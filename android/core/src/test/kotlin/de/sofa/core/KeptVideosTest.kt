package de.sofa.core

import kotlin.test.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

class KeptVideosTest {
    private val sofa = FakeSofa().apply { answers["play"] = { ok(STREAM) } }
    private val store = object : KeptStore { override var text: String? = null }
    private val fetcher = object : Fetcher {
        override var listener: Fetcher.Listener? = null
        val fetched = mutableListOf<Source>()
        val removed = mutableListOf<String>()
        override fun fetch(key: String, source: Source) { fetched += source }
        override fun remove(key: String) { removed += key }
    }
    private fun kept(scope: CoroutineScope) = KeptVideos(sofa.connection, fetcher, store, listOf("avc1", "mp4a"), Positions(), scope)
    private fun tvHas(state: String) {
        sofa.answers["state"] = { ok("""{"item":{"kind":"video","id":"x:1","dl":{"state":"$state","failure":"Kein Platz."},"d":{"id":"x:1"}}}""") }
    }

    @AfterTest fun close() = sofa.close()

    @Test fun theTvLoadsFirst() = onMain { work ->
        tvHas("none")
        val k = kept(work)
        k.add(VIDEO)
        until { sofa.sent("state").size == 2 }
        assertEquals("""{"item":{"id":"x:1"},"download":true}""", sofa.sent("state").last())
        assertEquals(KeptState.ON_TV, k.of(VIDEO)?.state)
        assertTrue(fetcher.fetched.isEmpty())
        tvHas("done")
        work.launch { k.follow() }
        until { fetcher.fetched.isNotEmpty() }
        assertEquals(KeptState.LOADING, k.of(VIDEO)?.state)
        k.fetching("x:1", 0.5)
        assertEquals(0.5, k.of(VIDEO)?.progress)
        k.fetched("x:1", 1234)
        until { sofa.sent("stream/s1").isNotEmpty() }
        assertEquals("""{"state":"closed"}""", sofa.sent("stream/s1").single())   // a download is no watching: no position
        val again = KeptVideo.read(store.text).single()   // as after a restart
        assertEquals(1234, again.bytes)
        assertEquals(VIDEO, again.item)
        assertEquals(Source(sofa.api.link("/m/s1/index.m3u8")!!, hls = true, kept = true), again.source)
    }

    @Test fun aFailureIsTriedAgain() = onMain { work ->
        tvHas("failed")
        val k = kept(work)
        k.add(VIDEO)
        until { k.of(VIDEO)?.state == KeptState.FAILED }
        assertEquals("Kein Platz.", k.of(VIDEO)?.failure)
        tvHas("done")
        k.add(VIDEO)
        until { k.of(VIDEO)?.state == KeptState.LOADING }
        assertNull(k.of(VIDEO)?.failure)
        k.fetchesKnown(emptySet())   // lost by the system
        assertEquals(KeptState.FAILED, k.of(VIDEO)?.state)
    }

    @Test fun removedWhileTheTvLoads() = onMain { work ->
        tvHas("running")
        val k = kept(work)
        k.add(VIDEO)
        until { sofa.sent("state").isNotEmpty() }
        k.remove("x:1")
        assertTrue(k.videos.value.isEmpty())
        assertEquals(listOf("x:1"), fetcher.removed)
    }

    @Test fun aBrokenListIsAnEmptyOne() = assertTrue(KeptVideo.read("{kaputt").isEmpty())
}
