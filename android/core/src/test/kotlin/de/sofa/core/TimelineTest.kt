package de.sofa.core

import java.time.Instant
import java.time.ZoneOffset
import kotlin.test.*

class TimelineTest {
    @Test fun clocks() {
        assertEquals("5:07", Timeline.clock(307.9))
        assertEquals("1:02:05", Timeline.clock(3725.0))
        assertEquals("0:00", Timeline.clock(Double.NaN))
        assertEquals("−4:05", Timeline.remaining(55.4, 300.0))
        assertEquals("Endet um 00:10", Timeline.endsAt(600.0, Instant.EPOCH, ZoneOffset.UTC))
    }

    @Test fun seekTargets() {
        assertEquals(98.0, Timeline.seekTarget(500.0, 100.0))
        assertEquals(0.0, Timeline.seekTarget(-3.0, 100.0))
        assertEquals(500.0, Timeline.seekTarget(500.0, 0.0))
        assertEquals(0.0, Timeline.seekTarget(1.0, 1.0))
    }

    @Test fun endCardsLieOverThePicture() {
        // 4:3 in a wide area: bars left and right
        val picture = Box.fit(4f / 3, 1600, 900)
        assertEquals(Box(200, 0, 1200, 900), picture)
        val card = EndCard(EndCardKind.VIDEO, VIDEO, left = 0.5, top = 0.1, width = 0.25, aspectRatio = 1.5, start = 80.0, end = 90.0)
        assertEquals(Box(800, 90, 300, 200), card.boxIn(picture))
        assertEquals(300, card.copy(kind = EndCardKind.CHANNEL).boxIn(picture).height)
        assertTrue(card.shownAt(80.0) && !card.shownAt(90.0) && card.copy(end = null).shownAt(1e6))
        assertEquals(Box(0, 0, 1600, 900), Box.fit(0f, 1600, 900))
    }

    @Test fun tilesTakeAnItemsNewState() {
        val page = Page(shelves = listOf(Shelf(items = listOf(VIDEO.copy(style = TileStyle.WIDE), Item(title = "ohne id")), more = "h")))
        val now = page.updated(listOf(VIDEO.copy(later = true))).shelves[0].items
        assertTrue(now[0].later && now[0].style == TileStyle.WIDE)
        assertSame(page, page.updated(listOf(Item(id = "anders"))))
        assertEquals(3, page.extended("h", More(listOf(VIDEO), more = false)).shelves[0].items.size)
        assertNull(page.extended("h", More()).shelves[0].more)
    }

    @Test fun textOnTints() {
        assertTrue(Argb.parse("#ffffff")!!.wantsDarkText)
        assertFalse(Argb.parse("#1c1f26")!!.wantsDarkText)
    }
}
