package app.rasil

import org.signal.libsignal.protocol.IdentityKey
import org.signal.libsignal.protocol.fingerprint.NumericFingerprintGenerator
import java.nio.ByteBuffer
import java.util.UUID

/**
 * رمز الأمان (متل سيغنال): ٦٠ رقم محسوبين من مفتاح هويتي ومفتاح هوية الشخص التاني
 * ورقم حساب كل واحد. الطرفين بيطلعلهم نفس الأرقام بالضبط (libsignal بيرتّبهم).
 * إذا تطابقت الأرقام عند الاتنين (وجهاً لوجه أو باتصال)، ما في حدا بالنص.
 *
 * ما منكتب تشفير بإيدينا: الحساب كله من libsignal (NumericFingerprintGenerator).
 */
object Safety {
    /** نفس عدد الدورات يلي بيستعمله سيغنال (بيصعّب تزوير مفتاح بيعطي نفس الأرقام). */
    private const val ITERATIONS = 5200

    /** نسخة ٢ = المعرّف الثابت هو ١٦ بايت (رقم الحساب UUID)، متل ACI بسيغنال. */
    private const val VERSION = 2

    fun number(myId: String, myKey: IdentityKey, peerId: String, peerKey: IdentityKey): String {
        val fp = NumericFingerprintGenerator(ITERATIONS)
            .createFor(VERSION, uuidBytes(myId), myKey, uuidBytes(peerId), peerKey)
        return fp.displayableFingerprint.displayText
    }

    /** ١٢ مجموعة كل وحدة ٥ أرقام (أسهل للقراءة والمقارنة). */
    fun groups(digits: String): List<String> = digits.chunked(5)

    private fun uuidBytes(id: String): ByteArray {
        val u = UUID.fromString(id)
        return ByteBuffer.allocate(16).putLong(u.mostSignificantBits).putLong(u.leastSignificantBits).array()
    }
}
