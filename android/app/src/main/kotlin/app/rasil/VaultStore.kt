package app.rasil

import android.content.ContentValues
import net.zetetic.database.sqlcipher.SQLiteDatabase
import org.signal.libsignal.protocol.IdentityKey
import org.signal.libsignal.protocol.IdentityKeyPair
import org.signal.libsignal.protocol.InvalidKeyIdException
import org.signal.libsignal.protocol.NoSessionException
import org.signal.libsignal.protocol.ReusedBaseKeyException
import org.signal.libsignal.protocol.SignalProtocolAddress
import org.signal.libsignal.protocol.ecc.ECPublicKey
import org.signal.libsignal.protocol.groups.state.SenderKeyRecord
import org.signal.libsignal.protocol.state.IdentityKeyStore
import org.signal.libsignal.protocol.state.KyberPreKeyRecord
import org.signal.libsignal.protocol.state.PreKeyRecord
import org.signal.libsignal.protocol.state.SessionRecord
import org.signal.libsignal.protocol.state.SignalProtocolStore
import org.signal.libsignal.protocol.state.SignedPreKeyRecord
import java.util.UUID

/**
 * مخزن Signal على الخزنة المشفّرة (المرحلة ١.٦ب).
 *
 * libsignal بيطلب من هالمخزن: مفتاح هويتي، المفاتيح المؤقتة، الجلسات مع الناس،
 * ومفاتيح هوية الناس يلي حكينا معهن. كل شي بقاعدة SQLCipher نفسها، فما في
 * ولا مفتاح بينحفظ برّا الخزنة.
 *
 * كل النداءات بتصير على خيط الخزنة الوحيد (MainActivity.worker)، فما في تضارب.
 */
class VaultStore(private val d: SQLiteDatabase) : SignalProtocolStore {

    companion object {
        /** رَسيل جهاز واحد لكل حساب حالياً. */
        const val DEVICE_ID = 1

        fun createTables(d: SQLiteDatabase) {
            d.execSQL("CREATE TABLE IF NOT EXISTS sessions (addr TEXT PRIMARY KEY, record BLOB NOT NULL)")
            d.execSQL("CREATE TABLE IF NOT EXISTS identities (addr TEXT PRIMARY KEY, key BLOB NOT NULL)")
            d.execSQL(
                "CREATE TABLE IF NOT EXISTS kyber_used (kyber_id INTEGER NOT NULL, signed_id INTEGER NOT NULL, " +
                    "base_key BLOB NOT NULL, PRIMARY KEY (kyber_id, signed_id, base_key))"
            )
            d.execSQL(
                "CREATE TABLE IF NOT EXISTS sender_keys (addr TEXT NOT NULL, dist TEXT NOT NULL, " +
                    "record BLOB NOT NULL, PRIMARY KEY (addr, dist))"
            )
        }

        /** لما ينعمل حساب جديد (مفاتيح جديدة): كل الجلسات القديمة ما عاد إلها قيمة. */
        fun clear(d: SQLiteDatabase) {
            for (t in listOf("sessions", "identities", "kyber_used", "sender_keys")) d.execSQL("DELETE FROM $t")
        }

        fun key(a: SignalProtocolAddress) = "${a.name}.${a.deviceId}"
    }

