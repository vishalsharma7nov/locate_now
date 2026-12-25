package com.hovr.locate_now

import android.app.Activity
import android.app.Application
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.SensorManager
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Android side of the plugin, called directly from Dart over JNI. One instance per Flutter engine
 * (the app's, and the background engine's when it runs).
 *
 * All state is touched on the main thread only: suspend calls and streams switch to
 * [Dispatchers.Main], and synchronous JNI calls already arrive on it.
 */
class LocateNowPlugin : FlutterPlugin, ActivityAware, LocateNowHostApi {
    private var context: Context? = null
    private var state: DeviceState? = null
    private var permissions: PermissionController? = null
    private var geofences: GeofenceManager? = null
    private var heading: HeadingSource? = null
    private val limiter = RequestLimiter(MAX_ACTIVE_REQUESTS)
    private val streams = mutableSetOf<Job>()
    private var scope: CoroutineScope? = null
    private var backgroundStreams = 0

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val ctx = binding.applicationContext
        val deviceState = DeviceState(ctx)
        context = ctx
        state = deviceState
        permissions = PermissionController(deviceState)
        geofences = GeofenceManager(ctx, deviceState).also { restoreGeofencesOnce(it) }
        ctx.getSystemService(SensorManager::class.java)?.let { heading = HeadingSource(it) }
        LocateNowHostApiRegistrar().register(this, binding)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        LocateNowHostApiRegistrar().unregister(this, binding)
        stopAll()
        scope?.cancel()
        scope = null
        permissions?.detach(finishPending = true)
        context = null
        state = null
        permissions = null
        geofences = null
        heading = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        permissions?.attach(binding)
        resumeTrackingIfNeeded()
    }

    override fun onDetachedFromActivityForConfigChanges() {
        permissions?.detach(finishPending = false)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        permissions?.attach(binding)
    }

    override fun onDetachedFromActivity() {
        permissions?.detach(finishPending = true)
    }

    private fun mainScope(): CoroutineScope = scope ?: CoroutineScope(SupervisorJob() + Dispatchers.Main).also { scope = it }

    private fun restoreGeofencesOnce(manager: GeofenceManager) {
        if (geofencesRestored) return
        geofencesRestored = true
        mainScope().launch { manager.restore() }
    }

    /** Tracking was saved but its service is gone (killed, not restarted): restart while visible. */
    private fun resumeTrackingIfNeeded() {
        val ctx = context ?: return
        val saved = BackgroundPrefs(ctx).trackingSettings ?: return
        if (LocationTrackingService.isRunning()) return
        try {
            LocationTrackingService.startTracking(ctx, saved)
            DebugLog.d("Resumed saved background tracking")
        } catch (e: IllegalStateException) {
            Log.w(TAG, "Saved background tracking not resumed", e)
        }
    }

    // ---- Status ----

    override suspend fun getStatus(): LocationStatus = withContext(Dispatchers.Main) { status() }

    override fun statusStream(): Flow<LocationStatus> = limited {
        val app = requireContext().applicationContext as Application
        callbackFlow {
            trySend(status())
            // Location switch toggled.
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    trySend(status())
                }
            }
            val filter = IntentFilter(LocationManager.PROVIDERS_CHANGED_ACTION)
                .apply { addAction(LocationManager.MODE_CHANGED_ACTION) }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                app.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                app.registerReceiver(receiver, filter)
            }
            // Permission changed in settings (granted, or "only this time" expired) shows on resume.
            val lifecycle = ResumeCallbacks { trySend(status()) }
            app.registerActivityLifecycleCallbacks(lifecycle)
            awaitClose {
                app.unregisterReceiver(receiver)
                app.unregisterActivityLifecycleCallbacks(lifecycle)
            }
        }.distinctUntilChanged().buffer(STREAM_BUFFER, BufferOverflow.DROP_OLDEST)
    }

    private fun status(): LocationStatus {
        val s = requireState()
        val foreground = s.hasForeground()
        // A grant made in settings clears a saved "denied forever".
        if (foreground && s.deniedForever) s.deniedForever = false
        return LocationStatus(
            permission = permissionFrom(foreground, s.hasBackground(), Build.VERSION.SDK_INT, s.deniedForever),
            precise = s.isGranted(FINE),
            serviceEnabled = s.serviceEnabled(),
            playServicesAvailable = s.playServicesAvailable(),
            shouldShowRationale = permissions?.shouldShowRationale() ?: false,
            backgroundDeclared = s.missingBackgroundDeclaration() == null,
            notificationsAllowed = s.notificationsAllowed(),
            batteryOptimized = s.batteryOptimized(),
            locationButtonOnly = s.locationButtonOnly(),
        )
    }

    // ---- Permission and settings dialogs ----

    override suspend fun requestPermission(always: Boolean): LocationPermission = withContext(Dispatchers.Main) {
        requirePermissions().requestPermission(always)
        status().permission
    }

    override suspend fun requestPrecise(purposeKey: String): Boolean = withContext(Dispatchers.Main) {
        requirePermissions().requestPrecise()
    }

    override suspend fun requestServiceEnable(): Boolean = withContext(Dispatchers.Main) {
        val s = requireState()
        if (s.playServicesAvailable()) {
            requirePermissions().requestServiceEnable()
        } else {
            // Without Google Play services there is no in-app dialog.
            openLocationSettings()
            s.serviceEnabled()
        }
    }

    override suspend fun requestNotificationPermission(): Boolean = withContext(Dispatchers.Main) {
        requirePermissions().requestNotifications()
    }

    // ---- Fixes ----

    override suspend fun getLastKnownPosition(): Position? = withContext(Dispatchers.Main) {
        checkReady(requireService = false)
        guardRevoked { source().lastKnown()?.toPosition() }
    }

    override suspend fun getCurrentPosition(
        accuracy: LocationAccuracy,
        timeoutMs: Long,
        maxAgeMs: Long,
        desiredAccuracyM: Double?,
    ): Position = withContext(Dispatchers.Main) {
        require(timeoutMs > 0) { "timeoutMs must be positive" }
        require(maxAgeMs >= 0) { "maxAgeMs must not be negative" }
        if (!limiter.tryAcquire()) throw tooMany()
        try {
            checkReady(requireService = true)
            val s = requireState()
            DebugLog.d("Current fix: accuracy=$accuracy timeout=${timeoutMs}ms desired=$desiredAccuracyM")
            if (desiredAccuracyM != null) {
                guardRevoked { source().bestWithin(accuracy, timeoutMs, desiredAccuracyM, s::lossReason) }
                    ?: throw failure(Codes.TIMEOUT, "No fix within $timeoutMs ms.")
            } else {
                val fix = guardRevoked { source().current(accuracy, timeoutMs, maxAgeMs) }
                    ?: throw failure(Codes.TIMEOUT, "No fix within $timeoutMs ms.")
                fix.toPosition() ?: throw failure(Codes.LOCATION_UNAVAILABLE, "The device returned an invalid fix.")
            }
        } finally {
            limiter.release()
        }
    }

    override fun positionStream(settings: StreamSettings): Flow<Position> = limited {
        flow {
            checkMode(settings)
            checkReady(requireService = true)
            val s = requireState()
            val fixes = source().updates(settings, s::lossReason).mapNotNull { it.toPosition() }
            if (!settings.background) {
                emitAll(fixes)
                return@flow
            }
            startBackground(settings)
            try {
                // The notification's "Stop" action ends the stream like a cancel.
                emitAll(fixes.until(LocationTrackingService.stopRequests))
            } finally {
                stopBackground()
            }
        }
    }

    override fun headingStream(filterDeg: Double): Flow<Heading> = limited {
        flow {
            val source = heading ?: throw failure(Codes.SENSOR_UNAVAILABLE, "This device has no sensors.")
            // Declination needs a location; without permission only magnetic heading is given.
            val s = requireState()
            val location = if (s.hasForeground()) {
                try {
                    source().lastKnown()
                } catch (e: SecurityException) {
                    DebugLog.d("No location for true heading: ${e.message}")
                    null
                }
            } else {
                null
            }
            emitAll(source.headings(filterDeg, location))
        }
    }

    private fun checkMode(settings: StreamSettings) {
        if (settings.mode == LocationMode.VISITS) {
            throw failure(Codes.UNSUPPORTED_PLATFORM, "Visits mode is only available on iOS.")
        }
    }

    private fun checkReady(requireService: Boolean) {
        val s = requireState()
        if (!s.hasForeground()) {
            val code = if (s.deniedForever) Codes.PERMISSION_DENIED_FOREVER else Codes.PERMISSION_DENIED
            throw failure(code, "Location permission not granted.")
        }
        if (requireService && !s.serviceEnabled()) {
            throw failure(Codes.SERVICE_DISABLED, "Device location is turned off.")
        }
    }

    private fun source(): LocationSource =
        createSource(requireContext(), requireState())
            ?: throw failure(Codes.LOCATION_UNAVAILABLE, "No location provider on this device.")

    private fun checkBackgroundDeclared() {
        requireState().missingBackgroundDeclaration()?.let {
            throw failure(Codes.MISSING_PERMISSION_DECLARATION, "Background tracking needs $it in AndroidManifest.xml.")
        }
    }

    private fun startBackground(settings: StreamSettings) {
        checkBackgroundDeclared()
        try {
            LocationTrackingService.hold(requireContext(), settings)
        } catch (e: IllegalStateException) {
            // ForegroundServiceStartNotAllowedException (Android 12+) extends IllegalStateException.
            throw failure(Codes.BACKGROUND_NOT_ALLOWED, "Start background tracking while the app is visible. ${e.message}")
        }
        backgroundStreams++
    }

    private fun stopBackground() {
        check(backgroundStreams > 0) { "stopBackground() without startBackground()" }
        backgroundStreams--
        context?.let { LocationTrackingService.release(it) }
    }

    // ---- Native background tracking ----

    override suspend fun startBackgroundTracking(settings: StreamSettings) = withContext(Dispatchers.Main) {
        checkMode(settings)
        checkReady(requireService = true)
        checkBackgroundDeclared()
        try {
            LocationTrackingService.startTracking(requireContext(), settings)
        } catch (e: IllegalStateException) {
            throw failure(Codes.BACKGROUND_NOT_ALLOWED, "Start background tracking while the app is visible. ${e.message}")
        }
    }

    override suspend fun stopBackgroundTracking() = withContext(Dispatchers.Main) {
        val ctx = requireContext()
        LocationTrackingService.stopTracking(ctx)
        HeadlessEngine.stopIfIdle(ctx)
    }

    override fun isBackgroundTracking(): Boolean = BackgroundPrefs(requireContext()).trackingSettings != null

    // ---- Geofences ----

    override suspend fun addGeofence(geofence: Geofence) = withContext(Dispatchers.Main) {
        requireGeofences().add(geofence)
    }

    override suspend fun removeGeofence(id: String) = withContext(Dispatchers.Main) {
        requireGeofences().remove(id)
    }

    override fun getGeofences(): List<Geofence> = requireGeofences().list()

    // ---- Background events ----

    override fun setBackgroundHandles(dispatcherHandle: Long, handlerHandle: Long) {
        val prefs = BackgroundPrefs(requireContext())
        prefs.dispatcherHandle = dispatcherHandle
        prefs.handlerHandle = handlerHandle
    }

    override fun getHandlerHandle(): Long = BackgroundPrefs(requireContext()).handlerHandle

    override fun backgroundEventSignals(): Flow<Long> = limited { BackgroundEvents.signalsFor(requireContext()) }

    // Reads a small app-private file on the calling thread; called rarely, in batches.
    override fun takeBackgroundEvents(max: Long): List<BackgroundEvent> {
        require(max in 1..MAX_EVENTS_PER_TAKE) { "max must be 1..$MAX_EVENTS_PER_TAKE" }
        return EventStore.get(requireContext()).take(max.toInt())
    }

    override fun backgroundHandled() {
        context?.let { HeadlessEngine.stopIfIdle(it) }
    }

    // ---- Housekeeping ----

    override fun stopAll() {
        val running = streams.toList()
        streams.clear()
        running.forEach { it.cancel() }
        if (running.isNotEmpty()) DebugLog.d("Stopped ${running.size} streams left by a previous Dart run")
    }

    override fun setDebugLogging(enabled: Boolean) {
        DebugLog.enabled = enabled
    }

    /** Runs [block] with a slot from [limiter], released when the flow ends, on the main thread. */
    private fun <T> limited(block: () -> Flow<T>): Flow<T> = flow {
        if (!limiter.tryAcquire()) throw tooMany()
        val job = currentCoroutineContext().job
        streams += job
        try {
            emitAll(block())
        } finally {
            streams -= job
            limiter.release()
        }
    }.flowOn(Dispatchers.Main)

    // ---- Settings ----

    override fun openAppSettings(): Boolean {
        val ctx = context ?: return false
        return startSettings(
            ctx,
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", ctx.packageName, null)),
        )
    }

    override fun openLocationSettings(): Boolean {
        val ctx = context ?: return false
        return startSettings(ctx, Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
    }

    // The list screen needs no permission; asking for an exemption directly is restricted by Play.
    override fun openBatteryOptimizationSettings(): Boolean {
        val ctx = context ?: return false
        return startSettings(ctx, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
    }

    private fun startSettings(ctx: Context, intent: Intent): Boolean = try {
        ctx.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: ActivityNotFoundException) {
        Log.w(TAG, "No settings screen for ${intent.action}", e)
        false
    }

    private fun requireContext(): Context = context ?: throw detached()
    private fun requireState(): DeviceState = state ?: throw detached()
    private fun requirePermissions(): PermissionController = permissions ?: throw detached()
    private fun requireGeofences(): GeofenceManager = geofences ?: throw detached()

    private companion object {
        /** Once per process: every engine shares the same saved geofences. */
        var geofencesRestored = false
    }
}

private fun detached() = failure(Codes.LOCATION_UNAVAILABLE, "Plugin is detached from the Flutter engine.")

private fun tooMany() = failure(Codes.TOO_MANY_REQUESTS, "More than $MAX_ACTIVE_REQUESTS location requests are running.")

/** A SecurityException here means the permission was revoked between the check and the call. */
private inline fun <T> guardRevoked(block: () -> T): T = try {
    block()
} catch (e: SecurityException) {
    throw failure(Codes.PERMISSION_DENIED, e.message ?: "Location permission was removed.")
}

/** Calls [onResume] whenever any activity of the app resumes. */
private class ResumeCallbacks(private val onResume: () -> Unit) : Application.ActivityLifecycleCallbacks {
    override fun onActivityResumed(activity: Activity) = onResume()
    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivityStarted(activity: Activity) = Unit
    override fun onActivityPaused(activity: Activity) = Unit
    override fun onActivityStopped(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}
