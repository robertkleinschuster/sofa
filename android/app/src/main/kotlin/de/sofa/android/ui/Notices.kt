package de.sofa.android.ui

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import de.sofa.core.Question
import de.sofa.core.Viewer
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel

/** Notes and questions, shown over whatever screen is in front. */
class Notices : Viewer {
    /** Something to read or to answer; [answer] is null for what is only read. */
    class Dialog(val title: String?, val text: String, val yes: String, val answer: CompletableDeferred<Boolean>?)

    val notes = Channel<String>(1, BufferOverflow.DROP_OLDEST)
    val dialogs = mutableStateListOf<Dialog>()

    override fun note(text: String) { notes.trySend(text) }

    override fun tell(text: String) { dialogs += Dialog(null, text, "OK", null) }

    override suspend fun ask(question: Question): Boolean {
        val answer = CompletableDeferred<Boolean>()
        val dialog = Dialog(question.title, question.text, question.yes, answer)
        dialogs += dialog
        return try { answer.await() } finally { dialogs -= dialog }
    }

    fun close(dialog: Dialog, yes: Boolean) {
        dialogs -= dialog
        dialog.answer?.complete(yes)
    }
}

/** Shows them; [modifier] places the notes. */
@Composable
fun NoticesHost(notices: Notices, modifier: Modifier = Modifier) {
    val host = remember { SnackbarHostState() }
    val tokens = LocalTokens.current
    LaunchedEffect(notices) { for (text in notices.notes) host.showSnackbar(text, duration = SnackbarDuration.Short) }
    Box(modifier.fillMaxSize().safeDrawingPadding().padding(bottom = 80.dp), Alignment.BottomCenter) {
        SnackbarHost(host) { Snackbar(it, containerColor = tokens.text.color, contentColor = tokens.background.color) }
    }
    notices.dialogs.firstOrNull()?.let { d ->
        AlertDialog(
            onDismissRequest = { notices.close(d, false) },
            title = d.title?.let { { Text(it) } },
            text = { Text(d.text) },
            confirmButton = { TextButton({ notices.close(d, true) }) { Text(d.yes) } },
            dismissButton = { if (d.answer != null) TextButton({ notices.close(d, false) }) { Text("Abbrechen") } },
        )
    }
}
