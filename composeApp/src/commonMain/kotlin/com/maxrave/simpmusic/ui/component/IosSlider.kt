package com.maxrave.simpmusic.ui.component

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.maxrave.simpmusic.ui.theme.LocalIsDarkTheme

/**
 * A slider drawn the way iOS 26 draws one: an 8pt track whose filled half is the accent colour, and
 * a white round thumb with a soft shadow. No Material ticks, no value bubble, no height jump when the
 * thumb is grabbed — at 44pt the whole thing is one continuous gesture.
 *
 * Material's [androidx.compose.material3.Slider] puts the accent on the thumb's trailing side and the
 * track on a 4dp bar, which is the wrong silhouette next to Apple's controls. The gesture is
 * hand-rolled for the same reason: the track has to fill from the left edge to the thumb's centre, and
 * `fillMaxWidth(fraction)` cannot express that without the thumb's own radius.
 */
@Composable
fun IosSlider(
    value: Float,
    onValueChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    onValueChangeFinished: (() -> Unit)? = null,
) {
    val dark = LocalIsDarkTheme.current
    val accent = MaterialTheme.colorScheme.primary
    val trackColor = if (dark) Color.White.copy(alpha = 0.24f) else Color.Black.copy(alpha = 0.12f)
    val thumbRadius = 13.dp
    val thumbRadiusPx = with(LocalDensity.current) { thumbRadius.toPx() }
    val fraction = value.coerceIn(0f, 1f)

    // The canvas reads these in the draw phase, so a drag repaints without recomposing this file's
    // callers (the Settings screen is a long lazy list).
    val currentValue by rememberUpdatedState(fraction)
    val currentOnChange by rememberUpdatedState(onValueChange)
    val currentOnFinished by rememberUpdatedState(onValueChangeFinished)

    Canvas(
        modifier =
            modifier
                .fillMaxWidth()
                .height(44.dp)
                .pointerInput(thumbRadiusPx) {
                    detectHorizontalDragGestures(
                        onDragEnd = { currentOnFinished?.invoke() },
                        onDragCancel = { currentOnFinished?.invoke() },
                    ) { change, _ ->
                        change.consume()
                        currentOnChange(positionToValue(change.position.x, size.width, thumbRadiusPx))
                    }
                }.pointerInput(thumbRadiusPx) {
                    detectTapGestures { offset ->
                        currentOnChange(positionToValue(offset.x, size.width, thumbRadiusPx))
                        currentOnFinished?.invoke()
                    }
                },
    ) {
        val trackHeight = 8.dp.toPx()
        val centerY = size.height / 2f
        val usable = (size.width - thumbRadiusPx * 2f).coerceAtLeast(1f)
        val thumbX = thumbRadiusPx + usable * currentValue
        val radius = CornerRadius(trackHeight / 2f)

        drawRoundRect(
            color = trackColor,
            topLeft = Offset(0f, centerY - trackHeight / 2f),
            size = Size(size.width, trackHeight),
            cornerRadius = radius,
        )
        drawRoundRect(
            color = accent,
            topLeft = Offset(0f, centerY - trackHeight / 2f),
            size = Size(thumbX, trackHeight),
            cornerRadius = radius,
        )
        // The shadow is what makes the thumb read as a physical knob on the glass.
        drawCircle(
            color = Color.Black.copy(alpha = 0.18f),
            radius = thumbRadiusPx + 0.5.dp.toPx(),
            center = Offset(thumbX, centerY + 1.dp.toPx()),
        )
        drawCircle(
            color = Color.White,
            radius = thumbRadiusPx,
            center = Offset(thumbX, centerY),
        )
    }
}

/** Maps a touch's x to 0..1 across the track the thumb can actually travel. */
private fun positionToValue(
    x: Float,
    width: Int,
    thumbRadius: Float,
): Float {
    val usable = (width - thumbRadius * 2f).coerceAtLeast(1f)
    return ((x - thumbRadius) / usable).coerceIn(0f, 1f)
}
