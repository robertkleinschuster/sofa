package de.sofa.android.screens

import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import de.sofa.android.LocalSofa
import de.sofa.android.Options
import de.sofa.android.R
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.android.ui.endHour
import de.sofa.android.ui.sized
import de.sofa.core.Choice
import de.sofa.core.ChoiceAction
import de.sofa.core.Item
import de.sofa.core.Symbol

/** An item's options, below what it is. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ItemSheet(options: Options, onDone: () -> Unit) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    // only so that the download shows its progress; it runs without it too
    val notifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { }
    ModalBottomSheet(onDone, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = tokens.surface.color) {
        Column(Modifier.verticalScroll(rememberScrollState()).navigationBarsPadding().padding(bottom = 12.dp)) {
            About(options.item)
            HorizontalDivider(color = tokens.text.color.copy(alpha = 0.1f))
            for (choice in sofa.actions.choices(options)) ChoiceRow(choice) {
                onDone()
                sofa.actions.run(choice, options)
                if (choice.action == ChoiceAction.Keep && android.os.Build.VERSION.SDK_INT >= 33) notifications.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
    }
}

@Composable
private fun About(item: Item) {
    val tokens = LocalTokens.current
    val sofa = LocalSofa.current
    Column(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 16.dp), Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            item.picture?.let { sofa.connection.usableApi?.link(it) }?.let {
                AsyncImage(sized(it, 384), null, Modifier.width(128.dp).aspectRatio(16f / 9).clip(RoundedCornerShape(8.dp)), contentScale = ContentScale.Crop)
            }
            Column(Modifier.weight(1f)) {
                Text(item.title.orEmpty(), color = tokens.text.color, style = Type.body, fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold, maxLines = 3, overflow = TextOverflow.Ellipsis)
                (item.sub ?: item.channel)?.let { Text(it, color = tokens.textDim.color, style = Type.line, maxLines = 2, overflow = TextOverflow.Ellipsis) }
            }
        }
        item.now?.let { Text("Jetzt: ${it.title} · bis ${it.endHour()}", color = tokens.text.color, style = Type.tile) }
        item.next?.let { Text("Danach: ${it.title}", color = tokens.textDim.color, style = Type.tile) }
        item.plot?.ifEmpty { null }?.let { Text(it, color = tokens.textDim.color, style = Type.tile, maxLines = 5, overflow = TextOverflow.Ellipsis) }
    }
}

@Composable
private fun ChoiceRow(choice: Choice, onClick: () -> Unit) {
    val tokens = LocalTokens.current
    val note = choice.action == ChoiceAction.Note
    val ink = if (choice.destructive) DANGER else if (note) tokens.textDim.color else tokens.text.color
    Row(Modifier.fillMaxWidth().clickable(enabled = !note, onClick = onClick).heightIn(min = 52.dp).padding(horizontal = 20.dp, vertical = 8.dp),
        Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Icon(painterResource(choice.symbol.icon), null, Modifier.size(24.dp), tint = ink)
        Column {
            Text(choice.label, color = ink, style = Type.body)
            choice.detail?.let { Text(it, color = tokens.textDim.color, style = Type.line) }
        }
    }
}

val DANGER = Color(0xFFFF6B60)

private val Symbol.icon get() = when (this) {
    Symbol.LOCK -> R.drawable.ic_lock
    Symbol.PLAY -> R.drawable.ic_play
    Symbol.START -> R.drawable.ic_start
    Symbol.TV -> R.drawable.ic_tv
    Symbol.LATER -> R.drawable.ic_later
    Symbol.LATER_OFF -> R.drawable.ic_later_off
    Symbol.PHONE -> R.drawable.ic_phone
    Symbol.DOWNLOAD -> R.drawable.ic_download
    Symbol.CANCEL -> R.drawable.ic_close
    Symbol.RETRY -> R.drawable.ic_again
    Symbol.REMOVE -> R.drawable.ic_remove
    Symbol.PIN -> R.drawable.ic_pin
    Symbol.DELETE -> R.drawable.ic_delete
    Symbol.SEEN -> R.drawable.ic_seen
    Symbol.UNSEEN -> R.drawable.ic_unseen
    Symbol.SHOW -> R.drawable.ic_show
    Symbol.OPEN -> R.drawable.ic_chevron_right
    Symbol.FOLLOW -> R.drawable.ic_follow
    Symbol.UNFOLLOW -> R.drawable.ic_unfollow
}
