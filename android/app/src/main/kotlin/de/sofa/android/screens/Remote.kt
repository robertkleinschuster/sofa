package de.sofa.android.screens

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventTimeoutCancellationException
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import de.sofa.android.R
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.color
import de.sofa.core.RemoteKey
import kotlin.math.abs

private val PAD = 260.dp
private const val OK_SHARE = 0.36f      // OK's diameter of the pad's
private const val HOLD_MS = 550L        // a press this long is the remote's "halten"
private val SWIPE = 28.dp               // a move this far is a swipe, not a tap

/** The TV's own remote: click pad, MENU, Play/Pause, volume. Each press is felt. */
@Composable
fun Remote(onKey: (RemoteKey) -> Unit) {
    val feel = LocalHapticFeedback.current
    val press = { key: RemoteKey -> feel.performHapticFeedback(HapticFeedbackType.KeyboardTap); onKey(key) }
    Column(verticalArrangement = Arrangement.spacedBy(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Pad(press)
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Key("MENU", 76.dp, { press(RemoteKey.MENU) }, { press(RemoteKey.MENU_HOLD) }) { Label("MENU") }
            Key("Abspielen/Pause", 76.dp, { press(RemoteKey.PLAY) }) { Icon(painterResource(R.drawable.ic_play_pause), null, tint = LocalTokens.current.text.color) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Key("Leiser", 60.dp, { press(RemoteKey.VOLUME_DOWN) }) { Label("–") }
            Key("Lauter", 60.dp, { press(RemoteKey.VOLUME_UP) }) { Label("+") }
        }
    }
}

@Composable
private fun Label(text: String) = Text(text, color = LocalTokens.current.text.color, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Key(name: String, size: Dp, onPress: () -> Unit, onHold: (() -> Unit)? = null, face: @Composable () -> Unit) =
    Box(Modifier.size(size).clip(CircleShape).background(LocalTokens.current.surface.color)
        .combinedClickable(onLongClickLabel = onHold?.let { "Halten" }, onLongClick = onHold, onClick = onPress).semantics { contentDescription = name },
        Alignment.Center) { face() }

/** Tap an edge or swipe for the arrows, the middle for OK (held: the TV's options). */
@Composable
private fun Pad(onKey: (RemoteKey) -> Unit) {
    val tokens = LocalTokens.current
    val press by rememberUpdatedState(onKey)
    var lit by remember { mutableStateOf<RemoteKey?>(null) }
    val names = listOf("Hoch" to RemoteKey.UP, "Runter" to RemoteKey.DOWN, "Links" to RemoteKey.LEFT, "Rechts" to RemoteKey.RIGHT,
        "OK" to RemoteKey.SELECT, "OK halten" to RemoteKey.SELECT_HOLD)
    Box(
        Modifier.size(PAD).clip(CircleShape).background(tokens.surface.color)
            .semantics {
                contentDescription = "Steuerkreuz"
                customActions = names.map { (name, key) -> CustomAccessibilityAction(name) { press(key); true } }
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    down.consume()
                    val zone = zoneAt(down.position, size.width.toFloat())
                    var moved: RemoteKey? = null
                    // until lifted; an arrow once the finger has moved far enough
                    suspend fun androidx.compose.ui.input.pointer.AwaitPointerEventScope.follow() {
                        while (true) {
                            val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: return
                            change.consume()
                            val way = change.position - down.position
                            if (moved == null && way.getDistance() >= SWIPE.toPx()) { moved = direction(way).also { lit = it; press(it) } }
                            if (!change.pressed) return
                        }
                    }
                    lit = zone
                    try {
                        if (zone == RemoteKey.SELECT) try {
                            withTimeout(HOLD_MS) { follow() }
                            if (moved == null) press(zone)
                        } catch (_: PointerEventTimeoutCancellationException) {
                            if (moved == null) { moved = RemoteKey.SELECT_HOLD; press(RemoteKey.SELECT_HOLD) }
                            follow()
                        } else {
                            follow()
                            if (moved == null) press(zone)
                        }
                    } finally { lit = null }
                }
            },
        Alignment.Center,
    ) {
        for ((key, place, turn) in listOf(Triple(RemoteKey.UP, Alignment.TopCenter, 0f), Triple(RemoteKey.RIGHT, Alignment.CenterEnd, 90f),
            Triple(RemoteKey.DOWN, Alignment.BottomCenter, 180f), Triple(RemoteKey.LEFT, Alignment.CenterStart, 270f)))
            Icon(painterResource(R.drawable.ic_chevron_up), null, Modifier.align(place).padding(18.dp).size(32.dp).rotate(turn),
                tint = if (lit == key) tokens.text.color else tokens.textDim.color)
        Box(Modifier.size(PAD * OK_SHARE).clip(CircleShape).background(tokens.text.color.copy(alpha = if (lit == RemoteKey.SELECT) 0.2f else 0.08f)), Alignment.Center) { Label("OK") }
    }
}

private fun zoneAt(p: Offset, side: Float): RemoteKey {
    val way = p - Offset(side / 2, side / 2)
    return if (way.getDistance() <= side * OK_SHARE / 2) RemoteKey.SELECT else direction(way)
}

private fun direction(way: Offset) =
    if (abs(way.x) > abs(way.y)) { if (way.x > 0) RemoteKey.RIGHT else RemoteKey.LEFT } else { if (way.y > 0) RemoteKey.DOWN else RemoteKey.UP }
