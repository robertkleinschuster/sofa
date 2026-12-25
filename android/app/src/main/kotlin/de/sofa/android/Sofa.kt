package de.sofa.android

import android.content.Context
import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import de.sofa.android.offline.Downloads
import de.sofa.android.player.ExoEngine
import de.sofa.android.player.Formats
import de.sofa.android.player.PlayerService
import de.sofa.android.screens.Actions
import de.sofa.android.ui.Notices
import de.sofa.core.Api
import de.sofa.core.Connection
import de.sofa.core.Continuity
import de.sofa.core.Discovery
import de.sofa.core.KeptVideos
import de.sofa.core.Playback
import de.sofa.core.SofaHost
import de.sofa.core.StatusFeed
import de.sofa.core.TvLink
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient

/** Monotonic seconds. */
fun uptime() = SystemClock.elapsedRealtime() / 1000.0

/** What the app's screens and services share; it lives as long as the process. Main thread only. */
class Sofa(context: Context, stores: Stores, apiFor: (SofaHost, OkHttpClient) -> Api = ::Api) {
    val scope = MainScope()
    private val http = OkHttpClient()
    /** Media and pictures: a segment made on demand may take 60 s (docs/api.md "What the iOS app needs"). */
    val media: OkHttpClient = http.newBuilder().readTimeout(75, TimeUnit.SECONDS).build()

    val connection = Connection(stores.host) { apiFor(it, http) }
    val discovery = Discovery(http)
    val infos = Infos(connection, stores)
    val notices = Notices()
    val status = StatusFeed(connection, scope, ::uptime)
    val tv = TvLink(connection, status, notices, ::uptime)

    val downloads = Downloads(context, media)
    val engine = ExoEngine(context, media, downloads) { infos.info.app(it)?.name }
    val playback = Playback(engine, connection, Formats.preferred, stores.positions, scope)
    val continuity = Continuity(playback, tv, notices, ::uptime)
    val kept = KeptVideos(connection, downloads, stores.kept, Formats.preferred, stores.positions, scope)

    val shell = ShellState()

    /** Counts what may have changed marks, progress or shelves on Sofa's pages: a change of an item, a playback's end. */
    var changes by mutableIntStateOf(0)
        private set

    fun noteChange() { changes++ }
    val actions = Actions(this)

    init {
        PlayerService.follow(context, playback, scope)
        downloads.start()
        scope.launch { playback.now.map { it.session to (it.item == null) }.distinctUntilChanged().drop(1).collect { noteChange() } }
        scope.launch { playback.opened.collect { shell.show(Tab.PLAYER) } }
        scope.launch {   // another Sofa: nothing of the earlier one stays on the screen
            connection.state.map { it.host }.distinctUntilChanged().drop(1).collect { infos.forget(); shell.reset() }
        }
    }
}
