package com.hovr.locate_now

import android.annotation.SuppressLint
import android.content.Context
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.tasks.CancellationTokenSource
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume

/** Interval used while waiting for a target accuracy. */
private const val ACCURACY_WAIT_INTERVAL_MS = 1_000L

/**
 * Where fixes come from. Callers check permission first; a SecurityException still means the
 * permission was revoked in between. Main thread only.
 */
internal interface LocationSource {
    suspend fun lastKnown(): Location?

    /** A fresh fix no older than [maxAgeMs], or null when none arrives within [timeoutMs]. */
    suspend fun current(accuracy: LocationAccuracy, timeoutMs: Long, maxAgeMs: Long): Location?

    /** Fixes until cancelled; [onUnavailable] decides whether a loss of signal ends the stream. */
    fun updates(settings: StreamSettings, onUnavailable: () -> Throwable?): Flow<Location>
}

/**
 * Waits up to [timeoutMs] for a fix with accuracy of [desiredAccuracyM] or better, and returns the
 * most accurate fix seen (null when none arrived).
 */
internal suspend fun LocationSource.bestWithin(
    accuracy: LocationAccuracy,
    timeoutMs: Long,
    desiredAccuracyM: Double,
    onUnavailable: () -> Throwable?,
): Position? {
    require(timeoutMs > 0) { "timeoutMs must be positive" }
    require(desiredAccuracyM > 0) { "desiredAccuracyM must be positive" }
    var best: Position? = null
    val settings = singleFixSettings(accuracy)
    withTimeoutOrNull(timeoutMs) {
        updates(settings, onUnavailable)
            .mapNotNull { it.toPosition() }
            .takeWhile { fix ->
                best = moreAccurate(best, fix)
                fix.accuracyM > desiredAccuracyM
            }
            .collect { }
    }
    return best
}

private fun singleFixSettings(accuracy: LocationAccuracy) = StreamSettings(
    accuracy = accuracy,
    distanceFilterM = 0.0,
    intervalMs = ACCURACY_WAIT_INTERVAL_MS,
    maxUpdateDelayMs = 0L,
    background = false,
    activityType = ActivityType.OTHER,
    pauseAutomatically = false,
    mode = LocationMode.CONTINUOUS,
)

/** Fused provider when Google Play services works, else Android's LocationManager; null when neither. */
internal fun createSource(context: Context, state: DeviceState): LocationSource? {
    if (state.playServicesAvailable()) return FusedSource(LocationServices.getFusedLocationProviderClient(context))
    val manager = context.getSystemService(LocationManager::class.java) ?: return null
    return PlatformSource(manager) { state.isGranted(FINE) }
}

/** Google Play services Fused Location Provider. */
@SuppressLint("MissingPermission") // Checked by the plugin before every call.
internal class FusedSource(private val client: FusedLocationProviderClient) : LocationSource {
    override suspend fun lastKnown(): Location? = client.lastLocation.await()

    override suspend fun current(accuracy: LocationAccuracy, timeoutMs: Long, maxAgeMs: Long): Location? {
        require(timeoutMs > 0) { "timeoutMs must be positive" }
        require(maxAgeMs >= 0) { "maxAgeMs must not be negative" }
        val request = CurrentLocationRequest.Builder()
            .setPriority(accuracy.toPriority())
            .setDurationMillis(timeoutMs)
            // Google's default accepts a cached fix up to a minute old.
            .setMaxUpdateAgeMillis(maxAgeMs)
            .build()
        val cancel = CancellationTokenSource()
        return try {
            client.getCurrentLocation(request, cancel.token).await()
        } finally {
            // Stops the native request when the coroutine was cancelled (no-op after success).
            cancel.cancel()
        }
    }

