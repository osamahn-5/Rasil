package app.rasil

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabaseCorruptException
import android.database.sqlite.SQLiteException
import android.os.Build
import android.security.keystore.KeyPermanentlyInvalidatedException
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
import java.security.UnrecoverableKeyException
import javax.crypto.AEADBadTagException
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
 * إذا القاعدة أو مفتاحها خربوا عن جد (مثلاً بعد نقل التطبيق لموبايل تاني)، منمسح كل شي
 * والمستخدم بيسجّل من جديد. أحسن من إنو نشتغل بمفاتيح ناقصة.
 * بس أي عطل مؤقت (Keystore مشغول، قراءة ملف، ذاكرة...) ما بيمسح شي: الخطأ بيطلع
 * لفلاتر وهي بتعرض «أعد المحاولة». المسح بيمحي الهوية وكل الرسائل، فلازم نكون متأكدين.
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
            // عطل مؤقت: ما منمسح شي، والخطأ بيرجع لفلاتر (بتعرض «أعد المحاولة»)
            if (!isPermanent(e)) throw e
            // القاعدة أو المفتاح خربانين عن جد: منبلّش من جديد
            wipeFiles(context)
            openWith(dbFile, loadOrCreatePassphrase(keyFile, dbFile))
        }
        createTables(opened)
        db = opened
        return opened
    }

    /** خراب أكيد ودايم بالمفتاح أو بالقاعدة (مش عطل مؤقت). */
    private class VaultCorrupt(what: String, cause: Throwable? = null) : Exception(what, cause)

    /**
     * بس هدول بيعنوا إنو البيانات راحت عن جد وما في أمل نفتحها:
     * - مفتاح الـ Keystore مش موجود أو انلغى نهائياً، أو ملف المفتاح مخربط؛
     * - فك ملف المفتاح فشل بالتحقق (AEADBadTag = مفتاح تاني أو ملف خربان)؛
     * - SQLCipher بيقول إنو الملف مش قاعدة (مفتاح غلط) أو القاعدة خربانة.
     * أي شي تاني (Keystore مشغول، IO، ...) منعتبره مؤقت.
     */
    private val notADbCode = Regex("code 26(?![0-9])")

    private fun isPermanent(e: Throwable): Boolean {
        var t: Throwable? = e
        var depth = 0
        while (t != null && depth < 8) {
            when (t) {
                is VaultCorrupt, is KeyPermanentlyInvalidatedException, is AEADBadTagException,
                is SQLiteDatabaseCorruptException -> return true
                is SQLiteException -> {
                    val m = t.message?.lowercase() ?: ""
                    // SQLITE_NOTADB (26): المفتاح غلط أو الملف مش قاعدة.
                    // (انتبه: «code 261» = BUSY_RECOVERY مؤقت، فمنطابق 26 بالضبط)
                    if ("file is not a database" in m || "sqlite_notadb" in m || notADbCode.containsMatchIn(m)) return true
                }
            }
            t = t.cause
            depth++
        }
        return false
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
        try {
            d.rawQuery("SELECT count(*) FROM sqlite_master", arrayOf<String>()).use { it.moveToFirst() }
        } catch (e: Exception) {
            try {
                d.close()
            } catch (_: Exception) {
            }
            throw e
        }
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

    /**
     * مفتاح Keystore جديد لملف مفتاح جديد. ما في ملف مفتاح قديم، فأي مفتاح قديم
     * بنفس الاسم ما إلو لزوم (وممكن يكون خربان): منمسحه ومنعمل واحد نضيف.
     */
    private fun newKeystoreKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (ks.containsAlias(KEYSTORE_ALIAS)) ks.deleteEntry(KEYSTORE_ALIAS)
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

    /**
     * مفتاح الـ Keystore الموجود (لفك ملف مفتاح موجود). ما منعمل واحد جديد هون:
     * إذا راح، الملف ما عاد بينفك أبداً (خراب دايم).
     */
    private fun existingKeystoreKey(): SecretKey {
        var last: UnrecoverableKeyException? = null
        for (attempt in 1..3) {
            val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            try {
                return ks.getKey(KEYSTORE_ALIAS, null) as? SecretKey
                    ?: throw VaultCorrupt("keystore_key_missing")
            } catch (e: UnrecoverableKeyException) {
                // أحياناً الـ Keystore بيرجّع هالخطأ لعطل مؤقت: منجرّب كمان مرتين
                if (isTransientKeystore(e)) throw IllegalStateException("keystore_busy", e)
                last = e
                if (attempt < 3) Thread.sleep(150L * attempt)
            }
        }
        throw VaultCorrupt("keystore_key_unrecoverable", last)
    }

    /** أندرويد ١٣+ بيقلنا صراحةً إذا خطأ الـ Keystore مؤقت. */
    private fun isTransientKeystore(e: Throwable): Boolean {
        if (Build.VERSION.SDK_INT < 33) return false
        var t: Throwable? = e
        while (t != null) {
            if (t is KeyPermanentlyInvalidatedException) return false
            if (t is android.security.KeyStoreException && t.isTransientFailure) return true
            t = t.cause
        }
        return false
    }

    /** بيقرا مفتاح القاعدة (بيفكه بالـ Keystore)، أو بيعمل واحد جديد لقاعدة جديدة. */
    private fun loadOrCreatePassphrase(keyFile: File, dbFile: File): ByteArray {
        if (keyFile.exists()) {
            // خطأ قراءة (IO) = مؤقت، بيطلع متل ما هو
            val blob = keyFile.readBytes()
            // الصيغة: [طول IV][IV][مشفّر ٣٢ بايت + ١٦ تحقق]
            val ivLen = if (blob.isNotEmpty()) blob[0].toInt() else -1
            if (ivLen < 12 || ivLen > 32 || blob.size < 1 + ivLen + 17) throw VaultCorrupt("key_file_malformed")
            val iv = blob.copyOfRange(1, 1 + ivLen)
            val ct = blob.copyOfRange(1 + ivLen, blob.size)
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            // KeyPermanentlyInvalidatedException من init، وAEADBadTagException من doFinal = دايم
            c.init(Cipher.DECRYPT_MODE, existingKeystoreKey(), GCMParameterSpec(128, iv))
            return c.doFinal(ct)
        }
        // ما في مفتاح: أي قاعدة قديمة ما عاد فينا نفتحها
        dbFile.delete()
        val pass = ByteArray(32).also { random.nextBytes(it) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, newKeystoreKey())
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

    // ───────────── صيانة المفاتيح (المرحلة ٣): تعبئة وتدوير ─────────────

    /** أكتر عدد مفاتيح لمرة وحدة منخليه محلياً (يلي ما انطلبت بتضل لحتى تنطلب). */
    private const val MAX_LOCAL_PREKEYS = 400

    /** كم مفتاح موقّع قديم منخلّي (لرسائل وصلت مبنية عليه قبل التدوير). */
    private const val KEEP_SIGNED = 3

    /**
     * مفاتيح جديدة لمرة وحدة: بتنحفظ هون أول (الخاصة)، وبيرجع العام بس ليرتفع.
     * إذا الرفع فشل، المفاتيح الزايدة هون ما بتضر.
     */
    @Synchronized
    fun newPreKeys(context: Context, count: Int): List<Map<String, Any>> {
        val d = open(context)
        if (getText(d, "account_id") == null) return emptyList()
        val have = d.rawQuery("SELECT COUNT(*) FROM prekeys", arrayOf<String>()).use { c ->
            if (c.moveToFirst()) c.getInt(0) else 0
        }
        val n = count.coerceIn(0, 100).coerceAtMost(MAX_LOCAL_PREKEYS - have)
        if (n <= 0) return emptyList()
        val out = mutableListOf<Map<String, Any>>()
        d.beginTransaction()
        try {
            var next = getText(d, "next_prekey_id")?.toIntOrNull() ?: (random.nextInt(0xFFFFFF) + 1)
            repeat(n) {
                // الأرقام بتلف بعد 0xFFFFFF، ومنتخطّى أي رقم لسا موجود
                if (next > 0xFFFFFF || next < 1) next = 1
                while (d.rawQuery("SELECT 1 FROM prekeys WHERE id = ?", arrayOf(next.toString())).use { it.moveToFirst() }) {
                    next = if (next >= 0xFFFFFF) 1 else next + 1
                }
                val pair = ECKeyPair.generate()
                d.insertOrThrow("prekeys", null, ContentValues().apply {
                    put("id", next)
                    put("record", PreKeyRecord(next, pair).serialize())
                })
                out.add(mapOf("id" to next, "public_key" to b64(pair.publicKey.serialize())))
                next++
            }
            putText(d, "next_prekey_id", next.toString())
            d.setTransactionSuccessful()
        } finally {
            d.endTransaction()
        }
        return out
    }

    /** بدنا نفحص المفاتيح عالسيرفر؟ (مرة باليوم بالكتير، فما في طلبات زايدة). */
    @Synchronized
    fun keysCheckDue(context: Context, everyMs: Long): Boolean {
        val d = open(context)
        if (getText(d, "account_id") == null) return false
        val last = getText(d, "keys_checked_at")?.toLongOrNull() ?: 0L
        val now = System.currentTimeMillis()
        // ساعة الموبايل رجعت لورا: منعتبره مستحق
        return last > now || now - last >= everyMs
    }

    @Synchronized
    fun keysChecked(context: Context) {
        putText(open(context), "keys_checked_at", System.currentTimeMillis().toString())
    }

    /** عمر المفتاح الموقّع الأحدث (بالميلي ثانية)، أو -1 إذا ما في. */
    @Synchronized
    fun signedPreKeyAge(context: Context): Long {
        val d = open(context)
        val newest = newestSignedTs(d) ?: return -1
        return (System.currentTimeMillis() - newest).coerceAtLeast(0)
    }

    private fun newestSignedTs(d: SQLiteDatabase): Long? =
        d.rawQuery("SELECT record FROM signed_prekeys", arrayOf<String>()).use { c ->
            var best: Long? = null
            while (c.moveToNext()) {
                val ts = try {
                    SignedPreKeyRecord(c.getBlob(0)).timestamp
                } catch (_: Exception) {
                    continue
                }
                if (best == null || ts > best) best = ts
            }
            best
        }

    /**
     * مفتاح موقّع جديد (تدوير كل ٣٠ يوم): بينحفظ هون، والقديم بيضل شوي
     * (آخر [KEEP_SIGNED]) لرسائل انبعتت عليه قبل ما يوصل الجديد للسيرفر.
     */
    @Synchronized
    fun newSignedPreKey(context: Context): Map<String, Any>? {
        val d = open(context)
        if (getText(d, "account_id") == null) return null
        val identity = getBlob(d, "identity_key_pair")?.let { IdentityKeyPair(it) } ?: return null
        val pair = ECKeyPair.generate()
        val sig = identity.privateKey.calculateSignature(pair.publicKey.serialize())
        val now = System.currentTimeMillis()
        d.beginTransaction()
        try {
            var id = random.nextInt(0xFFFFFF) + 1
            while (d.rawQuery("SELECT 1 FROM signed_prekeys WHERE id = ?", arrayOf(id.toString())).use { it.moveToFirst() }) {
                id = random.nextInt(0xFFFFFF) + 1
            }
            d.insertOrThrow("signed_prekeys", null, ContentValues().apply {
                put("id", id)
                put("record", SignedPreKeyRecord(id, now, pair, sig).serialize())
            })
            // منخلي الأحدث بس
            val all = d.rawQuery("SELECT id, record FROM signed_prekeys", arrayOf<String>()).use { c ->
                val l = mutableListOf<Pair<Int, Long>>()
                while (c.moveToNext()) {
                    val ts = try {
                        SignedPreKeyRecord(c.getBlob(1)).timestamp
                    } catch (_: Exception) {
                        0L
                    }
                    l.add(c.getInt(0) to ts)
                }
                l
            }
            for ((old, _) in all.sortedByDescending { it.second }.drop(KEEP_SIGNED)) {
                d.delete("signed_prekeys", "id = ?", arrayOf(old.toString()))
            }
            d.setTransactionSuccessful()
            return mapOf(
                "id" to id,
                "public_key" to b64(pair.publicKey.serialize()),
                "signature" to b64(sig),
            )
        } finally {
            d.endTransaction()
        }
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
