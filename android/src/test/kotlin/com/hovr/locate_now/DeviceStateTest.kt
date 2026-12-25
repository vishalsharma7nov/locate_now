package com.hovr.locate_now

import android.Manifest
import android.app.Application
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
internal class DeviceStateTest {
    private val app: Application = RuntimeEnvironment.getApplication()

    @Test
    fun permissions_followWhatTheUserGranted() {
        val state = DeviceState(app)
        assertFalse(state.hasForeground())
        shadowOf(app).grantPermissions(Manifest.permission.ACCESS_COARSE_LOCATION)
        assertTrue(state.hasForeground())
        assertFalse(state.hasBackground())
        shadowOf(app).grantPermissions(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        assertTrue(state.hasBackground())
    }

    @Test
    fun deniedForever_isRemembered() {
        DeviceState(app).deniedForever = true
        assertTrue(DeviceState(app).deniedForever)
        DeviceState(app).deniedForever = false
        assertFalse(DeviceState(app).deniedForever)
    }

    @Test
    fun locationButtonOnly_isFalseBeforeAndroid17() {
        assertFalse(DeviceState(app).locationButtonOnly())
    }

    @Test
    fun withoutAnAppManifestTheServiceDeclarationIsReportedMissing() {
        // The plugin's own manifest declares no service; the app must.
        assertTrue(DeviceState(app).missingBackgroundDeclaration() != null)
    }
}
