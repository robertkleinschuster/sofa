package de.sofa.core

import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull

/** One playback moving between this device and the TV with its position (docs/ios.md "Continuity"). */
class Continuity(private val playback: Playback, private val tv: TvLink, private val viewer: Viewer, private val uptime: () -> Double) {
    /** "Auf dem Fernseher fortsetzen": true once the TV has it; kept as it was when the TV's video stays. */
    suspend fun toTv(): Boolean {
        val here = playback.now.value
        val item = here.item?.takeIf { it.d != null } ?: return false
        // not known while the first stream is on its way: the TV resumes at Sofa's stored position, as this device would
        val at = playback.position.takeIf { !here.live && playback.positionKnown }
        playback.pause()   // no sound from both while the TV starts
        val sent = tv.play(item, at)
        if (playback.now.value.session == here.session) { if (sent) playback.handOver() else if (here.wantsToPlay) playback.resume() }
        return sent
    }

    /**
     * "Auf dem Handy fortsetzen": plays the TV's video from where it is. The TV stops only once this device
     * plays - one that can't leaves the TV running, and the viewer hears why.
     */
    suspend fun toPhone(clock: TvClock) {
        val tvState = clock.state
        if (!tvState.playableHere) return
        val at = if (tvState.state == TvPlayback.ENDED) 0.0 else clock.positionAt(uptime())
        playback.playAt(tvState.item, at.takeIf { !tvState.live })
        val session = playback.now.value.session
        val outcome = withTimeoutOrNull(START_MS) {
            playback.now.first { it.session != session || it.item == null || it.state == PlaybackState.PLAYING || it.state == PlaybackState.FAILED }
        }
        when {
            outcome == null -> {
                if (playback.now.value.session == session) playback.close()   // never both later on
                viewer.tell("Das Handy hat das Video nicht rechtzeitig gestartet – der Fernseher spielt weiter.")
            }
            outcome.session != session || outcome.item == null -> Unit   // closed here, or another video: the TV stays as it is
            outcome.state == PlaybackState.PLAYING -> tv.control(TvAction.STOP)
            else -> viewer.tell("Auf dem Handy ließ sich das Video nicht starten – der Fernseher spielt weiter.")
        }
    }

    private companion object {
        /** `/play`, then the first segments of a converted stream (one may take 60 s, docs/api.md "Access"). */
        const val START_MS = 90_000L
    }
}
