package de.sofa.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

enum class PlaybackState { NONE, LOADING, PLAYING, PAUSED, BUFFERING, ENDED, FAILED }

/** What this device plays, as the player, the bar above the tabs and the notification show it. */
data class PlaybackNow(
    val item: Item? = null, val state: PlaybackState = PlaybackState.NONE,
    /** Why it failed (German). */
    val failure: String? = null,
    /** A video kept on this device. */
    val kept: Boolean = false,
    val live: Boolean = false,
    /** Seconds; 0: not known (yet), live. */
    val duration: Double = 0.0,
    val endCards: List<EndCard> = emptyList(),
    /** Playing, or on its way to. */
    val wantsToPlay: Boolean = false,
    /** Counts the items opened: tells two playbacks of the same item apart. */
    val session: Int = 0,
    /** Counts the jumps of the position (a seek, a new start). */
    val jumps: Int = 0,
)

/** Where a video kept on this device was left. */
interface PositionStore {
    fun position(key: String): Double
    fun keep(key: String, position: Double?)
}

/**
 * The one playback on this device (docs/ios.md "Playing"): an item streamed from Sofa (`POST /play` with the
 * device's formats, reported to `POST /stream/<id>`), or a video kept on the device. Main thread only.
 */
class Playback(
    private val engine: Engine, private val connection: Connection, private val formats: List<String>,
    private val positions: PositionStore, private val scope: CoroutineScope,
    private val reportMs: Long = REPORT_MS,
) : Engine.Listener {
    private val _now = MutableStateFlow(PlaybackNow())
    val now: StateFlow<PlaybackNow> = _now.asStateFlow()

    private val _opened = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    /** The viewer chose something to play: show the player. */
    val opened: SharedFlow<Unit> = _opened.asSharedFlow()

    private var item: Item? = null
    private var kept: Source? = null
    private var api: Api? = null              // the Sofa this item plays from: its streams, reports, replays
    private var stream: StreamReports? = null // null: none open (kept, loading, handed over)
    private var endCards = emptyList<EndCard>()
    private var streamDuration = 0.0
    private var loading: Any? = null          // the latest POST /play on its way
    private var failure: String? = null
    private var opensPaused = false           // paused before it could play
    private var played = false                // this stream has played: a later failure replays it
    private var seeking = false               // waits for media because of a seek: no stall
    private var replaying = false             // a failed stream opened again: a failure now is shown
    private var resumeAt: Double? = null      // where a fresh stream starts (a hand-over, a replay)
    private var engineFilled = false
    private var session = 0
    private var jumps = 0

    init {
        engine.listener = this
        scope.launch {
            while (true) {
                delay(reportMs)
                if (engine.phase == EnginePhase.PLAYING) { stream?.repeat(position, duration); remember() }
            }
        }
        // a playback belongs to its Sofa: another one, or none usable, ends it
        scope.launch { connection.state.collect { s -> if (api != null && (!s.usable || s.api !== api)) close() } }
    }

    val position: Double get() = resumeAt?.takeIf { stream == null || !engineFilled } ?: if (engineFilled) engine.position else 0.0

    /** False while the first `POST /play` is on its way: where it will start only Sofa knows. */
    val positionKnown get() = resumeAt != null || engineFilled

    private val live get() = item?.kind == ItemKind.LIVE
    private val duration: Double get() =
        if (live) 0.0 else engine.duration.takeIf { engineFilled && it > 0 } ?: streamDuration.takeIf { it > 0 } ?: item?.duration ?: 0.0

    // --- starting ---

    /** On from Sofa's stored position, or from the start. */
    fun play(item: Item, fromStart: Boolean = false) = begin(item) { load(if (fromStart) 0.0 else null) }

    /** A playback continued from elsewhere. */
    fun playAt(item: Item, position: Double?) = begin(item) { load(position) }

    fun playKept(item: Item, source: Source) = begin(item, source) { openKept(positions.position(item.id.orEmpty())) }

    private fun begin(item: Item, source: Source? = null, open: () -> Unit) {
        finish()
        session++
        this.item = item
        kept = source
        api = if (source == null) connection.usableApi else null
        failure = null
        opensPaused = false; played = false; replaying = false; seeking = false
        open()
        _opened.tryEmit(Unit)
    }

    private fun load(at: Double?) {
        val api = api ?: return fail("Keine Verbindung zu Sofa.")
        val item = item ?: return
        stream = null
        endCards = emptyList()
        resumeAt = at.takeIf { !live }
        val mine = Any()
        loading = mine
        scope.launch {
            val answer = try { api.play(item, formats) } catch (e: ApiError) {
                if (loading !== mine) return@launch
                loading = null
                if (!connection.noteRefusal(e)) fail(e.message)
                return@launch
            }
            // closed, handed over or another item since: not wanted
            if (loading !== mine) return@launch StreamReports(api, answer.stream, scope) {}.close(null, 0.0)
            loading = null
            streamDuration = answer.duration
            endCards = answer.endCards.filter { it.usable }
            stream = StreamReports(api, answer.stream, scope) { streamGone(it) }
            played = false
            val url = api.link(answer.url) ?: return@launch fail("Sofa hat keinen Stream geschickt.")
            open(Source(url, answer.kind == StreamKind.HLS, answer.live), if (answer.live) null else resumeAt ?: answer.start)
        }
        update()
    }

    private fun openKept(at: Double) { kept?.let { open(it, at) } }

    private fun open(source: Source, at: Double?) {
        val item = item ?: return
        engineFilled = true
        resumeAt = null
        jumps++
        engine.open(source, item, at?.let { if (it > 1) it else 0.0 }, play = !opensPaused)
        update()
    }

    // --- transport ---

    /** Plays; after the end from the start, after a failure, a hand-over or a lost stream again. */
    fun resume() {
        if (item == null) return
        opensPaused = false
        if (loading != null) return update()
        if (failure != null || (kept == null && stream == null)) {
            val at = position
            val known = positionKnown
            failure = null
            endStream()   // a failed one is of no more use
            if (kept != null) openKept(at) else load(at.takeIf { known })
            return
        }
        if (engine.phase == EnginePhase.ENDED) { jumps++; seeking = true; engine.seek(0.0) }
        engine.play()
        update()
    }

    fun pause() {
        if (loading != null) opensPaused = true
        engine.pause()
        remember()
        update()
    }

    fun toggle() = if (now.value.wantsToPlay) pause() else resume()

    fun seekTo(position: Double) {
        if (item == null || live || !positionKnown) return
        val to = Timeline.seekTarget(position, duration)
        jumps++
        if (stream == null && kept == null) resumeAt = to   // no stream to seek in: playing again starts there
        else { seeking = true; engine.seek(to) }
        update()
    }

    fun skip(seconds: Double) = seekTo(position + seconds)

    /** While the viewer drags: a kept video shows the spot; of a stream every look would fetch a segment. */
    fun look(position: Double) { if (kept != null && engineFilled) engine.look(position) }

    /** The TV took it: paused, its stream ended; playing again here opens a fresh one where it was. */
    fun handOver() {
        if (item == null) return
        resumeAt = position.takeIf { positionKnown }
        loading = null
        opensPaused = false
        engine.pause()
        endStream()
        update()
    }

    /** The viewer is done. */
    fun close() {
        finish()
        item = null; kept = null; api = null; failure = null
        update()
    }

    private fun finish() {
        remember()
        loading = null
        endStream()
        resumeAt = null
        streamDuration = 0.0
        engineFilled = false
        engine.clear()
    }

    private fun endStream() {
        stream?.close(position.takeIf { positionKnown }, duration)
        stream = null
        endCards = emptyList()
    }

    /** A kept video's position stays on this device; near its end it starts over next time. */
    fun remember() {
        val key = item?.id
        if (kept == null || key == null || !engineFilled) return
        val at = engine.position
        val nearEnd = duration > 0 && at > duration - 30
        if (nearEnd) positions.keep(key, null) else if (at > 1) positions.keep(key, at)
    }

    // --- failures ---

    override fun engineFailed(words: String) {
        if (item == null || loading != null || failure != null) return
        if (kept != null) return fail("Dieses Video lässt sich nicht mehr abspielen. Lade es erneut herunter.")
        val s = stream ?: return   // handed over: its stream is gone on purpose
        s.report(ReportState.FAILED, position, duration, words)
        if (played && !replaying) replay() else fail("Dieses Video lässt sich auf diesem Gerät nicht abspielen.")
    }

    /** Sofa no longer has the stream (a long pause ends it): again where it was, while the viewer plays. */
    private fun streamGone(which: StreamReports) {
        if (which === stream && loading == null && failure == null && now.value.wantsToPlay && !replaying) replay()
    }

    private fun replay() {
        val at = position
        replaying = true
        endStream()
        load(at)
    }

    private fun fail(why: String) {
        resumeAt = position.takeIf { positionKnown }
        failure = why
        replaying = false
        engine.pause()
        update()
    }

    // --- state ---

    override fun engineChanged() = update()

    private fun derive(): PlaybackState = when {
        item == null -> PlaybackState.NONE
        failure != null -> PlaybackState.FAILED
        loading != null -> if (opensPaused) PlaybackState.PAUSED else PlaybackState.LOADING
        kept == null && stream == null -> PlaybackState.PAUSED   // handed over: here when the viewer wants it again
        else -> when (engine.phase) {
            EnginePhase.PLAYING -> PlaybackState.PLAYING
            EnginePhase.PAUSED -> PlaybackState.PAUSED
            EnginePhase.BUFFERING -> if (played && !seeking) PlaybackState.BUFFERING else PlaybackState.LOADING
            EnginePhase.ENDED -> PlaybackState.ENDED
            EnginePhase.LOADING, EnginePhase.EMPTY -> PlaybackState.LOADING
        }
    }

    private fun update() {
        val state = derive()
        if (state == PlaybackState.PLAYING) { played = true; replaying = false }
        if (state != PlaybackState.LOADING) seeking = false
        val wants = state == PlaybackState.PLAYING || state == PlaybackState.BUFFERING || state == PlaybackState.LOADING
        val before = _now.value
        _now.value = PlaybackNow(item, state, failure, kept != null, live, duration, endCards, wants, session, jumps)
        if (before.state == state && before.session == session) return
        if (state == PlaybackState.ENDED) remember()
        val report = when (state) {
            PlaybackState.PLAYING -> ReportState.PLAYING
            PlaybackState.PAUSED -> ReportState.PAUSED
            PlaybackState.BUFFERING -> ReportState.BUFFERING
            PlaybackState.ENDED -> ReportState.ENDED
            else -> return
        }
        stream?.report(report, position, duration)
    }

    private companion object { const val REPORT_MS = 10_000L }
}
