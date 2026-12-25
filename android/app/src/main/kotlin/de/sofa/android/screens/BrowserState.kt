package de.sofa.android.screens

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import de.sofa.android.uptime
import de.sofa.core.Api
import de.sofa.core.ApiError
import de.sofa.core.Backoff
import de.sofa.core.Connection
import de.sofa.core.Info
import de.sofa.core.Item
import de.sofa.core.More
import de.sofa.core.Page
import de.sofa.core.PageRef
import de.sofa.core.StatusNow
import de.sofa.core.Target
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow

/** One screen of a tab's stack. */
sealed interface Screen {
    /** Whose theme it is drawn in; null: Sofa's own. */
    fun theme(info: Info): String?
}

class SettingsPage : Screen { override fun theme(info: Info): String? = null }

/** The screens opened one from the other; the last is shown. They stay while another tab is in front. */
class BrowserState(private val first: () -> Screen) {
    private val screens = mutableStateListOf(first())
    val current get() = screens.last()
    val canGoBack get() = screens.size > 1

    fun open(screen: Screen) { screens += screen }
    fun open(target: Target) = open(when (target) { is Target.Page -> OpenPage(target.ref); is Target.Search -> OpenSearch(target.app) })
    fun back() { if (canGoBack) screens.removeAt(screens.lastIndex) }

    /** The way back to the tab's first screen. */
    fun home() { while (canGoBack) screens.removeAt(screens.lastIndex) }
    fun restart() { screens.clear(); screens += first() }
}

/** The shelves shown, growing as the viewer nears their ends. */
class Shelves {
    var page by mutableStateOf<Page?>(null)
        private set
    val scroll = LazyListState()
    private val rails = mutableMapOf<Int, LazyListState>()
    private val asked = mutableSetOf<String>()
    private var grown = false

    /** How far the viewer has gone along the shelf at [index]. */
    fun rail(index: Int) = rails.getOrPut(index) { LazyListState() }

    fun show(fresh: Page?) { asked.clear(); grown = false; page = fresh }

    /** The page asked for again behind the viewer's back: where it has grown it stays, only its tiles change. */
    fun renew(fresh: Page) { if (grown) update(fresh.shelves.flatMap { it.items }) else show(fresh) }

    fun update(items: Collection<Item>) { page = page?.updated(items) }

    /** Appends a shelf's next items, each handle asked once at a time. */
    suspend fun more(api: Api, handle: String) {
        if (!asked.add(handle)) return
        val from = page
        val more = try { api.get<More>("more/$handle") } catch (_: ApiError) { return }   // asked again with the next load
        if (from != null && page?.shelves?.any { it.more == handle } == true) { page = page?.extended(handle, more); grown = true }
        asked -= handle
    }
}

/** A page of Sofa's: what it shows, or why it can't. */
class OpenPage(val ref: PageRef) : Screen {
    val shelves = Shelves()
    var problem by mutableStateOf<String?>(null)
        private set
    override fun theme(info: Info) = shelves.page?.theme ?: ref.theme

    private var loadedAt = 0.0
    private var seen = -1

    /** Shown again: asked for anew only if something here may have changed it ([changes]) or it is old. */
    suspend fun loadIfDue(connection: Connection, api: Api, changes: Int): Boolean =
        if (shelves.page != null && seen == changes && uptime() - loadedAt < FRESH_S) true else load(connection, api, changes, shelves::renew)

    /** Loads or refreshes; an old answer stays while Sofa can't be asked. False: Sofa no longer has the page. */
    suspend fun load(connection: Connection, api: Api, changes: Int, show: (Page) -> Unit = shelves::show): Boolean {
        val backoff = Backoff()
        while (true) {
            try {
                show(api.get<Page>(ref.path, ref.query))
                problem = null
                loadedAt = uptime()
                seen = changes
                return true
            } catch (e: ApiError) {
                when {
                    connection.noteRefusal(e) -> return true
                    e.hasCode(ApiError.PAGE_GONE) -> return false
                    !e.hasCode(ApiError.NOT_READY) -> { problem = e.message; return true }
                }
            }
            delay(backoff.next())
        }
    }

    /**
     * The tiles follow the TV's downloads; one that left the list (done, failed, cancelled) is asked for once
     * and shows its final state.
     */
    suspend fun follow(status: Flow<StatusNow>, api: Api) {
        var before = emptyMap<String?, Item>()
        status.collect { s ->
            if (!s.known) return@collect
            val now = s.downloads.associateBy { it.id }
            shelves.update(now.values)
            for ((id, item) in before) if (id !in now && item.d != null)
                try { api.state(item).item?.let { shelves.update(listOf(it)) } } catch (_: ApiError) { }   // the next load shows it
            before = now
        }
    }

    private companion object { const val FRESH_S = 600.0 }
}
