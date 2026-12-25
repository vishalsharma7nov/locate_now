package com.hovr.locate_now

import android.content.Context
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
internal class BackgroundStoreTest {
    private lateinit var context: Context

    private val fix = Position(
        latitude = 28.6139,
        longitude = 77.209,
        accuracyM = 4.5,
        altitudeM = 216.0,
        speedMps = 1.5,
        headingDeg = 90.0,
        timestampMs = 1_766_400_000_000L,
        ageMs = 12L,
        isMocked = false,
        source = PositionSource.GPS,
        satellites = 9L,
    )

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        val store = EventStore.get(context)
        // The store is a process-wide singleton: empty it between tests (bounded).
        repeat(10) { if (store.take(MAX_EVENTS_PER_TAKE).isEmpty()) return@repeat }
    }

    @Test
    fun codecs_roundTripEveryEventKind() {
        val geofence = GeofenceEvent("home", GeofenceTransition.EXIT, 5L, fix)
        val events = listOf(
            BackgroundEvent(position = fix),
            BackgroundEvent(geofence = geofence),
            BackgroundEvent(trackingStoppedCode = Codes.SERVICE_DISABLED),
        )
        for (e in events) {
            assertEquals(e, decodeEvent(JSONObject(encodeEvent(e).toString())))
        }
    }

    @Test
    fun codecs_roundTripSettingsAndGeofences() {
        val settings = StreamSettings(
            accuracy = LocationAccuracy.HIGH,
            distanceFilterM = 20.0,
            intervalMs = 10_000L,
            maxUpdateDelayMs = 0L,
            background = true,
            activityType = ActivityType.AUTOMOTIVE,
            pauseAutomatically = false,
            mode = LocationMode.SIGNIFICANT_CHANGES,
            notificationTitle = "Delivery",
            notificationStopLabel = "Stop",
        )
        assertEquals(settings, decodeSettings(JSONObject(encodeSettings(settings).toString())))
        val fence = Geofence("shop", 1.0, 2.0, 150.0, notifyOnEntry = true, notifyOnExit = false)
        assertEquals(fence, decodeGeofence(JSONObject(encodeGeofence(fence).toString())))
    }

    @Test
    fun eventStore_returnsEventsOldestFirstAndRemovesThem() {
        val store = EventStore.get(context)
        store.append(BackgroundEvent(position = fix.copy(ageMs = 1L)))
        store.append(BackgroundEvent(position = fix.copy(ageMs = 2L)))
        store.append(BackgroundEvent(position = fix.copy(ageMs = 3L)))
        assertEquals(3, store.count())
        assertEquals(listOf(1L, 2L), store.take(2).map { it.position?.ageMs })
        assertEquals(listOf(3L), store.take(10).map { it.position?.ageMs })
        assertTrue(store.take(10).isEmpty())
    }

    @Test
    fun eventStore_keepsOnlyTheNewestWhenFull() {
        val store = EventStore.get(context)
        val total = MAX_QUEUED_EVENTS + 250
        for (i in 0 until total) store.append(BackgroundEvent(position = fix.copy(ageMs = i.toLong())))
        assertEquals(MAX_QUEUED_EVENTS, store.count())
        val first = store.take(1).single()
        assertEquals((total - MAX_QUEUED_EVENTS).toLong(), first.position?.ageMs)
    }

    @Test
    fun eventStore_skipsUnreadableLines() {
        val store = EventStore.get(context)
        store.append(BackgroundEvent(position = fix))
        File(context.noBackupFilesDir, "locate_now_events.jsonl")
            .appendText("not json\n{\"geofence\":{\"geofenceId\":\"a\",\"transition\":\"SIDEWAYS\",\"timestampMs\":1}}\n")
        store.append(BackgroundEvent(trackingStoppedCode = Codes.TIMEOUT))
        val taken = store.take(10)
        assertEquals(2, taken.size)
        assertEquals(Codes.TIMEOUT, taken.last().trackingStoppedCode)
    }

    @Test
    fun prefs_saveAndClearTrackingAndIgnoreCorruptValues() {
        val prefs = BackgroundPrefs(context)
        val fence = Geofence("shop", 1.0, 2.0, 150.0, notifyOnEntry = true, notifyOnExit = true)
        prefs.geofences = listOf(fence)
        assertEquals(listOf(fence), BackgroundPrefs(context).geofences)
        prefs.trackingSettings = null
        assertNull(prefs.trackingSettings)
        context.getSharedPreferences("locate_now_background", Context.MODE_PRIVATE)
            .edit().putString("tracking_settings", "{broken").commit()
        assertNull(BackgroundPrefs(context).trackingSettings)
    }
}
