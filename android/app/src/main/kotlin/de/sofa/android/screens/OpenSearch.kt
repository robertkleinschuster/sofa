package de.sofa.android.screens

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import de.sofa.core.Api
import de.sofa.core.ApiError
import de.sofa.core.Connection
import de.sofa.core.Info
import de.sofa.core.Page
import de.sofa.core.RecentSearches
import de.sofa.core.SofaApp
import de.sofa.core.Suggestions
import kotlinx.coroutines.delay

/**
 * An app's search: the household's recent searches, suggestions while typing, the results as a page.
 * [first]: the app searched until the viewer picks another; null: the first that can.
 */
class OpenSearch(private val first: String?) : Screen {
    /** What the list of words holds. */
    data class Words(val list: List<String> = emptyList(), val suggested: Boolean = false)

    private var chosen by mutableStateOf(first)
    var typed by mutableStateOf("")
        private set

    /** What the results are for; null: the words are shown. */
    var asked by mutableStateOf<String?>(null)
        private set
    var words by mutableStateOf(Words())
        private set
    val results = Shelves()
    var problem by mutableStateOf<String?>(null)
        private set

    fun apps(info: Info) = info.apps.filter { it.search }
    fun app(info: Info): SofaApp? = apps(info).let { all -> all.firstOrNull { it.id == chosen } ?: all.firstOrNull() }

    override fun theme(info: Info) = app(info)?.id

    /** Words already there are searched in it at once. */
    fun choose(app: SofaApp) { chosen = app.id; clearResults(); search(typed) }
    fun type(text: String) { typed = text; asked = null; clearResults() }

    fun search(text: String) {
        val q = text.trim()
        if (q.isEmpty()) return
        typed = q
        clearResults()
        asked = q
    }

    private fun clearResults() { results.show(null); problem = null }

    suspend fun loadWords(connection: Connection, api: Api, app: SofaApp) {
        val q = typed.trim()
        val list = try {
            if (q.isEmpty()) api.get<RecentSearches>("search", mapOf("app" to app.id)).recent
            else { delay(SUGGEST_MS); api.get<Suggestions>("suggest", mapOf("app" to app.id, "q" to q)).list }
        } catch (e: ApiError) { connection.noteRefusal(e); return }   // one can search without them
        words = Words(list, suggested = q.isNotEmpty())
    }

    /** Asked once: every question is remembered as a recent search. */
    suspend fun loadResults(connection: Connection, api: Api, app: SofaApp) {
        val q = asked ?: return
        if (results.page != null) return
        problem = null
        try { results.show(api.get<Page>("search", mapOf("app" to app.id, "q" to q))) } catch (e: ApiError) {
            if (!connection.noteRefusal(e)) problem = e.message
        }
    }

    private companion object { const val SUGGEST_MS = 250L }   // typing pauses this long first
}
