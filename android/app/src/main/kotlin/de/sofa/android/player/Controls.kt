package de.sofa.android.player

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import de.sofa.android.R
import de.sofa.android.ui.IconKey
import de.sofa.android.ui.LocalThemes
import de.sofa.android.ui.Scrubber
import de.sofa.android.ui.SkipKey
import de.sofa.android.ui.SkipSign
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.core.Playback
import de.sofa.core.PlaybackNow
import de.sofa.core.PlaybackState
import de.sofa.core.Timeline
import kotlinx.coroutines.delay

/** Whether the controls lie over the picture. They go by themselves while it plays. */
class Shown {
    var now by mutableStateOf(true)

    /** Counts the touches: each starts the wait anew. */
    var touches by mutableIntStateOf(0)
        private set

    fun touch() { now = true; touches++ }
}

/** What the bar at the top of the picture leads to; null: not offered. */
class ControlActions(val close: () -> Unit, val toTv: (() -> Unit)?, val float: (() -> Unit)?, val fullScreen: () -> Unit)

/** Over the picture: tap for the controls, double tap for ±10 s. [yields]: the end cards have the picture. */
@Composable
fun Controls(playback: Playback, now: PlaybackNow, full: Boolean, yields: Boolean, shown: Shown, actions: ControlActions, modifier: Modifier = Modifier) {
    val failed = now.state == PlaybackState.FAILED
    val hides = now.state == PlaybackState.PLAYING || yields && now.state != PlaybackState.LOADING && !failed
    val mayHide by rememberUpdatedState(hides)
    val canSkip by rememberUpdatedState(!now.live && !failed)
    val feel = LocalHapticFeedback.current
    val reader = LocalAccessibilityManager.current
    var skipped by remember { mutableStateOf<Boolean?>(null) }
    var skips by remember { mutableIntStateOf(0) }
    fun skip(forward: Boolean) {
        feel.performHapticFeedback(HapticFeedbackType.SegmentTick)
        playback.skip(if (forward) Timeline.SKIP else -Timeline.SKIP)
        if (shown.now) shown.touch()
    }
    LaunchedEffect(hides, shown.now, shown.touches) {
        if (!hides) shown.now = true   // paused, loading, ended, failed: they stay
        else if (shown.now) {
            delay(reader?.calculateRecommendedTimeoutMillis(HIDE_MS, containsIcons = true, containsControls = true) ?: HIDE_MS)
            shown.now = false
        }
    }
    LaunchedEffect(skips) { if (skipped != null) { delay(500); skipped = null } }
    Box(modifier.fillMaxSize().pointerInput(Unit) {
        detectTapGestures(
            onTap = { if (shown.now && mayHide) shown.now = false else shown.touch() },
            onDoubleTap = { if (canSkip) { val forward = it.x > size.width / 2; skip(forward); skipped = forward; skips++ } },
        )
    }) {
        AnimatedVisibility(shown.now, enter = fadeIn(), exit = fadeOut()) {
            Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.42f))) {
                TopRow(now, full, actions)
                if (failed) Failure(now.failure.orEmpty(), playback::resume) else Transport(playback, now, ::skip) { playback.toggle(); shown.touch() }
                if (!failed) Scrubber({ playback.position }, now.duration, now.state == PlaybackState.PLAYING, now.session to now.jumps to now.state,
                    LocalThemes.current[now.item?.theme].seekBar.color, Color.White, now.live,
                    Modifier.align(Alignment.BottomCenter).padding(horizontal = 16.dp, vertical = 4.dp),
                    onLook = { playback.look(it); shown.touch() }) { playback.seekTo(it); shown.touch() }
            }
        }
        for (forward in listOf(false, true)) AnimatedVisibility(skipped == forward, Modifier.align(if (forward) Alignment.CenterEnd else Alignment.CenterStart).padding(horizontal = 40.dp),
            enter = fadeIn(), exit = fadeOut()) {
            Box(Modifier.size(80.dp).background(Color.Black.copy(alpha = 0.35f), CircleShape), Alignment.Center) { SkipSign(forward, Color.White) }
        }
    }
}

@Composable
private fun TopRow(now: PlaybackNow, full: Boolean, actions: ControlActions) = Row(Modifier.fillMaxWidth().padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
    IconKey(R.drawable.ic_close, "Wiedergabe beenden", tint = Color.White, onClick = actions.close)
    Text(if (full) now.item?.title.orEmpty() else "", Modifier.weight(1f).padding(horizontal = 4.dp), color = Color.White, style = Type.body, fontWeight = FontWeight.SemiBold,
        maxLines = 1, overflow = TextOverflow.Ellipsis)
    if (full) actions.toTv?.let { IconKey(R.drawable.ic_tv, "Auf dem Fernseher fortsetzen", tint = Color.White, onClick = it) }
    actions.float?.let { IconKey(R.drawable.ic_pip, "Bild-in-Bild", tint = Color.White, onClick = it) }
    IconKey(if (full) R.drawable.ic_full_exit else R.drawable.ic_full, if (full) "Vollbild beenden" else "Vollbild", tint = Color.White, onClick = actions.fullScreen)
}

@Composable
private fun BoxScope.Transport(playback: Playback, now: PlaybackNow, skip: (Boolean) -> Unit, toggle: () -> Unit) =
    Row(Modifier.align(Alignment.Center), Arrangement.spacedBy(28.dp), Alignment.CenterVertically) {
        if (!now.live) SkipKey(false, tint = Color.White) { skip(false) }
        Box(Modifier.size(72.dp), Alignment.Center) {
            when (now.state) {
                PlaybackState.LOADING, PlaybackState.BUFFERING -> CircularProgressIndicator(Modifier.size(44.dp), color = Color.White)
                PlaybackState.ENDED -> IconKey(R.drawable.ic_again, "Noch einmal abspielen", Modifier.size(72.dp), 48.dp, Color.White, onClick = playback::resume)
                else -> IconKey(if (now.wantsToPlay) R.drawable.ic_pause else R.drawable.ic_play, if (now.wantsToPlay) "Pause" else "Abspielen",
                    Modifier.size(72.dp), 52.dp, Color.White, onClick = toggle)
            }
        }
        if (!now.live) SkipKey(true, tint = Color.White) { skip(true) }
    }

@Composable
private fun BoxScope.Failure(text: String, onRetry: () -> Unit) =
    Column(Modifier.align(Alignment.Center).widthIn(max = 420.dp).padding(horizontal = 24.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        Text(text, color = Color.White, style = Type.body, textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
        Button(onRetry, colors = ButtonDefaults.buttonColors(Color.White.copy(alpha = 0.2f), Color.White)) { Text("Erneut versuchen") }
    }

private const val HIDE_MS = 3_500L
