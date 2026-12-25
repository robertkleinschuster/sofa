package de.sofa.core

import kotlin.test.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

class TvLinkTest {
    private val sofa = FakeSofa()
    private val viewer = FakeViewer()
    private var uptime = 100.0
    private fun tv(position: Int, state: String = "playing") =
        """{"item":{"kind":"video","id":"x:1","title":"Film","d":{"id":"x:1"}},"state":"$state","position":$position,"duration":100,"live":false}"""
    private fun status(gen: String, tv: String) = """{"gen":"$gen","tv":$tv,"downloads":[]}"""

    private class Parts(val feed: StatusFeed, val tv: TvLink)
    private fun parts(scope: CoroutineScope) =
        StatusFeed(sofa.connection, scope) { uptime }.let { Parts(it, TvLink(sofa.connection, it, viewer) { uptime }) }

    @AfterTest fun close() = sofa.close()

    @Test fun askedOnlyWhileSomeoneLooks() = onMain { work ->
        sofa.answers["status"] = { Thread.sleep(20); ok(status("1", tv(10))) }
        val p = parts(work)
        delay(100)
        assertTrue(sofa.requests.isEmpty())
        assertEquals(10.0, p.feed.now.first { it.known }.tv?.positionAt(uptime))
        delay(60)
        val asked = sofa.requests.size
        delay(150)
        assertEquals(asked, sofa.requests.size)
        assertEquals("Film", p.feed.now.value.tv?.state?.item?.title)   // the last word stays
    }

    @Test fun aSeekShowsItsTargetWhateverTheStatusSays() = onMain { work ->
        sofa.answers["status"] = { Thread.sleep(10); uptime += 0.001; ok(status("1", tv(10))) }
        sofa.answers["tv/control"] = { Thread.sleep(200); ok("""{"tv":${tv(60, "paused")}}""") }
        val p = parts(work)
        var shown: TvClock? = null
        work.launch { p.tv.clock.collect { shown = it } }
        until { shown != null }
        val seek = launch { p.tv.seekTo(60.0, shown!!) }
        delay(100)   // several status answers with the old position meanwhile
        assertEquals(60.0, shown!!.state.position)
        seek.join()
        assertEquals("""{"action":"seek","position":60.0}""", sofa.sent("tv/control").single())
    }

    @Test fun aRefusedSeekGoesBack() = onMain { work ->
        sofa.answers["status"] = { Thread.sleep(10); ok(status("1", tv(10))) }
        sofa.answers["tv/control"] = { refuse(409, "not_seekable") }
        val p = parts(work)
        var shown: TvClock? = null
        work.launch { p.tv.clock.collect { shown = it } }
        until { shown != null }
        p.tv.seekTo(60.0, shown!!)
        until { shown?.state?.position == 10.0 }
        assertEquals(listOf("Nein."), viewer.heard)
    }

    @Test fun anotherVideoIsReplacedOnlyAfterAYes() = onMain { work ->
        sofa.answers["tv/play"] = { body ->
            if ("replace" in body) ok("""{"tv":${tv(0)}}""")
            else mockwebserver3.MockResponse(409, body = """{"code":"tv_busy","error":"Besetzt.","busy":{"title":"ZIB"}}""")
        }
        val p = parts(work)
        viewer.answer = false
        assertFalse(p.tv.play(VIDEO))
        assertEquals("Am Fernseher läuft gerade „ZIB“.", viewer.heard.single())
        viewer.answer = true
        assertTrue(p.tv.play(VIDEO, at = 12.0))
        assertEquals("""{"item":{"id":"x:1"},"at":12.0,"replace":true}""", sofa.sent("tv/play").last())
    }

    // --- continuity ---

    private inner class Both(scope: CoroutineScope) {
        val engine = FakeEngine()
        val parts = parts(scope)
        val playback = Playback(engine, sofa.connection, listOf("avc1", "mp4a"), Positions(), scope)
        val continuity = Continuity(playback, parts.tv, viewer) { uptime }
    }

    @Test fun toTheTvWithItsPosition() = onMain { work ->
        sofa.answers["play"] = { ok(STREAM) }
        sofa.answers["tv/play"] = { ok("""{"tv":${tv(47)}}""") }
        val b = Both(work)
        b.playback.play(VIDEO)
        until { b.engine.opened == 1 }
        b.engine.become(EnginePhase.PLAYING)
        b.engine.position = 47.0
        assertTrue(b.continuity.toTv())
        assertEquals("""{"item":{"id":"x:1"},"at":47.0}""", sofa.sent("tv/play").single())
        assertEquals(PlaybackState.PAUSED, b.playback.now.value.state)
        until { sofa.sent("stream/s1").any { "closed" in it } }
    }

    @Test fun keptAsItWasWhenTheTvRefuses() = onMain { work ->
        sofa.answers["play"] = { ok(STREAM) }
        sofa.answers["tv/play"] = { refuse(503, "not_ready") }
        val b = Both(work)
        b.playback.play(VIDEO)
        until { b.engine.opened == 1 }
        b.engine.become(EnginePhase.PLAYING)
        assertFalse(b.continuity.toTv())
        assertEquals(PlaybackState.PLAYING, b.playback.now.value.state)
    }

    @Test fun theTvStopsOnceThePhonePlays() = onMain { work ->
        sofa.answers["play"] = { ok(STREAM) }
        sofa.answers["tv/control"] = { ok("""{"tv":null}""") }
        val b = Both(work)
        val clock = TvClock(TvState(VIDEO, TvPlayback.PLAYING, 30.0, 100.0), at = 95.0)
        val move = launch { b.continuity.toPhone(clock) }
        until { b.engine.opened == 1 }
        assertEquals(35.0, b.engine.position)   // counted on
        delay(50)
        assertTrue(sofa.sent("tv/control").isEmpty())
        b.engine.become(EnginePhase.PLAYING)
        move.join()
        assertEquals("""{"action":"stop"}""", sofa.sent("tv/control").single())
    }

    @Test fun aPhoneThatFailsLeavesTheTvRunning() = onMain { work ->
        sofa.answers["play"] = { refuse(415, "not_playable") }
        val b = Both(work)
        b.continuity.toPhone(TvClock(TvState(VIDEO, TvPlayback.PLAYING, 30.0, 100.0), at = 95.0))
        assertTrue(sofa.sent("tv/control").isEmpty())
        assertTrue("der Fernseher spielt weiter" in viewer.heard.single())
    }
}
