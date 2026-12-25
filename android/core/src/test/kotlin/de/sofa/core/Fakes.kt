package de.sofa.core

import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import okhttp3.OkHttpClient

internal fun ok(body: String) = MockResponse(200, body = body)
internal fun refuse(status: Int, code: String) = MockResponse(status, body = """{"code":"$code","error":"Nein."}""")

/** A Sofa that answers by path; every request is kept as "path body". */
internal class FakeSofa : AutoCloseable {
    val requests = java.util.Collections.synchronizedList(mutableListOf<String>())
    val answers = java.util.concurrent.ConcurrentHashMap<String, (String) -> MockResponse>()
    private val server = MockWebServer().apply {
        dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.url.encodedPath.removePrefix("/api/v1/")
                val body = request.body?.utf8().orEmpty()
                requests += "$path $body"
                return (answers[path] ?: answers[path.substringBefore('/')])?.invoke(body) ?: ok("""{"ok":true}""")
            }
        }
        start()
    }
    val host = SofaHost("a.t.ts.net", 443)
    val api = Api(server.url("/"), OkHttpClient())
    val connection = Connection(object : HostStore { override var host: SofaHost? = this@FakeSofa.host }) { api }

    fun sent(path: String) = synchronized(requests) { requests.filter { it.startsWith(path) }.map { it.substringAfter(' ') } }

    override fun close() = server.close()
}

internal class FakeEngine : Engine {
    override var listener: Engine.Listener? = null
    override var phase = EnginePhase.EMPTY
        private set
    override var position = 0.0
    override var duration = 0.0
    var source: Source? = null
    var opened = 0

    fun become(p: EnginePhase) { phase = p; listener?.engineChanged() }
    fun fail() = listener!!.engineFailed("ERROR_CODE_IO")

    override fun open(source: Source, item: Item, at: Double?, play: Boolean) {
        this.source = source; position = at ?: 0.0; opened++
        phase = if (play) EnginePhase.BUFFERING else EnginePhase.PAUSED
    }
    override fun play() = become(EnginePhase.PLAYING)
    override fun pause() = become(EnginePhase.PAUSED)
    override fun seek(position: Double) {   // as ExoPlayer: it buffers from the moment it is asked
        this.position = position
        if (phase == EnginePhase.PLAYING) phase = EnginePhase.BUFFERING
    }
    override fun look(position: Double) { this.position = position }
    override fun clear() { phase = EnginePhase.EMPTY; source = null }
}

internal class FakeViewer(var answer: Boolean = true) : Viewer {
    val heard = mutableListOf<String>()
    override fun note(text: String) { heard += text }
    override fun tell(text: String) { heard += text }
    override suspend fun ask(question: Question): Boolean { heard += question.text; return answer }
}

internal class Positions : PositionStore {
    val kept = mutableMapOf<String, Double>()
    override fun position(key: String) = kept[key] ?: 0.0
    override fun keep(key: String, position: Double?) { if (position == null) kept -= key else kept[key] = position }
}

internal val VIDEO = SofaJson.decodeFromString<Item>("""{"kind":"video","id":"x:1","title":"Film","duration":100,"d":{"id":"x:1"}}""")
internal const val STREAM = """{"stream":"s1","kind":"hls","url":"/m/s1/index.m3u8","start":40,"duration":100,"live":false,"title":"Film"}"""

/** Runs [test] on one thread standing in for the main thread; [work] outlives no test. */
internal fun onMain(test: suspend kotlinx.coroutines.CoroutineScope.(work: kotlinx.coroutines.CoroutineScope) -> Unit) = kotlinx.coroutines.runBlocking {
    val work = kotlinx.coroutines.CoroutineScope(coroutineContext + kotlinx.coroutines.Job())
    try { kotlinx.coroutines.withTimeout(20_000) { test(work) } } finally { work.coroutineContext[kotlinx.coroutines.Job]!!.cancel() }
}

internal suspend fun until(what: () -> Boolean) { while (!what()) kotlinx.coroutines.delay(5) }
