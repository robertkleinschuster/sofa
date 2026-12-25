package de.sofa.android.ui

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import de.sofa.core.Timeline
import kotlinx.coroutines.delay

/**
 * A playback's position as a bar with the elapsed and the remaining time, for the phone's player and the TV's
 * remote. [position] is read again and again while [running], else whenever [anchor] changes; dragging or
 * tapping seeks on release.
 */
@Composable
fun Scrubber(
    position: () -> Double, duration: Double, running: Boolean, anchor: Any?, fill: Color, ink: Color, live: Boolean, modifier: Modifier = Modifier,
    onLook: (Double) -> Unit = {}, onSeek: (Double) -> Unit,
) {
    if (live) { Text("LIVE", modifier.height(48.dp), color = ink, style = Type.tile, fontWeight = FontWeight.Bold); return }
    val read by rememberUpdatedState(position)
    val look by rememberUpdatedState(onLook)
    val seek by rememberUpdatedState(onSeek)
    val length by rememberUpdatedState(duration)
    var shown by remember { mutableDoubleStateOf(position()) }
    var dragged by remember { mutableStateOf<Double?>(null) }
    LaunchedEffect(running, anchor, duration) {
        do { shown = read(); delay(TICK_MS) } while (running)
    }
    val at = (dragged ?: shown).let { if (duration > 0) it.coerceIn(0.0, duration) else it }
    val thickness by animateDpAsState(if (dragged != null) 9.dp else 5.dp, label = "bar")
    Column(modifier.clearAndSetSemantics {
        contentDescription = "Position"
        stateDescription = "${Timeline.clock(at)} von ${Timeline.clock(length)}"
        if (length > 0) {
            progressBarRangeInfo = ProgressBarRangeInfo(at.toFloat(), 0f..length.toFloat())
            setProgress { seek(it.toDouble()); true }
        }
    }) {
        Canvas(Modifier.fillMaxWidth().height(28.dp)
            .pointerInput(Unit) { detectTapGestures { if (length > 0) seek(it.x / size.width * length) } }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    if (length <= 0) return@awaitEachGesture
                    val from = shown
                    // the bar moves with the finger from where it is, it doesn't jump to it
                    fun target(x: Float) = (from + (x - down.position.x) / size.width * length).coerceIn(0.0, length)
                    val start = awaitHorizontalTouchSlopOrCancellation(down.id) { change, _ -> change.consume() } ?: return@awaitEachGesture
                    dragged = target(start.position.x)
                    val done = horizontalDrag(start.id) { change ->
                        change.consume()
                        dragged = target(change.position.x).also { look(it) }
                    }
                    if (done) dragged?.let { shown = it; seek(it) }
                    dragged = null
                }
            }) {
            val h = thickness.toPx()
            val top = (size.height - h) / 2
            drawRoundRect(ink.copy(alpha = 0.25f), Offset(0f, top), Size(size.width, h), CornerRadius(h / 2))
            if (duration > 0) drawRoundRect(fill, Offset(0f, top), Size((size.width * (at / duration)).toFloat(), h), CornerRadius(h / 2))
        }
        Row(Modifier.fillMaxWidth().height(20.dp), Arrangement.SpaceBetween) {
            Text(Timeline.clock(at), color = ink.copy(alpha = 0.7f), style = Type.line)
            if (duration > 0) Text(Timeline.remaining(at, duration), color = ink.copy(alpha = 0.7f), style = Type.line)
        }
    }
}

private const val TICK_MS = 250L
