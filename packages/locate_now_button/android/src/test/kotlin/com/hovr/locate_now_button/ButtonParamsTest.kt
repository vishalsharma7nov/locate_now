package com.hovr.locate_now_button

import androidx.core.locationbutton.LocationButton
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

internal class ButtonParamsTest {
    @Test
    fun textType_followsTheDartEnumOrder() {
        assertEquals(
            listOf(
                LocationButton.TEXT_TYPE_NONE,
                LocationButton.TEXT_TYPE_PRECISE_LOCATION,
                LocationButton.TEXT_TYPE_USE_PRECISE_LOCATION,
                LocationButton.TEXT_TYPE_SHARE_PRECISE_LOCATION,
                LocationButton.TEXT_TYPE_NEAR_MY_PRECISE_LOCATION,
                LocationButton.TEXT_TYPE_NEAR_YOUR_PRECISE_LOCATION,
            ),
            (0..5).map(::textTypeFor),
        )
    }

    @Test
    fun textType_unknownIndexUsesTheDefault() {
        assertEquals(LocationButton.TEXT_TYPE_USE_PRECISE_LOCATION, textTypeFor(99))
        assertEquals(LocationButton.TEXT_TYPE_USE_PRECISE_LOCATION, textTypeFor(-1))
    }

    @Test
    fun params_readOnlyValidValues() {
        val p = ButtonParams.from(
            mapOf("textType" to 3, "backgroundColor" to 0xFF00796B.toInt(), "strokeWidth" to 2.0, "cornerRadius" to -4.0),
        )
        assertEquals(3, p.textIndex)
        assertEquals(0xFF00796B.toInt(), p.backgroundColor)
        assertNull(p.textColor)
        assertEquals(2.0, p.strokeWidthDp)
        assertNull(p.cornerRadiusDp) // negative is ignored
        assertEquals(2, ButtonParams.from(null).textIndex)
        assertEquals(2, ButtonParams.from("not a map").textIndex)
    }
}
