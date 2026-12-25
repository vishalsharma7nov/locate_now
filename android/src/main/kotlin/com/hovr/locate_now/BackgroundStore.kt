package com.hovr.locate_now

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException

private const val EVENTS_FILE = "locate_now_events.jsonl"
private const val PREFS = "locate_now_background"
private const val KEY_TRACKING = "tracking_settings"
private const val KEY_GEOFENCES = "geofences"
private const val KEY_DISPATCHER = "dispatcher_handle"
private const val KEY_HANDLER = "handler_handle"

/** Extra lines allowed before the file is compacted, so most appends stay O(1). */
private const val COMPACT_SLACK = 200

/**
 * Background events saved on the device (app-private, excluded from backups) until Dart takes
 * them. At most [MAX_QUEUED_EVENTS]; the oldest are dropped. Thread-safe.
 */
internal class EventStore private constructor(private val file: File) {
    private var lines = -1 // Unknown until first counted.

    @Synchronized
    fun append(event: BackgroundEvent) {
        val line = encodeEvent(event).toString()
        try {
            file.appendText(line + "\n")
            lines = if (lines < 0) readAll().size else lines + 1
            if (lines > MAX_QUEUED_EVENTS + COMPACT_SLACK) rewrite(readAll().takeLast(MAX_QUEUED_EVENTS))
        } catch (e: IOException) {
            Log.e(TAG, "Cannot save background event", e)
        }
    }

    /** Removes and returns up to [max] events, oldest first. */
    @Synchronized
    fun take(max: Int): List<BackgroundEvent> {
        require(max > 0) { "max must be positive" }
        val all = readAll().takeLast(MAX_QUEUED_EVENTS)
        if (all.isEmpty()) return emptyList()
        val taken = all.take(max)
        rewrite(all.drop(taken.size))
        return taken.mapNotNull(::decodeEventOrNull)
    }

    @Synchronized
    fun count(): Int {
        if (lines < 0) lines = readAll().size
        return minOf(lines, MAX_QUEUED_EVENTS)
    }

    private fun readAll(): List<String> = try {
        if (file.exists()) file.readLines().filter { it.isNotBlank() } else emptyList()
    } catch (e: IOException) {
        Log.e(TAG, "Cannot read background events", e)
        emptyList()
    }

    private fun rewrite(kept: List<String>) {
        try {
            val tmp = File(file.parentFile, file.name + ".tmp")
            tmp.writeText(if (kept.isEmpty()) "" else kept.joinToString("\n", postfix = "\n"))
            if (!tmp.renameTo(file)) Log.e(TAG, "Cannot replace background events file")
            lines = kept.size
        } catch (e: IOException) {
            Log.e(TAG, "Cannot rewrite background events", e)
        }
    }

    private fun decodeEventOrNull(line: String): BackgroundEvent? = try {
        decodeEvent(JSONObject(line))
    } catch (e: JSONException) {
        Log.w(TAG, "Dropping unreadable background event", e)
        null
    } catch (e: IllegalArgumentException) {
        Log.w(TAG, "Dropping background event with an unknown value", e)
        null
    }

    companion object {
        @Volatile private var instance: EventStore? = null

        fun get(context: Context): EventStore = instance ?: synchronized(this) {
            instance ?: EventStore(File(context.applicationContext.noBackupFilesDir, EVENTS_FILE)).also { instance = it }
        }
    }
}

/** Small settings saved across process restarts: tracking, geofences, callback handles. */
internal class BackgroundPrefs(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    var trackingSettings: StreamSettings?
        get() = prefs.getString(KEY_TRACKING, null)?.let { parseOrNull { decodeSettings(JSONObject(it)) } }
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_TRACKING) else putString(KEY_TRACKING, encodeSettings(value).toString())
            }.apply()
        }

    var geofences: List<Geofence>
        get() {
            val raw = prefs.getString(KEY_GEOFENCES, null) ?: return emptyList()
            return parseOrNull {
                val array = JSONArray(raw)
                (0 until minOf(array.length(), MAX_GEOFENCES)).map { decodeGeofence(array.getJSONObject(it)) }
            } ?: emptyList()
        }
        set(value) {
            require(value.size <= MAX_GEOFENCES) { "at most $MAX_GEOFENCES geofences" }
            val array = JSONArray().apply { value.forEach { put(encodeGeofence(it)) } }
            prefs.edit().putString(KEY_GEOFENCES, array.toString()).apply()
        }

    var dispatcherHandle: Long
        get() = prefs.getLong(KEY_DISPATCHER, 0L)
        set(value) = prefs.edit().putLong(KEY_DISPATCHER, value).apply()

    var handlerHandle: Long
        get() = prefs.getLong(KEY_HANDLER, 0L)
        set(value) = prefs.edit().putLong(KEY_HANDLER, value).apply()

    private fun <T> parseOrNull(block: () -> T): T? = try {
        block()
    } catch (e: JSONException) {
        Log.e(TAG, "Saved background settings are unreadable; ignoring them", e)
        null
    } catch (e: IllegalArgumentException) {
        Log.e(TAG, "Saved background settings have an unknown value; ignoring them", e)
        null
    }
}

// ---- JSON codecs (fields named like the Dart classes) ----

internal fun encodeEvent(event: BackgroundEvent): JSONObject = JSONObject().apply {
    event.position?.let { put("position", encodePosition(it)) }
    event.geofence?.let { put("geofence", encodeGeofenceEvent(it)) }
    event.trackingStoppedCode?.let { put("trackingStoppedCode", it) }
}

