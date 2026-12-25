package de.sofa.android

import android.graphics.Rect
import androidx.annotation.DrawableRes
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import de.sofa.android.screens.BrowserState
import de.sofa.android.screens.OpenPage
import de.sofa.android.screens.OpenSearch
import de.sofa.android.screens.SettingsPage
import de.sofa.core.Item
import de.sofa.core.PageRef
import de.sofa.core.Target

enum class Tab(val title: String, @param:DrawableRes val icon: Int) {
    START("Start", R.drawable.ic_home), SEARCH("Suche", R.drawable.ic_search), PLAYER("Wiedergabe", R.drawable.ic_play),
    TV("Fernseher", R.drawable.ic_tv), DOWNLOADS("Downloads", R.drawable.ic_download)
}

/** An item whose options are shown; [here]: the show page it lies on; [changed] gets it as it is now. */
class Options(val item: Item, val here: String? = null, val changed: (Item) -> Unit = {})

/** Where the viewer is. It outlives the activity: folding the phone or coming back changes nothing. */
class ShellState {
    var tab by mutableStateOf(Tab.START)
        private set
    private var beforePlayer = Tab.START
    val start = BrowserState { OpenPage(PageRef.HOME) }
    val search = BrowserState { OpenSearch(null) }

    var options by mutableStateOf<Options?>(null)

    /** Full screen without a turned phone (the unfolded one, a tablet). */
    var fullScreen by mutableStateOf(false)

    /** The app is the small window over others. */
    var floating by mutableStateOf(false)

    /** Where the video's picture is in the window, for the way into the small one. */
    var picture by mutableStateOf<Rect?>(null)

    /** The pages of the tab in front, if it has any. */
    val browser get() = when (tab) { Tab.START -> start; Tab.SEARCH -> search; else -> null }

    fun show(to: Tab) {
        if (to == Tab.PLAYER && tab != Tab.PLAYER) beforePlayer = tab
        if (to != Tab.PLAYER) fullScreen = false
        tab = to
    }

    /** The player was closed: back to where the viewer came from. */
    fun leavePlayer() { if (tab == Tab.PLAYER) show(beforePlayer) }

    /** A page opens over the one in front, or on Start; a playback goes on in the bar above the tabs. */
    fun browse(target: Target) {
        if (browser == null) show(Tab.START)
        browser?.open(target)
    }

    fun openSettings() {
        show(Tab.START)
        if (start.current !is SettingsPage) start.open(SettingsPage())
    }

    /** Another Sofa: nothing of the earlier one's pages is left. */
    fun reset() {
        start.restart(); search.restart()
        options = null
        show(Tab.START)
    }
}
