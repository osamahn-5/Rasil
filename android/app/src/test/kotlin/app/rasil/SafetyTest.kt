package app.rasil

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.signal.libsignal.protocol.IdentityKeyPair
import java.util.UUID

class SafetyTest {
    private val alice = UUID.randomUUID().toString()
    private val bob = UUID.randomUUID().toString()
    private val aKey = IdentityKeyPair.generate().publicKey
    private val bKey = IdentityKeyPair.generate().publicKey

    @Test
    fun bothSidesSeeTheSameSixtyDigits() {
        val fromAlice = Safety.number(alice, aKey, bob, bKey)
        val fromBob = Safety.number(bob, bKey, alice, aKey)
        assertEquals(fromAlice, fromBob)
        assertEquals(60, fromAlice.length)
        assertTrue(fromAlice.all { it in '0'..'9' })
        assertEquals(12, Safety.groups(fromAlice).size)
        assertTrue(Safety.groups(fromAlice).all { it.length == 5 })
    }

    @Test
    fun aNewKeyGivesADifferentNumber() {
        val before = Safety.number(alice, aKey, bob, bKey)
        val bobAgain = IdentityKeyPair.generate().publicKey
        assertNotEquals(before, Safety.number(alice, aKey, bob, bobAgain))
    }

    @Test
    fun theAccountIdIsPartOfTheNumber() {
        val other = UUID.randomUUID().toString()
        assertNotEquals(Safety.number(alice, aKey, bob, bKey), Safety.number(alice, aKey, other, bKey))
    }

    @Test
    fun stableForTheSameInputs() {
        assertEquals(Safety.number(alice, aKey, bob, bKey), Safety.number(alice, aKey, bob, bKey))
    }
}
