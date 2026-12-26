package app.rasil

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.RandomAccessFile
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/** غلاف النسخة الاحتياطية: بيرجع متل ما كان، وأي لعب فيه بينكشف. */
class BackupFileTest {
    private val key = MediaCrypto.newKey()
    private val salt = BackupFile.newSalt()
    private val check = ByteArray(BackupFile.CHECK) { 7 }

    private fun temp() = File.createTempFile("backup", ".bin").apply { deleteOnExit() }

    private fun make(vararg entries: Pair<String, ByteArray>): File {
        val f = temp()
        f.outputStream().use { o ->
            val w = BackupFile.Writer(o, key, salt, check)
            val z = ZipOutputStream(w)
            for ((name, data) in entries) {
                z.putNextEntry(ZipEntry(name))
                z.write(data)
                z.closeEntry()
            }
            z.finish()
            w.finish()
        }
        return f
    }

    @Test
    fun roundTrip() {
        val text = "مرحبا يا جماعة\n".repeat(5000).toByteArray()
        val big = ByteArray(300_001) { (it * 31).toByte() }
        val f = make("a.jsonl" to text, "empty" to ByteArray(0), "media/x" to big)
        val h = BackupFile.readHeader(f)!!
        assertArrayEquals(salt, h.salt)
        assertTrue(BackupFile.sameCheck(check, h.check))
        assertTrue(BackupFile.verify(f, key))
        ZipInputStream(BackupFile.open(f, key)).use { z ->
            assertEquals("a.jsonl", z.nextEntry!!.name)
            assertArrayEquals(text, z.readBytes())
            assertEquals("empty", z.nextEntry!!.name)
            assertEquals(0, z.readBytes().size)
            assertEquals("media/x", z.nextEntry!!.name)
            assertArrayEquals(big, z.readBytes())
            assertNull(z.nextEntry)
        }
    }

    @Test
    fun plaintextNeverAppears() {
        val raw = String(make("manifest.json" to "SECRET-MARK".toByteArray()).readBytes(), Charsets.ISO_8859_1)
        assertFalse(raw.contains("manifest"))
        assertFalse(raw.contains("SECRET"))
    }

    @Test
    fun anyChangeIsRejected() {
        val size = make("a" to ByteArray(100)).length()
        // بالـ salt، بالـ check، بالـ iv، بالنص، وبالتوقيع
        for (at in listOf(10L, 45L, 60L, 90L, size - 1)) {
            val f = make("a" to ByteArray(100))
            RandomAccessFile(f, "rw").use { r ->
                r.seek(at)
                val b = r.read()
                r.seek(at)
                r.write(b xor 1)
            }
            assertFalse("offset $at", BackupFile.verify(f, key))
        }
    }

    @Test
    fun truncatedOrWrongKeyIsRejected() {
        val f = make("a" to ByteArray(5000))
        assertFalse(BackupFile.verify(f, MediaCrypto.newKey()))
        RandomAccessFile(f, "rw").use { it.setLength(it.length() - 16) }
        assertFalse(BackupFile.verify(f, key))
    }

    @Test
    fun otherFilesAreNotBackups() {
        val f = temp().apply { writeBytes(ByteArray(5000)) }
        assertNull(BackupFile.readHeader(f))
        assertNull(BackupFile.readHeader(temp()))
    }

    @Test
    fun codeIsCleaned() {
        assertEquals("ab12cd34", BackupFile.cleanCode(" AB12-cd34\n"))
        assertEquals("ab", BackupFile.cleanCode("aب٣b"))
    }
}
