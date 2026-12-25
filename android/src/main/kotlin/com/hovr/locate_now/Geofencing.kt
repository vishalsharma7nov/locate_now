package com.hovr.locate_now

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import com.google.android.gms.location.GeofenceStatusCodes
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import com.google.android.gms.location.Geofence as PlayGeofence

private const val GEOFENCE_REQUEST_CODE = 0x4C47

/**
 * Geofences through Google Play services. Saved by the plugin too, because Android drops them on
 * reboot, app update and when location is switched off. Main thread only.
 */
internal class GeofenceManager(private val context: Context, private val state: DeviceState) {
    private val prefs = BackgroundPrefs(context)

    fun list(): List<Geofence> = prefs.geofences

    suspend fun add(geofence: Geofence) {
        geofenceProblem(geofence)?.let { throw IllegalArgumentException("Invalid geofence: $it") }
        checkCanMonitor()
        val others = prefs.geofences.filter { it.id != geofence.id }
        if (others.size >= MAX_GEOFENCES) {
            throw failure(Codes.LIMIT_REACHED, "At most $MAX_GEOFENCES geofences; remove one first.")
        }
        register(listOf(geofence))
        prefs.geofences = others + geofence
        DebugLog.d("Geofence added (${others.size + 1} active)")
    }

    suspend fun remove(id: String) {
        val all = prefs.geofences
        if (all.none { it.id == id }) return
        prefs.geofences = all.filter { it.id != id }
        if (state.playServicesAvailable()) {
            LocationServices.getGeofencingClient(context).removeGeofences(listOf(id)).await()
        }
    }

    /** Registers the saved geofences again; failures are logged, the list is kept for next time. */
    suspend fun restore() {
        val saved = prefs.geofences
        if (saved.isEmpty()) return
        try {
            checkCanMonitor()
            register(saved)
            DebugLog.d("Restored ${saved.size} geofences")
        } catch (e: FlutterError) {
            Log.w(TAG, "Geofences not restored: ${e.message}")
        } catch (e: Exception) {
            // Play services task failures (ApiException) and revoked permission.
            Log.w(TAG, "Geofences not restored", e)
        }
    }

    private fun checkCanMonitor() {
        if (!state.playServicesAvailable()) {
            throw failure(Codes.UNSUPPORTED_PLATFORM, "Geofencing needs Google Play services.")
        }
        if (!state.isGranted(FINE)) {
            throw failure(Codes.PERMISSION_DENIED, "Geofencing needs precise location (ACCESS_FINE_LOCATION).")
        }
        if (!state.hasBackground()) {
            throw failure(
                Codes.BACKGROUND_PERMISSION_DENIED,
                "Geofencing needs \"Allow all the time\": call requestPermission(always: true).",
            )
        }
    }

    @SuppressLint("MissingPermission") // checkCanMonitor() ran first.
    private suspend fun register(geofences: List<Geofence>) {
        val request = GeofencingRequest.Builder()
            .setInitialTrigger(GeofencingRequest.INITIAL_TRIGGER_ENTER)
            .addGeofences(geofences.map(::toPlay))
            .build()
        try {
            LocationServices.getGeofencingClient(context).addGeofences(request, pendingIntent(context)).await()
        } catch (e: SecurityException) {
            throw failure(Codes.PERMISSION_DENIED, e.message ?: "Location permission was removed.")
        } catch (e: com.google.android.gms.common.api.ApiException) {
            val code = if (e.statusCode == GeofenceStatusCodes.GEOFENCE_TOO_MANY_GEOFENCES) {
                Codes.LIMIT_REACHED
            } else {
                Codes.LOCATION_UNAVAILABLE
            }
            throw failure(code, "Geofence not added: ${GeofenceStatusCodes.getStatusCodeString(e.statusCode)}")
        }
    }

    private fun toPlay(g: Geofence): PlayGeofence {
        val transitions = (if (g.notifyOnEntry) PlayGeofence.GEOFENCE_TRANSITION_ENTER else 0) or
            (if (g.notifyOnExit) PlayGeofence.GEOFENCE_TRANSITION_EXIT else 0)
        return PlayGeofence.Builder()
            .setRequestId(g.id)
            .setCircularRegion(g.latitude, g.longitude, g.radiusM.toFloat())
            .setExpirationDuration(PlayGeofence.NEVER_EXPIRE)
            .setTransitionTypes(transitions)
            .build()
    }

    companion object {
        /** Mutable: Play services adds the event extras (required since Android 12). */
        fun pendingIntent(context: Context): PendingIntent {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
            val intent = Intent(context, GeofenceReceiver::class.java)
            return PendingIntent.getBroadcast(context, GEOFENCE_REQUEST_CODE, intent, flags)
        }
    }
}

/** Receives geofence transitions from Play services, also when the app is not running. */
class GeofenceReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val event = GeofencingEvent.fromIntent(intent) ?: return
        if (event.hasError()) {
            // GEOFENCE_NOT_AVAILABLE: location was switched off; restore() runs on next app start.
            Log.w(TAG, "Geofence error: ${GeofenceStatusCodes.getStatusCodeString(event.errorCode)}")
            return
        }
        val transition = when (event.geofenceTransition) {
            PlayGeofence.GEOFENCE_TRANSITION_ENTER -> GeofenceTransition.ENTER
            PlayGeofence.GEOFENCE_TRANSITION_EXIT -> GeofenceTransition.EXIT
            else -> return
        }
        val position = event.triggeringLocation?.toPosition()
        val now = System.currentTimeMillis()
        val pending = goAsync()
        // Saving touches a file: off the main thread, but in order.
        Thread {
            try {
                event.triggeringGeofences.orEmpty().forEach { fence ->
                    val geofenceEvent = GeofenceEvent(fence.requestId, transition, now, position)
                    BackgroundEvents.publish(context, BackgroundEvent(geofence = geofenceEvent))
                }
            } finally {
                pending.finish()
            }
        }.start()
    }
}

/** Puts saved geofences back after a reboot or app update. Needs RECEIVE_BOOT_COMPLETED. */
class GeofenceRestoreReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action != Intent.ACTION_BOOT_COMPLETED && action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val pending = goAsync()
        val manager = GeofenceManager(context, DeviceState(context))
        CoroutineScope(Dispatchers.Main).launch {
            try {
                manager.restore()
            } finally {
                pending.finish()
            }
        }
    }
}
