package com.hovr.locate_now_button

import android.app.Activity
import android.content.Context
import android.util.Log
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.View
import android.widget.FrameLayout
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.core.locationbutton.LocationButton
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

private const val VIEW_TYPE = "locate_now_button/view"
private const val CHANNEL_PREFIX = "locate_now_button/view_"
private const val TAG = "LocationButton"

/** Registers the system location button as a platform view. */
class LocationButtonPlugin : FlutterPlugin, ActivityAware {
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val factory = ButtonFactory(binding.binaryMessenger) { activity }
        binding.platformViewRegistry.registerViewFactory(VIEW_TYPE, factory)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) = Unit

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }
}

private class ButtonFactory(
    private val messenger: BinaryMessenger,
    private val activity: () -> Activity?,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val channel = MethodChannel(messenger, CHANNEL_PREFIX + viewId)
        return ButtonView(context, activity(), ButtonParams.from(args), channel)
    }
}

/** One button. Reports the permission result and errors to Dart on [channel]. */
private class ButtonView(
    context: Context,
    activity: Activity?,
    params: ButtonParams,
    private val channel: MethodChannel,
) : PlatformView {
    private val view: View = createButton(context, activity, params)

    override fun getView(): View = view

    /**
     * The button's style reads `?colorPrimary`, which Flutter's default launch
     * theme does not define. Apps with an AppCompat or Material theme keep it.
     */
    private fun themed(activity: Activity): Context {
        val value = TypedValue()
        val hasPrimary = activity.theme.resolveAttribute(androidx.appcompat.R.attr.colorPrimary, value, true)
        return if (hasPrimary) activity else ContextThemeWrapper(activity, androidx.appcompat.R.style.Theme_AppCompat_DayNight)
    }

    override fun dispose() = Unit

    private fun createButton(context: Context, activity: Activity?, params: ButtonParams): View {
        // The button returns its result through the activity-result API.
        if (activity !is ActivityResultRegistryOwner) {
            val problem = "MainActivity must extend FlutterFragmentActivity for the location button."
            Log.e(TAG, problem)
            // After the Dart side has its handler: it is set before the view is created.
            channel.invokeMethod("onError", problem)
            return FrameLayout(context)
        }
        val density = context.resources.displayMetrics.density
        return LocationButton(themed(activity)).apply {
            // The activity-result key is derived from the view id.
            id = View.generateViewId()
            parentActivity = activity
            setTextType(textTypeFor(params.textIndex))
            params.backgroundColor?.let(::setBackgroundColor)
            params.textColor?.let(::setTextColor)
            params.iconTint?.let(::setIconTint)
            params.strokeColor?.let(::setStrokeColor)
            params.strokeWidthDp?.let { setStrokeWidth((it * density).toInt()) }
            params.cornerRadiusDp?.let { setCornerRadius((it * density).toFloat()) }
            setOnPermissionResultListener { granted -> channel.invokeMethod("onPermissionResult", granted) }
            setOnErrorListener { error ->
                Log.e(TAG, "Location button failed", error)
                channel.invokeMethod("onError", error.message ?: error.javaClass.simpleName)
            }
        }
    }
}
