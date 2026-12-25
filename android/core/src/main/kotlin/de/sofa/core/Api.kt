package de.sofa.core

import java.io.IOException
import java.io.InterruptedIOException
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.UnknownHostException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.serializer
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

/** Requests to one Sofa (the contract: api/openapi.yaml). Every failure is an [ApiError]. */
class Api(private val base: HttpUrl, client: OkHttpClient) {
    constructor(host: SofaHost, client: OkHttpClient) :
        this(HttpUrl.Builder().scheme("https").host(host.name).port(host.port).build(), client)

    private val requests = client.newBuilder().callTimeout(REQUEST_S, TimeUnit.SECONDS).readTimeout(REQUEST_S, TimeUnit.SECONDS).build()
    private val polls = client.newBuilder().callTimeout(POLL_S, TimeUnit.SECONDS).readTimeout(POLL_S, TimeUnit.SECONDS).build()

    suspend inline fun <reified T> get(path: String, query: Map<String, String> = emptyMap()): T = get(serializer<T>(), path, query)

    suspend fun <T> get(type: DeserializationStrategy<T>, path: String, query: Map<String, String> = emptyMap()): T =
        send(requests, Request.Builder().url(url(path, query)).build(), type)

    /** Sofa's status: answers when something changed since [since], at the latest after 25 s. */
    suspend fun status(since: String?): Status =
        send(polls, Request.Builder().url(url("status", since?.let { mapOf("since" to it) }.orEmpty())).build(), Status.serializer())

    /** A button of the TV's remote. */
    suspend fun remote(key: RemoteKey) {
        post("tv/remote", JsonObject(mapOf("key" to JsonPrimitive(key.wire))), JsonElement.serializer())
    }

    /** Plays [item] on the TV, from [at] if given; another video there is replaced only with [replace] (else `tv_busy`). */
    suspend fun playOnTv(item: Item, at: Double? = null, replace: Boolean = false): TvAnswer = post("tv/play", body(item) {
        if (at != null) put("at", JsonPrimitive(at.coerceAtLeast(0.0)))
        if (replace) put("replace", JsonPrimitive(true))
    }, TvAnswer.serializer())

    suspend fun controlTv(action: TvAction): TvAnswer =
        post("tv/control", JsonObject(mapOf("action" to JsonPrimitive(action.wire))), TvAnswer.serializer())

    /** The answer's position is already the new one. */
    suspend fun seekTv(position: Double): TvAnswer = post("tv/control",
        JsonObject(mapOf("action" to JsonPrimitive("seek"), "position" to JsonPrimitive(position.coerceAtLeast(0.0)))), TvAnswer.serializer())

    /** Changes the item's marks or download on the TV; without [mark] only asks for its state now. */
    suspend fun state(item: Item, mark: Mark? = null): Marked = post("state", body(item) {
        if (mark != null) put(mark.field.wire, JsonPrimitive(mark.on))
    }, Marked.serializer())

    /** A stream of [item] in one of the [formats] this device decodes, its preferred first. */
    suspend fun play(item: Item, formats: List<String>): Stream =
        post("play", body(item) { put("formats", JsonArray(formats.map(::JsonPrimitive))) }, Stream.serializer())

    /** Without a [position] Sofa keeps the one it has. */
    suspend fun report(stream: String, state: ReportState, position: Double? = null, duration: Double = 0.0, error: String? = null) {
        post("stream/$stream", JsonObject(buildMap {
            put("state", JsonPrimitive(state.wire))
            if (position != null) put("position", JsonPrimitive(position.coerceAtLeast(0.0)))
            if (duration > 0) put("duration", JsonPrimitive(duration))
            if (error != null) put("error", JsonPrimitive(error.take(300)))
        }), JsonElement.serializer())
    }

    /** A path of an answer (`img`, ...) on this Sofa. */
    fun link(path: String): String? = base.resolve(path)?.toString()

    private fun body(item: Item, more: MutableMap<String, JsonElement>.() -> Unit): JsonObject {
        val stored = item.d ?: throw ApiError.Unreadable("Mit diesem Eintrag geht das nicht.")
        return JsonObject(buildMap { put("item", stored); more() })
    }

    private suspend fun <T> post(path: String, body: JsonObject, type: DeserializationStrategy<T>): T =
        send(requests, Request.Builder().url(url(path, emptyMap())).post(body.toString().toRequestBody(JSON_TYPE)).build(), type)

    private fun url(path: String, query: Map<String, String>): HttpUrl =
        base.newBuilder().addPathSegments("api/v1/$path").apply { query.forEach { (k, v) -> addQueryParameter(k, v) } }.build()

    private suspend fun <T> send(client: OkHttpClient, request: Request, type: DeserializationStrategy<T>): T {
        val (status, text) = try { client.newCall(request).text() } catch (e: IOException) { throw ApiError.Unreachable(reason(e), e) }
        return withContext(Dispatchers.Default) {
            if (status !in 200..299) throw refusal(status, text)
            try { SofaJson.decodeFromString(type, text) } catch (_: SerializationException) { throw ApiError.Unreadable() }
        }
    }

    companion object {
        private const val REQUEST_S = 30L   // a page may take a while (an app's source online)
        private const val POLL_S = 45L      // the long poll answers within 25 s (docs/api.md)
        private val JSON_TYPE = "application/json".toMediaType()

        internal fun refusal(status: Int, text: String): ApiError.Refused {
            val body = try { SofaJson.parseToJsonElement(text) as? JsonObject } catch (_: SerializationException) { null }
            fun word(o: JsonObject?, key: String) = (o?.get(key) as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull
            return ApiError.Refused(status, word(body, "code"), word(body, "error") ?: "Sofa antwortet mit Fehler $status.",
                word(body?.get("busy") as? JsonObject, "title"))
        }

        private fun reason(e: IOException) = when (e) {
            is UnknownHostException, is ConnectException, is NoRouteToHostException ->
                "Sofa ist nicht erreichbar. Läuft Tailscale auf diesem Gerät?"
            is InterruptedIOException -> "Sofa antwortet nicht."
            else -> "Die Verbindung zu Sofa ist abgebrochen."
        }
    }
}

/** The answer of `POST /state`: the item as it is now (nothing: Sofa no longer knows it), what the TV would say. */
@Serializable
data class Marked(@SerialName("item") private val answered: Item = Item(), val message: String? = null) {
    val item get() = answered.takeIf { it.kind != ItemKind.UNKNOWN }
}

/** Status and body, read off the caller's thread; cancelling the coroutine cancels the call. */
internal suspend fun Call.text(): Pair<Int, String> = suspendCancellableCoroutine { c ->
    c.invokeOnCancellation { cancel() }
    enqueue(object : Callback {
        override fun onFailure(call: Call, e: IOException) = c.resumeWithException(e)
        override fun onResponse(call: Call, response: Response) {
            val answer = try { response.use { it.code to it.body.string() } } catch (e: IOException) { return c.resumeWithException(e) }
            c.resume(answer)
        }
    })
}
