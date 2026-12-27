package app.rasil

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GameRulesTest {
    @Test
    fun results() {
        assertEquals(XoRules.ONGOING, XoRules.result(emptyList()))
        assertEquals(XoRules.FIRST, XoRules.result(listOf(0, 3, 1, 4, 2)))
        assertEquals(XoRules.SECOND, XoRules.result(listOf(0, 2, 1, 4, 8, 6)))
        assertEquals(XoRules.DRAW, XoRules.result(listOf(0, 1, 2, 4, 3, 5, 7, 6, 8)))
        // ربح بآخر خانة: مش تعادل
        assertEquals(XoRules.FIRST, XoRules.result(listOf(0, 1, 2, 3, 4, 5, 7, 6, 8)))
    }

    @Test
    fun illegalGames() {
        assertTrue(XoRules.legal(listOf(4, 0, 8)))
        assertFalse(XoRules.legal(listOf(4, 4)))
        assertFalse(XoRules.legal(listOf(9)))
        assertFalse(XoRules.legal(listOf(-1)))
        assertFalse(XoRules.legal(listOf(0, 3, 1, 4, 2, 5))) // حركة بعد الربح
    }

    @Test
    fun turns() {
        assertTrue(XoRules.myTurn(emptyList(), true))
        assertFalse(XoRules.myTurn(emptyList(), false))
        assertTrue(XoRules.myTurn(listOf(4), false))
        assertFalse(XoRules.myTurn(listOf(0, 3, 1, 4, 2), false)) // خلصت
    }

    @Test
    fun onlyTheirNextLegalMove() {
        // أنا الأول، لعبت ٤، ودوره
        assertTrue(XoRules.accepts(listOf(4), listOf(4, 0), true))
        assertFalse(XoRules.accepts(listOf(4), listOf(4), true)) // مكررة
        assertFalse(XoRules.accepts(listOf(4), listOf(3, 0), true)) // غيّر حركتي
        assertFalse(XoRules.accepts(listOf(4), listOf(4, 4), true)) // خانة مليانة
        assertFalse(XoRules.accepts(listOf(4), listOf(4, 0, 1), true)) // لعب عني
        assertFalse(XoRules.accepts(listOf(4, 0), listOf(4, 0, 1), true)) // مش دوره
        assertFalse(XoRules.accepts(listOf(0, 3, 1, 4, 2), listOf(0, 3, 1, 4, 2, 5), true)) // بعد النهاية
    }
}
