package com.hovr.locate_now

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.view.FlutterCallbackInformation
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import java.util.concurrent.atomic.AtomicInteger

/** Tells Dart listeners in any engine that saved events are waiting. */
internal object BackgroundEvents {
    private val signals = MutableSharedFlow<Long>(extraBufferCapacity = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    private val listeners = AtomicInteger(0)

    /** The waiting count on listen (when any), then a value after each new event. */
    fun signalsFor(context: Context): Flow<Long> = flow {
        listeners.incrementAndGet()
        try {
            val waiting = EventStore.get(context).count()
            if (waiting > 0) emit(waiting.toLong())
            emitAll(signals)
        } finally {
            listeners.decrementAndGet()
        }
    }

    /** Saves [event], then wakes a Dart listener or starts the background engine. */
    fun publish(context: Context, event: BackgroundEvent) {
        val store = EventStore.get(context)
        store.append(event)
        if (listeners.get() > 0) {
            signals.tryEmit(store.count().toLong())
        } else {
            HeadlessEngine.start(context)
        }
    }
}

/**
 * A Flutter engine without UI that runs the plugin's background entry point, which calls the
 * app's handler. Created on demand, kept while background tracking runs. Main thread only.
 */
internal object HeadlessEngine {
    private var engine: FlutterEngine? = null
    private var starting = false
    private val main = Handler(Looper.getMainLooper())

    fun start(context: Context) {
        val app = context.applicationContext
        main.post { startOnMain(app) }
    }

    /** Destroys the engine unless background tracking still needs it. */
    fun stopIfIdle(context: Context) {
        val app = context.applicationContext
        // Posted: Dart may call this from inside the engine that is being destroyed.
        main.post {
            if (BackgroundPrefs(app).trackingSettings != null) return@post
            engine?.destroy()
            engine = null
            DebugLog.d("Background engine stopped")
        }
    }

    private fun startOnMain(app: Context) {
        if (engine != null || starting) return
        val handle = BackgroundPrefs(app).dispatcherHandle
        if (handle == 0L) {
            DebugLog.d("No background handler registered; events stay saved until the app opens")
            return
        }
        starting = true
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(app)
        loader.ensureInitializationCompleteAsync(app, null, main) {
            starting = false
            runDispatcher(app, handle, loader.findAppBundlePath())
        }
    }

    private fun runDispatcher(app: Context, handle: Long, bundlePath: String) {
        if (engine != null) return
        val info = FlutterCallbackInformation.lookupCallbackInformation(handle)
        if (info == null) {
            Log.e(TAG, "Background handler not found; call LocateNow.registerBackgroundHandler again")
            return
        }
        val created = FlutterEngine(app)
        engine = created
        DebugLog.d("Background engine started")
        created.dartExecutor.executeDartCallback(DartExecutor.DartCallback(app.assets, bundlePath, info))
    }
}
