package de.sofa.android

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import de.sofa.core.ConnectLink

class MainActivity : ComponentActivity() {
    private var link by mutableStateOf<ConnectLink?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        sofa.shell.floating = isInPictureInPictureMode
        if (savedInstanceState == null) take(intent)
        setContent { Root(sofa, link, onLinkDone = { link = null }) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        take(intent)
    }

    override fun onStop() {
        super.onStop()
        sofa.playback.remember()   // the system may end the app from here on
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        sofa.shell.floating = isInPictureInPictureMode
        if (isInPictureInPictureMode) { sofa.shell.fullScreen = false; return }
        // the small window closed: stop, as everywhere on Android; opened again: the player
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) sofa.shell.show(Tab.PLAYER) else sofa.playback.pause()
    }

    private fun take(intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_VIEW -> intent.dataString?.let(ConnectLink::parse)?.let { link = it }
            SHOW -> Tab.entries.firstOrNull { it.name == intent.getStringExtra(TAB) }?.let(sofa.shell::show)
        }
    }

    companion object {
        private const val SHOW = "de.sofa.android.SHOW"
        private const val TAB = "tab"

        /** Opens the app at [tab], from a notification. */
        fun at(tab: Tab, context: Context): Intent = Intent(context, MainActivity::class.java).setAction(SHOW).putExtra(TAB, tab.name)
    }
}
