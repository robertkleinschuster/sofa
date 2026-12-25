package de.sofa.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer

@Serializable
enum class KeptState {
    /** Waiting for the TV's copy. */
    @SerialName("tv") ON_TV,

    /** Being fetched to this device. */
    @SerialName("loading") LOADING, @SerialName("done") DONE, @SerialName("failed") FAILED
}

/** A video kept on this device to watch without Sofa. */
@Serializable
data class KeptVideo(
    /** The item's id. */
    val key: String, val item: Item,
    /** The Sofa it comes from: only that one is asked. */
    val host: String,
    val state: KeptState = KeptState.ON_TV, val failure: String? = null,
    /** The stream fetched, closed once it is here; [url] and [hls] stay: the copy is found by them. */
    val stream: String? = null, val url: String? = null, val hls: Boolean = false,
    val progress: Double = 0.0, val bytes: Long = 0,
) {
    val source get() = url?.takeIf { state == KeptState.DONE }?.let { Source(it, hls, kept = true) }

    companion object {
        private val LIST = ListSerializer(serializer())

        fun read(text: String?): List<KeptVideo> =
            try { SofaJson.decodeFromString(LIST, text ?: "[]") } catch (_: IllegalArgumentException) { emptyList() }

        fun write(list: List<KeptVideo>) = SofaJson.encodeToString(LIST, list)
    }
}

/** Where the list is kept between launches. */
interface KeptStore { var text: String? }

/** Fetches a whole stream into the app's storage, also in the background. */
interface Fetcher {
    interface Listener {
        fun fetching(key: String, progress: Double)
        fun fetched(key: String, bytes: Long)
        fun fetchFailed(key: String)

        /** What is on its way or here after a launch; anything else the list says is loading got lost. */
        fun fetchesKnown(keys: Set<String>)
    }

    var listener: Listener?
    fun fetch(key: String, source: Source)
    fun remove(key: String)
}
