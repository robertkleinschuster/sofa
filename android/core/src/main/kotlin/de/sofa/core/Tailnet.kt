package de.sofa.core

import java.net.URI
import java.net.URISyntaxException
import java.net.URLDecoder

/** Where a Sofa is: its full MagicDNS name (the certificate's) and port. */
data class SofaHost(val name: String, val port: Int) {
    /** What the viewer calls it ("sofa"). */
    val shortName get() = name.substringBefore('.')

    override fun toString() = "$name:$port"

    companion object {
        /** `<name>.ts.net:<port>`, nothing else: Sofa answers only in a tailnet. */
        fun parse(text: String?): SofaHost? {
            val parts = text?.lowercase()?.split(':') ?: return null
            return if (parts.size == 2) of(parts[0], parts[1]) else null
        }

        fun of(name: String, port: String): SofaHost? {
            val labels = name.removeSuffix(TAILNET).split('.')
            if (!name.endsWith(TAILNET) || !isName(name) || labels.any { it.isEmpty() } || !isPort(port)) return null
            return SofaHost(name, port.toInt())
        }

        private const val TAILNET = ".ts.net"
    }
}

internal fun isName(s: String) = s.isNotEmpty() && s.all { it in 'a'..'z' || it in '0'..'9' || it == '.' || it == '-' }

private fun isPort(s: String) = s.length in 1..5 && s.all { it in '0'..'9' } && s.toInt() in 1..65535

/** The install page's "Sofa öffnen": `sofa://connect?host=<full name>&port=<port>`. */
sealed interface ConnectLink {
    data class To(val host: SofaHost) : ConnectLink
    data class Bad(val message: String) : ConnectLink

    companion object {
        /** null: not a connect link at all. */
        fun parse(link: String): ConnectLink? {
            val uri = try { URI(link) } catch (_: URISyntaxException) { return null }
            if (!uri.scheme.equals("sofa", true) || !uri.host.equals("connect", true)) return null
            val query = uri.rawQuery.orEmpty().split('&').associate {
                it.substringBefore('=') to decode(it.substringAfter('=', ""))
            }
            val name = query["host"].orEmpty().lowercase()
            val port = query["port"].orEmpty()
            SofaHost.of(name, port)?.let { return To(it) }
            return Bad(if (isName(name) && isPort(port)) NOT_TAILNET else "Dieser Link ist kein gültiger Sofa-Link.")
        }

        private fun decode(s: String) = try { URLDecoder.decode(s, "UTF-8") } catch (_: IllegalArgumentException) { "" }
    }
}

internal const val NOT_TAILNET = "Diese Adresse ist kein Sofa in deinem Tailnet – Sofa-Adressen enden auf „.ts.net“."
