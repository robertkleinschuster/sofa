package de.sofa.core

import kotlin.test.*

class ChoicesTest {
    private fun labels(item: Item, toPhone: Boolean = true, channels: Boolean = false, here: String? = null) =
        Choices.of(item, toPhone, channels, here).map { it.label }

    @Test fun aNewVideo() = assertEquals(
        listOf("Abspielen", "Auf dem Fernseher abspielen", "Später ansehen", "Aufs Handy laden", "Herunterladen", "Als gesehen markieren", "Zur Sendung „ZIB“"),
        labels(VIDEO.copy(dl = Download(), showRef = "s:1", channel = "ZIB")))

    @Test fun aStartedOne() {
        val l = labels(VIDEO.copy(progress = 0.4f, later = true), toPhone = false)
        assertEquals(listOf("Fortsetzen", "Von Anfang abspielen", "Auf dem Fernseher abspielen", "Aus „Später ansehen“ entfernen",
            "Als gesehen markieren", "Aus „Weiterschauen“ entfernen"), l)
    }

    @Test fun aWatchedOne() = assertEquals(listOf("Abspielen", "Auf dem Fernseher abspielen", "Aufs Handy laden", "Als ungesehen markieren"),
        labels(VIDEO.copy(watched = true)))

    @Test fun protectedOnesSaySo() = assertEquals(listOf("Kopiergeschützt (DRM)"), labels(VIDEO.copy(drm = true)))

    @Test fun noWayToWhereOneIs() {
        val item = VIDEO.copy(showRef = "s:1")
        assertTrue("Zum Kanal" in labels(item, channels = true))
        assertFalse("Zum Kanal" in labels(item, channels = true, here = "s:1"))
    }

    @Test fun deletingTheOnlyCopyIsAsked() {
        fun ask(dl: Download) = (Choices.of(VIDEO.copy(dl = dl), true, false, null).single { it.destructive }.action as ChoiceAction.Change).ask
        assertNull(ask(Download(DownloadState.DONE)))
        assertTrue("einzige" in ask(Download(DownloadState.DONE, gone = true))!!.text)
        assertNotNull(ask(Download(DownloadState.DONE, kept = true)))
    }

    @Test fun foldersAreFollowedWhereTheyCanBe() {
        val show = SofaJson.decodeFromString<Item>("""{"kind":"folder","id":"s:1","title":"ZIB","following":false,"d":{"id":"s:1"}}""")
        assertEquals(listOf("Öffnen", "Folgen"), labels(show))
        assertEquals(listOf("Öffnen", "Nicht mehr folgen"), labels(show.copy(following = true)))
        assertEquals(listOf("Öffnen"), labels(show.copy(following = null)))
    }
}
