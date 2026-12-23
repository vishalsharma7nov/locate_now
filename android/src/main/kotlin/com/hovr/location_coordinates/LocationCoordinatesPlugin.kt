package com.hovr.location_coordinates

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Looper
import android.provider.Settings
import android.util.Log
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry

private const val TAG = "LocationCoordinates"
private const val REQUEST_FOREGROUND = 0x4C43 // "LC": unlikely to clash with app request codes.
private const val REQUEST_BACKGROUND = REQUEST_FOREGROUND + 1
private val FOREGROUND_PERMISSIONS = arrayOf(
    Manifest.permission.ACCESS_FINE_LOCATION,
    Manifest.permission.ACCESS_COARSE_LOCATION,
)

/** Android side of the plugin: permission and fixes from the Fused Location Provider. */
class LocationCoordinatesPlugin :
    FlutterPlugin,
    ActivityAware,
    PluginRegistry.RequestPermissionsResultListener,
    LocationCoordinatesHostApi {
    private var context: Context? = null
    private var client: FusedLocationProviderClient? = null
    private var binding: ActivityPluginBinding? = null
    private var pendingRequest: ((Result<LocationPermission>) -> Unit)? = null
    private var pendingAlways = false

    // shortcut: kept in memory only, so after an app restart a permanently denied permission
    // reads as DENIED until the next request; persist it if apps need it at cold start.
    private var deniedForever = false

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        val appContext = flutterPluginBinding.applicationContext
        context = appContext
        client = LocationServices.getFusedLocationProviderClient(appContext)
        LocationCoordinatesHostApi.setUp(flutterPluginBinding.binaryMessenger, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        LocationCoordinatesHostApi.setUp(binding.binaryMessenger, null)
        context = null
        client = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = detachActivity(completePending = false)

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() = detachActivity(completePending = true)

    private fun detachActivity(completePending: Boolean) {
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        // On rotation the result still arrives on the recreated activity, so keep waiting.
        if (completePending) finishRequest()
    }

    // ---- Permission ----

    override fun checkPermission(): LocationPermission {
        val ctx = context ?: return LocationPermission.DENIED
        return permissionFrom(
            foreground = hasForeground(ctx),
            background = isGranted(ctx, Manifest.permission.ACCESS_BACKGROUND_LOCATION),
            sdk = Build.VERSION.SDK_INT,
            deniedForever = deniedForever,
        )
    }

    override fun requestPermission(always: Boolean, callback: (Result<LocationPermission>) -> Unit) {
        val activity = binding?.activity
        if (activity == null) {
            callback(Result.failure(FlutterError("NO_ACTIVITY", "No foreground activity to show the dialog.")))
            return
        }
        if (pendingRequest != null) {
            callback(Result.failure(FlutterError("PERMISSION_REQUEST_IN_PROGRESS", "A permission request is already open.")))
            return
        }
        pendingRequest = callback
        pendingAlways = always
        if (!hasForeground(activity)) {
            activity.requestPermissions(FOREGROUND_PERMISSIONS, REQUEST_FOREGROUND)
            return
        }
        requestBackgroundOrFinish(activity)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_FOREGROUND && requestCode != REQUEST_BACKGROUND) return false
        val activity = binding?.activity
        // Empty results mean the dialog was dismissed: keep the deniedForever flag unchanged.
        if (requestCode == REQUEST_FOREGROUND && activity != null && grantResults.isNotEmpty()) {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            // Denied with no rationale to show means the system will not ask again.
            deniedForever = !granted &&
                !activity.shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION)
            if (granted) {
                requestBackgroundOrFinish(activity)
                return true
            }
        }
        finishRequest()
        return true
    }

    /** Asks for background access when Dart asked for it and it applies, else completes. */
    private fun requestBackgroundOrFinish(activity: Activity) {
        val needsBackground = pendingAlways &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            !isGranted(activity, Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        if (!needsBackground) {
            finishRequest()
            return
        }
        // If the app manifest lacks ACCESS_BACKGROUND_LOCATION the system denies at once.
        activity.requestPermissions(arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), REQUEST_BACKGROUND)
    }

    private fun finishRequest() {
        val callback = pendingRequest ?: return
        pendingRequest = null
        callback(Result.success(checkPermission()))
    }

    // ---- Location ----

    override fun isLocationServiceEnabled(callback: (Result<Boolean>) -> Unit) {
        callback(Result.success(context?.let(::serviceEnabled) ?: false))
    }

    override fun getLastKnownPosition(callback: (Result<Position?>) -> Unit) {
        val fused = readyClient(requireService = false).getOrElse {
            callback(Result.failure(it))
            return
        }
        try {
            fused.lastLocation
                .addOnSuccessListener { callback(Result.success(it?.toPosition())) }
                .addOnFailureListener { callback(Result.failure(locationError(it))) }
        } catch (e: SecurityException) {
            callback(Result.failure(permissionDenied(e)))
        }
    }

    override fun getCurrentPosition(
        accuracy: LocationAccuracy,
        timeoutMs: Long,
        callback: (Result<Position?>) -> Unit,
    ) {
        val fused = readyClient(requireService = true).getOrElse {
            callback(Result.failure(it))
            return
        }
        val request = CurrentLocationRequest.Builder()
            .setPriority(accuracy.toPriority())
            .setDurationMillis(timeoutMs)
            .build()
        try {
            // Returns null when no fix arrives within the duration.
            fused.getCurrentLocation(request, null)
                .addOnSuccessListener { callback(Result.success(it?.toPosition())) }
                .addOnFailureListener { callback(Result.failure(locationError(it))) }
        } catch (e: SecurityException) {
            callback(Result.failure(permissionDenied(e)))
        }
    }

    override fun positionStream(
        accuracy: LocationAccuracy,
        distanceFilterM: Double,
        intervalMs: Long,
        sink: MessagesPigeonEventSink<Position>,
    ): AutoCloseable? {
        val fused = readyClient(requireService = true).getOrElse {
            sink.fail(it)
            return null
        }
        val request = LocationRequest.Builder(accuracy.toPriority(), intervalMs)
            .setMinUpdateDistanceMeters(distanceFilterM.toFloat())
            .build()
        val locationCallback = object : LocationCallback() {
            override fun onLocationResult(result: LocationResult) {
                result.locations.forEach { sink.success(it.toPosition()) }
            }
        }
        try {
            fused.requestLocationUpdates(request, locationCallback, Looper.getMainLooper())
                .addOnFailureListener { sink.fail(locationError(it)) }
        } catch (e: SecurityException) {
            sink.fail(permissionDenied(e))
            return null
        }
        return AutoCloseable { fused.removeLocationUpdates(locationCallback) }
    }

    /** Client when permission (and, if asked, the location switch) allow a fix. */
    private fun readyClient(requireService: Boolean): Result<FusedLocationProviderClient> {
        val ctx = context
        val fused = client
        if (ctx == null || fused == null) {
            return Result.failure(FlutterError("LOCATION_ERROR", "Plugin is detached from the engine."))
        }
        if (!hasForeground(ctx)) {
            return Result.failure(FlutterError("PERMISSION_DENIED", "Location permission not granted."))
        }
        if (requireService && !serviceEnabled(ctx)) {
            return Result.failure(FlutterError("SERVICE_DISABLED", "Device location is turned off."))
        }
        return Result.success(fused)
    }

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

    private fun startSettings(ctx: Context, intent: Intent): Boolean = try {
        ctx.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: ActivityNotFoundException) {
        Log.w(TAG, "No settings screen for ${intent.action}", e)
        false
    }
}

private fun isGranted(ctx: Context, permission: String): Boolean =
    ctx.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

private fun hasForeground(ctx: Context): Boolean = FOREGROUND_PERMISSIONS.any { isGranted(ctx, it) }

private fun serviceEnabled(ctx: Context): Boolean {
    val manager = ctx.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return false
    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        manager.isLocationEnabled
    } else {
        manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
            manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
    }
}

private fun locationError(e: Exception): FlutterError {
    Log.w(TAG, "Location request failed", e)
    return FlutterError("LOCATION_ERROR", e.message)
}

/** Permission was revoked between the check and the call. */
private fun permissionDenied(e: SecurityException): FlutterError =
    FlutterError("PERMISSION_DENIED", e.message)

private fun MessagesPigeonEventSink<Position>.fail(e: Throwable) {
    val flutterError = e as? FlutterError ?: FlutterError("LOCATION_ERROR", e.message)
    error(flutterError.code, flutterError.message, flutterError.details)
}
