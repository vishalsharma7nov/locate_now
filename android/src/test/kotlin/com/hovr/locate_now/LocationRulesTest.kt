package com.hovr.locate_now

import android.location.LocationManager
import com.google.android.gms.location.Priority
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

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

    @Test
    fun request_asksOnlyForDeclaredPermissions() {
        assertContentEquals(arrayOf(FINE, COARSE), foregroundRequest(declaredFine = true, declaredCoarse = true))
        // Android 12+ needs COARSE next to FINE; asking for FINE alone is ignored.
        assertContentEquals(arrayOf(FINE, COARSE), foregroundRequest(declaredFine = true, declaredCoarse = false))
        assertContentEquals(arrayOf(COARSE), foregroundRequest(declaredFine = false, declaredCoarse = true))
        assertContentEquals(emptyArray(), foregroundRequest(declaredFine = false, declaredCoarse = false))
    }

    @Test
    fun fixValidity_rejectsImpossibleValues() {
        assertTrue(isValidFix(28.6, 77.2, 5f))
        assertTrue(isValidFix(-90.0, 180.0, 0f))
        assertFalse(isValidFix(Double.NaN, 0.0, 5f))
        assertFalse(isValidFix(91.0, 0.0, 5f))
        assertFalse(isValidFix(0.0, -181.0, 5f))
        assertFalse(isValidFix(0.0, 0.0, -1f))
        assertFalse(isValidFix(0.0, 0.0, Float.NaN))
    }

    @Test
    fun providers_preciseHighAccuracyPrefersGps() {
        assertEquals(
            listOf(LocationManager.GPS_PROVIDER, LocationManager.FUSED_PROVIDER, LocationManager.NETWORK_PROVIDER),
            providerCandidates(LocationAccuracy.HIGH, fineGranted = true, sdk = 31),
        )
    }

    @Test
    fun providers_coarseNeverUsesGps() {
        assertEquals(
            listOf(LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER),
            providerCandidates(LocationAccuracy.HIGH, fineGranted = false, sdk = 30),
        )
    }

    @Test
    fun providers_lowAccuracyPrefersNetwork() {
        assertEquals(
            listOf(LocationManager.FUSED_PROVIDER, LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER),
            providerCandidates(LocationAccuracy.BALANCED, fineGranted = true, sdk = 33),
        )
    }

    @Test
    fun providers_withoutNetworkProviderLowAccuracyUsesGps() {
        // No Play services: nothing feeds network or fused locations except GPS.
        assertEquals(
            listOf(LocationManager.GPS_PROVIDER, LocationManager.FUSED_PROVIDER),
            providerCandidates(LocationAccuracy.BALANCED, fineGranted = true, sdk = 33, networkAvailable = false),
        )
        assertEquals(
            listOf(LocationManager.FUSED_PROVIDER, LocationManager.PASSIVE_PROVIDER),
            providerCandidates(LocationAccuracy.LOW, fineGranted = false, sdk = 33, networkAvailable = false),
        )
    }

    @Test
    fun ageMs_usesMonotonicClockAndNeverGoesNegative() {
        assertEquals(1500L, ageMs(fixElapsedNanos = 1_000_000_000L, nowElapsedNanos = 2_500_000_000L))
        assertEquals(0L, ageMs(fixElapsedNanos = 3_000_000_000L, nowElapsedNanos = 2_000_000_000L))
    }

    @Test
    fun activeRequests_areCapped() {
        val limiter = RequestLimiter(max = 2)
        assertTrue(limiter.tryAcquire())
        assertTrue(limiter.tryAcquire())
        assertFalse(limiter.tryAcquire())
        limiter.release()
        assertTrue(limiter.tryAcquire())
    }

    private fun settings(mode: LocationMode, distance: Double = 0.0) = StreamSettings(
        accuracy = LocationAccuracy.BEST,
        distanceFilterM = distance,
        intervalMs = 1000L,
        maxUpdateDelayMs = 0L,
        background = false,
        activityType = ActivityType.OTHER,
        pauseAutomatically = false,
        mode = mode,
    )

    private fun fix(accuracy: Double) = Position(
        latitude = 1.0,
        longitude = 2.0,
        accuracyM = accuracy,
        timestampMs = 0L,
        ageMs = 0L,
        isMocked = false,
        source = PositionSource.GPS,
    )

    @Test
    fun requestShape_continuousKeepsTheAppValues() {
        val shape = requestShape(settings(LocationMode.CONTINUOUS, distance = 5.0))
        assertEquals(RequestShape(LocationAccuracy.BEST, 1000L, 5f, 0L), shape)
    }

    @Test
    fun requestShape_significantChangesSavesBattery() {
        val shape = requestShape(settings(LocationMode.SIGNIFICANT_CHANGES, distance = 10.0))
        assertEquals(LocationAccuracy.BALANCED, shape.accuracy)
        assertEquals(500f, shape.distanceM)
        assertTrue(shape.intervalMs >= 60_000L)
        // A larger app filter wins over the 500 m floor.
        assertEquals(2000f, requestShape(settings(LocationMode.SIGNIFICANT_CHANGES, 2000.0)).distanceM)
    }

    @Test
    fun geofenceProblem_namesEachMistake() {
        val ok = Geofence("home", 28.6, 77.2, 100.0, notifyOnEntry = true, notifyOnExit = false)
        assertEquals(null, geofenceProblem(ok))
        assertEquals("id must not be empty", geofenceProblem(ok.copy(id = "")))
        assertEquals("coordinates out of range", geofenceProblem(ok.copy(latitude = 91.0)))
        assertEquals("coordinates out of range", geofenceProblem(ok.copy(longitude = Double.NaN)))
        assertTrue(geofenceProblem(ok.copy(radiusM = 0.0))!!.startsWith("radiusM"))
        assertTrue(geofenceProblem(ok.copy(radiusM = 100_001.0))!!.startsWith("radiusM"))
        assertTrue(geofenceProblem(ok.copy(notifyOnEntry = false))!!.startsWith("notifyOnEntry"))
    }

    @Test
    fun moreAccurate_keepsTheBestAndPrefersNewerOnTies() {
        val a = fix(10.0)
        val b = fix(5.0)
        val c = fix(5.0).copy(timestampMs = 1L)
        assertEquals(a, moreAccurate(null, a))
        assertEquals(b, moreAccurate(a, b))
        assertEquals(b, moreAccurate(b, a))
        assertEquals(c, moreAccurate(b, c))
    }

    @Test
    fun sourceOf_mapsProviderNames() {
        assertEquals(PositionSource.GPS, sourceOf(LocationManager.GPS_PROVIDER))
        assertEquals(PositionSource.NETWORK, sourceOf(LocationManager.NETWORK_PROVIDER))
        assertEquals(PositionSource.PASSIVE, sourceOf(LocationManager.PASSIVE_PROVIDER))
        assertEquals(PositionSource.FUSED, sourceOf("fused"))
        assertEquals(PositionSource.UNKNOWN, sourceOf(null))
        assertEquals(PositionSource.UNKNOWN, sourceOf("vendor"))
    }

    @Test
    fun headings_wrapAroundNorth() {
        assertEquals(0.0, normalizeDegrees(360.0))
        assertEquals(350.0, normalizeDegrees(-10.0))
        assertEquals(10.0, normalizeDegrees(730.0))
        assertEquals(20.0, headingDelta(350.0, 10.0))
        assertEquals(180.0, headingDelta(0.0, 180.0))
        assertEquals(0.0, headingDelta(-360.0, 0.0))
    }
}
