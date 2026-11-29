package app.rasil

import org.signal.libsignal.protocol.IdentityKeyPair
import org.signal.libsignal.protocol.SessionBuilder
import org.signal.libsignal.protocol.SessionCipher
import org.signal.libsignal.protocol.SignalProtocolAddress
import org.signal.libsignal.protocol.ecc.ECKeyPair
import org.signal.libsignal.protocol.kem.KEMKeyPair
import org.signal.libsignal.protocol.kem.KEMKeyType
import org.signal.libsignal.protocol.message.CiphertextMessage
import org.signal.libsignal.protocol.message.PreKeySignalMessage
import org.signal.libsignal.protocol.message.SignalMessage
import org.signal.libsignal.protocol.state.KyberPreKeyRecord
import org.signal.libsignal.protocol.state.PreKeyBundle
import org.signal.libsignal.protocol.state.PreKeyRecord
import org.signal.libsignal.protocol.state.SignedPreKeyRecord
import org.signal.libsignal.protocol.state.impl.InMemorySignalProtocolStore
import java.security.SecureRandom

/**
 * فحص التشفير (المرحلة ١.١).
 *
 * شخصين وهميين «أ» و«ب» جوّا الموبايل بس: بيعملوا جلسة Signal كاملة
 * (مع مفاتيح Kyber ضد الكمبيوترات الكمومية) وبيبعتوا رسائل مشفّرة لبعض.
 * ما في أي اتصال بالنت، وما بينحفظ شي. كل شي بيروح لما يخلص الفحص.
 */
object CryptoCheck {

    private val random = SecureRandom()

    private class Person(name: String) {
        val address = SignalProtocolAddress(name, 1)
        val store = InMemorySignalProtocolStore(
            IdentityKeyPair.generate(),
            random.nextInt(16380) + 1,
        )
    }

    /** بيرجّع نتيجة الفحص: نجح أو لا، والخطوات، والوقت. */
    fun run(): Map<String, Any> {
        val steps = mutableListOf<String>()
        val started = System.nanoTime()
        return try {
            val a = Person("rasil-test-a")
            val b = Person("rasil-test-b")
            steps.add("تم توليد مفاتيح الهوية للطرفين")

            // «ب» بيجهّز مفاتيحه العامة (متل يلي رح يرفعها عالسيرفر لاحقاً)
            val bIdentity = b.store.identityKeyPair
            val preKey = ECKeyPair.generate()
            val signedPreKey = ECKeyPair.generate()
            val signedSig = bIdentity.privateKey.calculateSignature(signedPreKey.publicKey.serialize())
            val kyber = KEMKeyPair.generate(KEMKeyType.KYBER_1024)
            val kyberSig = bIdentity.privateKey.calculateSignature(kyber.publicKey.serialize())
            val now = System.currentTimeMillis()

            b.store.storePreKey(1, PreKeyRecord(1, preKey))
            b.store.storeSignedPreKey(1, SignedPreKeyRecord(1, now, signedPreKey, signedSig))
            b.store.storeKyberPreKey(1, KyberPreKeyRecord(1, now, kyber, kyberSig))

            val bundle = PreKeyBundle(
                b.store.localRegistrationId, 1,
                1, preKey.publicKey,
                1, signedPreKey.publicKey, signedSig,
                bIdentity.publicKey,
                1, kyber.publicKey, kyberSig,
            )
            steps.add("تم تجهيز حزمة المفاتيح العامة (مع Kyber)")

            // «أ» بيبني جلسة من حزمة «ب»
            SessionBuilder(a.store, b.address, a.address).process(bundle)
            steps.add("تم إنشاء جلسة مشفّرة")

            val aCipher = SessionCipher(a.store, a.address, b.address)
            val bCipher = SessionCipher(b.store, b.address, a.address)

            // أول رسالة من «أ» لـ«ب»
            val first = "مرحباً من رَسيل 🔐"
            val m1 = aCipher.encrypt(first.toByteArray(Charsets.UTF_8))
            check(m1.type == CiphertextMessage.PREKEY_TYPE) { "نوع الرسالة الأولى غير صحيح" }
            val ciphertext = m1.serialize()
            check(!String(ciphertext, Charsets.UTF_8).contains(first)) { "النص ظاهر بدون تشفير" }
            val d1 = String(bCipher.decrypt(PreKeySignalMessage(ciphertext)), Charsets.UTF_8)
            check(d1 == first) { "الرسالة الأولى لم تُفك بشكل صحيح" }
            steps.add("الرسالة الأولى وصلت وفُكّ تشفيرها")

            // رد من «ب» لـ«أ»
            val reply = "وصلت رسالتك ✅"
            val m2 = bCipher.encrypt(reply.toByteArray(Charsets.UTF_8))
            check(m2.type == CiphertextMessage.WHISPER_TYPE) { "نوع الرد غير صحيح" }
            val d2 = String(aCipher.decrypt(SignalMessage(m2.serialize())), Charsets.UTF_8)
            check(d2 == reply) { "الرد لم يُفك بشكل صحيح" }
            steps.add("الرد وصل وفُكّ تشفيره")

            // ٢٠ رسالة رايحة جاية (المفاتيح بتتغيّر مع كل رسالة)
            for (i in 1..20) {
                val (from, to) = if (i % 2 == 0) aCipher to bCipher else bCipher to aCipher
                val text = "رسالة رقم $i"
                val m = from.encrypt(text.toByteArray(Charsets.UTF_8))
                val out = String(to.decrypt(SignalMessage(m.serialize())), Charsets.UTF_8)
                check(out == text) { "الرسالة رقم $i لم تُفك بشكل صحيح" }
            }
            steps.add("٢٠ رسالة إضافية ذهاباً وإياباً بنجاح")

            // رسالة معدّلة لازم تنرفض
            val m3 = aCipher.encrypt("اختبار".toByteArray(Charsets.UTF_8)).serialize()
            m3[m3.size - 3] = (m3[m3.size - 3].toInt() xor 0x01).toByte()
            val rejected = try {
                bCipher.decrypt(SignalMessage(m3))
                false
            } catch (e: Exception) {
                true
            }
            check(rejected) { "رسالة معدّلة قُبلت ولم تُرفض" }
            steps.add("الرسالة المعدّلة رُفضت كما يجب")

            mapOf("ok" to true, "steps" to steps, "ms" to elapsed(started))
        } catch (e: Throwable) {
            mapOf(
                "ok" to false,
                "steps" to steps,
                "ms" to elapsed(started),
                "error" to "${e.javaClass.simpleName}: ${e.message ?: ""}",
            )
        }
    }

    private fun elapsed(started: Long): Int = ((System.nanoTime() - started) / 1_000_000).toInt()
}