    private fun meta(k: String): ByteArray? =
        d.rawQuery("SELECT v FROM meta WHERE k = ?", arrayOf(k)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) c.getBlob(0) else null
        }

    private fun blob(sql: String, vararg args: String): ByteArray? =
        d.rawQuery(sql, args).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getBlob(0) else null }

    private fun exists(sql: String, vararg args: String): Boolean =
        d.rawQuery(sql, args).use { it.moveToFirst() }

    private fun replace(table: String, values: ContentValues) {
        d.insertWithOnConflict(table, null, values, SQLiteDatabase.CONFLICT_REPLACE)
    }

    // ───────────── الهوية ─────────────

    override fun getIdentityKeyPair(): IdentityKeyPair =
        IdentityKeyPair(meta("identity_key_pair") ?: throw IllegalStateException("no_identity"))

    override fun getLocalRegistrationId(): Int =
        meta("registration_id")?.let { String(it, Charsets.UTF_8).toInt() }
            ?: throw IllegalStateException("no_registration_id")

    override fun saveIdentity(
        address: SignalProtocolAddress,
        identityKey: IdentityKey,
    ): IdentityKeyStore.IdentityChange {
        val existing = getIdentity(address)
        if (existing == identityKey) return IdentityKeyStore.IdentityChange.NEW_OR_UNCHANGED
        replace("identities", ContentValues().apply {
            put("addr", key(address))
            put("key", identityKey.serialize())
        })
        return if (existing == null) {
            IdentityKeyStore.IdentityChange.NEW_OR_UNCHANGED
        } else {
            IdentityKeyStore.IdentityChange.REPLACED_EXISTING
        }
    }

    /**
     * الثقة: أول مفتاح منشوفه لشخص منثق فيه (متل سيغنال وواتساب).
     * إذا الشخص رجع سجّل (مفتاح جديد)، منقبل رسائله ومنحط تنبيه بالمحادثة
     * «تغيّر مفتاح الأمان» (Chat.kt). مقارنة رمز الأمان يدوياً جاية بمرحلة لاحقة.
     */
    override fun isTrustedIdentity(
        address: SignalProtocolAddress,
        identityKey: IdentityKey,
        direction: IdentityKeyStore.Direction,
    ): Boolean = true

    override fun getIdentity(address: SignalProtocolAddress): IdentityKey? =
        blob("SELECT key FROM identities WHERE addr = ?", key(address))?.let { IdentityKey(it) }

    // ───────────── المفاتيح لمرة وحدة ─────────────

    override fun loadPreKey(preKeyId: Int): PreKeyRecord =
        blob("SELECT record FROM prekeys WHERE id = ?", preKeyId.toString())?.let { PreKeyRecord(it) }
            ?: throw InvalidKeyIdException("no prekey $preKeyId")

    override fun storePreKey(preKeyId: Int, record: PreKeyRecord) =
        replace("prekeys", ContentValues().apply {
            put("id", preKeyId)
            put("record", record.serialize())
        })

    override fun containsPreKey(preKeyId: Int): Boolean =
        exists("SELECT 1 FROM prekeys WHERE id = ?", preKeyId.toString())

    override fun removePreKey(preKeyId: Int) {
        d.delete("prekeys", "id = ?", arrayOf(preKeyId.toString()))
    }

    // ───────────── المفتاح الموقّع ─────────────

    override fun loadSignedPreKey(signedPreKeyId: Int): SignedPreKeyRecord =
        blob("SELECT record FROM signed_prekeys WHERE id = ?", signedPreKeyId.toString())
            ?.let { SignedPreKeyRecord(it) }
            ?: throw InvalidKeyIdException("no signed prekey $signedPreKeyId")

    override fun loadSignedPreKeys(): List<SignedPreKeyRecord> =
        d.rawQuery("SELECT record FROM signed_prekeys", arrayOf<String>()).use { c ->
            val out = mutableListOf<SignedPreKeyRecord>()
            while (c.moveToNext()) out.add(SignedPreKeyRecord(c.getBlob(0)))
            out
        }

    override fun storeSignedPreKey(signedPreKeyId: Int, record: SignedPreKeyRecord) =
        replace("signed_prekeys", ContentValues().apply {
            put("id", signedPreKeyId)
            put("record", record.serialize())
        })

    override fun containsSignedPreKey(signedPreKeyId: Int): Boolean =
        exists("SELECT 1 FROM signed_prekeys WHERE id = ?", signedPreKeyId.toString())

    override fun removeSignedPreKey(signedPreKeyId: Int) {
        d.delete("signed_prekeys", "id = ?", arrayOf(signedPreKeyId.toString()))
    }

    // ───────────── Kyber ─────────────

    override fun loadKyberPreKey(kyberPreKeyId: Int): KyberPreKeyRecord =
        blob("SELECT record FROM kyber_prekeys WHERE id = ?", kyberPreKeyId.toString())
            ?.let { KyberPreKeyRecord(it) }
            ?: throw InvalidKeyIdException("no kyber prekey $kyberPreKeyId")

    override fun loadKyberPreKeys(): List<KyberPreKeyRecord> =
        d.rawQuery("SELECT record FROM kyber_prekeys", arrayOf<String>()).use { c ->
            val out = mutableListOf<KyberPreKeyRecord>()
            while (c.moveToNext()) out.add(KyberPreKeyRecord(c.getBlob(0)))
            out
        }

    override fun storeKyberPreKey(kyberPreKeyId: Int, record: KyberPreKeyRecord) =
        replace("kyber_prekeys", ContentValues().apply {
            put("id", kyberPreKeyId)
            put("record", record.serialize())
        })

    override fun containsKyberPreKey(kyberPreKeyId: Int): Boolean =
        exists("SELECT 1 FROM kyber_prekeys WHERE id = ?", kyberPreKeyId.toString())

    /**
     * Kyber الاحتياطي (last resort) بينستعمل أكتر من مرة، بس نفس «المفتاح الأساسي»
     * من المرسل ما لازم يتكرر (حماية من إعادة إرسال رسالة قديمة لعمل جلسة).
     * Kyber العادي (لمرة وحدة) بينمسح بعد ما ينستعمل.
     */
    override fun markKyberPreKeyUsed(kyberPreKeyId: Int, signedPreKeyId: Int, baseKey: ECPublicKey) {
        val lastResort = d.rawQuery(
            "SELECT last_resort FROM kyber_prekeys WHERE id = ?",
            arrayOf(kyberPreKeyId.toString()),
        ).use { c -> c.moveToFirst() && c.getInt(0) == 1 }
        if (!lastResort) {
            d.delete("kyber_prekeys", "id = ?", arrayOf(kyberPreKeyId.toString()))
            return
        }
        val row = ContentValues().apply {
            put("kyber_id", kyberPreKeyId)
            put("signed_id", signedPreKeyId)
            put("base_key", baseKey.serialize())
        }
        if (d.insertWithOnConflict("kyber_used", null, row, SQLiteDatabase.CONFLICT_IGNORE) == -1L) {
            throw ReusedBaseKeyException("reused base key")
        }
    }

    // ───────────── الجلسات ─────────────

    override fun loadSession(address: SignalProtocolAddress): SessionRecord? =
        blob("SELECT record FROM sessions WHERE addr = ?", key(address))?.let { SessionRecord(it) }

    override fun loadExistingSessions(addresses: List<SignalProtocolAddress>): List<SessionRecord> =
        addresses.map { a -> loadSession(a) ?: throw NoSessionException(a, "no session for $a") }

    override fun getSubDeviceSessions(name: String): List<Int> =
        d.rawQuery("SELECT addr FROM sessions WHERE addr LIKE ?", arrayOf("$name.%")).use { c ->
            val out = mutableListOf<Int>()
            while (c.moveToNext()) {
                val dev = c.getString(0).substringAfterLast('.').toIntOrNull()
                if (dev != null && dev != DEVICE_ID) out.add(dev)
            }
            out
        }

    override fun storeSession(address: SignalProtocolAddress, record: SessionRecord) =
        replace("sessions", ContentValues().apply {
            put("addr", key(address))
            put("record", record.serialize())
        })

    override fun containsSession(address: SignalProtocolAddress): Boolean =
        loadSession(address)?.hasSenderChain() == true

    override fun deleteSession(address: SignalProtocolAddress) {
        d.delete("sessions", "addr = ?", arrayOf(key(address)))
    }

    override fun deleteAllSessions(name: String) {
        d.delete("sessions", "addr LIKE ?", arrayOf("$name.%"))
    }

    // ───────────── مفاتيح المجموعات (للمرحلة ٥) ─────────────

    override fun storeSenderKey(sender: SignalProtocolAddress, distributionId: UUID, record: SenderKeyRecord) =
        replace("sender_keys", ContentValues().apply {
            put("addr", key(sender))
            put("dist", distributionId.toString())
            put("record", record.serialize())
        })

    override fun loadSenderKey(sender: SignalProtocolAddress, distributionId: UUID): SenderKeyRecord? =
        blob(
            "SELECT record FROM sender_keys WHERE addr = ? AND dist = ?",
            key(sender),
            distributionId.toString(),
        )?.let { SenderKeyRecord(it) }
}
