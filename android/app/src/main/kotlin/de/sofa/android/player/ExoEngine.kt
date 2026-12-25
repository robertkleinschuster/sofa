@file:OptIn(UnstableApi::class)

package de.sofa.android.player

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.setValue
import androidx.core.net.toUri
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import de.sofa.android.offline.Downloads
import de.sofa.core.Engine
import de.sofa.core.EnginePhase
import de.sofa.core.Item
import de.sofa.core.Source
import de.sofa.core.Timeline
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient

/** [Playback][de.sofa.core.Playback]'s engine: one ExoPlayer for the app's life. */
class ExoEngine(context: Context, http: OkHttpClient, downloads: Downloads, private val appName: (String?) -> String?) : Engine, Player.Listener {
    private val streams = DefaultMediaSourceFactory(context).setDataSourceFactory(OkHttpDataSource.Factory(http)).setLoadErrorHandlingPolicy(GoneIsGone())
    private val kept = DefaultMediaSourceFactory(context).setDataSourceFactory(downloads.reader)

    val player: ExoPlayer = ExoPlayer.Builder(context)
        .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
        .setHandleAudioBecomingNoisy(true)
        .setWakeMode(C.WAKE_MODE_NETWORK)
        .setSeekBackIncrementMs((Timeline.SKIP * 1000).toLong()).setSeekForwardIncrementMs((Timeline.SKIP * 1000).toLong())
        .build().also { it.addListener(this) }

    override var listener: Engine.Listener? = null

    /** Width over height of the picture; 0: not known yet. */
    var aspect by mutableFloatStateOf(0f)
        private set

    override val phase: EnginePhase get() = when {
        player.mediaItemCount == 0 -> EnginePhase.EMPTY
        player.playbackState == Player.STATE_ENDED -> EnginePhase.ENDED
        !player.playWhenReady || suppressed -> EnginePhase.PAUSED
        player.playbackState == Player.STATE_READY -> EnginePhase.PLAYING
        player.playbackState == Player.STATE_BUFFERING -> EnginePhase.BUFFERING
        else -> EnginePhase.LOADING
    }

    /** A call or another app has the sound for now. */
    private val suppressed get() = player.playbackSuppressionReason != Player.PLAYBACK_SUPPRESSION_REASON_NONE

    override val position get() = player.currentPosition.coerceAtLeast(0) / 1000.0
    override val duration get() = player.duration.takeIf { it != C.TIME_UNSET && it > 0 }?.div(1000.0) ?: 0.0

    override fun open(source: Source, item: Item, at: Double?, play: Boolean) {
        aspect = 0f
        val media = (if (source.kept) kept else streams).createMediaSource(mediaItem(source, item))
        if (at != null) player.setMediaSource(media, (at * 1000).toLong()) else player.setMediaSource(media)
        player.playWhenReady = play
        player.prepare()
    }

    private fun mediaItem(source: Source, item: Item): MediaItem {
        val picture = item.picture?.let { source.url.toHttpUrlOrNull()?.resolve(it) }?.newBuilder()?.setQueryParameter("w", "640")?.build()
        val app = appName(item.source)
        return MediaItem.Builder().setUri(source.url).setMediaId(item.id.orEmpty())
            .setMimeType(if (source.hls) MimeTypes.APPLICATION_M3U8 else null)
            .setMediaMetadata(MediaMetadata.Builder().setTitle(item.title ?: "Sofa").setArtist(item.by)
                .setAlbumTitle(if (app.isNullOrEmpty()) "Sofa" else "Sofa · $app").setArtworkUri(picture?.toString()?.toUri())
                .setMediaType(MediaMetadata.MEDIA_TYPE_VIDEO).build())
            .build()
    }

    override fun play() {
        if (suppressed) player.pause()   // asks for the sound again
        player.play()
    }

    override fun pause() = player.pause()

    override fun seek(position: Double) {
        player.isScrubbingModeEnabled = false
        player.seekTo((position * 1000).toLong())
    }

    override fun look(position: Double) {
        player.isScrubbingModeEnabled = true   // pictures as fast as they come, no stale ones queued
        player.seekTo((position * 1000).toLong())
    }

    override fun clear() {
        player.isScrubbingModeEnabled = false
        player.stop()
        player.clearMediaItems()
        aspect = 0f
    }

    // --- Player.Listener ---

    override fun onEvents(player: Player, events: Player.Events) { listener?.engineChanged() }

    override fun onPlayerError(error: PlaybackException) { listener?.engineFailed("${error.errorCodeName}: ${error.cause?.message ?: error.message}") }

    override fun onVideoSizeChanged(size: VideoSize) {
        if (size.width > 0 && size.height > 0) aspect = size.width * size.pixelWidthHeightRatio / size.height
    }
}

/** Sofa's 404 and 410 say that the stream ended: no use asking again, the item is played again instead. */
private class GoneIsGone : DefaultLoadErrorHandlingPolicy() {
    override fun getRetryDelayMsFor(info: LoadErrorHandlingPolicy.LoadErrorInfo): Long {
        val status = (info.exception as? HttpDataSource.InvalidResponseCodeException)?.responseCode
        return if (status == 404 || status == 410) C.TIME_UNSET else super.getRetryDelayMsFor(info)
    }
}
