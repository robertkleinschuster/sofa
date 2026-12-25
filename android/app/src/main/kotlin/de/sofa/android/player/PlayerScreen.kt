package de.sofa.android.player

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.displayCutoutPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import de.sofa.android.LocalSofa
import de.sofa.android.Sofa
import de.sofa.android.Tab
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.ground
import de.sofa.core.EndCard
import de.sofa.core.PlaybackNow
import de.sofa.core.PlaybackState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** This device's player: the picture with its controls, below or beside it what plays; [full]: the picture alone. */
@Composable
fun PlayerScreen(now: PlaybackNow, full: Boolean, onFullScreen: () -> Unit, modifier: Modifier) {
    val item = now.item
    val tokens = LocalTokens.current
    if (item == null) { PlayerIdle(modifier); return }
    BoxWithConstraints(modifier.fillMaxSize().then(if (full) Modifier.background(Color.Black) else Modifier.ground(tokens))) {
        val beside = !full && maxWidth >= BESIDE && maxWidth > maxHeight
        val picture = when {
            full -> Modifier.fillMaxSize()
            beside -> Modifier.width(maxWidth * 0.62f).fillMaxHeight()
            else -> Modifier.fillMaxWidth().height(minOf(maxWidth * 9 / 16, maxHeight * 0.6f))
        }
        if (!full) Box(Modifier.fillMaxWidth().background(Color.Black).statusBarsPadding())
        val top = if (full) Modifier else Modifier.statusBarsPadding()
        if (beside) Row(top) {
            Stage(now, full, onFullScreen, picture)
            PlayerInfo(now, item, Modifier.weight(1f))
        } else Column(top) {
            Stage(now, full, onFullScreen, picture)
            if (!full) PlayerInfo(now, item, Modifier.weight(1f))
        }
    }
}

/** The unfolded phone held wide, a tablet. */
private val BESIDE = 840.dp

@Composable
private fun Stage(now: PlaybackNow, full: Boolean, onFullScreen: () -> Unit, modifier: Modifier) {
    val sofa = LocalSofa.current
    val activity = LocalActivity.current
    val shown = remember { Shown() }
    val cards = visibleCards(now)
    val follows = remember(now.session) { mutableStateMapOf<EndCard, Boolean>() }
    val actions = ControlActions(
        close = { sofa.playback.close(); sofa.shell.leavePlayer() },
        toTv = if (now.item?.d == null) null else ({ sofa.scope.launch { toTv(sofa) } }),
        float = if (activity?.canFloat != true || now.state == PlaybackState.FAILED) null else ({ activity.floatNow(sofa.engine.aspect, sofa.shell.picture, now.wantsToPlay) }),
        fullScreen = onFullScreen,
    )
    Box(modifier.background(Color.Black)) {
        Picture(now.wantsToPlay, Modifier.fillMaxSize()) { sofa.shell.picture = it }
        Controls(sofa.playback, now, full, cards.isNotEmpty(), shown, actions, if (full) Modifier.displayCutoutPadding() else Modifier)
        // over the controls' ground, which takes the taps beside them
        if (!shown.now) EndCards(now.endCards, cards, sofa.engine.aspect, { sofa.connection.usableApi?.link(it) }, { follows[it] ?: (it.item.following == true) }) { card ->
            sofa.actions.open(card, follows[card] ?: (card.item.following == true)) { follows[card] = it }
        }
    }
}

/** "Auf dem Fernseher fortsetzen": once it has it, its remote is what the viewer needs. */
suspend fun toTv(sofa: Sofa) { if (sofa.continuity.toTv()) sofa.shell.show(Tab.TV) }

/** The end cards due at the position, read while there are any. */
@Composable
private fun visibleCards(now: PlaybackNow): Set<EndCard> {
    val playback = LocalSofa.current.playback
    var visible by remember(now.session) { mutableStateOf(emptySet<EndCard>()) }
    val lost = now.state == PlaybackState.FAILED || now.state == PlaybackState.LOADING
    LaunchedEffect(now.endCards, now.state, now.jumps) {
        if (now.endCards.isEmpty() || lost) visible = emptySet()
        else do {
            val at = playback.position
            visible = now.endCards.filter { it.shownAt(at) }.toSet()
            delay(250)
        } while (now.state == PlaybackState.PLAYING)
    }
    return visible
}
