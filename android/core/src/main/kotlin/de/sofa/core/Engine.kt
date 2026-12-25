package de.sofa.core

/** What an engine plays: a stream of Sofa's, or a video kept on this device. */
data class Source(val url: String, val hls: Boolean, val live: Boolean = false, val kept: Boolean = false)

enum class EnginePhase { EMPTY, LOADING, PLAYING, PAUSED, BUFFERING, ENDED }

/** The device's media player as [Playback] uses it (the app: ExoPlayer). Main thread only, seconds. */
interface Engine {
    interface Listener {
        /** The phase or the duration changed. */
        fun engineChanged()

        /** The player gave up; [words] are its own, for Sofa's log. */
        fun engineFailed(words: String)
    }

    var listener: Listener?
    val phase: EnginePhase

    /** A seek's target from the moment it is asked. */
    val position: Double

    /** 0: not known. */
    val duration: Double

    /** Opens [source] at [at] (null: where it starts by itself, a live programme's now). */
    fun open(source: Source, item: Item, at: Double?, play: Boolean)
    fun play()
    fun pause()
    fun seek(position: Double)

    /** A look at [position] while the viewer drags: the nearest picture is enough. */
    fun look(position: Double)
    fun clear()
}
