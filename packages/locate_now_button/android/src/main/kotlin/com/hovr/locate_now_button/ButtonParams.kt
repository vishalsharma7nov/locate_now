package com.hovr.locate_now_button

import androidx.core.locationbutton.LocationButton

/** Index of `LocationButtonText.usePreciseLocation` in Dart. */
private const val DEFAULT_TEXT_INDEX = 2

/** Largest border width or corner radius accepted, in dp. */
private const val MAX_DP = 200.0

/** Values sent by Dart when a button is created (see `creationParams` in Dart). */
internal data class ButtonParams(
    val textIndex: Int,
    val backgroundColor: Int?,
    val textColor: Int?,
    val iconTint: Int?,
    val strokeColor: Int?,
    val strokeWidthDp: Double?,
    val cornerRadiusDp: Double?,
) {
    companion object {
        /** Reads [args]; anything missing, of the wrong type or out of range is left to the system default. */
        fun from(args: Any?): ButtonParams {
            val map = args as? Map<*, *> ?: emptyMap<Any, Any>()
            fun color(key: String) = map[key] as? Int
            fun dp(key: String) = (map[key] as? Double)?.takeIf { it.isFinite() && it in 0.0..MAX_DP }
            return ButtonParams(
                textIndex = map["textType"] as? Int ?: DEFAULT_TEXT_INDEX,
                backgroundColor = color("backgroundColor"),
                textColor = color("textColor"),
                iconTint = color("iconTint"),
                strokeColor = color("strokeColor"),
                strokeWidthDp = dp("strokeWidth"),
                cornerRadiusDp = dp("cornerRadius"),
            )
        }
    }
}

/** Dart `LocationButtonText` index to the library constant. Keep the order in sync with Dart. */
internal fun textTypeFor(index: Int): Int = when (index) {
    0 -> LocationButton.TEXT_TYPE_NONE
    1 -> LocationButton.TEXT_TYPE_PRECISE_LOCATION
    3 -> LocationButton.TEXT_TYPE_SHARE_PRECISE_LOCATION
    4 -> LocationButton.TEXT_TYPE_NEAR_MY_PRECISE_LOCATION
    5 -> LocationButton.TEXT_TYPE_NEAR_YOUR_PRECISE_LOCATION
    else -> LocationButton.TEXT_TYPE_USE_PRECISE_LOCATION
}
