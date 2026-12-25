package de.sofa.core

import java.io.IOException

/** A request that gave no answer to use; [message] is German, for the viewer. */
sealed class ApiError(override val message: String, cause: Throwable? = null) : Exception(message, cause) {
    /** Sofa's own `{error, code}` (docs/api.md "Errors"): branch on [code], never on the text. */
    class Refused(val status: Int, val code: String?, message: String, val busyTitle: String? = null) : ApiError(message)

    /** No answer: the network, Tailscale off, a timeout. */
    class Unreachable(message: String, cause: IOException) : ApiError(message, cause)

    /** An answer that isn't Sofa's. */
    class Unreadable(message: String = "Sofa hat eine unlesbare Antwort geschickt.") : ApiError(message)

    /** The stream ended at Sofa: play the item again (docs/api.md "Client rule"). */
    val streamGone get() = this is Refused && (code == STREAM_GONE || status == 404 || status == 410)

    fun hasCode(code: String) = this is Refused && this.code == code

    companion object {
        const val NOT_ALLOWED = "not_allowed"
        const val NOT_READY = "not_ready"
        const val PAGE_GONE = "page_gone"
        const val TV_BUSY = "tv_busy"
        const val STREAM_GONE = "stream_gone"
    }
}
