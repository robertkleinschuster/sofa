package de.sofa.core

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine

/** The TV's player worked from here; what goes wrong is told to the viewer. Main thread only. */
class TvLink(private val connection: Connection, private val feed: StatusFeed, private val viewer: Viewer, private val uptime: () -> Double) {
    /** A seek sent from here: its target is shown until the TV's answer to it. */
    private data class Seek(val pending: Int = 0, val clock: TvClock? = null)
    private val seek = MutableStateFlow(Seek())

    /** What the TV plays, as shown here: status answers that overtake a seek on its way don't count. */
    val clock: Flow<TvClock?> = combine(feed.now, seek) { status, s -> if (s.pending > 0) s.clock else status.newerThan(s.clock) }

    private fun StatusNow.newerThan(answer: TvClock?) = if (answer != null && tv != null && answer.at > tv.at) answer else tv

    /** Plays [item] on the TV, asking before it replaces another video. True once the TV has it. */
    suspend fun play(item: Item, at: Double? = null): Boolean = send(item, at) != null

    /** "Auf dem Fernseher abspielen": says how it went. */
    suspend fun playAndTell(item: Item) {
        val answer = send(item, null) ?: return
        viewer.note(if (answer.already) "Läuft schon auf dem Fernseher." else "Läuft auf dem Fernseher.")
    }

    private suspend fun send(item: Item, at: Double?): TvAnswer? {
        val api = connection.usableApi ?: return null
        val answer = try { api.playOnTv(item, at) } catch (e: ApiError) {
            if (!e.hasCode(ApiError.TV_BUSY)) return failed(e)
            val other = (e as? ApiError.Refused)?.busyTitle
            val text = if (other != null) "Am Fernseher läuft gerade „$other“." else "Am Fernseher läuft gerade ein anderes Video."
            if (!viewer.ask(Question("Ersetzen?", text, "Ersetzen"))) return null
            try { api.playOnTv(item, at, replace = true) } catch (again: ApiError) { return failed(again) }
        }
        feed.refresh()
        return answer
    }

    suspend fun control(action: TvAction): Boolean {
        val api = connection.usableApi ?: return false
        val done = try { api.controlTv(action); true } catch (e: ApiError) { failed(e); false }
        feed.refresh()
        return done
    }

    suspend fun press(key: RemoteKey) {
        try { connection.usableApi?.remote(key) } catch (e: ApiError) { failed(e) }
    }

    /**
     * Shown at the target at once; the answer - the TV's state right after the seek - takes over. A refused
     * one (a live programme, the TV still loading) goes back to the status's last word.
     */
    suspend fun seekTo(position: Double, from: TvClock) {
        val api = connection.usableApi ?: return
        val to = Timeline.seekTarget(position, from.state.duration)
        seek.value = Seek(seek.value.pending + 1, from.movedTo(to, uptime()))
        var answer: TvClock? = null
        try { answer = api.seekTv(to).tv?.let { TvClock(it, uptime()) } } catch (e: ApiError) { failed(e) } finally {
            val left = seek.value.pending - 1
            seek.value = if (left > 0) seek.value.copy(pending = left) else Seek(0, answer)   // a later seek's answer rules
        }
        feed.refresh()
    }

    private fun failed(e: ApiError): Nothing? {
        if (!connection.noteRefusal(e)) viewer.note(e.message)
        return null
    }
}
