package app.rasil

import android.content.ContentValues
import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import net.zetetic.database.DatabaseErrorHandler
import net.zetetic.database.sqlcipher.SQLiteDatabase
import org.signal.libsignal.protocol.IdentityKeyPair
import org.signal.libsignal.protocol.ecc.ECKeyPair
import org.signal.libsignal.protocol.kem.KEMKeyPair
import org.signal.libsignal.protocol.kem.KEMKeyType
import org.signal.libsignal.protocol.state.KyberPreKeyRecord
import org.signal.libsignal.protocol.state.PreKeyRecord
import org.signal.libsignal.protocol.state.SignedPreKeyRecord
import java.io.File
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * خزنة رَسيل على الموبايل (المرحلة ١.٤).
 *
 * - قاعدة بيانات مشفّرة بالكامل (SQLCipher) بمجلد ما بينعمله نسخ احتياطي.
 * - مفتاح القاعدة: ٣٢ بايت عشوائية، محفوظة مشفّرة بمفتاح Android Keystore
 *   (مفتاح الـ Keystore ما بيطلع من شريحة الأمان بالموبايل أبداً).
 * - جوّاها: مفاتيح Signal الخاصة، ورقم الحساب، وكلمة سر الجهاز، والاسم.
 *
 * إذا القاعدة أو مفتاحها خربوا (مثلاً بعد نقل التطبيق لموبايل تاني)، منمسح كل شي
 * والمستخدم بيسجّل من جديد. أحسن من إنو نشتغل بمفاتيح ناقصة.
 */
object Vault {

    private const val DB_NAME = "rasil.db"
    private const val KEY_FILE = "rasil.db.key"
    private const val KEYSTORE_ALIAS = "rasil_db_key"
    private const val ONE_TIME_PREKEYS = 20

    private val random = SecureRandom()
    private var db: SQLiteDatabase? = null
    private var libLoaded = false

    // ───────────── فتح القاعدة ─────────────

    @Synchronized
    private fun open(context: Context): SQLiteDatabase {
        db?.let { return it }
        if (!libLoaded) {
            System.loadLibrary("sqlcipher")
            libLoaded = true
        }
        val dir = context.noBackupFilesDir
        val dbFile = File(dir, DB_NAME)
        val keyFile = File(dir, KEY_FILE)

        val opened = try {
            openWith(dbFile, loadOrCreatePassphrase(keyFile, dbFile))
        } catch (e: Exception) {
            // القاعدة أو المفتاح خربانين: منبلّش من جديد
            wipeFiles(context)
            openWith(dbFile, loadOrCreatePassphrase(keyFile, dbFile))
        }
        createTables(opened)
        db = opened
        return opened
    }

    private fun openWith(file: File, passphrase: ByteArray): SQLiteDatabase {
        // مفتاح خام بصيغة x'...' (بدون اشتقاق بطيء، لأنو أصلاً عشوائي ٢٥٦ بت)
        val raw = "x'${hex(passphrase)}'".toByteArray(Charsets.US_ASCII)
        val d = SQLiteDatabase.openOrCreateDatabase(
            file,
            raw,
            null as SQLiteDatabase.CursorFactory?,
            null as DatabaseErrorHandler?,
        )
        raw.fill(0)
        passphrase.fill(0)
        // بيتأكد إنو المفتاح صح (بيرمي خطأ إذا غلط)
        d.rawQuery("SELECT count(*) FROM sqlite_master", arrayOf<String>()).use { it.moveToFirst() }
        return d
    }

    private fun createTables(d: SQLiteDatabase) {
        d.execSQL("CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v BLOB)")
        d.execSQL("CREATE TABLE IF NOT EXISTS prekeys (id INTEGER PRIMARY KEY, record BLOB NOT NULL)")
        d.execSQL("CREATE TABLE IF NOT EXISTS signed_prekeys (id INTEGER PRIMARY KEY, record BLOB NOT NULL)")
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS kyber_prekeys (id INTEGER PRIMARY KEY, record BLOB NOT NULL, " +
                "last_resort INTEGER NOT NULL DEFAULT 0)"
        )
        // ١.٦ب: الجلسات والمحادثات والرسائل (Chat.kt وVaultStore.kt)
        Chat.createTables(d)
    }

    /** القاعدة المفتوحة (لـ Chat.kt). */
    @Synchronized
    fun database(context: Context): SQLiteDatabase = open(context)

    // ───────────── مفتاح القاعدة بـ Keystore ─────────────

