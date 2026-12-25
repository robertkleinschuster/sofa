package de.sofa.core

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.ceil
import kotlin.math.floor

/** A playback's times as the viewer reads them, on the phone's player and the TV's remote alike. */
object Timeline {
    /** A seek stops this short of the end (as the TV's): the end itself would end the video. */
    const val END_MARGIN = 2.0
    const val SKIP = 10.0
    private val HOUR = DateTimeFormatter.ofPattern("HH:mm")

    /** 5:07, 1:02:05 */
    fun clock(seconds: Double): String {
        val s = if (seconds.isFinite()) seconds.toLong().coerceAtLeast(0) else 0
        return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60)
    }

    /** "−4:05": whole seconds, so that elapsed and remaining always add up to the duration. */
    fun remaining(position: Double, duration: Double) =
        "−" + clock(ceil(duration.coerceAtLeast(0.0) - floor(position.coerceAtLeast(0.0))))

    fun endsAt(remaining: Double, now: Instant, zone: ZoneId) = "Endet um " + hour(now.plusSeconds(remaining.coerceAtLeast(0.0).toLong()), zone)

    fun hour(at: Instant, zone: ZoneId): String = HOUR.format(at.atZone(zone))

    /** Kept inside the video; without a known duration only not before its start. */
    fun seekTarget(to: Double, duration: Double): Double {
        val t = if (to.isFinite()) to.coerceAtLeast(0.0) else 0.0
        return if (duration > 0) t.coerceAtMost((duration - END_MARGIN).coerceAtLeast(0.0)) else t
    }
}
