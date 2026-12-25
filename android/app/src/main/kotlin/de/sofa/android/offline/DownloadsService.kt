@file:OptIn(UnstableApi::class)

package de.sofa.android.offline

import android.app.Notification
import android.app.PendingIntent
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.offline.Download
import androidx.media3.exoplayer.offline.DownloadNotificationHelper
import androidx.media3.exoplayer.offline.DownloadService
import androidx.media3.exoplayer.scheduler.Scheduler
import de.sofa.android.MainActivity
import de.sofa.android.R
import de.sofa.android.Tab
import de.sofa.android.sofa

/** Keeps a download running while the app is in the background, with its progress as a notification. */
class DownloadsService : DownloadService(NOTIFICATION, 1000, CHANNEL, R.string.downloads_channel, 0) {
    private val notifications by lazy { DownloadNotificationHelper(this, CHANNEL) }

    override fun getDownloadManager() = sofa.downloads.manager

    /** None: Android lets no download start from the background; the app goes on with it when it is opened. */
    override fun getScheduler(): Scheduler? = null

    override fun getForegroundNotification(downloads: List<Download>, notMetRequirements: Int): Notification {
        val open = PendingIntent.getActivity(this, 2, MainActivity.at(Tab.DOWNLOADS, this), PendingIntent.FLAG_IMMUTABLE)
        val title = sofa.kept.videos.value.firstOrNull { v -> downloads.any { it.request.id == v.key } }?.item?.title
        return notifications.buildProgressNotification(this, R.drawable.ic_download, open, title, downloads, notMetRequirements)
    }

    private companion object { const val NOTIFICATION = 2; const val CHANNEL = "downloads" }
}
