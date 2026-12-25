package com.hovr.locate_now

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExecutorCoroutineDispatcher
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.transformWhile
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.Executors

private const val CHANNEL_ID = "locate_now_tracking"
private const val NOTIFICATION_ID = 0x4C43
private const val ACTION_HOLD = "com.hovr.locate_now.HOLD"
private const val ACTION_TRACK = "com.hovr.locate_now.TRACK"
private const val ACTION_STOP = "com.hovr.locate_now.STOP"
private const val EXTRA_TITLE = "title"
private const val EXTRA_TEXT = "text"
private const val EXTRA_ICON = "icon"
private const val EXTRA_STOP = "stop"
private const val DEFAULT_TITLE = "Using your location"
private const val DEFAULT_TEXT = "Location is being tracked while the app is in the background."

/**
 * Foreground service (type `location`). Two jobs, either keeps it running:
 * - holds the notification while a Dart `getPositionStream(background: true)` runs;
 * - runs `startBackgroundTracking` itself, saving fixes for Dart, so tracking continues when the
 *   app is closed and resumes when Android restarts the service.
 *
 * Declared by the app, not by this plugin, so apps that never track in the background do not need
 * the Play Console foreground-service declaration. Main thread only.
 */
class LocationTrackingService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val io: ExecutorCoroutineDispatcher = Executors.newSingleThreadExecutor().asCoroutineDispatcher()
    private var trackingJob: Job? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = this
    }

    override fun onDestroy() {
        running = null
        scope.cancel()
        io.close()
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopRequestedByUser()
            return START_NOT_STICKY
        }
        // A null intent is Android restarting the service after it killed the process.
        val tracking = BackgroundPrefs(this).trackingSettings
        if (intent == null && tracking == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!enterForeground(intent, tracking)) return START_NOT_STICKY
        if (tracking != null && (intent == null || intent.action == ACTION_TRACK)) track(tracking)
        return if (tracking != null) START_STICKY else START_NOT_STICKY
    }

    private fun enterForeground(intent: Intent?, tracking: StreamSettings?): Boolean {
        val notification = buildNotification(
            title = intent?.getStringExtra(EXTRA_TITLE) ?: tracking?.notificationTitle ?: DEFAULT_TITLE,
            text = intent?.getStringExtra(EXTRA_TEXT) ?: tracking?.notificationText ?: DEFAULT_TEXT,
            icon = intent?.getStringExtra(EXTRA_ICON) ?: tracking?.notificationIcon,
            stopLabel = intent?.getStringExtra(EXTRA_STOP) ?: tracking?.notificationStopLabel,
        )
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            true
        } catch (e: RuntimeException) {
            // SecurityException or ForegroundServiceStartNotAllowedException: stop instead of crashing.
            // A restart from the background needs "Allow all the time" on Android 14+.
            Log.e(TAG, "Cannot start location foreground service", e)
            stopSelf()
            false
        }
    }

    private fun track(settings: StreamSettings) {
        trackingJob?.cancel()
        val state = DeviceState(this)
        val source = createSource(this, state)
        if (!state.hasForeground() || source == null) {
            Log.w(TAG, "Background tracking stopped: no permission or no location provider")
            endTracking()
            return
        }
        DebugLog.d("Native background tracking started")
        trackingJob = scope.launch {
            try {
                source.updates(settings) { state.lossReason() }.mapNotNull { it.toPosition() }.collect { fix ->
                    withContext(io) { BackgroundEvents.publish(this@LocationTrackingService, BackgroundEvent(fix)) }
                }
            } catch (e: FlutterError) {
                Log.w(TAG, "Background tracking ended: ${e.code} ${e.message}")
                endWithReason(e.code)
            } catch (e: SecurityException) {
                Log.w(TAG, "Background tracking ended: permission removed", e)
                endWithReason(Codes.PERMISSION_DENIED)
            }
        }
    }

    /** Tells the app's handler why tracking stopped, then stops it. */
    private suspend fun endWithReason(code: String) {
        withContext(io) {
            BackgroundEvents.publish(this@LocationTrackingService, BackgroundEvent(trackingStoppedCode = code))
        }
        endTracking()
    }

    /** Stops native tracking; the service stays while a Dart background stream holds it. */
    internal fun endTracking() {
        trackingJob?.cancel()
        trackingJob = null
        BackgroundPrefs(this).trackingSettings = null
        HeadlessEngine.stopIfIdle(this)
        stopIfUnused()
    }

    private fun stopRequestedByUser() {
        DebugLog.d("Tracking stopped from the notification")
        stopRequests.tryEmit(Unit)
        endTracking()
        stopSelf()
    }

    private fun stopIfUnused() {
        if (holders == 0 && trackingJob == null) stopSelf()
    }

    private fun buildNotification(title: String, text: String, icon: String?, stopLabel: String?): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            createChannel()
            Notification.Builder(this, CHANNEL_ID)
        } else {
            // Only constructor before Android 8, which has no channels.
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val iconRes = iconResource(icon)
        builder
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(iconRes)
            .setOngoing(true)
            .setContentIntent(openAppIntent())
        if (stopLabel != null) {
            val stop = PendingIntent.getService(
                this, 0, Intent(this, LocationTrackingService::class.java).setAction(ACTION_STOP),
                PendingIntent.FLAG_IMMUTABLE,
            )
            builder.addAction(Notification.Action.Builder(Icon.createWithResource(this, iconRes), stopLabel, stop).build())
        }
        return builder.build()
    }

    /** Resource id of the drawable named by the app, or the app icon. */
    private fun iconResource(name: String?): Int {
        if (name.isNullOrEmpty()) return applicationInfo.icon
        // Names come from Dart, so the id has to be looked up; no other API resolves a name.
        @Suppress("DiscouragedApi")
        val id = resources.getIdentifier(name, "drawable", packageName)
        if (id == 0) Log.w(TAG, "Notification icon \"$name\" not found in res/drawable; using the app icon")
        return if (id != 0) id else applicationInfo.icon
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(CHANNEL_ID, "Location tracking", NotificationManager.IMPORTANCE_LOW)
        manager.createNotificationChannel(channel)
    }

    private fun openAppIntent(): PendingIntent? {
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return null
        return PendingIntent.getActivity(this, 0, launch, PendingIntent.FLAG_IMMUTABLE)
    }

    internal companion object {
        /** Dart background streams holding the service. Main thread only. */
        private var holders = 0
        private var running: LocationTrackingService? = null

        /** Emits when the user taps "Stop" on the notification. */
        val stopRequests = MutableSharedFlow<Unit>(extraBufferCapacity = 1)

        /** Starts or joins the service for a Dart background stream; throws when Android refuses. */
        fun hold(context: Context, settings: StreamSettings) {
            launch(context, ACTION_HOLD, settings)
            holders++
        }

        fun release(context: Context) {
            check(holders > 0) { "release() without hold()" }
            holders--
            if (holders == 0 && BackgroundPrefs(context).trackingSettings == null) {
                context.stopService(Intent(context, LocationTrackingService::class.java))
            }
        }

        /** Saves [settings] and starts native tracking; throws when Android refuses. */
        fun startTracking(context: Context, settings: StreamSettings) {
            val prefs = BackgroundPrefs(context)
            prefs.trackingSettings = settings
            try {
                launch(context, ACTION_TRACK, settings)
            } catch (e: IllegalStateException) {
                prefs.trackingSettings = null
                throw e
            }
        }

        fun stopTracking(context: Context) {
            val service = running
            if (service != null) service.endTracking() else BackgroundPrefs(context).trackingSettings = null
        }

        fun isRunning(): Boolean = running != null

        private fun launch(context: Context, action: String, settings: StreamSettings) {
            val intent = Intent(context, LocationTrackingService::class.java)
                .setAction(action)
                .putExtra(EXTRA_TITLE, settings.notificationTitle)
                .putExtra(EXTRA_TEXT, settings.notificationText)
                .putExtra(EXTRA_ICON, settings.notificationIcon)
                .putExtra(EXTRA_STOP, settings.notificationStopLabel)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }
}

/** Marks the end of [until]'s upstream. */
private object End

/** Completes normally when [signal] emits once, or when this flow completes. */
internal fun <T : Any> Flow<T>.until(signal: Flow<*>): Flow<T> {
    val values: Flow<Any> = map<T, Any> { it }.onCompletion { if (it == null) emit(End) }
    return merge(values, signal.take(1).map { End }).transformWhile { item ->
        if (item === End) return@transformWhile false
        @Suppress("UNCHECKED_CAST") // Every item that is not End came from this Flow<T>.
        emit(item as T)
        true
    }
}
