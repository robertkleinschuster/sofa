package de.sofa.android.screens

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import de.sofa.android.LocalSofa
import de.sofa.android.R
import de.sofa.android.ui.Brand
import de.sofa.android.ui.IconKey
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Metrics
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.android.ui.fadingDown
import de.sofa.android.ui.ground
import de.sofa.android.ui.sized
import de.sofa.core.Api
import de.sofa.core.Page
import de.sofa.core.Target
import kotlinx.coroutines.launch

/** One of Sofa's pages: the app's brand, below its start the page's title over its backdrop, the shelves. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PageView(open: OpenPage, api: Api, onBack: (() -> Unit)?, reload: suspend () -> Unit, modifier: Modifier) {
    val tokens = LocalTokens.current
    val sofa = LocalSofa.current
    val scope = rememberCoroutineScope()
    var refreshing by remember { mutableStateOf(false) }
    // the page comes with its theme, so nothing changes its looks once shown
    val page = open.shelves.page.takeIf { sofa.infos.settled }
    Box(modifier.fillMaxSize().ground(tokens)) {
        if (page != null && !open.ref.isStart) Backdrop(page, api)
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            TopBar(open, api, onBack)
            if (page != null) PullToRefreshBox(refreshing, { scope.launch { refreshing = true; reload(); refreshing = false } }, Modifier.fillMaxSize()) {
                val words = (page.empty ?: "Hier ist noch nichts.").takeIf { page.shelves.isEmpty() }
                ShelvesView(open.shelves, api, open.ref.showRef, words) { if (!open.ref.isStart) item("header") { Title(open, page) } }
            } else Box(Modifier.fillMaxSize(), Alignment.Center) {
                val problem = open.problem
                if (problem == null) CircularProgressIndicator(color = tokens.accent.color)
                else Problem(problem) { scope.launch { reload() } }
            }
        }
    }
}

@Composable
fun Problem(text: String, onRetry: () -> Unit) = Column(Modifier.padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    Text(text, color = LocalTokens.current.textDim.color, style = Type.body, textAlign = TextAlign.Center)
    Button(onRetry, Modifier.padding(top = 20.dp)) { Text("Erneut versuchen") }
}

@Composable
private fun TopBar(open: OpenPage, api: Api, onBack: (() -> Unit)?) {
    val sofa = LocalSofa.current
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = if (onBack == null) Metrics.MARGIN else 4.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        if (onBack != null) IconKey(R.drawable.ic_back, "Zurück", onClick = onBack)
        Brand(api::link)
        Spacer(Modifier.weight(1f))
        val app = sofa.infos.info.app(open.theme(sofa.infos.info))
        if (app?.search == true) IconKey(R.drawable.ic_search, "In ${app.name} suchen") { sofa.shell.browse(Target.Search(app.id)) }
        if (open.ref.path == "home") IconKey(R.drawable.ic_settings, "Einstellungen") { sofa.shell.openSettings() }
    }
}

@Composable
private fun Title(open: OpenPage, page: Page) {
    val tokens = LocalTokens.current
    Column(Modifier.padding(start = Metrics.MARGIN, end = Metrics.MARGIN, top = if (page.backdrop != null) 110.dp else 4.dp, bottom = 6.dp)) {
        Text(page.title ?: open.ref.title.orEmpty(), Modifier.semantics { heading() }, color = tokens.text.color, style = Type.title, maxLines = 3, overflow = TextOverflow.Ellipsis)
        page.subtitle?.let { Text(it, Modifier.padding(top = 4.dp), color = tokens.textDim.color, style = Type.tile, maxLines = 2, overflow = TextOverflow.Ellipsis) }
    }
}

/** Behind the page's head, fading into its ground. */
@Composable
private fun Backdrop(page: Page, api: Api) {
    val url = page.backdrop?.let(api::link) ?: return
    val light = LocalTokens.current.light
    AsyncImage(sized(url, 1280), null, Modifier.fillMaxWidth().height(290.dp).alpha(if (light) 0.45f else 0.75f).fadingDown(0.45f), contentScale = ContentScale.Crop)
}
