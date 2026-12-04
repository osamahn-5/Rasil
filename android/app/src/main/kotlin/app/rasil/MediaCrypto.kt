package app.rasil

import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * تشفير الملفات (الدفعة ٢)، بنفس طريقة سيغنال:
 * - لكل ملف مفتاح جديد عشوائي ٦٤ بايت: ٣٢ للتشفير (AES-256-CBC) و٣٢ للتوقيع (HMAC-SHA256).
 * - الملف المشفّر = iv (16) | النص المشفّر | توقيع (32) على iv والنص المشفّر.
 * - المفتاح ما بيطلع من الموبايل إلا جوّا رسالة مشفّرة من طرف لطرف.
 * - قبل أي فك: منتأكد من التوقيع أول (إذا حدا لعب بالملف بالسيرفر، منرفضه).
 * - كل شي بيمشي «سطر سطر» (stream)، فحتى فيديو كبير ما بيعبّي الذاكرة.
 *
 * الملفات بتضل مشفّرة على الموبايل كمان (filesDir/media)، والمفتاح بالخزنة المشفّرة.
 * منفكّها بس وقت العرض (بالذاكرة للصور، وبملف مؤقت للصوت والفيديو بينمسح بعدين).
 */
object MediaCrypto {

    private const val IV = 16
    private const val MAC = 32
    private val random = SecureRandom()

    fun newKey(): ByteArray = ByteArray(64).also { random.nextBytes(it) }

    private fun aes(key: ByteArray) = SecretKeySpec(key, 0, 32, "AES")
    private fun mac(key: ByteArray): Mac = Mac.getInstance("HmacSHA256").apply {
        init(SecretKeySpec(key, 32, 32, "HmacSHA256"))
    }

    /** بيشفّر plain لـ out. بيرجّع حجم الملف المشفّر. */
    fun encrypt(plain: File, out: File, key: ByteArray): Long {
        require(key.size == 64)
        val iv = ByteArray(IV).also { random.nextBytes(it) }
        val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding").apply {
            init(Cipher.ENCRYPT_MODE, aes(key), IvParameterSpec(iv))
        }
        val hmac = mac(key)
        FileInputStream(plain).use { input ->
            FileOutputStream(out).use { os ->
                os.write(iv)
                hmac.update(iv)
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    val chunk = cipher.update(buf, 0, n)
                    if (chunk != null && chunk.isNotEmpty()) {
                        os.write(chunk)
                        hmac.update(chunk)
                    }
                }
                val last = cipher.doFinal()
                if (last.isNotEmpty()) {
                    os.write(last)
                    hmac.update(last)
                }
                os.write(hmac.doFinal())
            }
        }
        return out.length()
    }

    /** التوقيع سليم؟ (منفحصه قبل ما نقبل أي ملف من السيرفر) */
    fun verify(enc: File, key: ByteArray): Boolean {
        if (key.size != 64) return false
        val len = enc.length()
        if (len < IV + 16 + MAC) return false
        val hmac = mac(key)
        val expected = ByteArray(MAC)
        FileInputStream(enc).use { input ->
            var left = len - MAC
            val buf = ByteArray(64 * 1024)
            while (left > 0) {
                val n = input.read(buf, 0, minOf(buf.size.toLong(), left).toInt())
                if (n < 0) return false
                hmac.update(buf, 0, n)
                left -= n
            }
            var got = 0
            while (got < MAC) {
                val n = input.read(expected, got, MAC - got)
                if (n < 0) return false
                got += n
            }
        }
        return MessageDigest.isEqual(hmac.doFinal(), expected)
    }

    /** بيفك لـ out (بعد ما يتأكد من التوقيع). */
    fun decrypt(enc: File, key: ByteArray, out: OutputStream) {
        require(verify(enc, key)) { "bad_mac" }
        val len = enc.length()
        FileInputStream(enc).use { input ->
            val iv = readFully(input, IV)
            val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding").apply {
                init(Cipher.DECRYPT_MODE, aes(key), IvParameterSpec(iv))
            }
            var left = len - IV - MAC
            val buf = ByteArray(64 * 1024)
            while (left > 0) {
                val n = input.read(buf, 0, minOf(buf.size.toLong(), left).toInt())
                if (n < 0) break
                left -= n
                val chunk = cipher.update(buf, 0, n)
                if (chunk != null && chunk.isNotEmpty()) out.write(chunk)
            }
            out.write(cipher.doFinal())
        }
    }

    private fun readFully(input: InputStream, n: Int): ByteArray {
        val b = ByteArray(n)
        var got = 0
        while (got < n) {
            val r = input.read(b, got, n - got)
            require(r >= 0) { "short" }
            got += r
        }
        return b
    }
}
