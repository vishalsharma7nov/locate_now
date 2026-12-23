package com.hovr.location_coordinates

import com.google.android.gms.location.Priority
import kotlin.test.Test
import kotlin.test.assertEquals

internal class LocationRulesTest {
    @Test
    fun permission_noForeground_isDeniedOrDeniedForever() {
        assertEquals(LocationPermission.DENIED, permissionFrom(false, false, 34, false))
        assertEquals(LocationPermission.DENIED_FOREVER, permissionFrom(false, false, 34, true))
    }

    @Test
    fun permission_foregroundOnly_isWhileInUseFromAndroid10() {
        assertEquals(LocationPermission.WHILE_IN_USE, permissionFrom(true, false, 29, false))
    }

    @Test
    fun permission_withBackground_isAlways() {
        assertEquals(LocationPermission.ALWAYS, permissionFrom(true, true, 34, false))
    }

    @Test
    fun permission_beforeAndroid10_foregroundIsAlways() {
        // No separate background permission exists before API 29.
        assertEquals(LocationPermission.ALWAYS, permissionFrom(true, false, 28, false))
    }

    @Test
    fun permission_grantedWinsOverStaleDeniedForeverFlag() {
        assertEquals(LocationPermission.WHILE_IN_USE, permissionFrom(true, false, 34, true))
    }

    @Test
    fun accuracy_mapsToFusedPriority() {
        assertEquals(Priority.PRIORITY_PASSIVE, LocationAccuracy.LOWEST.toPriority())
        assertEquals(Priority.PRIORITY_LOW_POWER, LocationAccuracy.LOW.toPriority())
        assertEquals(Priority.PRIORITY_BALANCED_POWER_ACCURACY, LocationAccuracy.BALANCED.toPriority())
        assertEquals(Priority.PRIORITY_HIGH_ACCURACY, LocationAccuracy.HIGH.toPriority())
        assertEquals(Priority.PRIORITY_HIGH_ACCURACY, LocationAccuracy.BEST.toPriority())
    }
}