    private fun keystoreKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(KEYSTORE_ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(
                KEYSTORE_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    /** بيقرا مفتاح القاعدة (بيفكه بالـ Keystore)، أو بيعمل واحد جديد لقاعدة جديدة. */
    private fun loadOrCreatePassphrase(keyFile: File, dbFile: File): ByteArray {
        if (keyFile.exists()) {
            val blob = keyFile.readBytes()
            val ivLen = blob[0].toInt()
            val iv = blob.copyOfRange(1, 1 + ivLen)
            val ct = blob.copyOfRange(1 + ivLen, blob.size)
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.DECRYPT_MODE, keystoreKey(), GCMParameterSpec(128, iv))
            return c.doFinal(ct)
        }
        // ما في مفتاح: أي قاعدة قديمة ما عاد فينا نفتحها
        dbFile.delete()
        val pass = ByteArray(32).also { random.nextBytes(it) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, keystoreKey())
        val iv = c.iv
        val ct = c.doFinal(pass)
        val tmp = File(keyFile.parentFile, "$KEY_FILE.tmp")
        tmp.writeBytes(byteArrayOf(iv.size.toByte()) + iv + ct)
        tmp.renameTo(keyFile)
        return pass
    }

    private fun wipeFiles(context: Context) {
        val dir = context.noBackupFilesDir
        for (name in listOf(DB_NAME, "$DB_NAME-journal", "$DB_NAME-wal", "$DB_NAME-shm", KEY_FILE)) {
            File(dir, name).delete()
        }
        try {
            KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(KEYSTORE_ALIAS)
        } catch (_: Exception) {
        }
    }

    // ───────────── قيم بسيطة ─────────────

    private fun getText(d: SQLiteDatabase, k: String): String? =
        d.rawQuery("SELECT v FROM meta WHERE k = ?", arrayOf(k)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) String(c.getBlob(0), Charsets.UTF_8) else null
        }

