package de.sofa.core

import kotlin.test.*
import kotlinx.coroutines.runBlocking
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import okhttp3.OkHttpClient

/** Real requests against a small server standing in for each Sofa. */
class ConnectionTest {
    private class Store(override var host: SofaHost? = null) : HostStore
    private val http = OkHttpClient()
    private val servers = mutableMapOf<SofaHost, MockWebServer>()
    private val a = SofaHost("a.t.ts.net", 443)
    private val b = SofaHost("b.t.ts.net", 443)
    private val yes = """{"name":"Sofa","allowed":true,"features":["tv"]}"""
    private val no = """{"name":"Sofa","allowed":false,"refusal":"Nein."}"""
    private val notYet = MockResponse(503, body = """{"code":"not_ready","error":"Gleich."}""")

    private fun serve(host: SofaHost, vararg answers: MockResponse) = MockWebServer().also { s ->
        s.start(); answers.forEach(s::enqueue); servers[host] = s
    }
    private fun ok(body: String) = MockResponse(200, body = body)
    private fun connection(store: Store) = Connection(store) { Api(servers.getValue(it).url("/"), http) }

    @AfterTest fun close() = servers.values.forEach { it.close() }

    @Test fun connectsAndKeepsTheHost() = runBlocking {
        val server = serve(a, ok(yes)); val store = Store(); val c = connection(store)
        assertNull(c.connect(a))
        assertTrue(c.state.value.usable)
        assertEquals(a, store.host)
        assertEquals("/api/v1/hello", server.takeRequest().url.encodedPath)
    }

    @Test fun notReadyIsAskedAgain() = runBlocking {
        serve(a, notYet, ok(yes)); var waited = 0
        assertNull(connection(Store()).connect(a) { waited++ })
        assertEquals(1, waited)
    }

    @Test fun aSofaInUseIsReplacedOnlyByAYes() = runBlocking {
        serve(a, ok(yes)); serve(b, ok(no)); val store = Store(); val c = connection(store)
        c.connect(a)
        assertEquals("Nein.", c.connect(b))
        assertEquals(a, c.state.value.host)
        assertEquals(a, store.host)
        assertTrue(c.state.value.usable)
    }

    @Test fun aRefusalIsShownAndLiftedAgain() = runBlocking {
        serve(a, ok(no), ok(yes)); val c = connection(Store(a))
        c.check()
        assertEquals("Nein.", c.state.value.refusal)
        c.check()
        assertTrue(c.state.value.usable)
    }

    @Test fun followsSofaToItsNewAddress() = runBlocking {
        serve(a, ok("""{"name":"Sofa","allowed":true,"address":"$b"}""")); serve(b, ok(yes)); val store = Store()
        assertNull(connection(store).connect(a))
        assertEquals(b, store.host)
    }

    @Test fun staysWhenTheNewAddressRefuses() = runBlocking {
        serve(a, ok("""{"name":"Sofa","allowed":true,"address":"$b"}""")); serve(b, ok(no)); val store = Store()
        assertNull(connection(store).connect(a))
        assertEquals(a, store.host)
    }

    @Test fun remoteAndPlayRequests() = runBlocking {
        val server = serve(a, ok("""{"ok":true}"""), MockResponse(409, body = """{"code":"tv_busy","error":"Es läuft schon etwas.","busy":{"title":"ZIB"}}"""))
        val api = Api(server.url("/"), http)
        api.remote(RemoteKey.SELECT_HOLD)
        assertEquals("""{"key":"selecthold"}""", server.takeRequest().body?.utf8())
        val item = SofaJson.decodeFromString<Item>("""{"kind":"video","d":{"id":"x","kind":0}}""")
        val busy = assertFailsWith<ApiError.Refused> { api.playOnTv(item) }
        assertEquals("ZIB", busy.busyTitle)
        assertEquals("""{"item":{"id":"x","kind":0}}""", server.takeRequest().body?.utf8())
    }

    @Test fun backoffGrowsToItsLimit() {
        val w = Backoff()
        assertEquals(listOf(1L, 2, 4, 8, 16, 30, 30), List(7) { w.next() / 1000 })
    }
}