internal fun decodeEvent(json: JSONObject): BackgroundEvent = BackgroundEvent(
    position = json.optJSONObject("position")?.let(::decodePosition),
    geofence = json.optJSONObject("geofence")?.let(::decodeGeofenceEvent),
    trackingStoppedCode = json.optString("trackingStoppedCode").ifEmpty { null },
)

internal fun encodePosition(p: Position): JSONObject = JSONObject().apply {
    put("latitude", p.latitude)
    put("longitude", p.longitude)
    put("accuracyM", p.accuracyM)
    putOpt("altitudeM", p.altitudeM)
    putOpt("ellipsoidalAltitudeM", p.ellipsoidalAltitudeM)
    putOpt("altitudeAccuracyM", p.altitudeAccuracyM)
    putOpt("speedMps", p.speedMps)
    putOpt("speedAccuracyMps", p.speedAccuracyMps)
    putOpt("headingDeg", p.headingDeg)
    putOpt("headingAccuracyDeg", p.headingAccuracyDeg)
    put("timestampMs", p.timestampMs)
    put("ageMs", p.ageMs)
    put("isMocked", p.isMocked)
    put("source", p.source.name)
    putOpt("satellites", p.satellites)
}

internal fun decodePosition(j: JSONObject): Position = Position(
    latitude = j.getDouble("latitude"),
    longitude = j.getDouble("longitude"),
    accuracyM = j.getDouble("accuracyM"),
    altitudeM = j.optDoubleOrNull("altitudeM"),
    ellipsoidalAltitudeM = j.optDoubleOrNull("ellipsoidalAltitudeM"),
    altitudeAccuracyM = j.optDoubleOrNull("altitudeAccuracyM"),
    speedMps = j.optDoubleOrNull("speedMps"),
    speedAccuracyMps = j.optDoubleOrNull("speedAccuracyMps"),
    headingDeg = j.optDoubleOrNull("headingDeg"),
    headingAccuracyDeg = j.optDoubleOrNull("headingAccuracyDeg"),
    timestampMs = j.getLong("timestampMs"),
    ageMs = j.getLong("ageMs"),
    isMocked = j.getBoolean("isMocked"),
    source = PositionSource.entries.firstOrNull { it.name == j.optString("source") } ?: PositionSource.UNKNOWN,
    satellites = if (j.has("satellites")) j.getLong("satellites") else null,
)

internal fun encodeGeofenceEvent(e: GeofenceEvent): JSONObject = JSONObject().apply {
    put("geofenceId", e.geofenceId)
    put("transition", e.transition.name)
    put("timestampMs", e.timestampMs)
    e.position?.let { put("position", encodePosition(it)) }
}

internal fun decodeGeofenceEvent(j: JSONObject): GeofenceEvent = GeofenceEvent(
    geofenceId = j.getString("geofenceId"),
    transition = GeofenceTransition.valueOf(j.getString("transition")),
    timestampMs = j.getLong("timestampMs"),
    position = j.optJSONObject("position")?.let(::decodePosition),
)

internal fun encodeGeofence(g: Geofence): JSONObject = JSONObject().apply {
    put("id", g.id)
    put("latitude", g.latitude)
    put("longitude", g.longitude)
    put("radiusM", g.radiusM)
    put("notifyOnEntry", g.notifyOnEntry)
    put("notifyOnExit", g.notifyOnExit)
}

internal fun decodeGeofence(j: JSONObject): Geofence = Geofence(
    id = j.getString("id"),
    latitude = j.getDouble("latitude"),
    longitude = j.getDouble("longitude"),
    radiusM = j.getDouble("radiusM"),
    notifyOnEntry = j.getBoolean("notifyOnEntry"),
    notifyOnExit = j.getBoolean("notifyOnExit"),
)

internal fun encodeSettings(s: StreamSettings): JSONObject = JSONObject().apply {
    put("accuracy", s.accuracy.name)
    put("distanceFilterM", s.distanceFilterM)
    put("intervalMs", s.intervalMs)
    put("maxUpdateDelayMs", s.maxUpdateDelayMs)
    put("background", s.background)
    put("activityType", s.activityType.name)
    put("pauseAutomatically", s.pauseAutomatically)
    put("mode", s.mode.name)
    putOpt("notificationTitle", s.notificationTitle)
    putOpt("notificationText", s.notificationText)
    putOpt("notificationIcon", s.notificationIcon)
    putOpt("notificationStopLabel", s.notificationStopLabel)
}

internal fun decodeSettings(j: JSONObject): StreamSettings = StreamSettings(
    accuracy = LocationAccuracy.valueOf(j.getString("accuracy")),
    distanceFilterM = j.getDouble("distanceFilterM"),
    intervalMs = j.getLong("intervalMs"),
    maxUpdateDelayMs = j.getLong("maxUpdateDelayMs"),
    background = j.getBoolean("background"),
    activityType = ActivityType.valueOf(j.getString("activityType")),
    pauseAutomatically = j.getBoolean("pauseAutomatically"),
    mode = LocationMode.valueOf(j.getString("mode")),
    notificationTitle = j.optStringOrNull("notificationTitle"),
    notificationText = j.optStringOrNull("notificationText"),
    notificationIcon = j.optStringOrNull("notificationIcon"),
    notificationStopLabel = j.optStringOrNull("notificationStopLabel"),
)

private fun JSONObject.optDoubleOrNull(key: String): Double? = if (has(key) && !isNull(key)) getDouble(key) else null

private fun JSONObject.optStringOrNull(key: String): String? = if (has(key) && !isNull(key)) getString(key) else null
