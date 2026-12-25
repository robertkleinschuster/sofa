package de.sofa.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * The videos on this device (docs/ios.md "Downloads"). A copy always comes from the TV's: an item the TV
 * doesn't have is downloaded there first (at its own pace, no extra traffic at the sources), then its stream
 * is fetched whole. Main thread only.
 */
class KeptVideos(
    private val connection: Connection, private val fetcher: Fetcher, private val store: KeptStore,
    private val formats: List<String>, private val positions: PositionStore, private val scope: CoroutineScope,
) : Fetcher.Listener {
    private val _videos = MutableStateFlow(KeptVideo.read(store.text))

    /** Newest first. */
    val videos: StateFlow<List<KeptVideo>> = _videos.asStateFlow()
    private val asking = mutableSetOf<String>()

    init { fetcher.listener = this }

    fun of(item: Item) = item.id?.let(::find)

    /** Starts a copy, or a failed one again. */
    fun add(item: Item) {
        val key = item.id ?: return
        val host = connection.state.value.host ?: return
        val old = find(key)
        if (item.d == null || (old != null && old.state != KeptState.FAILED)) return
        if (old != null) fetcher.remove(key)   // what is left of the failed one
        val fresh = KeptVideo(key, item, host.toString())
        save(if (old == null) listOf(fresh) + videos.value else videos.value.map { if (it.key == key) fresh else it })
        scope.launch { askTv(key) }
    }

    fun remove(key: String) {
        val video = find(key) ?: return
        fetcher.remove(key)
        positions.keep(key, null)
        save(videos.value.filter { it.key != key })
        endStream(video)
    }

    /** While the app is in front: asks the TV for the copies that are waited for. */
    suspend fun follow() {
        while (true) {
            for (v in videos.value) if (v.state == KeptState.ON_TV) askTv(v.key)
            delay(TV_CHECK_MS)
        }
    }

    /** The client of the Sofa it comes from, while that one is in use: another answers for other items. */
    private fun apiFor(v: KeptVideo) = connection.usableApi?.takeIf { connection.state.value.host?.toString() == v.host }

    private suspend fun askTv(key: String) {
        val video = find(key)?.takeIf { it.state == KeptState.ON_TV } ?: return
        val api = apiFor(video) ?: return
        if (!asking.add(key)) return
        try {
            val now = try { api.state(video.item).item } catch (e: ApiError) { connection.noteRefusal(e); return }   // the next check asks again
            if (!waiting(video) || now == null) return
            when (now.dl?.state ?: DownloadState.NONE) {
                DownloadState.DONE -> fetch(video, api)
                DownloadState.FAILED -> fail(key, now.dl?.failure ?: "Der Fernseher konnte das Video nicht laden.")
                DownloadState.NONE -> try { api.state(video.item, Mark(Mark.Field.DOWNLOAD, true)) } catch (e: ApiError) {
                    if (e is ApiError.Refused && !connection.noteRefusal(e) && waiting(video)) fail(key, e.message)
                }
                DownloadState.QUEUED, DownloadState.RUNNING -> Unit
            }
        } finally { asking -= key }
    }

    private suspend fun fetch(video: KeptVideo, api: Api) {
        val stream = try { api.play(video.item, formats) } catch (e: ApiError) {
            if (e is ApiError.Refused && !connection.noteRefusal(e) && !e.hasCode(ApiError.NOT_READY) && waiting(video)) fail(video.key, e.message)
            return
        }
        val url = api.link(stream.url)
        if (!waiting(video) || stream.live || url == null) {
            end(api, stream.stream)
            if (waiting(video)) fail(video.key, "Dieses Video lässt sich nicht herunterladen.")
            return
        }
        val hls = stream.kind == StreamKind.HLS
        change(video.key) { it.copy(state = KeptState.LOADING, stream = stream.stream, url = url, hls = hls, progress = 0.0) }
        fetcher.fetch(video.key, Source(url, hls))
    }

    private fun waiting(video: KeptVideo) = find(video.key)?.let { it.state == KeptState.ON_TV && it.host == video.host } == true

    // --- the fetcher ---

    override fun fetching(key: String, progress: Double) {
        _videos.value = videos.value.map { if (it.key == key && it.state == KeptState.LOADING) it.copy(progress = progress) else it }
    }

    override fun fetched(key: String, bytes: Long) {
        val video = find(key)?.takeIf { it.state == KeptState.LOADING } ?: return
        change(key) { it.copy(state = KeptState.DONE, progress = 1.0, bytes = bytes, stream = null) }
        endStream(video)
    }

    override fun fetchFailed(key: String) {
        if (find(key)?.state == KeptState.LOADING) fail(key, "Der Download ist abgebrochen – zum Wiederholen tippen.")
    }

    override fun fetchesKnown(keys: Set<String>) {
        for (v in videos.value) if (v.state == KeptState.LOADING && v.key !in keys) fetchFailed(v.key)
    }

    // --- the list ---

    private fun find(key: String) = videos.value.firstOrNull { it.key == key }

    private fun fail(key: String, why: String) {
        val video = find(key) ?: return
        change(key) { it.copy(state = KeptState.FAILED, failure = why, stream = null) }
        endStream(video)
    }

    private fun endStream(v: KeptVideo) {
        val api = apiFor(v) ?: return   // another Sofa in use: there it ends by itself
        v.stream?.let { end(api, it) }
    }

    private fun end(api: Api, stream: String) {
        scope.launch { try { api.report(stream, ReportState.CLOSED) } catch (_: ApiError) { } }   // it ends by itself, too
    }

    private fun change(key: String, how: (KeptVideo) -> KeptVideo) = save(videos.value.map { if (it.key == key) how(it) else it })

    private fun save(list: List<KeptVideo>) {
        _videos.value = list
        store.text = KeptVideo.write(list)
    }

    private companion object { const val TV_CHECK_MS = 15_000L }
}
