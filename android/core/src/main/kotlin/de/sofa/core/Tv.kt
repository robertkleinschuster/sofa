package de.sofa.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class TvPlayback {
    @SerialName("playing") PLAYING, @SerialName("paused") PAUSED, @SerialName("buffering") BUFFERING,
    @SerialName("ended") ENDED, @SerialName("failed") FAILED, UNKNOWN;

    /** Playing, or about to. */
    val active get() = this == PLAYING || this == BUFFERING
}

@Serializable
data class TvState(
    val item: Item, val state: TvPlayback = TvPlayback.UNKNOWN, val position: Double = 0.0, val duration: Double = 0.0,
    val live: Boolean = false,
) {
    val seekable get() = !live && duration > 0

    /** Something this device can take over. */
    val playableHere get() = item.d != null && !item.drm && state != TvPlayback.FAILED
}

@Serializable
data class Status(val gen: String, val tv: TvState? = null, val downloads: List<Item> = emptyList())

@Serializable
data class TvAnswer(val tv: TvState? = null, val already: Boolean = false)

enum class TvAction(val wire: String) { PLAY("play"), PAUSE("pause"), STOP("stop") }

/** The TV remote's buttons, as the API names them. */
enum class RemoteKey(val wire: String) {
    UP("up"), DOWN("down"), LEFT("left"), RIGHT("right"), SELECT("select"), SELECT_HOLD("selecthold"),
    MENU("menu"), MENU_HOLD("menuhold"), PLAY("play"), VOLUME_UP("volumeup"), VOLUME_DOWN("volumedown"),
}

/**
 * The TV's position between two status answers: what the answer said, counted on in real time while the TV
 * plays (docs/api.md "The TV"). [at] is a monotonic time in seconds.
 */
data class TvClock(val state: TvState, val at: Double) {
    val running get() = state.state == TvPlayback.PLAYING && !state.live

    fun positionAt(now: Double): Double {
        if (state.live) return 0.0
        val p = state.position.coerceAtLeast(0.0) + if (running) (now - at).coerceAtLeast(0.0) else 0.0
        return if (state.duration > 0) p.coerceAtMost(state.duration) else p
    }

    fun movedTo(position: Double, now: Double) = TvClock(state.copy(position = position), now)
}
