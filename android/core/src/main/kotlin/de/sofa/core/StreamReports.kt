package de.sofa.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * One stream's reports to Sofa (docs/api.md "Streams"), in their order. [onGone]: Sofa no longer has the
 * stream, told by a `playing` or `buffering` report.
 */
internal class StreamReports(private val api: Api, private val id: String, private val scope: CoroutineScope, private val onGone: (StreamReports) -> Unit) {
    private val order = Mutex()   // first come, first served
    private var closed = false

    fun report(state: ReportState, position: Double?, duration: Double, error: String? = null) {
        if (closed) return
        closed = state == ReportState.CLOSED
        scope.launch {
            try { order.withLock { api.report(id, state, position, duration, error) } } catch (e: ApiError) {
                if (e.streamGone && (state == ReportState.PLAYING || state == ReportState.BUFFERING)) onGone(this@StreamReports)
            }
        }
    }

    /** The periodic one, so that the TV learns the progress. */
    fun repeat(position: Double, duration: Double) = report(ReportState.PLAYING, position, duration)

    fun close(position: Double?, duration: Double) = report(ReportState.CLOSED, position, duration)
}
