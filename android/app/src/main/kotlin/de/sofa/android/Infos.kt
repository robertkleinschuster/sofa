package de.sofa.android

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import de.sofa.core.Api
import de.sofa.core.ApiError
import de.sofa.core.Connection
import de.sofa.core.Info
import de.sofa.core.SofaJson

/** The apps and every theme of the Sofa in use (`GET /info`). */
class Infos(private val connection: Connection, private val stores: Stores) {
    var info by mutableStateOf(read())
        private set
    var themes by mutableStateOf(info.resolve())
        private set

    /** There is something to draw with: an answer, now or earlier, or the certainty that none came. */
    var settled by mutableStateOf(info.themes.isNotEmpty())
        private set

    suspend fun load(api: Api) {
        try {
            show(api.get<Info>("info"))
            stores.info = SofaJson.encodeToString(Info.serializer(), info)
        } catch (e: ApiError) { connection.noteRefusal(e) }
        settled = true
    }

    fun forget() {
        stores.info = null
        show(Info())
        settled = false
    }

    private fun show(now: Info) {
        if (now == info) return
        info = now
        themes = now.resolve()
    }

    private fun read(): Info = try { SofaJson.decodeFromString(stores.info ?: "{}") } catch (_: IllegalArgumentException) { Info() }
}
