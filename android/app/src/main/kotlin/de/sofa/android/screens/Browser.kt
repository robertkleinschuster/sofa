package de.sofa.android.screens

import androidx.activity.compose.BackHandler
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import de.sofa.android.LocalSofa
import de.sofa.android.WhileInFront
import de.sofa.android.ui.LocalThemes
import de.sofa.android.ui.SofaTheme
import de.sofa.core.Api

/** A tab of screens opened one from the other: Start and the search. */
@Composable
fun Browser(state: BrowserState, api: Api, modifier: Modifier) {
    val sofa = LocalSofa.current
    val screen = state.current
    val back: (() -> Unit)? = if (state.canGoBack) state::back else null
    BackHandler(state.canGoBack) { state.back() }
    key(screen) {
        SofaTheme(LocalThemes.current[screen.theme(sofa.infos.info)]) {
            when (screen) {
                is OpenPage -> {
                    fun gone() { if (state.canGoBack) state.home() else state.restart() }
                    suspend fun reload() {
                        if (sofa.infos.info.themes.isEmpty()) sofa.infos.load(api)
                        if (!screen.load(sofa.connection, api, sofa.changes)) gone()
                    }
                    WhileInFront(screen, sofa.changes) { if (!screen.loadIfDue(sofa.connection, api, sofa.changes)) gone() }
                    WhileInFront(screen) { screen.follow(sofa.status.now, api) }
                    PageView(screen, api, back, ::reload, modifier)
                }
                is OpenSearch -> SearchScreen(screen, api, back, modifier)
                is SettingsPage -> SettingsScreen(back, modifier)
            }
        }
    }
}
