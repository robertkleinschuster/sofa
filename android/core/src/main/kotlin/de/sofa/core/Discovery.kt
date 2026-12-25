package de.sofa.core

import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.serialization.SerializationException
import kotlinx.serialization.Serializable
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request

/** Finds Sofa's full name for what the viewer typed (docs/api.md "Finding Sofa"). */
class Discovery(client: OkHttpClient, private val ports: List<Int> = listOf(80, 7443)) {
    private val client = client.newBuilder().callTimeout(10, TimeUnit.SECONDS).build()

    @Serializable
    private data class Answer(val host: String? = null, val port: Int? = null)

    /** A full name is used as it is; for a short one the first port that names a tailnet Sofa wins. */
    suspend fun find(typed: String): Result {
        val name = typed.trim().lowercase()
        if (!isName(name)) return Result.Failed("Bitte den Namen von Sofa eingeben, zum Beispiel „sofa“.")
        SofaHost.of(name, "443")?.let { return Result.Found(it) }
        var foreign = false
        for (port in ports) {
            val answer = ask(name, port) ?: continue
            SofaHost.of(answer.host.orEmpty().lowercase(), answer.port.toString())?.let { return Result.Found(it) }
            foreign = true
        }
        return Result.Failed(if (foreign) NOT_TAILNET else "Unter diesem Namen antwortet kein Sofa. Läuft Tailscale auf diesem Gerät?")
    }

    private suspend fun ask(name: String, port: Int): Answer? = try {
        val url = HttpUrl.Builder().scheme("http").host(name).port(port).addPathSegment("discover").build()
        val (status, text) = client.newCall(Request.Builder().url(url).build()).text()
        if (status == 200) SofaJson.decodeFromString<Answer>(text) else null
    } catch (_: IOException) { null } catch (_: SerializationException) { null } catch (_: IllegalArgumentException) { null }

    sealed interface Result {
        data class Found(val host: SofaHost) : Result
        data class Failed(val message: String) : Result
    }
}
