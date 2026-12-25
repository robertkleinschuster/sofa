package de.sofa.android.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import de.sofa.android.LocalSofa
import de.sofa.android.Options
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Metrics
import de.sofa.android.ui.Tile
import de.sofa.android.ui.Type
import de.sofa.android.ui.captionHeight
import de.sofa.android.ui.color
import de.sofa.android.ui.header
import de.sofa.core.Api
import de.sofa.core.Item
import de.sofa.core.Shelf
import de.sofa.core.ShelfLayout
import kotlin.math.roundToInt

/** A page's shelves as the TV composes them, below [top]; [here]: the show whose page it is. */
@Composable
fun ShelvesView(shelves: Shelves, api: Api, here: String?, words: String?, modifier: Modifier = Modifier, top: LazyListScope.() -> Unit = {}) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val hold = { item: Item -> sofa.shell.options = Options(item, here) { shelves.update(listOf(it)) } }
    BoxWithConstraints(modifier.fillMaxSize()) {
        val metrics = Metrics(maxWidth)
        val width = maxWidth
        LazyColumn(Modifier.fillMaxSize(), shelves.scroll, contentPadding = PaddingValues(bottom = 24.dp)) {
            top()
            shelves.page?.shelves?.forEachIndexed { i, shelf ->
                if (shelf.items.isEmpty() && shelf.more == null) return@forEachIndexed
                val title = shelf.title
                if (title == null) item("gap$i") { Spacer(Modifier.height(SHELF_GAP)) }
                else {
                    item("title$i") {
                        Text(tokens.header(title), Modifier.padding(start = Metrics.MARGIN, end = Metrics.MARGIN, top = SHELF_GAP, bottom = 10.dp).semantics { heading() },
                            color = tokens.text.color, style = Type.shelf)
                    }
                }
                val gap = metrics.gap(shelf.style)
                if (shelf.layout == ShelfLayout.RAIL) item("rail$i") {
                    val caption = captionHeight(shelf.items, shelf.style, metrics)
                    LazyRow(state = shelves.rail(i), contentPadding = PaddingValues(horizontal = Metrics.MARGIN), horizontalArrangement = Arrangement.spacedBy(gap)) {
                        itemsIndexed(shelf.items) { _, item ->
                            Tile(item, shelf.style, api::link, Modifier.width(metrics.width(item.style ?: shelf.style)), caption, onHold = { hold(item) }) { sofa.actions.open(item) }
                        }
                        if (shelf.more != null) item("more") { More(shelf, shelves, api) }
                    }
                } else {
                    // about as many of the style's tiles as fit, sized to fill the row
                    val columns = ((width - Metrics.MARGIN * 2 + gap) / (metrics.width(shelf.style) + gap)).roundToInt().coerceAtLeast(2)
                    itemsIndexed(shelf.items.chunked(columns)) { _, row ->
                        Row(Modifier.padding(start = Metrics.MARGIN, end = Metrics.MARGIN, bottom = 18.dp), Arrangement.spacedBy(gap)) {
                            for (item in row) Tile(item, shelf.style, api::link, Modifier.weight(1f), onHold = { hold(item) }) { sofa.actions.open(item) }
                            repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                    if (shelf.more != null) item("more$i") { More(shelf, shelves, api) }
                }
            }
            if (words != null) item("words") {
                Text(words, Modifier.fillMaxWidth().padding(32.dp), color = tokens.textDim.color, style = Type.body, textAlign = TextAlign.Center)
            }
        }
    }
}

private val SHELF_GAP = 22.dp

/** At a shelf's end: asks for the next items once it is shown. */
@Composable
private fun More(shelf: Shelf, shelves: Shelves, api: Api) {
    val handle = shelf.more ?: return
    LaunchedEffect(handle, shelf.items.size) { shelves.more(api, handle) }
    Box(Modifier.width(1.dp).padding(top = 1.dp))
}
