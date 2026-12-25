package de.sofa.core

import kotlin.test.*

class TailnetTest {
    @Test fun onlyTailnetNames() {
        assertEquals(SofaHost("sofa.tail1.ts.net", 443), SofaHost.parse("Sofa.tail1.ts.net:443"))
        for (bad in listOf(null, "", "sofa:443", "sofa.example.com:443", ".ts.net:443", "a..ts.net:443", "sofa.ts.net", "sofa.ts.net:0",
            "sofa.ts.net:70000", "sofa.ts.net:443:1", "so_fa.ts.net:443", "evil.com/.ts.net:443")) assertNull(SofaHost.parse(bad), "$bad")
    }

    @Test fun shortName() = assertEquals("sofa", SofaHost("sofa.tail1.ts.net", 443).shortName)

    @Test fun links() {
        assertEquals(ConnectLink.To(SofaHost("sofa.tail1.ts.net", 443)), ConnectLink.parse("sofa://connect?host=sofa.tail1.ts.net&port=443"))
        assertEquals(ConnectLink.Bad(NOT_TAILNET), ConnectLink.parse("sofa://connect?host=evil.com&port=443"))
        assertIs<ConnectLink.Bad>(ConnectLink.parse("sofa://connect"))
        assertNull(ConnectLink.parse("sofa://connect?host=%zz&port=1"))   // no URI at all
        assertNull(ConnectLink.parse("https://connect?host=sofa.tail1.ts.net&port=443"))
        assertNull(ConnectLink.parse("sofa://play?x=1"))
    }
}
