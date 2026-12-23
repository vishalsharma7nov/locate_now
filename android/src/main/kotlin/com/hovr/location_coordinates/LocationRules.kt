package com.hovr.location_coordinates

import android.location.Location
import android.os.Build
import com.google.android.gms.location.Priority

/** Android 10 (API 29): first version with a separate background location permission. */
private const val SDK_BACKGROUND_PERMISSION = 29

/** Android 8 (API 26): first version with vertical, speed and bearing accuracy. */
private const val SDK_EXTRA_ACCURACY = 26

/** Android 12 (API 31): first version with [Location.isMock]. */
private const val SDK_IS_MOCK = 31

/**
 * Permission seen by Dart, from what the system reports.
 *
 * [deniedForever] is the plugin's own flag: Android has no API for "will not show the dialog
 * again", so it is inferred after a request.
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

/** Fused Location Provider priority for this accuracy. */
internal fun LocationAccuracy.toPriority(): Int = when (this) {
    LocationAccuracy.LOWEST -> Priority.PRIORITY_PASSIVE
    LocationAccuracy.LOW -> Priority.PRIORITY_LOW_POWER
    LocationAccuracy.BALANCED -> Priority.PRIORITY_BALANCED_POWER_ACCURACY
    LocationAccuracy.HIGH, LocationAccuracy.BEST -> Priority.PRIORITY_HIGH_ACCURACY
}

/** Bridge value for this fix; values the device did not measure become null. */
internal fun Location.toPosition(): Position {
    val extra = Build.VERSION.SDK_INT >= SDK_EXTRA_ACCURACY
    return Position(
        latitude = latitude,
        longitude = longitude,
        accuracyM = accuracy.toDouble(),
        altitudeM = if (hasAltitude()) altitude else null,
        altitudeAccuracyM = if (extra && hasVerticalAccuracy()) verticalAccuracyMeters.toDouble() else null,
        speedMps = if (hasSpeed()) speed.toDouble() else null,
        speedAccuracyMps = if (extra && hasSpeedAccuracy()) speedAccuracyMetersPerSecond.toDouble() else null,
        headingDeg = if (hasBearing()) bearing.toDouble() else null,
        headingAccuracyDeg = if (extra && hasBearingAccuracy()) bearingAccuracyDegrees.toDouble() else null,
        timestampMs = time,
        isMocked = isMockFix(),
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
