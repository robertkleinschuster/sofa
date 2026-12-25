package de.sofa.android.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import de.sofa.android.LocalSofa
import de.sofa.android.R
import de.sofa.android.ui.IconKey
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Metrics
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.android.ui.ground
import de.sofa.core.Api
import de.sofa.core.SofaApp

@Composable
fun SearchScreen(open: OpenSearch, api: Api, onBack: (() -> Unit)?, modifier: Modifier) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val app = open.app(sofa.infos.info)
    val focus = LocalFocusManager.current
    var tries by remember { mutableIntStateOf(0) }
    fun search(text: String) { focus.clearFocus(); open.search(text) }
    BackHandler(open.asked != null) { open.type("") }   // from the results to the words first

    Column(modifier.fillMaxSize().ground(tokens).statusBarsPadding()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = if (onBack == null) Metrics.MARGIN else 4.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            if (onBack != null) IconKey(R.drawable.ic_back, "Zurück", onClick = onBack)
            Text("Suche", Modifier.weight(1f).semantics { heading() }, color = tokens.text.color, style = Type.title, maxLines = 1)
            if (app != null) AppMenu(open, app)
        }
        Field(open, app, Modifier.fillMaxWidth().padding(horizontal = 16.dp), takeFocus = onBack != null && open.asked == null, ::search)
        if (app == null) {
            Box(Modifier.fillMaxSize(), Alignment.Center) { if (sofa.infos.settled) Text("Keine App kann suchen.", color = tokens.textDim.color) else CircularProgressIndicator() }
            return@Column
        }
        val asked = open.asked
        LaunchedEffect(app.id, open.typed, asked) { if (asked == null) open.loadWords(sofa.connection, api, app) }
        LaunchedEffect(app.id, asked, tries) { open.loadResults(sofa.connection, api, app) }
        val page = open.results.page
        val problem = open.problem
        when {
            asked == null -> Words(open.words, ::search)
            page != null -> ShelvesView(open.results, api, null, (page.empty ?: "Nichts gefunden für „$asked“.").takeIf { page.shelves.isEmpty() })
            else -> Box(Modifier.fillMaxSize(), Alignment.Center) {
                if (problem != null) Problem(problem) { tries++ } else CircularProgressIndicator(color = tokens.accent.color)
            }
        }
    }
}

@Composable
private fun Field(open: OpenSearch, app: SofaApp?, modifier: Modifier, takeFocus: Boolean, onSearch: (String) -> Unit) {
    val tokens = LocalTokens.current
    val here = remember { FocusRequester() }
    if (takeFocus) LaunchedEffect(Unit) { here.requestFocus() }
    val clear = Color.Transparent
    TextField(open.typed, open::type, modifier.focusRequester(here), textStyle = Type.body, singleLine = true, shape = CircleShape,
        placeholder = { Text(app?.searchPlaceholder ?: app?.let { "In ${it.name} suchen" }.orEmpty(), style = Type.body, maxLines = 1, overflow = TextOverflow.Ellipsis) },
        leadingIcon = { Icon(painterResource(R.drawable.ic_search), null) },
        trailingIcon = { if (open.typed.isNotEmpty()) IconKey(R.drawable.ic_close, "Leeren", tint = tokens.textDim.color) { open.type(""); here.requestFocus() } },
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { onSearch(open.typed) }),
        colors = TextFieldDefaults.colors(focusedContainerColor = tokens.surface.color, unfocusedContainerColor = tokens.surface.color,
            focusedIndicatorColor = clear, unfocusedIndicatorColor = clear, cursorColor = tokens.text.color))
}

/** Which app is searched. */
@Composable
private fun AppMenu(open: OpenSearch, app: SofaApp) {
    val tokens = LocalTokens.current
    val apps = open.apps(LocalSofa.current.infos.info)
    if (apps.size < 2) return
    var shown by remember { mutableStateOf(false) }
    Box {
        TextButton({ shown = true }) {
            Text(app.name, color = tokens.text.color, maxLines = 1)
            Icon(painterResource(R.drawable.ic_drop_down), "Suchen in", tint = tokens.text.color)
        }
        DropdownMenu(shown, { shown = false }) {
            for (a in apps) DropdownMenuItem({ Text(a.name) }, { shown = false; open.choose(a) },
                trailingIcon = { if (a.id == app.id) Icon(painterResource(R.drawable.ic_check), "gewählt") })
        }
    }
}

@Composable
private fun Words(words: OpenSearch.Words, onPick: (String) -> Unit) {
    val tokens = LocalTokens.current
    LazyColumn(Modifier.fillMaxSize().imePadding().padding(top = 8.dp)) {
        if (!words.suggested && words.list.isNotEmpty()) item {
            Text("Zuletzt gesucht", Modifier.padding(horizontal = 20.dp, vertical = 8.dp).semantics { heading() }, color = tokens.textDim.color, style = Type.tile)
        }
        items(words.list) { word ->
            Row(Modifier.fillMaxWidth().clickable { onPick(word) }.heightIn(min = 48.dp).padding(horizontal = 20.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Icon(painterResource(if (words.suggested) R.drawable.ic_search else R.drawable.ic_history), null, Modifier.size(20.dp), tint = tokens.textDim.color)
                Text(word, color = tokens.text.color, style = Type.body)
            }
        }
    }
}
