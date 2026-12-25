package de.sofa.android

import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import de.sofa.android.player.MiniBar
import de.sofa.android.player.PlayerScreen
import de.sofa.android.player.Turning
import de.sofa.android.player.showBars
import de.sofa.android.screens.Browser
import de.sofa.android.screens.DownloadsScreen
import de.sofa.android.screens.ItemSheet
import de.sofa.android.screens.TvScreen
import de.sofa.android.ui.LocalThemes
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Metrics
import de.sofa.android.ui.SofaTheme
import de.sofa.android.ui.color
import de.sofa.android.ui.ground
import de.sofa.core.Api
import de.sofa.core.PlaybackNow

/** The tabs, at the side where there is room, and what plays here above them. They wear the front page's theme. */
@Composable
fun Tabs(api: Api, now: PlaybackNow) {
    val sofa = LocalSofa.current
    val shell = sofa.shell
    val activity = LocalActivity.current
    val turning = remember(activity) { activity?.let(::Turning) }
    DisposableEffect(turning) { onDispose { turning?.free() } }
    val tokens = LocalThemes.current[shell.browser?.current?.theme(sofa.infos.info)]
    val player = shell.tab == Tab.PLAYER && now.item != null
    BoxWithConstraints(Modifier.fillMaxSize()) {
        // a phone turned on its side has room for the picture only
        val turned = maxHeight < LOW && maxWidth > maxHeight
        val full = player && (shell.fullScreen || turned)
        fun leaveFull() { shell.fullScreen = false; turning?.leave() }
        LaunchedEffect(full, tokens.light, player) { activity?.showBars(!full, onLight = tokens.light && !player) }
        LaunchedEffect(player) { if (!player) { shell.fullScreen = false; turning?.free() } }
        // the browser's and the search's own steps back come first: they are composed later
        BackHandler(shell.tab != Tab.START || full) { if (full) leaveFull() else if (shell.tab == Tab.PLAYER) shell.leavePlayer() else shell.show(Tab.START) }
        SofaTheme(tokens) {
            val wide = maxWidth >= Metrics.WIDE && !turned
            // one tree for every width, so that folding keeps the screens' state
            Row {
                if (wide && !full) Rail(shell)
                Column(Modifier.weight(1f)) {
                    Content(api, now, full, { if (full) leaveFull() else { shell.fullScreen = true; turning?.enter() } }, Modifier.weight(1f))
                    if (now.item != null && shell.tab != Tab.PLAYER) MiniBar(now, if (wide) Modifier.navigationBarsPadding() else Modifier)
                    if (!wide && !full) Bar(shell)
                }
            }
            shell.options?.let { ItemSheet(it) { shell.options = null } }
        }
    }
}

private val LOW = 480.dp

@Composable
private fun Content(api: Api, now: PlaybackNow, full: Boolean, onFullScreen: () -> Unit, modifier: Modifier) {
    val shell = LocalSofa.current.shell
    when (shell.tab) {
        Tab.START -> Browser(shell.start, api, modifier)
        Tab.SEARCH -> Browser(shell.search, api, modifier)
        Tab.PLAYER -> PlayerScreen(now, full, onFullScreen, modifier)
        Tab.TV -> TvScreen(modifier)
        Tab.DOWNLOADS -> DownloadsScreen(modifier)
    }
}

/** A tab touched again goes back to its first screen. */
private fun ShellState.touch(tab: Tab) { if (tab == this.tab) browser?.home() else show(tab) }

@Composable
private fun Rail(shell: ShellState) = NavigationRail(Modifier.fillMaxHeight().ground(LocalTokens.current), containerColor = Color.Transparent) {
    for (t in Tab.entries) NavigationRailItem(t == shell.tab, { shell.touch(t) }, { Icon(painterResource(t.icon), null) }, label = { Name(t) })
}

@Composable
private fun Bar(shell: ShellState) = NavigationBar(containerColor = LocalTokens.current.background.color) {
    for (t in Tab.entries) NavigationBarItem(t == shell.tab, { shell.touch(t) }, { Icon(painterResource(t.icon), null) }, label = { Name(t) })
}

/** A tab's name in a size of its own: five of them share a phone's width, however large the viewer reads. */
@Composable
private fun Name(tab: Tab) {
    val size = with(LocalDensity.current) { 11.dp.toSp() }
    Text(tab.title, fontSize = size, lineHeight = size, letterSpacing = 0.sp, maxLines = 1, softWrap = false)
}
