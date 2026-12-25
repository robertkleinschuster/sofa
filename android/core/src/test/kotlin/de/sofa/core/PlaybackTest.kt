package de.sofa.core

import kotlin.test.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay

class PlaybackTest {
    private val sofa = FakeSofa().apply { answers["play"] = { ok(STREAM) } }
    private val engine = FakeEngine()
    private val positions = Positions()
    private fun playback(scope: CoroutineScope, tick: Long = 10_000) = Playback(engine, sofa.connection, listOf("av01", "avc1", "mp4a"), positions, scope, tick)
    private val Playback.state get() = now.value.state

    @AfterTest fun close() = sofa.close()

    @Test fun resumesWhereSofaSaysAndReports() = onMain { work ->
        val p = playback(work)
        p.play(VIDEO)
        assertEquals(PlaybackState.LOADING, p.state)
        assertFalse(p.positionKnown)
        until { engine.opened == 1 }
        assertEquals(40.0, engine.position)
        assertTrue(engine.source!!.hls && engine.source!!.url.endsWith("/m/s1/index.m3u8"))
        assertEquals("""{"item":{"id":"x:1"},"formats":["av01","avc1","mp4a"]}""", sofa.sent("play").single())
        engine.become(EnginePhase.PLAYING)
        p.pause()
        p.close()
        until { sofa.sent("stream/s1").size == 3 }
        assertEquals(listOf("playing", "paused", "closed"), sofa.sent("stream/s1").map { it.substringAfter("state\":\"").substringBefore('"') })
        assertEquals(PlaybackState.NONE, p.state)
    }

    @Test fun fromStartOrFromAGivenPosition() = onMain { work ->
        val p = playback(work)
        p.play(VIDEO, fromStart = true)
        until { engine.opened == 1 }
        assertEquals(0.0, engine.position)
        p.playAt(VIDEO, 70.0)
        assertEquals(70.0, p.position)
        until { engine.opened == 2 }
        assertEquals(70.0, engine.position)
    }

    @Test fun pausedBeforeItCouldPlayOpensPaused() = onMain { work ->
        val p = playback(work)
        p.play(VIDEO)
        p.pause()
        assertEquals(PlaybackState.PAUSED, p.state)
        until { engine.opened == 1 }
        assertEquals(EnginePhase.PAUSED, engine.phase)
        p.toggle()
        assertEquals(PlaybackState.PLAYING, p.state)
    }

    @Test fun aLostStreamIsPlayedAgainOnceWhereItWas() = onMain { work ->
        val p = playback(work)
        p.play(VIDEO)
        until { engine.opened == 1 }
        engine.become(EnginePhase.PLAYING)
        engine.position = 55.0
        engine.fail()
        until { engine.opened == 2 }
        assertEquals(55.0, engine.position)
        assertNull(p.now.value.failure)
        engine.fail()   // before it played again: shown
        assertEquals(PlaybackState.FAILED, p.state)
        p.resume()
        until { engine.opened == 3 }
        assertEquals(55.0, engine.position)
    }

    @Test fun aGoneStreamToldByAReportIsPlayedAgain() = onMain { work ->
        sofa.answers["stream"] = { refuse(404, "stream_gone") }
        val p = playback(work)
        p.play(VIDEO)
        until { engine.opened == 1 }
        engine.position = 61.0
        engine.become(EnginePhase.PLAYING)
        until { engine.opened == 2 }
        assertEquals(61.0, engine.position)
    }

    @Test fun aRefusalIsShownInSofasWords() = onMain { work ->
        sofa.answers["play"] = { refuse(415, "not_playable") }
        val p = playback(work)
        p.play(VIDEO)
        until { p.state == PlaybackState.FAILED }
        assertEquals("Nein.", p.now.value.failure)
        assertEquals(0, engine.opened)
    }

    @Test fun anAnswerNoLongerWantedIsClosed() = onMain { work ->
        val p = playback(work)
        p.play(VIDEO)
        p.close()
        until { sofa.sent("stream/s1").isNotEmpty() }
        assertEquals("""{"state":"closed"}""", sofa.sent("stream/s1").single())   // no position: Sofa's stays
        assertEquals(0, engine.opened)
    }

    @Test fun handedOverItStaysPausedAndStartsAgainThere() = onMain { work ->
        val p = playback(work)
        p.play(VIDEO)
        until { engine.opened == 1 }
        engine.become(EnginePhase.PLAYING)
        engine.position = 50.0
        p.handOver()
        engine.fail()   // its stream is gone on purpose
        assertEquals(PlaybackState.PAUSED, p.state)
        p.seekTo(20.0)
        assertEquals(20.0, p.position)
        p.resume()
        until { engine.opened == 2 }
        assertEquals(20.0, engine.position)
    }

    @Test fun aKeptVideoNeedsNoSofaAndRemembersWhereItWas() = onMain { work ->
        val p = playback(work)
        val source = Source("https://a.t.ts.net/m/s1/index.m3u8", hls = true, kept = true)
        engine.duration = 100.0
        p.playKept(VIDEO, source)
        engine.become(EnginePhase.PLAYING)
        engine.position = 33.0
        p.close()
        assertEquals(33.0, positions.kept["x:1"])
        p.playKept(VIDEO, source)
        assertEquals(33.0, engine.position)
        engine.position = 90.0
        p.close()
        assertTrue(positions.kept.isEmpty())   // near the end: from the start next time
        delay(50)
        assertTrue(sofa.requests.isEmpty())
    }

    @Test fun aKeptVideosPositionIsStoredWhileItPlays() = onMain { work ->   // the system may end the app at any time
        val p = playback(work, tick = 20)
        engine.duration = 100.0
        p.playKept(VIDEO, Source("https://a.t.ts.net/m/s1/index.m3u8", hls = true, kept = true))
        engine.become(EnginePhase.PLAYING)
        engine.position = 33.0
        until { positions.kept["x:1"] == 33.0 }
    }

    @Test fun seeksStayInsideTheVideo() = onMain { work ->
        val p = playback(work)
        p.play(VIDEO)
        until { engine.opened == 1 }
        engine.become(EnginePhase.PLAYING)
        engine.duration = 100.0
        engine.position = 95.0
        p.skip(10.0)
        assertEquals(98.0, engine.position)
        assertEquals(PlaybackState.LOADING, p.state)   // a seek is no stall
        engine.become(EnginePhase.PLAYING)
        engine.become(EnginePhase.BUFFERING)
        assertEquals(PlaybackState.BUFFERING, p.state)
        p.seekTo(-5.0)
        assertEquals(0.0, engine.position)
    }

    @Test fun forgettingSofaEndsItsPlayback() = onMain { work ->
        val p = playback(work)
        p.play(VIDEO)
        until { engine.opened == 1 }
        sofa.connection.forget()
        until { p.state == PlaybackState.NONE }
    }
}