    override fun updates(settings: StreamSettings, onUnavailable: () -> Throwable?): Flow<Location> = callbackFlow {
        val shape = requestShape(settings)
        val highAccuracy = shape.accuracy == LocationAccuracy.HIGH || shape.accuracy == LocationAccuracy.BEST
        val request = LocationRequest.Builder(shape.accuracy.toPriority(), shape.intervalMs)
            .setMinUpdateDistanceMeters(shape.distanceM)
            .setMaxUpdateDelayMillis(shape.maxDelayMs)
            .setWaitForAccurateLocation(highAccuracy)
            .build()
        val callback = object : LocationCallback() {
            override fun onLocationResult(result: LocationResult) {
                result.locations.forEach { trySend(it) }
            }

            override fun onLocationAvailability(availability: LocationAvailability) {
                if (!availability.isLocationAvailable) onUnavailable()?.let { close(it) }
            }
        }
        DebugLog.d("Fused updates: priority=${request.priority} interval=${shape.intervalMs}ms")
        client.requestLocationUpdates(request, callback, Looper.getMainLooper())
            .addOnFailureListener { close(failure(Codes.LOCATION_UNAVAILABLE, it.message ?: "Request failed.")) }
        awaitClose {
            client.removeLocationUpdates(callback)
                .addOnFailureListener { Log.w(TAG, "removeLocationUpdates failed", it) }
        }
    }.buffer(STREAM_BUFFER, BufferOverflow.DROP_OLDEST)
}

/** Android's own LocationManager, for devices without Google Play services. */
@SuppressLint("MissingPermission") // Checked by the plugin before every call.
internal class PlatformSource(
    private val manager: LocationManager,
    private val fineGranted: () -> Boolean,
) : LocationSource {
    override suspend fun lastKnown(): Location? =
        providers(LocationAccuracy.BEST).mapNotNull { manager.getLastKnownLocation(it) }
            .maxByOrNull { it.elapsedRealtimeNanos }

    override suspend fun current(accuracy: LocationAccuracy, timeoutMs: Long, maxAgeMs: Long): Location? {
        require(timeoutMs > 0) { "timeoutMs must be positive" }
        lastKnown()?.takeIf { ageMs(it.elapsedRealtimeNanos, SystemClock.elapsedRealtimeNanos()) <= maxAgeMs }
            ?.let { return it }
        val provider = providers(accuracy).firstOrNull() ?: return null
        DebugLog.d("Platform current fix from $provider")
        return withTimeoutOrNull(timeoutMs) {
            suspendCancellableCoroutine { cont ->
                val listener = object : LocationListener {
                    override fun onLocationChanged(location: Location) {
                        manager.removeUpdates(this)
                        if (cont.isActive) cont.resume(location)
                    }
                }
                manager.requestLocationUpdates(provider, 0L, 0f, listener, Looper.getMainLooper())
                cont.invokeOnCancellation { manager.removeUpdates(listener) }
            }
        }
    }

    override fun updates(settings: StreamSettings, onUnavailable: () -> Throwable?): Flow<Location> = callbackFlow {
        val shape = requestShape(settings)
        val provider = providers(shape.accuracy).firstOrNull()
        if (provider == null) {
            close(failure(Codes.LOCATION_UNAVAILABLE, "No location provider is enabled."))
            return@callbackFlow
        }
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                trySend(location)
            }

            override fun onProviderDisabled(provider: String) {
                onUnavailable()?.let { close(it) }
            }
        }
        DebugLog.d("Platform updates from $provider every ${shape.intervalMs}ms")
        manager.requestLocationUpdates(provider, shape.intervalMs, shape.distanceM, listener, Looper.getMainLooper())
        awaitClose { manager.removeUpdates(listener) }
    }.buffer(STREAM_BUFFER, BufferOverflow.DROP_OLDEST)

    private fun providers(accuracy: LocationAccuracy): List<String> =
        providerCandidates(
            accuracy,
            fineGranted(),
            Build.VERSION.SDK_INT,
            networkAvailable = manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER),
        ).filter { manager.isProviderEnabled(it) }
}
