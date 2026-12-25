package com.hovr.locate_now

import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.callbackFlow

private const val FULL_CIRCLE = 360.0
private const val HALF_CIRCLE = 180.0
private const val ROTATION_MATRIX_SIZE = 9
private const val ORIENTATION_SIZE = 3
/** Index of the estimated heading accuracy (radians) in rotation-vector values. */
private const val ACCURACY_INDEX = 4

/** Degrees in [0, 360). */
internal fun normalizeDegrees(degrees: Double): Double {
    val wrapped = degrees % FULL_CIRCLE
    return if (wrapped < 0) wrapped + FULL_CIRCLE else wrapped
}

/** Smallest angle between two headings, 0..180. */
internal fun headingDelta(a: Double, b: Double): Double {
    val d = Math.abs(normalizeDegrees(a) - normalizeDegrees(b))
    return if (d > HALF_CIRCLE) FULL_CIRCLE - d else d
}

/** Compass from the rotation-vector sensor. Needs no permission. Main thread only. */
internal class HeadingSource(private val sensors: SensorManager) {
    /**
     * Headings that moved at least [filterDeg]. [location] gives the declination for true north;
     * when it is null, only magnetic heading is reported.
     */
    fun headings(filterDeg: Double, location: Location?): Flow<Heading> = callbackFlow {
        require(filterDeg >= 0) { "filterDeg must not be negative" }
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        if (sensor == null) {
            close(failure(Codes.SENSOR_UNAVAILABLE, "This device has no compass (rotation vector sensor)."))
            return@callbackFlow
        }
        val declination = location?.let {
            GeomagneticField(
                it.latitude.toFloat(), it.longitude.toFloat(), it.altitude.toFloat(), System.currentTimeMillis(),
            ).declination.toDouble()
        }
        val listener = HeadingListener(filterDeg, declination) { trySend(it) }
        sensors.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_UI)
        awaitClose { sensors.unregisterListener(listener) }
    }.buffer(1, BufferOverflow.DROP_OLDEST)
}

/** Turns sensor events into [Heading]s. Arrays are created once, not per event. */
private class HeadingListener(
    private val filterDeg: Double,
    private val declination: Double?,
    private val emit: (Heading) -> Unit,
) : SensorEventListener {
    private val rotation = FloatArray(ROTATION_MATRIX_SIZE)
    private val orientation = FloatArray(ORIENTATION_SIZE)
    private var lastSent: Double? = null
    private var sensorAccuracy = SensorManager.SENSOR_STATUS_ACCURACY_HIGH

    override fun onSensorChanged(event: SensorEvent) {
        SensorManager.getRotationMatrixFromVector(rotation, event.values)
        SensorManager.getOrientation(rotation, orientation)
        val magnetic = normalizeDegrees(Math.toDegrees(orientation[0].toDouble()))
        val previous = lastSent
        if (previous != null && headingDelta(previous, magnetic) < filterDeg) return
        lastSent = magnetic
        val accuracyRad = event.values.getOrNull(ACCURACY_INDEX)?.takeIf { it >= 0f }
        emit(
            Heading(
                magneticHeadingDeg = magnetic,
                trueHeadingDeg = declination?.let { normalizeDegrees(magnetic + it) },
                accuracyDeg = accuracyRad?.let { Math.toDegrees(it.toDouble()) },
                needsCalibration = sensorAccuracy <= SensorManager.SENSOR_STATUS_ACCURACY_LOW,
                timestampMs = System.currentTimeMillis(),
            ),
        )
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {
        sensorAccuracy = accuracy
    }
}
