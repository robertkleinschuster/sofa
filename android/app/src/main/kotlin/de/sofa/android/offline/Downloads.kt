@file:OptIn(UnstableApi::class)

package de.sofa.android.offline

import android.content.Context
import android.util.Log
import androidx.core.net.toUri
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.NoOpCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.offline.Download
import androidx.media3.exoplayer.offline.DownloadManager
import androidx.media3.exoplayer.offline.DownloadRequest
import androidx.media3.exoplayer.offline.DownloadService
import de.sofa.core.Fetcher
import de.sofa.core.Source
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient

/** Fetches Sofa's streams whole into the app's storage (Media3's download manager, kept alive by [DownloadsService]). */
class Downloads(private val context: Context, http: OkHttpClient) : Fetcher, DownloadManager.Listener {
    private val database = StandaloneDatabaseProvider(context)
    private val cache = SimpleCache(File(context.filesDir, "offline"), NoOpCacheEvictor(), database)

    /** One request after the other: Sofa makes a converted stream's segments in their order. */
    val manager = DownloadManager(context, database, cache, OkHttpDataSource.Factory(http), Runnable::run).apply { maxParallelDownloads = 1 }

    /** Reads what was fetched, never the network. */
    val reader: DataSource.Factory = CacheDataSource.Factory().setCache(cache).setUpstreamDataSourceFactory(null).setCacheWriteDataSinkFactory(null)

    override var listener: Fetcher.Listener? = null
    private val scope: CoroutineScope = MainScope()
    private var watching: Job? = null
    private var resumes = false

    /** Once the [listener] is there. */
    fun start() {
        manager.addListener(this)
        if (manager.isInitialized) onInitialized(manager)
    }

    override fun fetch(key: String, source: Source) {
        val request = DownloadRequest.Builder(key, source.url.toUri()).setMimeType(if (source.hls) MimeTypes.APPLICATION_M3U8 else null).build()
        try {
            DownloadService.sendAddDownload(context, DownloadsService::class.java, request, false)
        } catch (e: IllegalStateException) {   // the app left the front meanwhile: it goes on while the app lives
            Log.w("sofa", "no download service from the background", e)
            manager.addDownload(request)
            manager.resumeDownloads()
        }
    }

    override fun remove(key: String) = manager.removeDownload(key)

    /** The app is in front: the service may start, and goes on with what is unfinished. */
    fun resume() {
        resumes = !manager.isInitialized   // then once it knows what there is
        if (resumes || manager.currentDownloads.isEmpty()) return
        try { DownloadService.sendResumeDownloads(context, DownloadsService::class.java, false) } catch (e: IllegalStateException) {
            Log.w("sofa", "no download service from the background", e)
        }
    }

    // --- DownloadManager.Listener ---

    override fun onInitialized(manager: DownloadManager) {
        val known = mutableListOf<Download>()
        manager.downloadIndex.getDownloads().use { while (it.moveToNext()) known += it.download }
        listener?.fetchesKnown(known.map { it.request.id }.toSet())
        for (d in known) tell(d)   // finished while nobody listened
        if (resumes) resume()
        watch()
    }

    override fun onDownloadChanged(manager: DownloadManager, download: Download, finalException: Exception?) {
        if (finalException != null) Log.w("sofa", "download ${download.request.id}", finalException)
        tell(download)
        watch()
    }

    private fun tell(d: Download) {
        when (d.state) {
            Download.STATE_COMPLETED -> listener?.fetched(d.request.id, d.bytesDownloaded)
            Download.STATE_FAILED -> listener?.fetchFailed(d.request.id)
            Download.STATE_DOWNLOADING -> listener?.fetching(d.request.id, d.percentDownloaded.coerceIn(0f, 100f) / 100.0)
            else -> Unit
        }
    }

    /** The manager doesn't tell the progress: it is read while something is on its way. */
    private fun watch() {
        if (watching?.isActive == true) return
        watching = scope.launch {
            while (isActive && manager.currentDownloads.any { it.state == Download.STATE_DOWNLOADING }) {
                for (d in manager.currentDownloads) if (d.state == Download.STATE_DOWNLOADING) tell(d)
                delay(1000)
            }
        }
    }
}
