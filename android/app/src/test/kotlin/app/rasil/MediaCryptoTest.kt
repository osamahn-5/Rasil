package app.rasil

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.RandomAccessFile
import java.util.Random

/** فحوصات تشفير الملفات (JVM بس، بدون موبايل). */
class MediaCryptoTest {

    @get:Rule
    val tmp = TemporaryFolder()

    private fun plainFile(bytes: ByteArray): File = tmp.newFile().apply { writeBytes(bytes) }

    private fun randomBytes(n: Int, seed: Long = 42L): ByteArray = ByteArray(n).also { Random(seed).nextBytes(it) }

    private fun roundTrip(data: ByteArray) {
        val key = MediaCrypto.newKey()
        val enc = tmp.newFile()
        val size = MediaCrypto.encrypt(plainFile(data), enc, key)
        assertEquals(enc.length(), size)
        // iv (16) + نص مشفّر بحشوة PKCS5 (مضاعف ١٦، دايماً أكبر) + توقيع (32)
        assertEquals(16L + (data.size / 16 + 1) * 16L + 32L, size)
        assertTrue(MediaCrypto.verify(enc, key))
        val out = ByteArrayOutputStream()
        MediaCrypto.decrypt(enc, key, out)
        assertArrayEquals(data, out.toByteArray())
    }

    private fun expectRejected(enc: File, key: ByteArray) {
        assertFalse(MediaCrypto.verify(enc, key))
        try {
            MediaCrypto.decrypt(enc, key, ByteArrayOutputStream())
            fail("decrypt should reject")
        } catch (e: IllegalArgumentException) {
            assertEquals("bad_mac", e.message)
        }
    }

    @Test
    fun newKeyIs64RandomBytes() {
        val a = MediaCrypto.newKey()
        val b = MediaCrypto.newKey()
        assertEquals(64, a.size)
        assertFalse(a.contentEquals(b))
    }

    @Test
    fun roundTripSmall() = roundTrip("مرحبا رَسيل".toByteArray(Charsets.UTF_8))

    @Test
    fun roundTripEmpty() = roundTrip(ByteArray(0))

    @Test
    fun roundTripBlockBoundaries() {
        for (n in listOf(1, 15, 16, 17, 31, 32, 33)) roundTrip(randomBytes(n, n.toLong()))
    }

    @Test
    fun roundTripLargerThanBuffer() {
        // أكبر من بافر ٦٤ ك.ب بكتير، ومش مضاعف إلو
        roundTrip(randomBytes(3 * 1024 * 1024 + 12345))
    }

    @Test
    fun sameInputEncryptsDifferently() {
        val key = MediaCrypto.newKey()
        val plain = plainFile(randomBytes(1000))
        val a = tmp.newFile()
        val b = tmp.newFile()
        MediaCrypto.encrypt(plain, a, key)
        MediaCrypto.encrypt(plain, b, key)
        // iv عشوائي لكل مرة
        assertNotEquals(a.readBytes().toList(), b.readBytes().toList())
    }

    @Test
    fun ciphertextDoesNotContainPlaintext() {
        val data = ByteArray(4096) { 'A'.code.toByte() }
        val enc = tmp.newFile()
        MediaCrypto.encrypt(plainFile(data), enc, MediaCrypto.newKey())
        val s = String(enc.readBytes(), Charsets.ISO_8859_1)
        assertFalse(s.contains("AAAAAAAAAAAAAAAA"))
    }

    @Test
    fun tamperedCiphertextRejected() {
        val key = MediaCrypto.newKey()
        val enc = tmp.newFile()
        MediaCrypto.encrypt(plainFile(randomBytes(5000)), enc, key)
        // منقلب بت بالنص المشفّر (بعد الـ iv وقبل التوقيع)
        RandomAccessFile(enc, "rw").use { f ->
            f.seek(100)
            val b = f.read()
            f.seek(100)
            f.write(b xor 0x01)
        }
        expectRejected(enc, key)
    }

    @Test
    fun tamperedIvRejected() {
        val key = MediaCrypto.newKey()
        val enc = tmp.newFile()
        MediaCrypto.encrypt(plainFile(randomBytes(100)), enc, key)
        RandomAccessFile(enc, "rw").use { f ->
            f.seek(0)
            val b = f.read()
            f.seek(0)
            f.write(b xor 0x80)
        }
        expectRejected(enc, key)
    }

    @Test
    fun tamperedMacRejected() {
        val key = MediaCrypto.newKey()
        val enc = tmp.newFile()
        MediaCrypto.encrypt(plainFile(randomBytes(100)), enc, key)
        RandomAccessFile(enc, "rw").use { f ->
            f.seek(f.length() - 1)
            val b = f.read()
            f.seek(f.length() - 1)
            f.write(b xor 0x01)
        }
        expectRejected(enc, key)
    }

    @Test
    fun truncatedFileRejected() {
        val key = MediaCrypto.newKey()
        val enc = tmp.newFile()
        MediaCrypto.encrypt(plainFile(randomBytes(500)), enc, key)
        RandomAccessFile(enc, "rw").use { it.setLength(it.length() - 16) }
        expectRejected(enc, key)
        // أقصر من الحد الأدنى (iv + بلوك + توقيع)
        RandomAccessFile(enc, "rw").use { it.setLength(40) }
        expectRejected(enc, key)
    }

    @Test
    fun wrongKeyRejected() {
        val enc = tmp.newFile()
        MediaCrypto.encrypt(plainFile(randomBytes(2000)), enc, MediaCrypto.newKey())
        expectRejected(enc, MediaCrypto.newKey())
    }

    @Test
    fun sameAesKeyDifferentMacKeyRejected() {
        val key = MediaCrypto.newKey()
        val enc = tmp.newFile()
        MediaCrypto.encrypt(plainFile(randomBytes(2000)), enc, key)
        val other = key.copyOf().also { it[40] = (it[40].toInt() xor 1).toByte() }
        expectRejected(enc, other)
    }

    @Test
    fun badKeySize() {
        val enc = tmp.newFile()
        MediaCrypto.encrypt(plainFile(randomBytes(10)), enc, MediaCrypto.newKey())
        assertFalse(MediaCrypto.verify(enc, ByteArray(32)))
        try {
            MediaCrypto.encrypt(plainFile(randomBytes(10)), tmp.newFile(), ByteArray(32))
            fail("encrypt should require a 64-byte key")
        } catch (_: IllegalArgumentException) {
        }
    }
}
