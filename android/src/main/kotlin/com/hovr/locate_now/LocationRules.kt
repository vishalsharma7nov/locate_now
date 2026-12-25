package com.hovr.locate_now

import android.Manifest
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.SystemClock
import android.util.Log
import com.google.android.gms.location.Priority
import java.util.concurrent.atomic.AtomicInteger

internal const val FINE = Manifest.permission.ACCESS_FINE_LOCATION
internal const val COARSE = Manifest.permission.ACCESS_COARSE_LOCATION
internal const val BACKGROUND = Manifest.permission.ACCESS_BACKGROUND_LOCATION
internal const val POST_NOTIFICATIONS = "android.permission.POST_NOTIFICATIONS"

/** Most location requests (fixes, streams, status and heading streams) running at once. */
internal const val MAX_ACTIVE_REQUESTS = 8

/** Fixes buffered for a slow Dart listener before the oldest are dropped. */
internal const val STREAM_BUFFER = 64

/** Google Play services allows 100 geofences per app. */
internal const val MAX_GEOFENCES = 100

/** Largest geofence radius accepted, metres. */
internal const val MAX_GEOFENCE_RADIUS_M = 100_000.0

/** Background events kept on the device before the oldest are dropped. */
internal const val MAX_QUEUED_EVENTS = 1000

/** Most events handed to Dart in one call. */
internal const val MAX_EVENTS_PER_TAKE = 500

/** `PackageInfo.REQUESTED_PERMISSION_ONLY_FOR_LOCATION_BUTTON` (API 37); the plugin compiles against 36. */
internal const val FLAG_ONLY_FOR_LOCATION_BUTTON = 131072

internal const val TAG = "LocateNow"

private const val SDK_BACKGROUND_PERMISSION = 29
private const val SDK_FUSED_PROVIDER = 31
private const val SDK_EXTRA_ACCURACY = 26
private const val SDK_IS_MOCK = 31
private const val SDK_MSL_ALTITUDE = 34
private const val NANOS_PER_MILLI = 1_000_000L
private const val MAX_LATITUDE = 90.0
private const val MAX_LONGITUDE = 180.0
private const val SIGNIFICANT_DISTANCE_M = 500f
private const val SIGNIFICANT_INTERVAL_MS = 5 * 60_000L
private const val SIGNIFICANT_MAX_DELAY_MS = 15 * 60_000L
private const val SATELLITES_EXTRA = "satellites"

/** Error codes; must match `LocationFailure.code` in lib/src/exceptions.dart. */
internal object Codes {
    const val PERMISSION_DENIED = "PERMISSION_DENIED"
    const val PERMISSION_DENIED_FOREVER = "PERMISSION_DENIED_FOREVER"
    const val BACKGROUND_PERMISSION_DENIED = "BACKGROUND_PERMISSION_DENIED"
    const val MISSING_PERMISSION_DECLARATION = "MISSING_PERMISSION_DECLARATION"
    const val SERVICE_DISABLED = "SERVICE_DISABLED"
    const val TIMEOUT = "TIMEOUT"
    const val LOCATION_UNAVAILABLE = "LOCATION_UNAVAILABLE"
    const val SENSOR_UNAVAILABLE = "SENSOR_UNAVAILABLE"
    const val BACKGROUND_NOT_ALLOWED = "BACKGROUND_NOT_ALLOWED"
    const val NO_ACTIVITY = "NO_ACTIVITY"
    const val REQUEST_IN_PROGRESS = "REQUEST_IN_PROGRESS"
    const val TOO_MANY_REQUESTS = "TOO_MANY_REQUESTS"
    const val LIMIT_REACHED = "LIMIT_REACHED"
    const val UNSUPPORTED_PLATFORM = "UNSUPPORTED_PLATFORM"
}

/** Error that reaches Dart as a `LocationException` with [code]. */
internal fun failure(code: String, message: String): FlutterError = FlutterError(code, message)

/** Debug log switched on from Dart. Never logs coordinates. */
internal object DebugLog {
    @Volatile var enabled = false

