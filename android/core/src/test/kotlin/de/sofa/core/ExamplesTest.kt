package de.sofa.core

import java.io.File
import kotlin.test.*

/** The parsers against the answers Sofa really gives (api/examples, recorded by tools/test-api). */
class ExamplesTest {
    private fun text(name: String) = File(System.getProperty("sofa.examples"), "$name.json").readText()
    private inline fun <reified T> read(name: String) = SofaJson.decodeFromString<T>(text(name))

    @Test fun everyPageParses() {
        for (name in listOf("home.200", "appPage.200", "show.200")) {
            val page = read<Page>(name)
            assertTrue(page.shelves.isNotEmpty(), name)
            val items = page.shelves.flatMap { it.items }
            assertTrue(items.isNotEmpty() && items.none { it.kind == ItemKind.UNKNOWN }, name)
            for (item in items.filter { it.plays }) assertNotNull(item.d, "$name: ${item.title}")
        }
    }

    @Test fun anEmptyPageSaysSo() {
        val page = read<Page>("page.200")
        assertTrue(page.shelves.isEmpty() && !page.empty.isNullOrEmpty())
    }

    @Test fun homeTilesLeadSomewhere() {
        val (app, downloads) = read<Page>("home.200").shelves.first().items
        assertEquals(Target.Page(PageRef("app/example", title = "Beispiel", theme = "example")), app.target)
        assertEquals("page/<handle>", assertIs<Target.Page>(downloads.target).ref.path)
    }

    @Test fun themesInheritFromHome() {
        val themes = read<Info>("info.200").resolve()
        assertEquals(Argb(0xFF0D0F14), themes.home.background)
        assertEquals(Argb(0x99F4F5F7), themes.home.textDim)
        assertSame(themes.home, themes["nosuch"])
        val bare = Info(themes = mapOf("home" to ThemeJson(text = "rgba(1,2,3,1)"), "a" to ThemeJson(accent = "quatsch"))).resolve()["a"]
        assertEquals(Argb(0xFF010203), bare.text)
        assertEquals(ThemeTokens.BASE.accent, bare.accent)
    }

    @Test fun helloAndRefusals() {
        val hello = Hello.of(read<HelloJson>("hello.200"))
        assertIs<Hello.Allowed>(hello)
        assertTrue("tv-remote" in hello.features)
        assertNull(hello.address)   // the example's name is no tailnet name
        val refused = Api.refusal(403, text("home.403"))
        assertIs<Hello.Refused>(Hello.of(refused))
        assertIs<Hello.NoSofa>(Hello.of(Api.refusal(404, text("hello.404"))))
        assertEquals(ApiError.TV_BUSY, Api.refusal(409, text("tvPlay.409")).code)
        assertNotNull(Api.refusal(409, text("tvPlay.409")).busyTitle)
        assertEquals("Sofa antwortet mit Fehler 502.", Api.refusal(502, "<html>").message)
    }

    @Test fun statusWithNothingOnTv() = assertNull(read<Status>("status.200").tv)

    @Test fun unknownValuesDoNotBreakAPage() {
        val item = SofaJson.decodeFromString<Item>("""{"kind":"hologram","style":"cube","neu":1}""")
        assertEquals(ItemKind.UNKNOWN, item.kind)
        assertNull(item.style)
        assertNull(item.target)
    }

    @Test fun positionCountsOnOnlyWhilePlaying() {
        val tv = TvState(Item(), TvPlayback.PLAYING, position = 95.0, duration = 100.0)
        assertEquals(97.0, TvClock(tv, 10.0).positionAt(12.0))
        assertEquals(100.0, TvClock(tv, 10.0).positionAt(70.0))
        assertEquals(95.0, TvClock(tv.copy(state = TvPlayback.PAUSED), 10.0).positionAt(70.0))
    }

    @Test fun streamWithEndCards() {
        val stream = read<Stream>("play.200")
        assertTrue(stream.url.startsWith("/m/"))
        assertTrue(stream.endCards.isNotEmpty() && stream.endCards.all { it.usable })
    }

    @Test fun marksAnswerTheItem() {
        assertEquals(true, read<Marked>("mark.200").item?.later)
        assertNull(SofaJson.decodeFromString<Marked>("""{"item":{}}""").item)
    }

    @Test fun tvAnswers() {
        assertEquals(12.0, read<TvAnswer>("tvControl.200").tv?.position)
        assertTrue(read<More>("more.200").items.isNotEmpty())
        assertTrue(Api.refusal(410, text("media.410")).streamGone)
    }

    @Test fun appsAndTheirSearch() {
        val info = read<Info>("info.200")
        assertEquals(true, info.app("example")?.search)
        assertEquals(HeaderMark.DOT, info.resolve()["example"].headerMark)
        assertTrue(read<RecentSearches>("search.200").recent.isEmpty() && read<Suggestions>("suggest.200").list.isEmpty())
    }
}
