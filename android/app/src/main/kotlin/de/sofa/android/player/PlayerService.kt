@file:OptIn(UnstableApi::class)

package de.sofa.android.player

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import de.sofa.android.MainActivity
import de.sofa.android.Tab
import de.sofa.android.sofa
import de.sofa.core.Playback
import de.sofa.core.Timeline
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/** Keeps the sound playing in the background and shows it in the notification, on the lock screen and to headphones. */
class PlayerService : MediaSessionService() {
    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val open = PendingIntent.getActivity(this, 1, MainActivity.at(Tab.PLAYER, this), PendingIntent.FLAG_IMMUTABLE)
        fun skip(icon: Int, name: String, command: Int, slot: Int) =
            CommandButton.Builder(icon).setDisplayName(name).setPlayerCommand(command).setSlots(slot).build()
        session = MediaSession.Builder(this, SessionPlayer(sofa.engine.player, sofa.playback))
            .setSessionActivity(open)
            .setCallback(Commands)
            .setMediaButtonPreferences(listOf(
                skip(CommandButton.ICON_SKIP_BACK_10, "10 Sekunden zurück", Player.COMMAND_SEEK_BACK, CommandButton.SLOT_BACK),
                skip(CommandButton.ICON_SKIP_FORWARD_10, "10 Sekunden vor", Player.COMMAND_SEEK_FORWARD, CommandButton.SLOT_FORWARD)))
            .build().also(::addSession)
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = session

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        return START_NOT_STICKY   // restarted alone it would have nothing to play
    }

    override fun onDestroy() {
        session?.release()   // the player is the app's, it stays
        session = null
        super.onDestroy()
    }

    companion object {
        /** The service runs from the first playback until the viewer closes it. */
        fun follow(context: Context, playback: Playback, scope: CoroutineScope) {
            val service = Intent(context, PlayerService::class.java)
            scope.launch {
                playback.now.map { (it.item != null) to it.wantsToPlay }.distinctUntilChanged().collect { (something, wants) ->
                    if (!something) context.stopService(service)
                    else if (wants) try { context.startService(service) } catch (e: IllegalStateException) {
                        Log.w("sofa", "no player service from the background", e)
                    }
                }
            }
        }
    }
}

/** Next and previous have no meaning here: the ±10 s take their place. */
private object Commands : MediaSession.Callback {
    override fun onConnect(session: MediaSession, controller: MediaSession.ControllerInfo): MediaSession.ConnectionResult =
        MediaSession.ConnectionResult.AcceptedResultBuilder(session).setAvailablePlayerCommands(
            MediaSession.ConnectionResult.DEFAULT_PLAYER_COMMANDS.buildUpon().removeAll(
                Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM, Player.COMMAND_SEEK_TO_PREVIOUS,
                Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM, Player.COMMAND_SET_MEDIA_ITEM, Player.COMMAND_CHANGE_MEDIA_ITEMS,
                Player.COMMAND_SET_SPEED_AND_PITCH, Player.COMMAND_STOP).build()).build()
}

/** What the notification, the lock screen and headphones ask goes through [Playback]: it may have to open a stream again. */
private class SessionPlayer(player: Player, private val playback: Playback) : ForwardingPlayer(player) {
    override fun play() = playback.resume()
    override fun pause() = playback.pause()
    override fun setPlayWhenReady(playWhenReady: Boolean) = if (playWhenReady) play() else pause()
    override fun prepare() = Unit                       // resume() does it
    override fun seekToDefaultPosition() = Unit         // after the end resume() starts over
    override fun seekTo(positionMs: Long) = playback.seekTo(positionMs / 1000.0)
    override fun seekTo(mediaItemIndex: Int, positionMs: Long) = seekTo(positionMs)
    override fun seekBack() = playback.skip(-Timeline.SKIP)
    override fun seekForward() = playback.skip(Timeline.SKIP)
}
