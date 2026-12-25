package de.sofa.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update

/** Sofa's status as last heard: what the TV plays and the TV's downloads on their way. */
data class StatusNow(
    val tv: TvClock? = null, val downloads: List<Item> = emptyList(),
    /** An answer arrived. */
    val known: Boolean = false,
    /** Why the last question got none. */
    val problem: String? = null,
)

/**
 * The status long poll (`GET /status?since=`). It asks only while someone collects [now] - the screens do so
 * while they are in front (docs/api.md: "poll only while visible"). [uptime]: monotonic seconds.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class StatusFeed(private val connection: Connection, scope: CoroutineScope, private val uptime: () -> Double) {
    private val asked = MutableStateFlow(0)
    private var last = StatusNow()
    private var from: Api? = null

    val now: StateFlow<StatusNow> = combine(connection.state.map { s -> s.api.takeIf { s.usable } }.distinctUntilChanged(), asked) { api, _ -> api }
        .flatMapLatest(::poll)
        .stateIn(scope, SharingStarted.WhileSubscribed(), last)

    /** Ask now: this device changed something on the TV. */
    fun refresh() = asked.update { it + 1 }

    private fun poll(api: Api?): Flow<StatusNow> = flow {
        if (api !== from) { from = api; last = StatusNow() }   // another Sofa: nothing is known of it
        emit(last)
        if (api == null) return@flow
        val backoff = Backoff()
        var gen: String? = null
        while (true) {
            try {
                val s = api.status(gen)
                gen = s.gen
                last = StatusNow(s.tv?.let { TvClock(it, uptime()) }, s.downloads, known = true)
                emit(last)
                backoff.reset()
            } catch (e: ApiError) {
                if (connection.noteRefusal(e)) return@flow
                gen = null
                last = last.copy(problem = e.message)
                emit(last)
                delay(backoff.next())
            }
        }
    }
}