    fun d(message: String) {
        if (enabled) Log.d(TAG, message)
    }
}

/**
 * Permission seen by Dart. [deniedForever] is the plugin's saved flag: Android has no API for
 * "will not show the dialog again", so it is inferred after a request.
 */
internal fun permissionFrom(
    foreground: Boolean,
    background: Boolean,
    sdk: Int,
    deniedForever: Boolean,
): LocationPermission = when {
    foreground && (background || sdk < SDK_BACKGROUND_PERMISSION) -> LocationPermission.ALWAYS
    foreground -> LocationPermission.WHILE_IN_USE
    deniedForever -> LocationPermission.DENIED_FOREVER
    else -> LocationPermission.DENIED
}

/** Permissions to ask for: only what the app manifest declares (Play minimum-scope policy). */
internal fun foregroundRequest(declaredFine: Boolean, declaredCoarse: Boolean): Array<String> = when {
    declaredFine -> arrayOf(FINE, COARSE)
    declaredCoarse -> arrayOf(COARSE)
    else -> emptyArray()
}

/** Fused Location Provider priority for this accuracy. */
internal fun LocationAccuracy.toPriority(): Int = when (this) {
    LocationAccuracy.LOWEST -> Priority.PRIORITY_PASSIVE
    LocationAccuracy.LOW -> Priority.PRIORITY_LOW_POWER
    LocationAccuracy.BALANCED -> Priority.PRIORITY_BALANCED_POWER_ACCURACY
    LocationAccuracy.HIGH, LocationAccuracy.BEST -> Priority.PRIORITY_HIGH_ACCURACY
}

/** Values of one native update request. */
internal data class RequestShape(
    val accuracy: LocationAccuracy,
    val intervalMs: Long,
    val distanceM: Float,
    val maxDelayMs: Long,
)

/** Request values for [settings]; significant-change mode trades precision for battery. */
internal fun requestShape(settings: StreamSettings): RequestShape = when (settings.mode) {
    LocationMode.SIGNIFICANT_CHANGES -> RequestShape(
        accuracy = LocationAccuracy.BALANCED,
        intervalMs = SIGNIFICANT_INTERVAL_MS,
        distanceM = maxOf(SIGNIFICANT_DISTANCE_M, settings.distanceFilterM.toFloat()),
        maxDelayMs = SIGNIFICANT_MAX_DELAY_MS,
    )
    LocationMode.CONTINUOUS, LocationMode.VISITS -> RequestShape(
        accuracy = settings.accuracy,
        intervalMs = settings.intervalMs,
        distanceM = settings.distanceFilterM.toFloat(),
        maxDelayMs = settings.maxUpdateDelayMs,
    )
}

/** Platform providers to try, best first, when Google Play services is missing. */
internal fun providerCandidates(
    accuracy: LocationAccuracy,
    fineGranted: Boolean,
    sdk: Int,
    networkAvailable: Boolean = true,
): List<String> {
    val highAccuracy = accuracy == LocationAccuracy.HIGH || accuracy == LocationAccuracy.BEST
    // Without a network provider (no Play services) only GPS can produce a fix.
    val wantsGps = fineGranted && (highAccuracy || !networkAvailable)
    val fused = if (sdk >= SDK_FUSED_PROVIDER) listOf(LocationManager.FUSED_PROVIDER) else emptyList()
    val tail = if (networkAvailable) listOf(LocationManager.NETWORK_PROVIDER) else emptyList()
    return when {
        wantsGps -> listOf(LocationManager.GPS_PROVIDER) + fused + tail
        else -> fused + tail + LocationManager.PASSIVE_PROVIDER
    }
}

/** True for coordinates and accuracy a real fix can have. */
internal fun isValidFix(latitude: Double, longitude: Double, accuracyM: Float): Boolean =
    latitude.isFinite() && longitude.isFinite() && accuracyM.isFinite() &&
        latitude in -MAX_LATITUDE..MAX_LATITUDE && longitude in -MAX_LONGITUDE..MAX_LONGITUDE && accuracyM >= 0f

