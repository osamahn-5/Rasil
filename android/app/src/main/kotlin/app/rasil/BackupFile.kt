package app.rasil

import java.io.File
import java.io.FileInputStream
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.CipherInputStream
import javax.crypto.Mac
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * غلاف ملف النسخة الاحتياطية (الدفعة ٨). نفس بناء MediaCrypto (AES-256-CBC ثم HMAC-SHA256)،
 * بس «سطر سطر» للطرفين، فما في ولا لحظة بينكتب شي غير مشفّر عالقرص:
 *
 *   MAGIC (8) | salt (32) | check (16) | iv (16) | النص المشفّر | توقيع (32) على كل يلي قبله
 *
 * - salt جديد لكل ملف، فمفتاح كل نسخة مختلف حتى لو الرمز نفسه.
 * - check مشتق من الرمز: بيقلنا «الرمز غلط» فوراً، بدل ما نقرا ملف كبير كله.
 * - قبل أي فك: منتأكد من توقيع الملف كله.
 *
 * هون ما في أندرويد ولا libsignal (المفاتيح بتوصل جاهزة)، فبينفحص بـ BackupFileTest.
 */
object BackupFile {

    val MAGIC: ByteArray = "RASILBK1".toByteArray(Charsets.US_ASCII)
    const val SALT = 32
    const val CHECK = 16
    private const val IV = 16
    private const val MAC = 32
    val HEADER = MAGIC.size + SALT + CHECK

    private val random = SecureRandom()

    fun newSalt(): ByteArray = ByteArray(SALT).also { random.nextBytes(it) }

    class Header(val salt: ByteArray, val check: ByteArray)

    private fun aes(key: ByteArray) = SecretKeySpec(key, 0, 32, "AES")
    private fun mac(key: ByteArray): Mac = Mac.getInstance("HmacSHA256").apply {
        init(SecretKeySpec(key, 32, 32, "HmacSHA256"))
    }

    /** بيقرا بداية الملف. null = مش نسخة احتياطية من رَسيل. */
    fun readHeader(file: File): Header? {
        if (file.length() < HEADER + IV + 16 + MAC) return null
        val b = FileInputStream(file).use { readFully(it, HEADER) }
        if (!b.copyOf(MAGIC.size).contentEquals(MAGIC)) return null
        return Header(
            b.copyOfRange(MAGIC.size, MAGIC.size + SALT),
            b.copyOfRange(MAGIC.size + SALT, HEADER),
        )
    }

    fun sameCheck(a: ByteArray, b: ByteArray): Boolean = MessageDigest.isEqual(a, b)

    /** كل شي بينكتب هون بيطلع مشفّر. لازم [finish] بالآخر، وإلا الملف ناقص وما بينفتح. */
    class Writer(private val out: OutputStream, key: ByteArray, salt: ByteArray, check: ByteArray) : OutputStream() {
        private val cipher: Cipher
        private val hmac: Mac
        private var finished = false

        init {
            require(key.size == 64 && salt.size == SALT && check.size == CHECK) { "bad_key" }
            val iv = ByteArray(IV).also { random.nextBytes(it) }
            cipher = Cipher.getInstance("AES/CBC/PKCS5Padding").apply {
                init(Cipher.ENCRYPT_MODE, aes(key), IvParameterSpec(iv))
            }
            hmac = mac(key)
            for (part in listOf(MAGIC, salt, check, iv)) emit(part)
        }

        private fun emit(b: ByteArray?) {
            if (b == null || b.isEmpty()) return
            out.write(b)
            hmac.update(b)
        }

        override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)

        override fun write(b: ByteArray, off: Int, len: Int) {
            if (len > 0) emit(cipher.update(b, off, len))
        }

        override fun flush() = out.flush()

        fun finish() {
            if (finished) return
            finished = true
            emit(cipher.doFinal())
            out.write(hmac.doFinal())
            out.flush()
        }
    }

    /** توقيع الملف كله سليم؟ [progress] بيوصله كم بايت انقرا. */
    fun verify(file: File, key: ByteArray, progress: (Long) -> Unit = {}): Boolean {
        val len = file.length()
        if (key.size != 64 || len < HEADER + IV + 16 + MAC) return false
        val hmac = mac(key)
        FileInputStream(file).use { input ->
            var left = len - MAC
            val buf = ByteArray(64 * 1024)
            while (left > 0) {
                val n = input.read(buf, 0, minOf(buf.size.toLong(), left).toInt())
                if (n < 0) return false
                hmac.update(buf, 0, n)
                left -= n
                progress(len - left)
            }
            return MessageDigest.isEqual(hmac.doFinal(), readFully(input, MAC))
        }
    }

    /** المحتوى مفكوك. نادِ [verify] أول (هون ما منفحص التوقيع). */
    fun open(file: File, key: ByteArray): InputStream {
        val input = FileInputStream(file)
        try {
            readFully(input, HEADER)
            val iv = readFully(input, IV)
            val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding").apply {
                init(Cipher.DECRYPT_MODE, aes(key), IvParameterSpec(iv))
            }
            return CipherInputStream(Limited(input, file.length() - HEADER - IV - MAC), cipher)
        } catch (e: Exception) {
            input.close()
            throw e
        }
    }

    /** أول [left] بايت بس (حتى التوقيع بالآخر ما يدخل بالفك). */
    private class Limited(input: InputStream, private var left: Long) : FilterInputStream(input) {
        override fun read(): Int {
            if (left <= 0) return -1
            val r = super.read()
            if (r >= 0) left--
            return r
        }

        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (len == 0) return 0
            if (left <= 0) return -1
            val n = super.read(b, off, minOf(len.toLong(), left).toInt())
            if (n > 0) left -= n
            return n
        }

        override fun available(): Int = minOf(super.available().toLong(), left).toInt()
        override fun markSupported() = false
    }

    private fun readFully(input: InputStream, n: Int): ByteArray {
        val b = ByteArray(n)
        var got = 0
        while (got < n) {
            val r = input.read(b, got, n - got)
            if (r < 0) throw IOException("short")
            got += r
        }
        return b
    }

    /** الرمز متل ما كتبه المستخدم (فراغات، شرطات، حروف كبيرة) ← ٦٤ حرف صغير. */
    fun cleanCode(raw: String): String =
        raw.filter { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' }.lowercase()
}