    private fun getBlob(d: SQLiteDatabase, k: String): ByteArray? =
        d.rawQuery("SELECT v FROM meta WHERE k = ?", arrayOf(k)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) c.getBlob(0) else null
        }

    private fun put(d: SQLiteDatabase, k: String, v: ByteArray) {
        d.insertWithOnConflict(
            "meta",
            null,
            ContentValues().apply {
                put("k", k)
                put("v", v)
            },
            SQLiteDatabase.CONFLICT_REPLACE,
        )
    }

    private fun putText(d: SQLiteDatabase, k: String, v: String) = put(d, k, v.toByteArray(Charsets.UTF_8))

    private fun remove(d: SQLiteDatabase, vararg keys: String) {
        for (k in keys) d.delete("meta", "k = ?", arrayOf(k))
    }

    // ───────────── الأوامر يلي بتجي من فلاتر ─────────────

    /** حالة التسجيل وقت فتح التطبيق. */
    @Synchronized
    fun state(context: Context): Map<String, Any?> {
        val d = open(context)
        val accountId = getText(d, "account_id")
        return mapOf(
            "registered" to (accountId != null),
            "account_id" to accountId,
            "phone" to getText(d, "phone"),
            "name" to getText(d, "name"),
            "ticket" to getText(d, "ticket"),
        )
    }

    /** بعد ما الرمز طلع صح: منحفظ الرقم والتذكرة (لحد ما ينعمل الحساب). */
    @Synchronized
    fun setPending(context: Context, phone: String, ticket: String) {
        val d = open(context)
        d.beginTransaction()
        try {
            remove(d, "account_id", "auth_secret")
            putText(d, "phone", phone)
            putText(d, "ticket", ticket)
            d.setTransactionSuccessful()
        } finally {
            d.endTransaction()
        }
    }

    /**
     * بيولّد مفاتيح جديدة كلها (الهوية، الموقّع، Kyber، و٢٠ لمرة وحدة) وكلمة سر الجهاز،
     * وبيحفظ الخاصة بالقاعدة المشفّرة. بيرجّع العامة بس (لترتفع عالسيرفر).
     */
    @Synchronized
    fun prepareKeys(context: Context): Map<String, Any> {
        val d = open(context)
        val identity = IdentityKeyPair.generate()
        val registrationId = random.nextInt(16380) + 1
        val now = System.currentTimeMillis()

        val signedId = random.nextInt(0xFFFFFF) + 1
        val signed = ECKeyPair.generate()
        val signedSig = identity.privateKey.calculateSignature(signed.publicKey.serialize())

        val kyberId = random.nextInt(0xFFFFFF) + 1
        val kyber = KEMKeyPair.generate(KEMKeyType.KYBER_1024)
        val kyberSig = identity.privateKey.calculateSignature(kyber.publicKey.serialize())

        val firstPreKey = random.nextInt(0xFFFFFF - ONE_TIME_PREKEYS) + 1
        val preKeys = (0 until ONE_TIME_PREKEYS).map { firstPreKey + it to ECKeyPair.generate() }

        val secret = ByteArray(32).also { random.nextBytes(it) }
        val authSecret = Base64.encodeToString(secret, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
        secret.fill(0)

        d.beginTransaction()
        try {
            d.execSQL("DELETE FROM prekeys")
            d.execSQL("DELETE FROM signed_prekeys")
            d.execSQL("DELETE FROM kyber_prekeys")
            // مفاتيح جديدة = هوية جديدة: الجلسات والمحادثات القديمة ما عاد بتشتغل
            Chat.clear(d)
            remove(d, "account_id")
            put(d, "identity_key_pair", identity.serialize())
            putText(d, "registration_id", registrationId.toString())
            putText(d, "auth_secret", authSecret)
            putText(d, "next_prekey_id", (firstPreKey + ONE_TIME_PREKEYS).toString())
            d.insertOrThrow("signed_prekeys", null, ContentValues().apply {
                put("id", signedId)
                put("record", SignedPreKeyRecord(signedId, now, signed, signedSig).serialize())
            })
            d.insertOrThrow("kyber_prekeys", null, ContentValues().apply {
                put("id", kyberId)
                put("record", KyberPreKeyRecord(kyberId, now, kyber, kyberSig).serialize())
                put("last_resort", 1)
            })
            for ((id, pair) in preKeys) {
                d.insertOrThrow("prekeys", null, ContentValues().apply {
                    put("id", id)
                    put("record", PreKeyRecord(id, pair).serialize())
                })
            }
            d.setTransactionSuccessful()
        } finally {
            d.endTransaction()
        }

        return mapOf(
            "registration_id" to registrationId,
            "identity_key" to b64(identity.publicKey.serialize()),
            "signed_prekey" to mapOf(
                "id" to signedId,
                "public_key" to b64(signed.publicKey.serialize()),
                "signature" to b64(signedSig),
            ),
            "kyber_last_resort" to mapOf(
                "id" to kyberId,
                "public_key" to b64(kyber.publicKey.serialize()),
                "signature" to b64(kyberSig),
            ),
            "one_time_prekeys" to preKeys.map { (id, pair) ->
                mapOf("id" to id, "public_key" to b64(pair.publicKey.serialize()))
            },
            "auth_secret" to authSecret,
        )
    }

    /** السيرفر عمل الحساب: منحفظ رقمه ومنمسح التذكرة. */
    @Synchronized
    fun finish(context: Context, accountId: String, name: String) {
        val d = open(context)
        d.beginTransaction()
        try {
            putText(d, "account_id", accountId)
            putText(d, "name", name)
            remove(d, "ticket")
            d.setTransactionSuccessful()
        } finally {
            d.endTransaction()
        }
    }

    /** رقم الحساب وكلمة سر الجهاز (للاتصال بالسيرفر، ١.٥). بيرجّع null إذا لسا مو مسجّل. */
    @Synchronized
    fun credentials(context: Context): Map<String, String>? {
        val d = open(context)
        val id = getText(d, "account_id") ?: return null
        val secret = getText(d, "auth_secret") ?: return null
        return mapOf("account_id" to id, "auth_secret" to secret)
    }

    @Synchronized
    fun setName(context: Context, name: String) = putText(open(context), "name", name)

    /** بيمسح كل شي (تسجيل من جديد). */
    @Synchronized
    fun reset(context: Context) {
        try {
            db?.close()
        } catch (_: Exception) {
        }
        db = null
        wipeFiles(context)
    }

    /** فحص للخزنة (بيظهر بشاشة «فحص التشفير»). */
    @Synchronized
    fun check(context: Context): List<Pair<Boolean, String>> {
        val out = mutableListOf<Pair<Boolean, String>>()
        val d = try {
            open(context)
        } catch (e: Exception) {
            out.add(false to "تعذّر فتح قاعدة البيانات: ${e.javaClass.simpleName}")
            return out
        }
        val file = File(context.noBackupFilesDir, DB_NAME)
        val header = file.inputStream().use { s -> ByteArray(16).also { s.read(it) } }
        val plain = String(header, Charsets.US_ASCII).startsWith("SQLite format 3")
        out.add(!plain to if (plain) "قاعدة البيانات غير مشفّرة" else "قاعدة البيانات مشفّرة (SQLCipher)")
        val inKeystore = try {
            KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.containsAlias(KEYSTORE_ALIAS)
        } catch (_: Exception) {
            false
        }
        out.add(inKeystore to if (inKeystore) "مفتاح القاعدة محمي في Keystore" else "مفتاح Keystore غير موجود")
        val identity = getBlob(d, "identity_key_pair")
        val registered = getText(d, "account_id") != null
        if (identity != null) {
            val ok = try {
                IdentityKeyPair(identity)
                true
            } catch (_: Exception) {
                false
            }
            out.add(ok to if (ok) "مفتاح الهوية محفوظ على هذا الجهاز فقط" else "مفتاح الهوية تالف")
        }
        out.add(true to if (registered) "الحساب مسجّل على الخادم" else "لم يُنشأ الحساب بعد")
        return out
    }

    // ───────────── أدوات ─────────────

    private fun b64(bytes: ByteArray): String = Base64.encodeToString(bytes, Base64.NO_WRAP)

    private fun hex(bytes: ByteArray): String {
        val chars = "0123456789abcdef"
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            sb.append(chars[(b.toInt() shr 4) and 0xF])
            sb.append(chars[b.toInt() and 0xF])
        }
        return sb.toString()
    }
}
