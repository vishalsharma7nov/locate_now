package com.hovr.locate_now

import android.Manifest
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.LocationManager
import android.os.Build
import android.os.PowerManager
import android.util.Log
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability

private const val PREFS = "locate_now"
private const val KEY_DENIED_FOREVER = "denied_forever"
private const val SDK_FGS_LOCATION_PERMISSION = 34
private const val SDK_LOCATION_BUTTON = 37
private const val FOREGROUND_SERVICE_LOCATION = "android.permission.FOREGROUND_SERVICE_LOCATION"

/** Read-only facts about this app and device. Cheap; safe on any thread. */
internal class DeviceState(private val context: Context) {
    private val manifest: DeclaredPermissions by lazy { readDeclaredPermissions() }

    fun isDeclared(permission: String): Boolean = permission in manifest.names

    fun isGranted(permission: String): Boolean =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    fun hasForeground(): Boolean = isGranted(FINE) || isGranted(COARSE)

    fun hasBackground(): Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || isGranted(BACKGROUND)

    fun serviceEnabled(): Boolean {
        val manager = context.getSystemService(LocationManager::class.java) ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            manager.isLocationEnabled
        } else {
            manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    fun playServicesAvailable(): Boolean =
        GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) == ConnectionResult.SUCCESS

    /** Android 13+ needs the runtime grant for the tracking notification to show. */
    fun notificationsAllowed(): Boolean =
        context.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() ?: false

    /** True when Android may stop this app in the background to save battery. */
    fun batteryOptimized(): Boolean {
        val power = context.getSystemService(PowerManager::class.java) ?: return false
        return !power.isIgnoringBatteryOptimizations(context.packageName)
    }

    /** Android 17+: fine location declared only for the system location button. */
    fun locationButtonOnly(): Boolean =
        Build.VERSION.SDK_INT >= SDK_LOCATION_BUTTON &&
            (manifest.flags[FINE] ?: 0) and FLAG_ONLY_FOR_LOCATION_BUTTON != 0

    /** Saved because Android forgets nothing but tells nothing: see [permissionFrom]. */
    var deniedForever: Boolean
        get() = prefs().getBoolean(KEY_DENIED_FOREVER, false)
        set(value) {
            prefs().edit().putBoolean(KEY_DENIED_FOREVER, value).apply()
        }

    /** Why a running request must end after the signal went away, or null to keep waiting. */
    fun lossReason(): Throwable? = when {
        !hasForeground() -> failure(Codes.PERMISSION_DENIED, "Location permission was removed.")
        !serviceEnabled() -> failure(Codes.SERVICE_DISABLED, "Device location was turned off.")
        else -> null
    }

    /** What is missing for background tracking, or null when everything is declared. */
    fun missingBackgroundDeclaration(): String? {
        if (!isDeclared(Manifest.permission.FOREGROUND_SERVICE)) return "FOREGROUND_SERVICE permission"
        if (Build.VERSION.SDK_INT >= SDK_FGS_LOCATION_PERMISSION && !isDeclared(FOREGROUND_SERVICE_LOCATION)) {
            return "FOREGROUND_SERVICE_LOCATION permission"
        }
        val service = serviceInfo() ?: return "<service android:name=\"${LocationTrackingService::class.java.name}\">"
        val hasLocationType = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            service.foregroundServiceType and ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION != 0
        return if (hasLocationType) null else "android:foregroundServiceType=\"location\" on the service"
    }

    private fun serviceInfo(): ServiceInfo? = try {
        val component = ComponentName(context, LocationTrackingService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getServiceInfo(component, PackageManager.ComponentInfoFlags.of(0))
        } else {
            // Only API before Android 13.
            @Suppress("DEPRECATION")
            context.packageManager.getServiceInfo(component, 0)
        }
    } catch (e: PackageManager.NameNotFoundException) {
        Log.d(TAG, "Tracking service not declared: ${e.message}")
        null
    }

    private fun readDeclaredPermissions(): DeclaredPermissions {
        val info: PackageInfo = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()),
                )
            } else {
                // Only API before Android 13.
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
            }
        } catch (e: PackageManager.NameNotFoundException) {
            Log.e(TAG, "Cannot read own manifest", e)
            return DeclaredPermissions(emptySet(), emptyMap())
        }
        val names = info.requestedPermissions ?: emptyArray()
        val flags = info.requestedPermissionsFlags ?: IntArray(0)
        val flagMap = names.indices.filter { it < flags.size }.associate { names[it] to flags[it] }
        return DeclaredPermissions(names.toSet(), flagMap)
    }

    private fun prefs() = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

private class DeclaredPermissions(val names: Set<String>, val flags: Map<String, Int>)
