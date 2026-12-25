package de.sofa.android

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import de.sofa.android.player.Picture
import de.sofa.android.player.floatWhenLeft
import de.sofa.android.player.showBars
import de.sofa.android.screens.ConnectScreen
import de.sofa.android.ui.LocalThemes
import de.sofa.android.ui.NoticesHost
import de.sofa.android.ui.SofaTheme
import de.sofa.core.ConnectLink

/** The connect screen, or the tabs of the Sofa in use; over others only the video's picture. */
@Composable
fun Root(sofa: Sofa, link: ConnectLink?, onLinkDone: () -> Unit) {
    val state by sofa.connection.state.collectAsStateWithLifecycle()
    val now by sofa.playback.now.collectAsStateWithLifecycle()
    val api = state.api.takeIf { state.usable }
    // whenever the app comes to the front: may this device still? what is unfinished?
    WhileInFront(state.api) { sofa.connection.check() }
    WhileInFront(api) { if (api != null) sofa.infos.load(api) }
    WhileInFront { sofa.downloads.resume(); sofa.kept.follow() }
    LocalActivity.current?.let { activity ->
        val aspect = sofa.engine.aspect
        val picture = sofa.shell.picture
        LaunchedEffect(activity, aspect, picture, now.wantsToPlay) { if (!sofa.shell.floating) activity.floatWhenLeft(aspect, picture, now.wantsToPlay) }
    }
    CompositionLocalProvider(LocalSofa provides sofa, LocalThemes provides sofa.infos.themes) {
        SofaTheme(sofa.infos.themes.home) {
            if (sofa.shell.floating) { Picture(now.wantsToPlay, Modifier.fillMaxSize()); return@SofaTheme }
            if (api != null) Tabs(api, now) else {
                val activity = LocalActivity.current
                LaunchedEffect(activity) { activity?.showBars(shown = true, onLight = sofa.infos.themes.home.light) }
                ConnectScreen(sofa.connection, sofa.discovery)
            }
            NoticesHost(sofa.notices)
            if (link != null) LinkDialog(sofa.connection, link, onLinkDone)
        }
    }
}

/** Runs [work] each time the app comes to the front, and cancels it when it leaves. */
@Composable
fun WhileInFront(vararg keys: Any?, work: suspend () -> Unit) {
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(owner, *keys) { owner.repeatOnLifecycle(Lifecycle.State.STARTED) { work() } }
}
