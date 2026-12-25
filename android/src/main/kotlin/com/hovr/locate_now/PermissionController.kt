package com.hovr.locate_now

import android.app.Activity
import android.content.Intent
import android.content.IntentSender
import android.content.pm.PackageManager
import android.os.Build
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CancellableContinuation
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.tasks.await
import kotlin.coroutines.resume

private const val REQUEST_FOREGROUND = 0x4C43 // "LC": unlikely to clash with app request codes.
private const val REQUEST_BACKGROUND = REQUEST_FOREGROUND + 1
private const val REQUEST_PRECISE = REQUEST_FOREGROUND + 2
private const val REQUEST_SETTINGS = REQUEST_FOREGROUND + 3
private const val REQUEST_NOTIFICATIONS = REQUEST_FOREGROUND + 4
private const val SETTINGS_INTERVAL_MS = 10_000L

/**
 * Runtime permission and "turn on location" dialogs. One dialog at a time; main thread only.
 * The activity comes and goes with [attach] / [detach].
 */
internal class PermissionController(private val state: DeviceState) :
    PluginRegistry.RequestPermissionsResultListener,
    PluginRegistry.ActivityResultListener {
    private var binding: ActivityPluginBinding? = null
    private var pending: CancellableContinuation<Unit>? = null

    val activity: Activity? get() = binding?.activity

    fun attach(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addRequestPermissionsResultListener(this)
        binding.addActivityResultListener(this)
    }

    /** On rotation the result still arrives on the new activity, so [finishPending] stays false. */
    fun detach(finishPending: Boolean) {
        binding?.removeRequestPermissionsResultListener(this)
        binding?.removeActivityResultListener(this)
        binding = null
        if (finishPending) resumePending()
    }

    fun shouldShowRationale(): Boolean {
        val act = activity ?: return false
        val permission = if (state.isDeclared(FINE)) FINE else COARSE
        return act.shouldShowRequestPermissionRationale(permission)
    }

    /** Asks for the declared foreground permissions, then background when [always]. */
    suspend fun requestPermission(always: Boolean) {
        val request = foregroundRequest(state.isDeclared(FINE), state.isDeclared(COARSE))
        if (request.isEmpty()) {
            throw failure(
                Codes.MISSING_PERMISSION_DECLARATION,
                "Add ACCESS_COARSE_LOCATION (and ACCESS_FINE_LOCATION if you need precise) to AndroidManifest.xml.",
            )
        }
        if (always && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !state.isDeclared(BACKGROUND)) {
            throw failure(Codes.MISSING_PERMISSION_DECLARATION, "Add ACCESS_BACKGROUND_LOCATION to AndroidManifest.xml.")
        }
        if (!state.hasForeground()) await(request, REQUEST_FOREGROUND)
        // Android requires background to be asked separately, after foreground was granted.
        if (always && state.hasForeground() && !state.hasBackground()) await(arrayOf(BACKGROUND), REQUEST_BACKGROUND)
    }

    /** Asks for precise location again (Android 12+ lets users grant approximate only). */
    suspend fun requestPrecise(): Boolean {
        if (state.isGranted(FINE)) return true
        if (!state.isDeclared(FINE)) {
            throw failure(Codes.MISSING_PERMISSION_DECLARATION, "Add ACCESS_FINE_LOCATION to AndroidManifest.xml.")
        }
        await(arrayOf(FINE, COARSE), REQUEST_PRECISE)
        return state.isGranted(FINE)
    }

    /** Android 13+: asks to show notifications; true when allowed afterwards. */
    suspend fun requestNotifications(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || state.notificationsAllowed()) {
            return state.notificationsAllowed()
        }
        if (!state.isDeclared(POST_NOTIFICATIONS)) {
            throw failure(Codes.MISSING_PERMISSION_DECLARATION, "Add POST_NOTIFICATIONS to AndroidManifest.xml.")
        }
        await(arrayOf(POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
        return state.notificationsAllowed()
    }

    /** Shows the Google Play "turn on location" dialog; true when location is on afterwards. */
    suspend fun requestServiceEnable(): Boolean {
        if (state.serviceEnabled()) return true
        val act = activity ?: throw failure(Codes.NO_ACTIVITY, "No visible activity to show the dialog.")
        val request = LocationSettingsRequest.Builder()
            .addLocationRequest(LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, SETTINGS_INTERVAL_MS).build())
            .build()
        try {
            LocationServices.getSettingsClient(act).checkLocationSettings(request).await()
        } catch (e: ResolvableApiException) {
            awaitDialog { e.startResolutionForResult(act, REQUEST_SETTINGS) }
        }
        return state.serviceEnabled()
    }

    private suspend fun await(permissions: Array<String>, code: Int) {
        val act = activity ?: throw failure(Codes.NO_ACTIVITY, "No visible activity to show the dialog.")
        awaitDialog { act.requestPermissions(permissions, code) }
    }

    private suspend fun awaitDialog(show: () -> Unit) {
        if (pending != null) throw failure(Codes.REQUEST_IN_PROGRESS, "Another location dialog is open.")
        suspendCancellableCoroutine { cont ->
            pending = cont
            cont.invokeOnCancellation { pending = null }
            try {
                show()
            } catch (e: IntentSender.SendIntentException) {
                pending = null
                cont.resume(Unit) // Settings dialog could not open; the caller reads the current state.
            }
        }
    }

    private fun resumePending() {
        val cont = pending ?: return
        pending = null
        if (cont.isActive) cont.resume(Unit)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray): Boolean {
        if (code !in REQUEST_FOREGROUND..REQUEST_NOTIFICATIONS || code == REQUEST_SETTINGS) return false
        // Empty results mean the dialog was dismissed: leave the saved flag unchanged.
        if (code == REQUEST_FOREGROUND && results.isNotEmpty()) {
            val granted = results.any { it == PackageManager.PERMISSION_GRANTED }
            // Denied with no rationale to show means the system will not ask again.
            state.deniedForever = !granted && !shouldShowRationale()
        }
        resumePending()
        return true
    }

    override fun onActivityResult(code: Int, resultCode: Int, data: Intent?): Boolean {
        if (code != REQUEST_SETTINGS) return false
        resumePending()
        return true
    }
}
