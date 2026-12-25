package de.sofa.core

import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class StreamKind { @SerialName("hls") HLS, @SerialName("file") FILE }

/** The answer of `POST /play`. */
@Serializable
data class Stream(
    val stream: String, val kind: StreamKind, val url: String, val start: Double = 0.0, val duration: Double = 0.0,
    val live: Boolean = false, val title: String = "", val endCards: List<EndCard> = emptyList(),
)

/** What the player reports to `POST /stream/{stream}`. */
enum class ReportState(val wire: String) {
    PLAYING("playing"), PAUSED("paused"), BUFFERING("buffering"), ENDED("ended"), CLOSED("closed"), FAILED("failed")
}

@Serializable
enum class EndCardKind {
    @SerialName("video") VIDEO, @SerialName("playlist") PLAYLIST, @SerialName("channel") CHANNEL, @SerialName("follow") FOLLOW, UNKNOWN
}

/** One element of the creator's end screen (docs/api.md "End cards"). */
@Serializable
data class EndCard(
    val kind: EndCardKind = EndCardKind.UNKNOWN, val item: Item, val title: String? = null, val img: String? = null,
    val left: Double, val top: Double, val width: Double, val aspectRatio: Double, val start: Double = 0.0, val end: Double? = null,
) {
    val name get() = title ?: item.title.orEmpty()
    val picture get() = img ?: item.img
    val round get() = kind == EndCardKind.CHANNEL || kind == EndCardKind.FOLLOW
    val usable get() = kind != EndCardKind.UNKNOWN && width > 0 && aspectRatio > 0

    fun shownAt(position: Double) = position >= start && (end == null || position < end)

    /** Its place over the picture; a round one is a circle of its width. */
    fun boxIn(picture: Box): Box {
        val w = (width * picture.width).roundToInt()
        return Box(picture.x + (left * picture.width).roundToInt(), picture.y + (top * picture.height).roundToInt(),
            w, if (round) w else (w / aspectRatio).roundToInt())
    }
}

/** A rectangle in pixels. */
data class Box(val x: Int, val y: Int, val width: Int, val height: Int) {
    companion object {
        /** Where a picture of [aspect] (width over height; 0: not known, 16:9) lies fitted into an area. */
        fun fit(aspect: Float, width: Int, height: Int): Box {
            val a = if (aspect > 0) aspect else 16f / 9
            val w = min(width.toFloat(), height * a).roundToInt()
            val h = min(height.toFloat(), width / a).roundToInt()
            return Box((width - w) / 2, (height - h) / 2, w, h)
        }
    }
}