/** Null when [geofence] is valid, else why not. */
internal fun geofenceProblem(geofence: Geofence): String? = when {
    geofence.id.isEmpty() -> "id must not be empty"
    !isValidFix(geofence.latitude, geofence.longitude, 0f) -> "coordinates out of range"
    !(geofence.radiusM > 0.0 && geofence.radiusM <= MAX_GEOFENCE_RADIUS_M) -> "radiusM must be in (0, 100000]"
    !geofence.notifyOnEntry && !geofence.notifyOnExit -> "notifyOnEntry or notifyOnExit must be true"
    else -> null
}

/** Age from the monotonic clock, so wall-clock changes do not affect it. */
internal fun ageMs(fixElapsedNanos: Long, nowElapsedNanos: Long): Long =
    ((nowElapsedNanos - fixElapsedNanos) / NANOS_PER_MILLI).coerceAtLeast(0L)

/** The more accurate of two fixes; [candidate] wins ties because it is newer. */
internal fun moreAccurate(best: Position?, candidate: Position): Position =
    if (best == null || candidate.accuracyM <= best.accuracyM) candidate else best

/** Provider name to the bridge value. */
internal fun sourceOf(provider: String?): PositionSource = when (provider) {
    LocationManager.GPS_PROVIDER -> PositionSource.GPS
    LocationManager.NETWORK_PROVIDER -> PositionSource.NETWORK
    LocationManager.PASSIVE_PROVIDER -> PositionSource.PASSIVE
    "fused" -> PositionSource.FUSED
    else -> PositionSource.UNKNOWN
}

/** Counts running requests and refuses more than [max]. Thread-safe. */
internal class RequestLimiter(private val max: Int) {
    private val active = AtomicInteger(0)

    init {
        require(max > 0) { "max must be positive" }
    }

    fun tryAcquire(): Boolean {
        val after = active.incrementAndGet()
        if (after <= max) return true
        active.decrementAndGet()
        return false
    }

    fun release() {
        val after = active.decrementAndGet()
        check(after >= 0) { "release() without tryAcquire()" }
    }
}

/** Bridge value for this fix, or null when it has impossible values. */
internal fun Location.toPosition(): Position? {
    if (!isValidFix(latitude, longitude, accuracy)) return null
    val sdk = Build.VERSION.SDK_INT
    val extra = sdk >= SDK_EXTRA_ACCURACY
    val msl = sdk >= SDK_MSL_ALTITUDE && hasMslAltitude()
    val satellites = extras?.takeIf { it.containsKey(SATELLITES_EXTRA) }?.getInt(SATELLITES_EXTRA)
    return Position(
        latitude = latitude,
        longitude = longitude,
        accuracyM = accuracy.toDouble(),
        altitudeM = if (msl) mslAltitudeMeters else null,
        ellipsoidalAltitudeM = if (hasAltitude()) altitude else null,
        altitudeAccuracyM = if (extra && hasVerticalAccuracy()) verticalAccuracyMeters.toDouble() else null,
        speedMps = if (hasSpeed()) speed.toDouble() else null,
        speedAccuracyMps = if (extra && hasSpeedAccuracy()) speedAccuracyMetersPerSecond.toDouble() else null,
        headingDeg = if (hasBearing()) bearing.toDouble() else null,
        headingAccuracyDeg = if (extra && hasBearingAccuracy()) bearingAccuracyDegrees.toDouble() else null,
        timestampMs = time,
        ageMs = ageMs(elapsedRealtimeNanos, SystemClock.elapsedRealtimeNanos()),
        isMocked = isMockFix(),
        source = sourceOf(provider),
        satellites = satellites?.toLong(),
    )
}

private fun Location.isMockFix(): Boolean =
    if (Build.VERSION.SDK_INT >= SDK_IS_MOCK) {
        isMock
    } else {
        // Only API for Android 7-11, where isMock does not exist yet.
        @Suppress("DEPRECATION")
        isFromMockProvider
    }
