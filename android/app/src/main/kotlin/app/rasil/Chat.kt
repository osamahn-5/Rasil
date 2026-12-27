package app.rasil

import android.content.ContentValues
import android.content.Context
import android.util.Base64
import net.zetetic.database.sqlcipher.SQLiteDatabase
import org.json.JSONArray
import org.json.JSONObject
import org.signal.libsignal.protocol.DuplicateMessageException
import org.signal.libsignal.protocol.IdentityKey
import org.signal.libsignal.protocol.SessionBuilder
import org.signal.libsignal.protocol.SessionCipher
import org.signal.libsignal.protocol.SignalProtocolAddress
import org.signal.libsignal.protocol.ecc.ECPublicKey
import org.signal.libsignal.protocol.kem.KEMPublicKey
import org.signal.libsignal.protocol.message.CiphertextMessage
import org.signal.libsignal.protocol.message.PreKeySignalMessage
import org.signal.libsignal.protocol.message.SignalMessage
import org.signal.libsignal.protocol.state.PreKeyBundle
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID

/**
 * المحادثات والرسائل (المرحلة ١.٦ب). كل شي بالخزنة المشفّرة.
 *
 * شو بيمرق جوّا التشفير (السيرفر ما بيشوف ولا شي منه):
 *   نص:        {"k":"t","c":5,"x":"...","ts":1700000000000,"p":"+963...","n":"الاسم"}
 *   علامات:    {"k":"r","s":"d"|"r","ids":[...]}   d = وصلت، r = انقرت
 *   إعادة:     {"k":"rt","ids":[...]}              ما قدرت فك هدول، ابعتن من جديد
 * أي نوع منعرفوش (من نسخة أحدث) منتجاهله بهدوء.
 *
 * الرسالة قبل التشفير بتتعبّى لمضاعفات ١٦٠ بايت، حتى طولها ما يفضح شي.
 * الشي يلي بيروح عالسيرفر: بايت النوع (٣ = أول رسالة، ٢ = عادية) + الرسالة المشفّرة.
 *
 * الترتيب: كل رسالة إلها رقم تسلسلي «c» بالمحادثة من المرسل. إذا وصلت رسالة
 * رقمها أصغر من رسالة وصلت قبلها، منحطها بمكانها الصح (عمود pos).
 */
object Chat {

    private const val PAD = 160
    internal const val MAX_TEXT = 4000
    internal const val TYPE_PREKEY = 3
    internal const val TYPE_NORMAL = 2

    // حالات رسائلي
    const val PENDING = 0
    const val SENT = 1
    const val DELIVERED = 2
    const val READ = 3
    const val FAILED = -1

    // نوع الرسالة بالجدول
    internal const val IN = 0
    internal const val MINE = 1
    internal const val SYSTEM = 2

    // حالة الشخص عندي (الدفعة ١)
    const val STATE_REQUEST = 0 // طلب مراسلة: ما بيعرف إني قريت، وما بيشوف آخر ظهوري
    const val STATE_OK = 1 // جهة اتصال
    const val STATE_BLOCKED = 2 // محظور

    // رمز الأمان (المرحلة ٣)
    const val SAFETY_NONE = 0 // ما تحقّقت
    const val SAFETY_VERIFIED = 1 // تحقّقت (قارنت الأرقام)
    const val SAFETY_CHANGED = 2 // تغيّر بعد ما تحقّقت: الإرسال موقوف لحتى أأكّد

    // التعديل والحذف عند الجميع: خلال ٢٤ ساعة (و١٠ دقايق سماح لفرق الساعات)
    internal const val EDIT_WINDOW_MS = 24L * 60 * 60 * 1000
    internal const val EDIT_GRACE_MS = 10L * 60 * 1000

    // الدفعة ٢: الوسائط
    private val MEDIA_KINDS = setOf("image", "video", "voice", "file")

    // الرسائل المؤقتة: مدة الحذف (ثواني). ٠ = متوقفة. ٢٤ ساعة / ٧ أيام / ٩٠ يوم
    val TTL_CHOICES = setOf(0L, 86_400L, 604_800L, 7_776_000L)
    internal const val MAX_TTL = 7_776_000L
    private const val MAX_THUMB = 12_000
    private const val MAX_MEDIA = 100L * 1024 * 1024
    private val v4Re = Regex("^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
    const val M_REMOTE = 0 // عند السيرفر، لسا ما نزل
    const val M_SENDING = 1 // عم ينرفع (أو انقطع بالنص)
    const val M_READY = 2 // عندي ومشفّر
    const val M_FAILED = -1 // ما نرفع / ما عاد موجود عالسيرفر
    const val M_GONE = -2 // من نسخة احتياطية بلا وسائط: الملف مش عندي

    /** حبر سري: النص مغطّى لحتى يلمسه المستلم. بالإشعار والقائمة والاقتباس منعرض [INK_LABEL] بس. */
    const val FX_INK = 1
    const val INK_LABEL = "✨ رسالة بالحبر السري"

    /** لعبة (Games.kt): body فيه حالتها، فما منعرضه كنص أبداً. */
    const val FX_GAME = 2

    /** لعبة «متخفّي» بمجموعة (Mutakhaffi.kt): متل [FX_GAME]، body فيه حالتها. */
    const val FX_MT = 3

    /** رسائل ثنائية بتخص مجموعة (مفاتيح وأدوار لعبة): بتروح لأعضاء ممكن ما يكونوا جهات اتصال. */
    internal val GROUP_KINDS = setOf("gk", "gkr", "gr", "grr")

    /** نص بديل للرسائل يلي ما لازم يطلع body تبعها (null = عادية). */
    private fun fxLabel(fx: Int): String? = when (fx) {
        FX_INK -> INK_LABEL
        FX_GAME -> Games.LABEL
        FX_MT -> Mutakhaffi.LABEL
        else -> null
    }

    /** المؤثر من رسالة واصلة أو من نسخة احتياطية (يلي ما منعرفه = بلا مؤثر). */
    internal fun fxOf(v: Int): Int = if (v == FX_INK) FX_INK else 0

    fun createTables(d: SQLiteDatabase) {
        VaultStore.createTables(d)
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS contacts (peer TEXT PRIMARY KEY, phone TEXT, name TEXT, " +
                "verified INTEGER NOT NULL DEFAULT 0, next_c INTEGER NOT NULL DEFAULT 1, unread INTEGER NOT NULL DEFAULT 0, " +
                "last_pos REAL NOT NULL DEFAULT 0, last_ts INTEGER NOT NULL DEFAULT 0)"
        )
        d.execSQL("CREATE INDEX IF NOT EXISTS contacts_phone ON contacts(phone)")
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS messages (id TEXT PRIMARY KEY, peer TEXT NOT NULL, " +
                "dir INTEGER NOT NULL, c INTEGER NOT NULL DEFAULT 0, body TEXT NOT NULL, " +
                "ts INTEGER NOT NULL, status INTEGER NOT NULL DEFAULT 0, pos REAL NOT NULL)"
        )
        d.execSQL("CREATE INDEX IF NOT EXISTS messages_peer_pos ON messages(peer, pos)")
        // الشي يلي ناطر ينبعت، بالترتيب. «tried» = انشفّر وانبعت مرة (ما منضيف عليه)
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS outbox (seq INTEGER PRIMARY KEY AUTOINCREMENT, " +
                "id TEXT NOT NULL UNIQUE, peer TEXT NOT NULL, kind TEXT NOT NULL, " +
                "content TEXT NOT NULL, tried INTEGER NOT NULL DEFAULT 0)"
        )
        // رسائل وصلتنا وما قدرنا نفكها (منطلب إعادتها)
        d.execSQL("CREATE TABLE IF NOT EXISTS failed_in (id TEXT PRIMARY KEY, peer TEXT NOT NULL)")
        // الدفعة ١: الرد، التعديل، الحذف عند الجميع، الطلبات والحظر
        addColumn(d, "messages", "reply_to", "TEXT")
        addColumn(d, "messages", "edited", "INTEGER NOT NULL DEFAULT 0")
        addColumn(d, "messages", "deleted", "INTEGER NOT NULL DEFAULT 0")
        addColumn(d, "contacts", "state", "INTEGER NOT NULL DEFAULT 1")
        // الدفعة ٢: الوسائط (JSON فيه المفتاح، وما بيطلع لفلاتر) وحالة الملف
        addColumn(d, "messages", "media", "TEXT")
        addColumn(d, "messages", "mstate", "INTEGER NOT NULL DEFAULT 0")
        // كتم إشعارات محادثة (الرسائل بتوصل عادي، بس بلا إشعار؛ المكالمات بترن)
        addColumn(d, "contacts", "muted", "INTEGER NOT NULL DEFAULT 0")
        // رمز الأمان: SAFETY_NONE / SAFETY_VERIFIED / SAFETY_CHANGED
        addColumn(d, "contacts", "safety", "INTEGER NOT NULL DEFAULT 0")
        // سجل المكالمات: فهرس صغير على سطور النظام بس (منها سطور المكالمات)
        d.execSQL("CREATE INDEX IF NOT EXISTS messages_sys_ts ON messages(ts) WHERE dir = $SYSTEM")
        // الدفعة ٤: الرسائل المؤقتة (مدة المحادثة، ووقت حذف كل رسالة)
        addColumn(d, "contacts", "ttl", "INTEGER NOT NULL DEFAULT 0")
        addColumn(d, "messages", "expires", "INTEGER NOT NULL DEFAULT 0")
        d.execSQL("CREATE INDEX IF NOT EXISTS messages_exp ON messages(expires) WHERE expires > 0")
        // الدفعة ٥: محادثة مخفية (ما بتطلع بالقائمة، وإشعارها بلا اسم ولا نص)
        addColumn(d, "contacts", "hidden", "INTEGER NOT NULL DEFAULT 0")
        // الدفعة ٦: المجموعات (المحادثة صف بـ contacts نوعه 1، ورسائلها فيها مين بعت)
        addColumn(d, "contacts", "kind", "INTEGER NOT NULL DEFAULT 0")
        addColumn(d, "messages", "sender", "TEXT")
        // المرحلة ٧: مؤثر الرسالة (FX_INK = حبر سري)
        addColumn(d, "messages", "fx", "INTEGER NOT NULL DEFAULT 0")
        Groups.createTables(d)
        Mutakhaffi.createTables(d)
        repairOrder(d)
    }

    private fun addColumn(d: SQLiteDatabase, table: String, col: String, def: String) {
        val has = d.rawQuery("PRAGMA table_info($table)", arrayOf<String>()).use { c ->
            var found = false
            while (c.moveToNext()) if (c.getString(1) == col) found = true
            found
        }
        if (!has) d.execSQL("ALTER TABLE $table ADD COLUMN $col $def")
    }

    // قائمة جهات الاتصال والمحظورين عند السيرفر لازم تتحدّث
    internal fun peersDirty(d: SQLiteDatabase) {
        d.execSQL("DELETE FROM meta WHERE k = 'peers_synced'")
    }

    internal fun stateOf(d: SQLiteDatabase, peer: String): Int? =
        d.rawQuery("SELECT state FROM contacts WHERE peer = ?", arrayOf(peer)).use { c ->
            if (c.moveToFirst()) c.getInt(0) else null
        }

    /**
     * إصلاح لمرة وحدة (dev-69): النسخ القديمة كانت تحط الرسالة الواردة حسب عدّاد المرسل،
     * فإذا الطرف التاني رجع سجّل (العدّاد رجع من الصفر)، رسائله الجديدة كانت تنحشر
     * بنص المحادثة القديمة وما تبيّن تحت. هون منرجّع ترتيب كل محادثة حسب الوقت.
     */
    private fun repairOrder(d: SQLiteDatabase) {
        val done = d.rawQuery("SELECT 1 FROM meta WHERE k = 'chat_order_v2'", arrayOf<String>()).use { it.moveToFirst() }
        if (done) return
        d.beginTransaction()
        try {
            val peers = d.rawQuery("SELECT DISTINCT peer FROM messages", arrayOf<String>()).use { c ->
                val out = mutableListOf<String>()
                while (c.moveToNext()) out.add(c.getString(0))
                out
            }
            for (peer in peers) reorderByTime(d, peer)
            d.execSQL("INSERT OR REPLACE INTO meta (k, v) VALUES ('chat_order_v2', X'31')")
            d.setTransactionSuccessful()
        } finally {
            d.endTransaction()
        }
    }

    /** ترتيب محادثة ثنائية كلها حسب الوقت (الإصلاح فوق، وبعد دمج نسخة احتياطية). */
    internal fun reorderByTime(d: SQLiteDatabase, peer: String) {
        val ids = d.rawQuery(
            "SELECT id FROM messages WHERE peer = ? ORDER BY ts ASC, pos ASC",
            arrayOf(peer),
        ).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }
        ids.forEachIndexed { i, id ->
            d.execSQL("UPDATE messages SET pos = ? WHERE id = ?", arrayOf<Any>((i + 1).toDouble(), id))
        }
        d.execSQL("UPDATE contacts SET last_pos = ? WHERE peer = ?", arrayOf<Any>(ids.size.toDouble(), peer))
    }

    /** حساب جديد = مفاتيح جديدة: كل المحادثات القديمة ما عاد فينا نكمّلها. */
    fun clear(d: SQLiteDatabase) {
        VaultStore.clear(d)
        for (t in listOf("contacts", "messages", "outbox", "failed_in")) d.execSQL("DELETE FROM $t")
        Groups.clear(d)
        Mutakhaffi.clear(d)
    }

    // ───────────── أدوات ─────────────

    internal fun db(ctx: Context): SQLiteDatabase {
        appDir = ctx.filesDir
        return Vault.database(ctx)
    }

    internal fun me(d: SQLiteDatabase): String = metaText(d, "account_id") ?: throw IllegalStateException("not_registered")

    internal fun metaText(d: SQLiteDatabase, k: String): String? =
        d.rawQuery("SELECT v FROM meta WHERE k = ?", arrayOf(k)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) String(c.getBlob(0), Charsets.UTF_8) else null
        }

    internal fun addr(id: String) = SignalProtocolAddress(id, VaultStore.DEVICE_ID)

    internal fun <T> tx(d: SQLiteDatabase, block: () -> T): T {
        d.beginTransaction()
        try {
            val r = block()
            d.setTransactionSuccessful()
            return r
        } finally {
            d.endTransaction()
        }
    }

    internal fun b64d(s: String): ByteArray = Base64.decode(s, Base64.DEFAULT)
    internal fun b64(b: ByteArray): String = Base64.encodeToString(b, Base64.NO_WRAP)

    internal val uuidRe = Regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")

    internal fun pad(plain: ByteArray): ByteArray {
        val size = ((plain.size + 1 + PAD - 1) / PAD) * PAD
        val out = ByteArray(size)
        System.arraycopy(plain, 0, out, 0, plain.size)
        out[plain.size] = 0x80.toByte()
        return out
    }

    private fun unpad(padded: ByteArray): ByteArray {
        var i = padded.size - 1
        while (i >= 0 && padded[i] == 0.toByte()) i--
        if (i < 0 || padded[i] != 0x80.toByte()) throw IllegalArgumentException("bad_padding")
        return padded.copyOf(i)
    }

    internal fun nextPos(d: SQLiteDatabase, peer: String): Double =
        d.rawQuery("SELECT MAX(pos) FROM messages WHERE peer = ?", arrayOf(peer)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) c.getDouble(0) + 1.0 else 1.0
        }

    /**
     * مكان رسالة واردة: دايماً بالآخر (متل واتساب وسيغنال).
     * الترتيب مضمون من أساسه: المرسل بيبعت بالدور (outbox)، وصندوق السيرفر بيسلّم
     * بالدور (seq). فما في داعي نعتمد على عدّاد المرسل (بيرجع من الصفر إذا رجع سجّل).
     */
    @Suppress("UNUSED_PARAMETER")
    private fun incomingPos(d: SQLiteDatabase, peer: String, c: Long): Double = nextPos(d, peer)

    /**
     * phone موثّق (verified) = السيرفر نفسه قال إنو هالرقم لهالحساب (جبنا مفاتيحه بالرقم).
     * الرقم يلي بيكتبه المرسل جوّا رسالته غير موثّق: منعرضه بس، وما منفتح عليه
     * محادثة جديدة أبداً (حتى ما حدا ينتحل رقم غيره).
     */
    private fun ensureContact(d: SQLiteDatabase, peer: String, phone: String?, name: String?, verified: Boolean) {
        d.insertWithOnConflict("contacts", null, ContentValues().apply {
            put("peer", peer)
        }, SQLiteDatabase.CONFLICT_IGNORE)
        val upd = ContentValues()
        if (!phone.isNullOrEmpty()) {
            if (verified) {
                upd.put("phone", phone)
                upd.put("verified", 1)
            } else {
                d.execSQL(
                    "UPDATE contacts SET phone = ? WHERE peer = ? AND verified = 0",
                    arrayOf<Any>(phone, peer),
                )
            }
        }
        if (!name.isNullOrEmpty()) upd.put("name", name.take(60))
        if (upd.size() > 0) d.update("contacts", upd, "peer = ?", arrayOf(peer))
    }

    internal fun touch(d: SQLiteDatabase, peer: String, pos: Double, ts: Long) {
        d.execSQL(
            "UPDATE contacts SET last_pos = MAX(last_pos, ?), last_ts = MAX(last_ts, ?) WHERE peer = ?",
            arrayOf<Any>(pos, ts, peer),
        )
    }

    internal fun safetyOf(d: SQLiteDatabase, peer: String): Int =
        d.rawQuery("SELECT safety FROM contacts WHERE peer = ?", arrayOf(peer)).use { c ->
            if (c.moveToFirst()) c.getInt(0) else SAFETY_NONE
        }

    /**
     * مفتاح هوية الشخص تغيّر (رجع سجّل، أو حدا بالنص). إذا كنت متحقّق منه،
     * منوقف الإرسال والمكالمات معه لحتى أشوف الرمز الجديد وأأكّد.
     */
    internal fun identityChanged(d: SQLiteDatabase, peer: String) {
        // مش من جهاتي (عضو بمجموعة بس): ما في محادثة نكتب فيها
        if (stateOf(d, peer) == null) return
        if (safetyOf(d, peer) == SAFETY_VERIFIED) {
            d.execSQL("UPDATE contacts SET safety = $SAFETY_CHANGED WHERE peer = ?", arrayOf<Any>(peer))
            addSystem(
                d, peer,
                "تغيّر رمز الأمان لجهة اتصال تحقّقت منها. أُوقف الإرسال حتى تراجع الرمز الجديد وتؤكّده.",
            )
        } else {
            addSystem(d, peer, "تغيّر رمز الأمان لهذه المحادثة، ربما أعاد التسجيل.")
        }
    }

    /**
     * رمز الأمان مع شخص: {digits (٦٠ رقم), safety}. null إذا لسا ما في مفتاح إلو
     * (ما صار في تواصل). الحساب محلي بالكامل، ما في ولا طلب للسيرفر.
     */
    @Synchronized
    fun safetyNumber(ctx: Context, peer: String): Map<String, Any?>? {
        val d = db(ctx)
        if (!uuidRe.matches(peer)) return null
        val store = VaultStore(d)
        val theirs = store.getIdentity(addr(peer)) ?: return null
        val digits = Safety.number(me(d), store.identityKeyPair.publicKey, peer, theirs)
        return mapOf("digits" to digits, "safety" to safetyOf(d, peer))
    }

    /**
     * verified=true: «تحقّقت» (أو «أكّدت الرمز الجديد»). false: إلغاء التحقق
     * (وإذا كان الإرسال موقوف، بيرجع يمشي بدون علامة تحقق).
     */
    @Synchronized
    fun setSafety(ctx: Context, peer: String, verified: Boolean): Boolean {
        val d = db(ctx)
        if (stateOf(d, peer) == null) return false
        if (VaultStore(d).getIdentity(addr(peer)) == null) return false
        val v = if (verified) SAFETY_VERIFIED else SAFETY_NONE
        d.execSQL("UPDATE contacts SET safety = ? WHERE peer = ?", arrayOf<Any>(v, peer))
        return true
    }

    internal fun addSystem(d: SQLiteDatabase, peer: String, text: String, prefix: String = "sys-") {
        val pos = nextPos(d, peer)
        val now = System.currentTimeMillis()
        d.insert("messages", null, ContentValues().apply {
            put("id", prefix + UUID.randomUUID())
            put("peer", peer)
            put("dir", SYSTEM)
            put("body", text)
            put("ts", now)
            put("status", 0)
            put("pos", pos)
        })
        touch(d, peer, pos, now)
    }

    internal fun queue(d: SQLiteDatabase, id: String, peer: String, kind: String, content: JSONObject) {
        d.insertWithOnConflict("outbox", null, ContentValues().apply {
            put("id", id)
            put("peer", peer)
            put("kind", kind)
            put("content", content.toString())
        }, SQLiteDatabase.CONFLICT_IGNORE)
    }

    /**
     * علامة «وصلت/انقرت» أو طلب إعادة: إذا في وحدة لنفس الشخص لسا ما انبعتت،
     * منضيف عليها بدل ما نعمل رسالة جديدة (توفير للسيرفر).
     */
    internal fun queueIds(d: SQLiteDatabase, peer: String, kind: String, base: JSONObject, ids: List<String>) {
        if (ids.isEmpty()) return
        val row = d.rawQuery(
            "SELECT id, content FROM outbox WHERE peer = ? AND kind = ? AND tried = 0 ORDER BY seq DESC LIMIT 1",
            arrayOf(peer, kind),
        ).use { c -> if (c.moveToFirst()) c.getString(0) to c.getString(1) else null }
        if (row != null) {
            val obj = JSONObject(row.second)
            val arr = obj.optJSONArray("ids") ?: JSONArray()
            val have = (0 until arr.length()).map { arr.getString(it) }.toMutableSet()
            for (id in ids) if (have.size < 400 && have.add(id)) arr.put(id)
            obj.put("ids", arr)
            d.update("outbox", ContentValues().apply { put("content", obj.toString()) }, "id = ?", arrayOf(row.first))
            return
        }
        base.put("ids", JSONArray(ids.take(400)))
        queue(d, UUID.randomUUID().toString(), peer, kind, base)
    }

    private fun messageMap(c: android.database.Cursor): Map<String, Any?> = mapOf(
        "id" to c.getString(0),
        "peer" to c.getString(1),
        "dir" to c.getInt(2),
        "body" to c.getString(3),
        "ts" to c.getLong(4),
        "status" to c.getInt(5),
    )

    // ───────────── الأوامر من فلاتر ─────────────

    /** في جلسة جاهزة مع هالشخص؟ ومين هو (إذا منعرفه برقمه). */
    @Synchronized
    fun findByPhone(ctx: Context, phone: String): Map<String, Any?>? {
        val d = db(ctx)
        val peer = d.rawQuery("SELECT peer FROM contacts WHERE phone = ? AND verified = 1 LIMIT 1", arrayOf(phone)).use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        } ?: return null
        val store = VaultStore(d)
        if (!store.containsSession(addr(peer))) return null
        return contact(ctx, peer)
    }

    /**
     * جلسة جديدة من مفاتيح الشخص العامة (يلي جابها السيرفر).
     * إذا مفتاح هويته تغيّر عن آخر مرة، منحط تنبيه بالمحادثة.
     */
    @Synchronized
    fun startSession(ctx: Context, b: Map<String, Any?>, phone: String): Map<String, Any?> {
        val d = db(ctx)
        val peer = b["account_id"] as String
        require(uuidRe.matches(peer)) { "bad_account" }
        val myId = me(d)
        require(peer != myId) { "self" }
        @Suppress("UNCHECKED_CAST")
        val signed = b["signed_prekey"] as Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val kyber = b["kyber_prekey"] as Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val one = b["one_time_prekey"] as Map<String, Any?>?
        val identity = IdentityKey(b64d(b["identity_key"] as String))
        val bundle = PreKeyBundle(
            (b["registration_id"] as Number).toInt(),
            VaultStore.DEVICE_ID,
            (one?.get("id") as Number?)?.toInt() ?: PreKeyBundle.NULL_PRE_KEY_ID,
            one?.let { ECPublicKey(b64d(it["public_key"] as String)) },
            (signed["id"] as Number).toInt(),
            ECPublicKey(b64d(signed["public_key"] as String)),
            b64d(signed["signature"] as String),
            identity,
            (kyber["id"] as Number).toInt(),
            KEMPublicKey(b64d(kyber["public_key"] as String)),
            b64d(kyber["signature"] as String),
        )
        return tx(d) {
            val store = VaultStore(d)
            val old = store.getIdentity(addr(peer))
            SessionBuilder(store, addr(peer), addr(myId)).process(bundle)
            val before = stateOf(d, peer)
            // الدفعة ٦: جلسة مع حدا مش من جهاتي (عضو بمجموعة، أو إصلاح جلسة): ما منعمله محادثة
            val quiet = phone.isEmpty() && before == null
            if (!quiet) ensureContact(d, peer, phone, null, verified = true)
            // أنا يلي بلّشت المحادثة برقمه: جهة اتصال (إلا إذا محظور)
            if (phone.isNotEmpty() && (before == null || before == STATE_REQUEST)) {
                d.execSQL("UPDATE contacts SET state = $STATE_OK WHERE peer = ?", arrayOf<Any>(peer))
                peersDirty(d)
            }
            if (old != null && old != identity) identityChanged(d, peer)
            // إذا في رسائل منه ما قدرنا نفكها: منطلب إعادتها عالجلسة الجديدة
            val failed = d.rawQuery("SELECT id FROM failed_in WHERE peer = ?", arrayOf(peer)).use { c ->
                val out = mutableListOf<String>()
                while (c.moveToNext()) out.add(c.getString(0))
                out
            }
            if (failed.isNotEmpty()) {
                queueIds(d, peer, "rt", JSONObject().put("k", "rt"), failed)
                d.delete("failed_in", "peer = ?", arrayOf(peer))
            }
            contactIn(d, peer) ?: mapOf("peer" to peer)
        }
    }

    /** رسالة نصية جديدة: بتنحفظ فوراً (بتطلع عالشاشة) وبتستنّى دورها لتنبعت. */
    @Synchronized
    fun queueText(ctx: Context, peer: String, text: String, replyTo: String? = null, ink: Boolean = false): Map<String, Any?> {
        val d = db(ctx)
        val body = text.trim().take(MAX_TEXT)
        require(body.isNotEmpty()) { "empty" }
        val q = replyTo?.takeIf { uuidRe.matches(it) }
        return tx(d) {
            when (stateOf(d, peer)) {
                STATE_BLOCKED -> throw IllegalStateException("blocked")
                // ردّيت على طلب مراسلة: يعني قبلته
                STATE_REQUEST -> {
                    d.execSQL("UPDATE contacts SET state = $STATE_OK WHERE peer = ?", arrayOf<Any>(peer))
                    peersDirty(d)
                }
            }
            val c = d.rawQuery("SELECT next_c FROM contacts WHERE peer = ?", arrayOf(peer)).use { cur ->
                if (cur.moveToFirst()) cur.getLong(0) else throw IllegalStateException("no_contact")
            }
            d.execSQL("UPDATE contacts SET next_c = next_c + 1 WHERE peer = ?", arrayOf<Any>(peer))
            val id = UUID.randomUUID().toString()
            val now = System.currentTimeMillis()
            val pos = nextPos(d, peer)
            val ttl = ttlOf(d, peer)
            d.insert("messages", null, ContentValues().apply {
                put("id", id)
                put("peer", peer)
                put("dir", MINE)
                put("c", c)
                put("body", body)
                put("ts", now)
                put("status", PENDING)
                put("pos", pos)
                if (q != null) put("reply_to", q)
                if (ttl > 0) put("expires", now + ttl * 1000)
                if (ink) put("fx", FX_INK)
            })
            touch(d, peer, pos, now)
            queue(d, id, peer, "t", textContent(d, c, body, now, q, ttl, if (ink) FX_INK else 0))
            mapOf("id" to id, "peer" to peer, "dir" to MINE, "body" to body, "ts" to now, "status" to PENDING)
        }
    }

    private fun textContent(d: SQLiteDatabase, c: Long, body: String, ts: Long, replyTo: String? = null, ttl: Long = 0, fx: Int = 0): JSONObject {
        val o = JSONObject()
            .put("k", "t")
            .put("c", c)
            .put("x", body)
            .put("ts", ts)
            .put("p", metaText(d, "phone") ?: "")
            .put("n", metaText(d, "name") ?: "")
        if (replyTo != null) o.put("q", replyTo)
        if (ttl > 0) o.put("e", ttl)
        if (fx != 0) o.put("fx", fx)
        return o
    }

    internal fun recountUnread(d: SQLiteDatabase, peer: String) {
        d.execSQL(
            "UPDATE contacts SET unread = (SELECT COUNT(*) FROM messages WHERE peer = ? AND dir = $IN AND status = 0 AND deleted = 0) WHERE peer = ?",
            arrayOf<Any>(peer, peer),
        )
    }

    /** رسالة مني بعدها ضمن الـ ٢٤ ساعة؟ (للتعديل والحذف عند الجميع) */
    private fun myEditable(d: SQLiteDatabase, peer: String, id: String): Boolean =
        d.rawQuery(
            "SELECT 1 FROM messages WHERE id = ? AND peer = ? AND dir = $MINE AND deleted = 0 AND status != $FAILED AND ts >= ?",
            arrayOf(id, peer, (System.currentTimeMillis() - EDIT_WINDOW_MS).toString()),
        ).use { it.moveToFirst() }

    /** الرسالة الأصلية لسا ما طلعت من الموبايل أبداً؟ (منعدّلها/منشيلها من الدور مباشرة) */
    private fun unsentRow(d: SQLiteDatabase, id: String): Boolean =
        d.rawQuery("SELECT 1 FROM outbox WHERE id = ? AND tried = 0", arrayOf(id)).use { it.moveToFirst() }

    /** تعديل رسالتي (خلال ٢٤ ساعة). */
    @Synchronized
    fun editMessage(ctx: Context, peer: String, id: String, text: String): Boolean {
        val d = db(ctx)
        val body = text.trim().take(MAX_TEXT)
        require(body.isNotEmpty()) { "empty" }
        return tx(d) {
            if (!myEditable(d, peer, id)) return@tx false
            if (mediaOf(d, id) != null) return@tx false // الوسائط ما بتنعدّل
            if (d.rawQuery("SELECT 1 FROM messages WHERE id = ? AND fx IN ($FX_GAME, $FX_MT)", arrayOf(id)).use { it.moveToFirst() }) return@tx false
            d.execSQL("UPDATE messages SET body = ?, edited = 1 WHERE id = ?", arrayOf<Any>(body, id))
            if (unsentRow(d, id)) {
                // لسا ما انبعتت: منبعتها معدّلة من الأساس
                d.rawQuery("SELECT c, ts, reply_to, expires, fx FROM messages WHERE id = ?", arrayOf(id)).use { c ->
                    if (c.moveToFirst()) {
                        val q = if (c.isNull(2)) null else c.getString(2)
                        d.update(
                            "outbox",
                            ContentValues().apply { put("content", textContent(d, c.getLong(0), body, c.getLong(1), q, ttlFrom(c.getLong(3), c.getLong(1)), c.getInt(4)).toString()) },
                            "id = ?",
                            arrayOf(id),
                        )
                    }
                }
            } else {
                queue(d, UUID.randomUUID().toString(), peer, "e",
                    JSONObject().put("k", "e").put("id", id).put("x", body))
            }
            true
        }
    }

    /** حذف رسالتي عند الجميع (خلال ٢٤ ساعة). النص بينمسح من عندي كمان. */
    @Synchronized
    fun deleteForAll(ctx: Context, peer: String, id: String): Boolean {
        val d = db(ctx)
        return tx(d) {
            if (!myEditable(d, peer, id)) return@tx false
            val md = mediaOf(d, id)
            // وسائط لسا ما انرفعت/ما انبعتت رسالتها: الطرف التاني ما عنده شي ليحذفه
            val neverSent = md != null && d.rawQuery("SELECT mstate FROM messages WHERE id = ?", arrayOf(id))
                .use { c -> c.moveToFirst() && c.getInt(0) != M_READY }
            md?.let { dropMediaFile(it) }
            d.execSQL("UPDATE messages SET body = '', edited = 0, deleted = 1, media = NULL WHERE id = ?", arrayOf<Any>(id))
            if (neverSent) {
                d.execSQL("UPDATE messages SET status = $SENT WHERE id = ?", arrayOf<Any>(id))
            } else if (unsentRow(d, id)) {
                // ما طلعت أبداً: منشيلها من الدور وخلص (ما في شي نبعته)
                d.delete("outbox", "id = ?", arrayOf(id))
                d.execSQL("UPDATE messages SET status = $SENT WHERE id = ?", arrayOf<Any>(id))
            } else {
                queue(d, UUID.randomUUID().toString(), peer, "x", JSONObject().put("k", "x").put("id", id))
            }
            Mutakhaffi.drop(d, id)
            true
        }
    }

    /** حذف رسالة من عندي بس (أي رسالة). */
    @Synchronized
    fun deleteForMe(ctx: Context, peer: String, id: String): Boolean {
        val d = db(ctx)
        return tx(d) {
            // إذا رسالتي لسا ما طلعت: منلغي إرسالها كمان
            if (unsentRow(d, id)) d.delete("outbox", "id = ? AND peer = ?", arrayOf(id, peer))
            if (Groups.isGroup(peer)) Mutakhaffi.forget(d, peer, id)
            mediaOf(d, id)?.let { dropMediaFile(it) }
            val n = d.delete("messages", "id = ? AND peer = ?", arrayOf(id, peer))
            recountUnread(d, peer)
            n > 0
        }
    }

    /** قبول طلب مراسلة. */
    @Synchronized
    fun accept(ctx: Context, peer: String): Boolean {
        val d = db(ctx)
        return tx(d) {
            if (stateOf(d, peer) != STATE_REQUEST) return@tx false
            d.execSQL("UPDATE contacts SET state = $STATE_OK WHERE peer = ?", arrayOf<Any>(peer))
            peersDirty(d)
            true
        }
    }

    /** حظر أو إلغاء حظر. المحظور رسائله بتنرمى (عندي وبالسيرفر). */
    @Synchronized
    fun setBlocked(ctx: Context, peer: String, blocked: Boolean): Boolean {
        val d = db(ctx)
        return tx(d) {
            if (stateOf(d, peer) == null) return@tx false
            val st = if (blocked) STATE_BLOCKED else STATE_OK
            d.execSQL("UPDATE contacts SET state = $st WHERE peer = ?", arrayOf<Any>(peer))
            if (blocked) {
                // ما منبعتله شي بعد هلأ (ولا حتى علامات)
                d.delete("outbox", "peer = ?", arrayOf(peer))
                d.execSQL("UPDATE messages SET status = $FAILED WHERE peer = ? AND dir = $MINE AND status = $PENDING", arrayOf<Any>(peer))
                Mutakhaffi.blocked(d, peer)
            }
            peersDirty(d)
            true
        }
    }

    /** تجاهل طلب مراسلة: بتنمسح المحادثة (وإذا رجع بعت، بيرجع طلب جديد). */
    @Synchronized
    fun ignore(ctx: Context, peer: String): Boolean {
        val d = db(ctx)
        return tx(d) {
            if (stateOf(d, peer) != STATE_REQUEST) return@tx false
            d.rawQuery("SELECT media FROM messages WHERE peer = ? AND media IS NOT NULL", arrayOf(peer)).use { c ->
                while (c.moveToNext()) dropMediaFile(c.getString(0))
            }
            d.delete("messages", "peer = ?", arrayOf(peer))
            d.delete("outbox", "peer = ?", arrayOf(peer))
            d.delete("failed_in", "peer = ?", arrayOf(peer))
            d.delete("contacts", "peer = ?", arrayOf(peer))
            true
        }
    }

    /**
     * قائمة جهات الاتصال والمحظورين للسيرفر، إذا تغيّرت من آخر مرة (وإلا null).
     * السيرفر بيستعملها لـ «آخر ظهور» و«عم يكتب»، وليرمي رسائل المحظورين.
     */
    @Synchronized
    fun peersToSync(ctx: Context): Map<String, Any?>? {
        val d = db(ctx)
        if (metaText(d, "peers_synced") != null) return null
        fun list(st: Int) = d.rawQuery("SELECT peer FROM contacts WHERE state = ? LIMIT 2000", arrayOf(st.toString())).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }
        return mapOf("allow" to list(STATE_OK), "block" to list(STATE_BLOCKED))
    }

    @Synchronized
    fun peersSynced(ctx: Context) {
        db(ctx).execSQL("INSERT OR REPLACE INTO meta (k, v) VALUES ('peers_synced', X'31')")
    }

    /** مين بيشوف آخر ظهوري: all / contacts / nobody. */
    @Synchronized
    fun seenPolicy(ctx: Context): String = metaText(db(ctx), "seen_policy") ?: "contacts"

    @Synchronized
    fun setSeenPolicy(ctx: Context, policy: String) {
        require(policy in setOf("all", "contacts", "nobody")) { "bad_policy" }
        db(ctx).execSQL(
            "INSERT OR REPLACE INTO meta (k, v) VALUES ('seen_policy', ?)",
            arrayOf<Any>(policy.toByteArray(Charsets.UTF_8)),
        )
    }

    /**
     * أول شي بالدور: بيتشفّر وبيرجع جاهز للإرسال.
     * إذا ما في جلسة مع الشخص: {need_session, peer, phone} (فلاتر بتجيب مفاتيحه وبترجع).
     */
    /**
     * الدفعة ٦: [skipGroups] = من الخلفية (الإشعار): رسائل المجموعات بتستنّى التطبيق
     * (بتنبعت عبر الاتصال الدايم). رسائل المفاتيح (gk) بتنبعت أول دايماً: هي ثنائية عادية،
     * ولازم توصل قبل رسالة المجموعة يلي بعدها.
     */
    @Synchronized
    fun nextOutgoing(ctx: Context, skipGroups: Boolean = false): Map<String, Any?>? {
        val d = db(ctx)
        // صاحب جولة متخفّي: إذا في كشف أو كلمة لازم تنبعت، بتنحط بالدور هلأ
        try {
            tx(d) { Mutakhaffi.tick(d, ctx = ctx) }
        } catch (_: Exception) {
            // لعبة خربانة ما لازم توقّف الرسائل
        }
        repeat(64) {
            val r = nextOne(d, skipGroups)
            if (r == null || r["retry"] != true) return r
        }
        return null
    }

    private fun nextOne(d: SQLiteDatabase, skipGroups: Boolean): Map<String, Any?>? {
        // رسائل شخص تغيّر رمز أمانه بعد ما تحقّقنا منه بتستنّى (ما بتنبعت لحتى نأكّد)
        val row = d.rawQuery(
            "SELECT o.id, o.peer, o.content, o.kind FROM outbox o LEFT JOIN contacts c ON c.peer = o.peer " +
                "WHERE IFNULL(c.safety, 0) != $SAFETY_CHANGED" +
                (if (skipGroups) " AND o.peer NOT LIKE 'g%'" else "") +
                " ORDER BY (o.kind = 'gk') DESC, o.seq LIMIT 1",
            arrayOf<String>(),
        )
            .use { c -> if (c.moveToFirst()) listOf(c.getString(0), c.getString(1), c.getString(2), c.getString(3)) else null }
            ?: return null
        val (id, peer, content, kind) = row
        return tx(d) {
            if (Groups.isGroup(peer)) {
                // رسالة مجموعة: بتنشفّر مرة وحدة بمفتاح المرسل
                return@tx Groups.outgoing(d, id, peer, content, kind) ?: mapOf("retry" to true)
            }
            val store = VaultStore(d)
            if (!store.containsSession(addr(peer))) {
                val phone = d.rawQuery("SELECT phone FROM contacts WHERE peer = ? AND verified = 1", arrayOf(peer)).use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null
                }
                // مفتاح مجموعة لعضو ما في معه جلسة: فلاتر بتجيب مفاتيح كل الناقصين دفعة وحدة
                val g = if (kind in GROUP_KINDS) {
                    try {
                        JSONObject(content).optString("g").takeIf { Groups.isGroup(it) }
                    } catch (_: Exception) {
                        null
                    }
                } else {
                    null
                }
                return@tx mapOf("need_session" to true, "id" to id, "peer" to peer, "phone" to phone, "group" to g)
            }
            val cipher = SessionCipher(store, addr(me(d)), addr(peer))
            val m = cipher.encrypt(pad(content.toByteArray(Charsets.UTF_8)))
            val type = if (m.type == CiphertextMessage.PREKEY_TYPE) TYPE_PREKEY else TYPE_NORMAL
            val ser = m.serialize()
            val out = ByteArray(ser.size + 1)
            out[0] = type.toByte()
            System.arraycopy(ser, 0, out, 1, ser.size)
            d.execSQL("UPDATE outbox SET tried = 1 WHERE id = ?", arrayOf<Any>(id))
            // push: بس الرسائل النصية بتصحّي موبايل المستلم بإشعار (١.٧)، العلامات لا
            mapOf("id" to id, "peer" to peer, "body" to b64(out), "push" to (kind == "t" || kind == "m" || kind == "x" || kind == "g"))
        }
    }

    /** السيرفر قال «انبعتت». */
    @Synchronized
    fun markSent(ctx: Context, id: String, seq: Long = 0) {
        val d = db(ctx)
        tx(d) {
            // الدفعة ٦: مفتاح مجموعة وصل للعضو / رسالة مجموعة أخدت رقمها من السيرفر
            d.rawQuery("SELECT peer, kind, content FROM outbox WHERE id = ?", arrayOf(id)).use { c ->
                if (c.moveToFirst() && c.getString(1) == "gk") Groups.keySent(d, c.getString(0), c.getString(2))
            }
            if (seq > 0) Groups.placeMine(d, id, seq)
            Mutakhaffi.sent(d, id, seq)
            d.delete("outbox", "id = ?", arrayOf(id))
            d.execSQL("UPDATE messages SET status = MAX(status, $SENT) WHERE id = ? AND dir = $MINE", arrayOf<Any>(id))
        }
    }

    /** ما في أمل تنبعت (الرقم ما عاد على رَسيل مثلاً). */
    @Synchronized
    fun markFailed(ctx: Context, id: String) {
        val d = db(ctx)
        tx(d) {
            // مفتاح مجموعة ما وصل (العضو مش على رَسيل): ما منرجع نحاول (بيطلبه هو إذا لزم)
            d.rawQuery("SELECT peer, kind, content FROM outbox WHERE id = ?", arrayOf(id)).use { c ->
                if (c.moveToFirst() && c.getString(1) == "gk") Groups.keySent(d, c.getString(0), c.getString(2))
            }
            d.delete("outbox", "id = ?", arrayOf(id))
            d.execSQL("UPDATE messages SET status = $FAILED WHERE id = ? AND dir = $MINE AND status = $PENDING", arrayOf<Any>(id))
            Mutakhaffi.failed(d, id)
        }
    }

    /**
     * رسالة وصلت من السيرفر: منفكها ومنحفظها بنفس الخطوة (إذا وقف التطبيق بالنص،
     * يا إما الاتنين صاروا يا إما ولا واحد، والرسالة بترجع توصل).
     * openPeer: المحادثة المفتوحة هلأ (رسائلها منعتبرها انقرت فوراً).
     */
    @Synchronized
    fun receive(ctx: Context, from: String, id: String, body: String, openPeer: String?): Map<String, Any?> {
        val d = db(ctx)
        if (!uuidRe.matches(from)) return mapOf("kind" to "ignored")
        val seen = d.rawQuery("SELECT 1 FROM messages WHERE id = ?", arrayOf(id)).use { it.moveToFirst() }
        if (seen) return mapOf("kind" to "dup", "peer" to from)

        val raw = try {
            b64d(body)
        } catch (_: Exception) {
            return mapOf("kind" to "ignored")
        }
        if (raw.size < 2) return mapOf("kind" to "ignored")
        val ct = raw.copyOfRange(1, raw.size)

        d.beginTransaction()
        try {
            val store = VaultStore(d)
            val cipher = SessionCipher(store, addr(me(d)), addr(from))
            val oldIdentity = store.getIdentity(addr(from))
            val plain = try {
                when (raw[0].toInt()) {
                    TYPE_PREKEY -> cipher.decrypt(PreKeySignalMessage(ct))
                    TYPE_NORMAL -> cipher.decrypt(SignalMessage(ct))
                    else -> return mapOf("kind" to "ignored")
                }
            } catch (_: DuplicateMessageException) {
                return mapOf("kind" to "dup", "peer" to from)
            } catch (e: Exception) {
                // ما قدرنا نفكها (غالباً الطرف التاني أو نحنا رجعنا سجّلنا).
                // منتذكّرها لنطلب إعادتها لما تنعمل جلسة جديدة.
                d.endTransaction()
                d.beginTransaction()
                d.insertWithOnConflict("failed_in", null, ContentValues().apply {
                    put("id", id)
                    put("peer", from)
                }, SQLiteDatabase.CONFLICT_IGNORE)
                val phone = d.rawQuery("SELECT phone FROM contacts WHERE peer = ? AND verified = 1", arrayOf(from)).use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null
                }
                d.setTransactionSuccessful()
                return mapOf("kind" to "bad", "peer" to from, "phone" to phone, "error" to e.javaClass.simpleName)
            }
            val newIdentity = store.getIdentity(addr(from))
            if (oldIdentity != null && newIdentity != null && oldIdentity != newIdentity) {
                identityChanged(d, from)
            }
            val result = handle(d, from, id, unpadJson(plain), openPeer)
            d.setTransactionSuccessful()
            return result
        } finally {
            d.endTransaction()
        }
    }

    internal fun unpadJson(plain: ByteArray): JSONObject? = try {
        JSONObject(String(unpad(plain), Charsets.UTF_8))
    } catch (_: Exception) {
        null
    }

    private fun handle(d: SQLiteDatabase, from: String, id: String, m: JSONObject?, openPeer: String?): Map<String, Any?> {
        if (m == null) return mapOf("kind" to "ignored", "peer" to from)
        // محظور: الجلسة اتقدّمت (فكّينا)، بس ما منحفظ شي وما منرد بشي
        if (stateOf(d, from) == STATE_BLOCKED) return mapOf("kind" to "blocked", "peer" to from)
        when (m.optString("k")) {
            // الدفعة ٦: مفتاح مرسل لمجموعة، أو طلب مفتاحي (ما بيعملوا محادثة)
            "gk" -> return Groups.onSenderKey(d, from, m, openPeer)
            "gkr" -> return Groups.onKeyRequest(d, from, m)
            // ٧.٢ب: دوري السري بلعبة متخفّي، أو لاعب عم يطلب دوره
            "gr" -> return Mutakhaffi.onRole(d, from, m)
            "grr" -> return Mutakhaffi.onRoleRequest(d, from, m)
            "g" -> return Games.onGame(d, from, id, m, openPeer)
            "t", "m" -> {
                val text = m.optString("x").take(MAX_TEXT)
                val media = if (m.optString("k") == "m") {
                    parseMedia(m.optJSONObject("md")) ?: return mapOf("kind" to "ignored", "peer" to from)
                } else {
                    null
                }
                if (text.isEmpty() && media == null) return mapOf("kind" to "ignored", "peer" to from)
                val c = m.optLong("c", 0)
                val now = System.currentTimeMillis()
                // وقت المرسل، بس مو بالمستقبل (ساعة موبايله ممكن تكون غلط)
                val ts = m.optLong("ts", now).coerceIn(0, now)
                val phone = m.optString("p").takeIf { it.startsWith("+") && it.length in 8..16 }
                val name = m.optString("n").trim().takeIf { it.isNotEmpty() }
                val known = stateOf(d, from) != null
                ensureContact(d, from, phone, name, verified = false)
                // أول رسالة من حدا مش بجهات اتصالي: طلب مراسلة
                if (!known) d.execSQL("UPDATE contacts SET state = $STATE_REQUEST WHERE peer = ?", arrayOf<Any>(from))
                val accepted = stateOf(d, from) == STATE_OK
                val replyTo = m.optString("q").takeIf { uuidRe.matches(it) }
                val pos = incomingPos(d, from, c)
                val open = openPeer == from
                // رسالة مؤقتة: العدّاد بيبلّش من وقت ما وصلت لعندي (مش من ساعة موبايله)
                val ttl = m.optLong("e", 0).coerceIn(0, MAX_TTL)
                d.insert("messages", null, ContentValues().apply {
                    if (ttl > 0) put("expires", now + ttl * 1000)
                    put("id", id)
                    put("peer", from)
                    put("dir", IN)
                    put("c", c)
                    put("body", text)
                    put("ts", ts)
                    put("status", if (open) 1 else 0)
                    put("pos", pos)
                    if (replyTo != null) put("reply_to", replyTo)
                    if (media == null) put("fx", fxOf(m.optInt("fx")))
                    if (media != null) {
                        put("media", media.toString())
                        put("mstate", M_REMOTE)
                    }
                })
                touch(d, from, pos, ts)
                if (!open) d.execSQL("UPDATE contacts SET unread = unread + 1 WHERE peer = ?", arrayOf<Any>(from))
                // علامة وحدة بس: إذا المحادثة مفتوحة «انقرت» مباشرة (بدون «وصلت»).
                // طلب مراسلة: «وصلت» بس، لحد ما يقبله (ما بيعرف إني قريت)
                val s = if (open && accepted) "r" else "d"
                queueIds(d, from, "r$s", JSONObject().put("k", "r").put("s", s), listOf(id))
                // لاسلكي: بيشتغل لحاله بس من جهة اتصال (مش طلب) ومحادثتها مش مكتومة
                val walkie = media?.optBoolean("w") == true && accepted &&
                    contactIn(d, from)?.get("muted") != true
                return mapOf("kind" to "text", "peer" to from, "id" to id, "media" to media?.optString("k"), "walkie" to walkie)
            }
            "d" -> {
                // غيّر مدة الرسائل المؤقتة بالمحادثة
                val ttl = m.optLong("s", -1)
                if (ttl !in TTL_CHOICES || stateOf(d, from) == null) return mapOf("kind" to "ignored", "peer" to from)
                if (ttlOf(d, from) != ttl) {
                    d.execSQL("UPDATE contacts SET ttl = ? WHERE peer = ?", arrayOf<Any>(ttl, from))
                    addSystem(d, from, ttlText(ttl, mine = false))
                }
                return mapOf("kind" to "ttl", "peer" to from, "ttl" to ttl)
            }
            "e" -> {
                // تعديل: بس رسالة منه هو، مش محذوفة، وخلال ٢٤ ساعة من وقتها
                val target = m.optString("id")
                val text = m.optString("x").trim().take(MAX_TEXT)
                if (!uuidRe.matches(target) || text.isEmpty()) return mapOf("kind" to "ignored", "peer" to from)
                val since = System.currentTimeMillis() - EDIT_WINDOW_MS - EDIT_GRACE_MS
                d.execSQL(
                    "UPDATE messages SET body = ?, edited = 1 WHERE id = ? AND peer = ? AND dir = $IN AND deleted = 0 AND fx NOT IN ($FX_GAME, $FX_MT) AND ts >= ?",
                    arrayOf<Any>(text, target, from, since),
                )
                return mapOf("kind" to "edit", "peer" to from, "ids" to listOf(target))
            }
            "x" -> {
                // حذف عند الجميع: النص بينمسح فعلياً من عندي، وبيضل «تم حذف هذه الرسالة»
                val target = m.optString("id")
                if (!uuidRe.matches(target)) return mapOf("kind" to "ignored", "peer" to from)
                val since = System.currentTimeMillis() - EDIT_WINDOW_MS - EDIT_GRACE_MS
                val gone = d.rawQuery(
                    "SELECT media FROM messages WHERE id = ? AND peer = ? AND dir = $IN AND ts >= ?",
                    arrayOf(target, from, since.toString()),
                ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null }
                d.execSQL(
                    "UPDATE messages SET body = '', edited = 0, deleted = 1, status = MAX(status, 1), media = NULL " +
                        "WHERE id = ? AND peer = ? AND dir = $IN AND ts >= ?",
                    arrayOf<Any>(target, from, since),
                )
                if (gone != null) dropMediaFile(gone)
                recountUnread(d, from)
                return mapOf("kind" to "delete", "peer" to from, "ids" to listOf(target))
            }
            "r" -> {
                val status = when (m.optString("s")) {
                    "d" -> DELIVERED
                    "r" -> READ
                    else -> return mapOf("kind" to "ignored", "peer" to from)
                }
                val ids = m.optJSONArray("ids") ?: JSONArray()
                val touched = mutableListOf<String>()
                for (i in 0 until minOf(ids.length(), 400)) {
                    val rid = ids.getString(i)
                    d.execSQL(
                        "UPDATE messages SET status = MAX(status, $status) WHERE id = ? AND peer = ? AND dir = $MINE",
                        arrayOf<Any>(rid, from),
                    )
                    touched.add(rid)
                }
                // «ids»: لحتى شاشة المحادثة تحدّث بس هالرسائل إذا كانت بصفحة قديمة
                return mapOf("kind" to "receipt", "peer" to from, "ids" to touched)
            }
            "rt" -> {
                // الطرف التاني ما قدر يفك رسائل منا: منرجّعها عالدور بنفس أرقامها
                val ids = m.optJSONArray("ids") ?: JSONArray()
                var n = 0
                for (i in 0 until minOf(ids.length(), 400)) {
                    val mid = ids.getString(i)
                    d.rawQuery(
                        "SELECT c, body, ts, reply_to, media, mstate, expires, fx FROM messages WHERE id = ? AND peer = ? AND dir = $MINE AND deleted = 0 AND fx NOT IN ($FX_GAME, $FX_MT)",
                        arrayOf(mid, from),
                    ).use { c ->
                        if (c.moveToFirst()) {
                            val q = if (c.isNull(3)) null else c.getString(3)
                            val ttl = ttlFrom(c.getLong(6), c.getLong(2))
                            if (c.isNull(4)) {
                                queue(d, mid, from, "t", textContent(d, c.getLong(0), c.getString(1), c.getLong(2), q, ttl, c.getInt(7)))
                                n++
                            } else if (c.getInt(5) == M_READY) {
                                queue(d, mid, from, "m", mediaContent(d, c.getLong(0), c.getString(1), c.getLong(2), JSONObject(c.getString(4)), q, ttl))
                                n++
                            }
                        }
                    }
                }
                n += Games.resend(d, from, (0 until minOf(ids.length(), 400)).map { ids.optString(it) })
                return mapOf("kind" to "retry", "peer" to from, "count" to n)
            }
        }
        return mapOf("kind" to "ignored", "peer" to from)
    }

    /** فتحنا المحادثة: رسائله صارت مقروءة، ومنبعتله «انقرت» بعلامة وحدة. */
    @Synchronized
    fun markRead(ctx: Context, peer: String): Int {
        val d = db(ctx)
        return tx(d) {
            val ids = d.rawQuery(
                "SELECT id FROM messages WHERE peer = ? AND dir = $IN AND status = 0 ORDER BY pos",
                arrayOf(peer),
            ).use { c ->
                val out = mutableListOf<String>()
                while (c.moveToNext()) out.add(c.getString(0))
                out
            }
            d.execSQL("UPDATE contacts SET unread = 0 WHERE peer = ?", arrayOf<Any>(peer))
            if (ids.isNotEmpty()) {
                d.execSQL("UPDATE messages SET status = 1 WHERE peer = ? AND dir = $IN AND status = 0", arrayOf<Any>(peer))
                // طلب مراسلة أو محظور: ما بيعرف إني قريت. المجموعات: ما في علامات قراءة (توفير)
                if (stateOf(d, peer) != STATE_OK || Groups.isGroup(peer)) return@tx ids.size
                for (chunk in ids.chunked(400)) {
                    queueIds(d, peer, "rr", JSONObject().put("k", "r").put("s", "r"), chunk)
                }
            }
            ids.size
        }
    }

    internal fun contactIn(d: SQLiteDatabase, peer: String): Map<String, Any?>? =
        d.rawQuery("SELECT peer, phone, name, unread, verified, state, muted, safety, ttl, hidden, kind FROM contacts WHERE peer = ?", arrayOf(peer)).use { c ->
            if (!c.moveToFirst()) null
            else mapOf(
                "peer" to c.getString(0),
                "phone" to (if (c.isNull(1)) null else c.getString(1)),
                "name" to (if (c.isNull(2)) null else c.getString(2)),
                "unread" to c.getInt(3),
                "verified" to (c.getInt(4) == 1),
                "state" to c.getInt(5),
                "muted" to (c.getInt(6) == 1),
                "safety" to c.getInt(7),
                "ttl" to c.getLong(8),
                "hidden" to (c.getInt(9) == 1),
                "kind" to c.getInt(10),
            )
        }

    /** الدفعة ٥: إخفاء محادثة (أو إظهارها). */
    @Synchronized
    fun setHidden(ctx: Context, peer: String, hidden: Boolean): Boolean {
        val d = db(ctx)
        if (stateOf(d, peer) == null) return false
        d.execSQL("UPDATE contacts SET hidden = ? WHERE peer = ?", arrayOf<Any>(if (hidden) 1 else 0, peer))
        return true
    }

    /** كتم إشعارات محادثة (أو إلغاؤه). */
    @Synchronized
    fun setMuted(ctx: Context, peer: String, muted: Boolean): Boolean {
        val d = db(ctx)
        if (stateOf(d, peer) == null) return false
        d.execSQL("UPDATE contacts SET muted = ? WHERE peer = ?", arrayOf<Any>(if (muted) 1 else 0, peer))
        return true
    }

    /** عدد الصور والفيديو والصوتيات بمحادثة (بيستعمل فهرس peer). */
    @Synchronized
    fun mediaCount(ctx: Context, peer: String): Int =
        db(ctx).rawQuery(
            "SELECT COUNT(*) FROM messages WHERE peer = ? AND media IS NOT NULL AND deleted = 0",
            arrayOf(peer),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }

    /**
     * سجل المكالمات (الأحدث أول): من سطور المكالمات بالمحادثات.
     * الجديدة رقمها بيبلّش بـ «call-»، والقديمة منعرفها من أولها (📞 / 🎥).
     */
    @Synchronized
    fun callHistory(ctx: Context, limit: Int): List<Map<String, Any?>> {
        val d = db(ctx)
        val n = limit.coerceIn(1, 500)
        return d.rawQuery(
            "SELECT m.peer, m.ts, m.body, c.name, c.phone, c.state FROM messages m " +
                "JOIN contacts c ON c.peer = m.peer " +
                "WHERE c.hidden = 0 AND m.dir = $SYSTEM AND (m.id LIKE 'call-%' OR m.body LIKE '📞 %' OR m.body LIKE '🎥 %') " +
                "ORDER BY m.ts DESC LIMIT $n",
            arrayOf<String>(),
        ).use { c ->
            val out = mutableListOf<Map<String, Any?>>()
            while (c.moveToNext()) {
                val name = if (c.isNull(3)) null else c.getString(3)
                val phone = if (c.isNull(4)) null else c.getString(4)
                out.add(mapOf(
                    "peer" to c.getString(0),
                    "ts" to c.getLong(1),
                    "text" to (if (Groups.isGroup(c.getString(0))) Groups.render(d, c.getString(0), c.getString(2)) else c.getString(2)),
                    "name" to (name?.takeIf { it.isNotBlank() } ?: phone ?: "مستخدم رَسيل"),
                    "group" to Groups.isGroup(c.getString(0)),
                    "state" to c.getInt(5),
                ))
            }
            out
        }
    }

    @Synchronized
    fun contact(ctx: Context, peer: String): Map<String, Any?>? = contactIn(db(ctx), peer)

    /** قائمة الدردشات: الأحدث فوق، مع آخر رسالة. */
    @Synchronized
    fun chats(ctx: Context, hidden: Boolean = false): List<Map<String, Any?>> {
        val d = db(ctx)
        sweepIn(d)
        return d.rawQuery(
            "SELECT c.peer, c.phone, c.name, c.unread, m.body, m.ts, m.dir, m.status, c.state, m.deleted, m.media, c.muted, c.ttl, c.kind, m.sender, m.fx FROM contacts c " +
                "LEFT JOIN messages m ON m.id = (SELECT id FROM messages WHERE peer = c.peer ORDER BY pos DESC LIMIT 1) " +
                "WHERE c.hidden = ? ORDER BY c.last_ts DESC LIMIT 500",
            arrayOf(if (hidden) "1" else "0"),
        ).use { c ->
            val out = mutableListOf<Map<String, Any?>>()
            while (c.moveToNext()) {
                out.add(mapOf(
                    "peer" to c.getString(0),
                    "phone" to (if (c.isNull(1)) null else c.getString(1)),
                    "name" to (if (c.isNull(2)) null else c.getString(2)),
                    "unread" to c.getInt(3),
                    "ts" to (if (c.isNull(5)) 0L else c.getLong(5)),
                    "dir" to (if (c.isNull(6)) -1 else c.getInt(6)),
                    "status" to (if (c.isNull(7)) 0 else c.getInt(7)),
                    "state" to c.getInt(8),
                    "deleted" to (!c.isNull(9) && c.getInt(9) == 1),
                    "mkind" to (if (c.isNull(10)) null else JSONObject(c.getString(10)).optString("k")),
                    "muted" to (c.getInt(11) == 1),
                    "ttl" to c.getLong(12),
                    "hidden" to hidden,
                    "kind" to c.getInt(13),
                    // المجموعات: مين بعت آخر رسالة، والسطور فيها أسماء
                    "sender_name" to (if (c.getInt(13) == Groups.KIND_GROUP && !c.isNull(14)) Groups.nameIn(d, c.getString(0), c.getString(14)) else null),
                    "last" to (if (c.isNull(4)) null else if (c.getInt(9) == 0 && fxLabel(c.getInt(15)) != null) fxLabel(c.getInt(15)) else if (c.getInt(13) == Groups.KIND_GROUP) Groups.render(d, c.getString(0), c.getString(4)) else c.getString(4)),
                ))
            }
            out
        }
    }

    /**
     * آخر رسائل المحادثة، بالترتيب (الأقدم أول).
     * - before (اختياري): صفحة أقدم، الرسائل يلي ترتيبها (pos) أصغر منو.
     * - ids (اختياري): بس هالرسائل (لتحديث رسائل قديمة محمّلة بالشاشة). بيتجاهل before.
     * كل رسالة فيها "pos" (مفتاح الترتيب) لحتى فلاتر تطلب الصفحة يلي قبلها.
     */
    @Synchronized
    fun messages(
        ctx: Context,
        peer: String,
        limit: Int,
        before: Double? = null,
        ids: List<String>? = null,
    ): List<Map<String, Any?>> {
        val d = db(ctx)
        sweepIn(d)
        val group = Groups.isGroup(peer)
        val n = limit.coerceIn(1, 1000)
        val args = mutableListOf(peer)
        val where = when {
            ids != null -> {
                val ok = ids.filter { it.length in 1..64 }.distinct().take(200)
                if (ok.isEmpty()) return emptyList()
                args.addAll(ok)
                "peer = ? AND id IN (${ok.joinToString(",") { "?" }})"
            }
            before != null -> {
                args.add(before.toString())
                "peer = ? AND pos < CAST(? AS REAL)"
            }
            else -> "peer = ?"
        }
        return d.rawQuery(
            "SELECT m.id, m.peer, m.dir, m.body, m.ts, m.status, m.edited, m.deleted, m.reply_to, " +
                "q.body, q.dir, q.deleted, m.media, m.mstate, q.media, m.pos, m.sender, q.sender, m.fx, q.fx FROM (" +
                "SELECT * FROM messages WHERE $where ORDER BY pos DESC LIMIT $n" +
                ") m LEFT JOIN messages q ON q.id = m.reply_to ORDER BY m.pos ASC",
            args.toTypedArray(),
        ).use { c ->
            val out = mutableListOf<Map<String, Any?>>()
            while (c.moveToNext()) {
                val base = messageMap(c).toMutableMap()
                if (group) {
                    // الدفعة ٦: مين بعت (بالمجموعات)، والأسماء جوّا سطور النظام
                    if (!c.isNull(16)) {
                        base["sender"] = c.getString(16)
                        base["sender_name"] = Groups.nameIn(d, peer, c.getString(16))
                    }
                    if (c.getInt(2) == SYSTEM) base["body"] = Groups.render(d, peer, c.getString(3))
                    if (!c.isNull(17)) base["reply_name"] = Groups.nameIn(d, peer, c.getString(17))
                }
                base["edited"] = c.getInt(6) == 1
                base["deleted"] = c.getInt(7) == 1
                base["pos"] = c.getDouble(15)
                base["ink"] = c.getInt(18) == FX_INK
                if (c.getInt(18) == FX_GAME && c.getInt(7) == 0) {
                    base["game"] = c.getString(3)
                    base["body"] = Games.LABEL
                }
                if (c.getInt(18) == FX_MT && c.getInt(7) == 0) {
                    base["mt"] = Mutakhaffi.render(d, peer, c.getString(3))
                    base["body"] = Mutakhaffi.LABEL
                }
                if (!c.isNull(8)) {
                    base["reply_to"] = c.getString(8)
                    // الرسالة الأصلية ممكن تكون انمسحت من عندي
                    base["reply_found"] = !c.isNull(9)
                    if (!c.isNull(9)) {
                        val qBody = c.getString(9).take(200)
                        val qKind = if (c.isNull(14)) null else JSONObject(c.getString(14)).optString("k")
                        base["reply_body"] = if (c.getInt(11) == 1) "" else fxLabel(c.getInt(19)) ?: qBody.ifEmpty { mediaLabel(qKind) }
                        base["reply_kind"] = qKind
                        base["reply_mine"] = c.getInt(10) == MINE
                        base["reply_deleted"] = c.getInt(11) == 1
                    }
                }
                if (!c.isNull(12)) {
                    // الوسائط: كل شي إلا المفتاح (ما بيطلع من Kotlin)
                    val md = JSONObject(c.getString(12))
                    base["mkind"] = md.optString("k")
                    base["mid"] = md.optString("mid")
                    base["msize"] = md.optLong("size")
                    base["mw"] = md.optInt("w")
                    base["mh"] = md.optInt("h")
                    base["mdur"] = md.optLong("dur")
                    base["mthumb"] = md.optString("th").ifEmpty { null }
                    base["mname"] = md.optString("name").ifEmpty { null }
                    base["mmime"] = md.optString("mime").ifEmpty { null }
                    base["mwalkie"] = md.optBoolean("w")
                    base["mstate"] = c.getInt(13)
                }
                out.add(base)
            }
            out
        }
    }

    /**
     * للإشعار (١.٧): آخر الرسائل يلي ما انقرت من هالشخص (الأقدم أول)، وعددها كلها.
     */
    @Synchronized
    fun unreadPreview(ctx: Context, peer: String, limit: Int): Pair<List<String>, Int> {
        val d = db(ctx)
        val group = Groups.isGroup(peer)
        val lines = d.rawQuery(
            "SELECT body, media, sender, fx FROM (SELECT body, media, sender, fx, pos FROM messages WHERE peer = ? AND dir = $IN AND status = 0 AND deleted = 0 " +
                "ORDER BY pos DESC LIMIT ${limit.coerceIn(1, 20)}) ORDER BY pos ASC",
            arrayOf(peer),
        ).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) {
                val body = c.getString(0)
                val line = if (c.isNull(1)) {
                    fxLabel(c.getInt(3)) ?: body
                } else {
                    val mj = JSONObject(c.getString(1))
                    val label = if (mj.optBoolean("w")) "📻 لاسلكي" else mediaLabel(mj.optString("k"))
                    if (body.isEmpty()) label else "$label: $body"
                }
                // المجموعات: «أحمد: النص»
                out.add(if (group && !c.isNull(2)) "${Groups.nameIn(d, peer, c.getString(2))}: $line" else line)
            }
            out
        }
        val total = d.rawQuery(
            "SELECT COUNT(*) FROM messages WHERE peer = ? AND dir = $IN AND status = 0 AND deleted = 0",
            arrayOf(peer),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        return lines to total
    }

    // ───────────── الدفعة ٢: الوسائط ─────────────

    private var appDir: File? = null

    fun mediaLabel(kind: String?): String = when (kind) {
        "image" -> "📷 صورة"
        "video" -> "🎥 فيديو"
        "voice" -> "🎤 رسالة صوتية"
        else -> "📎 ملف"
    }

    /** وصف الوسائط من رسالة واصلة: منتأكد من كل حقل قبل ما نخزّنه. */
    internal fun parseMedia(md: JSONObject?): JSONObject? {
        if (md == null) return null
        val kind = md.optString("k")
        val mid = md.optString("mid")
        val key = md.optString("key")
        val size = md.optLong("size")
        if (kind !in MEDIA_KINDS || !v4Re.matches(mid) || size <= 0 || size > MAX_MEDIA) return null
        val raw = try {
            b64d(key)
        } catch (_: Exception) {
            return null
        }
        if (raw.size != 64) return null
        val out = JSONObject()
            .put("k", kind)
            .put("mid", mid)
            .put("key", key)
            .put("size", size)
            .put("mime", md.optString("mime").take(40))
            .put("w", md.optInt("w").coerceIn(0, 10000))
            .put("h", md.optInt("h").coerceIn(0, 10000))
            .put("dur", md.optLong("dur").coerceIn(0, 20L * 60 * 1000))
        val th = md.optString("th")
        if (th.isNotEmpty() && th.length <= MAX_THUMB) out.put("th", th)
        safeName(md.optString("name"))?.let { out.put("name", it) }
        // الدفعة ٥: رسالة لاسلكي (صوت بيشتغل لحاله عند المستلم)
        if (kind == "voice" && md.optBoolean("w")) out.put("w", true)
        return out
    }

    /** اسم ملف آمن للعرض والحفظ: بدون مجلدات ولا رموز تحكّم، ١٢٠ حرف بالكتير. */
    fun safeName(raw: String?): String? {
        val n = (raw ?: "").substringAfterLast('/').substringAfterLast('\\')
            .filter { it >= ' ' && it != '\u007f' && it !in "<>:\"|?*" }
            .trim().trimStart('.').take(120)
        return n.ifEmpty { null }
    }

    private fun mediaContent(d: SQLiteDatabase, c: Long, caption: String, ts: Long, md: JSONObject, replyTo: String?, ttl: Long = 0): JSONObject {
        val o = JSONObject()
            .put("k", "m")
            .put("c", c)
            .put("x", caption)
            .put("ts", ts)
            .put("md", md)
            .put("p", metaText(d, "phone") ?: "")
            .put("n", metaText(d, "name") ?: "")
        if (replyTo != null) o.put("q", replyTo)
        if (ttl > 0) o.put("e", ttl)
        return o
    }

    private fun mediaOf(d: SQLiteDatabase, id: String): String? =
        d.rawQuery("SELECT media FROM messages WHERE id = ?", arrayOf(id)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null
        }

    private fun encFile(mid: String): File? = appDir?.let { File(File(it, "media"), "$mid.enc") }

    internal fun dropMediaFile(mediaJson: String) {
        try {
            val mid = JSONObject(mediaJson).optString("mid")
            if (v4Re.matches(mid)) {
                val f = encFile(mid)
                f?.delete()
                // حالة الرفع على أجزاء (Dart بيكتبها جنب الملف) إذا كان لسا ما خلص
                f?.let { File(it.path + ".up").delete() }
            }
        } catch (_: Exception) {
        }
    }

    /**
     * رسالة وسائط جديدة مني: منشفّر الملف (بمفتاح جديد) ومنحفظ الرسالة فوراً.
     * ما بتدخل الدور لحد ما ينرفع الملف (mediaUploaded).
     */
    @Synchronized
    fun addMedia(ctx: Context, peer: String, p: Map<String, Any?>, caption: String, replyTo: String?): Map<String, Any?> {
        appDir = ctx.filesDir
        val d = db(ctx)
        val kind = p["kind"] as? String ?: ""
        require(kind in MEDIA_KINDS) { "bad_kind" }
        val plain = File(p["path"] as? String ?: "")
        require(plain.exists() && plain.canonicalPath.startsWith(Media.prepDir(ctx).canonicalPath)) { "bad_path" }
        require(plain.length() in 1..Media.MAX_FILE) { "too_big" }
        when (stateOf(d, peer)) {
            null -> throw IllegalStateException("no_contact")
            STATE_BLOCKED -> throw IllegalStateException("blocked")
        }
        val mid = UUID.randomUUID().toString()
        val key = MediaCrypto.newKey()
        val enc = File(Media.storeDir(ctx), "$mid.enc")
        val size = try {
            MediaCrypto.encrypt(plain, enc, key)
        } finally {
            plain.delete() // النسخة غير المشفّرة ما بتضل أبداً
        }
        val md = JSONObject()
            .put("k", kind)
            .put("mid", mid)
            .put("key", b64(key))
            .put("size", size)
            .put("mime", (p["mime"] as? String ?: "").take(40))
            .put("w", (p["w"] as? Number)?.toInt() ?: 0)
            .put("h", (p["h"] as? Number)?.toInt() ?: 0)
            .put("dur", (p["dur"] as? Number)?.toLong() ?: 0L)
        (p["thumb"] as? String)?.takeIf { it.length <= MAX_THUMB }?.let { md.put("th", it) }
        safeName(p["name"] as? String)?.let { md.put("name", it) }
        if (kind == "voice" && p["walkie"] == true) md.put("w", true)
        val body = caption.trim().take(MAX_TEXT)
        val q = replyTo?.takeIf { uuidRe.matches(it) }
        return tx(d) {
            if (stateOf(d, peer) == STATE_REQUEST) {
                d.execSQL("UPDATE contacts SET state = $STATE_OK WHERE peer = ?", arrayOf<Any>(peer))
                peersDirty(d)
            }
            val c = d.rawQuery("SELECT next_c FROM contacts WHERE peer = ?", arrayOf(peer)).use { cur ->
                if (cur.moveToFirst()) cur.getLong(0) else 0L
            }
            d.execSQL("UPDATE contacts SET next_c = next_c + 1 WHERE peer = ?", arrayOf<Any>(peer))
            val id = UUID.randomUUID().toString()
            val now = System.currentTimeMillis()
            val pos = nextPos(d, peer)
            d.insert("messages", null, ContentValues().apply {
                put("id", id)
                put("peer", peer)
                put("dir", MINE)
                put("c", c)
                put("body", body)
                put("ts", now)
                put("status", PENDING)
                put("pos", pos)
                put("media", md.toString())
                put("mstate", M_SENDING)
                if (q != null) put("reply_to", q)
                val ttl = ttlOf(d, peer)
                if (ttl > 0) put("expires", now + ttl * 1000)
            })
            touch(d, peer, pos, now)
            mapOf("id" to id, "mid" to mid, "path" to enc.absolutePath, "size" to size, "peer" to peer)
        }
    }

    /** للرفع (أو إعادته): وين الملف المشفّر ولمين. */
    @Synchronized
    fun uploadInfo(ctx: Context, id: String): Map<String, Any?>? {
        appDir = ctx.filesDir
        val d = db(ctx)
        return d.rawQuery(
            "SELECT peer, media FROM messages WHERE id = ? AND dir = $MINE AND deleted = 0 AND media IS NOT NULL AND mstate IN ($M_SENDING, $M_FAILED)",
            arrayOf(id),
        ).use { c ->
            if (!c.moveToFirst()) return null
            val md = JSONObject(c.getString(1))
            val f = encFile(md.optString("mid")) ?: return null
            if (!f.exists()) return null
            mapOf("id" to id, "peer" to c.getString(0), "mid" to md.optString("mid"), "path" to f.absolutePath, "size" to f.length())
        }
    }

    /** الرسائل يلي رفعها انقطع (منكمّلها لما يرجع النت). */
    @Synchronized
    fun pendingUploads(ctx: Context): List<String> =
        db(ctx).rawQuery(
            "SELECT id FROM messages WHERE dir = $MINE AND deleted = 0 AND media IS NOT NULL AND mstate = $M_SENDING ORDER BY pos",
            arrayOf<String>(),
        ).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }

    /** الملف انرفع: هلأ الرسالة (مع المفتاح) بتدخل الدور لتنبعت مشفّرة. */
    @Synchronized
    fun mediaUploaded(ctx: Context, id: String): Boolean {
        val d = db(ctx)
        return tx(d) {
            val row = d.rawQuery(
                "SELECT peer, c, body, ts, media, reply_to, expires FROM messages WHERE id = ? AND dir = $MINE AND deleted = 0 AND media IS NOT NULL AND mstate IN ($M_SENDING, $M_FAILED)",
                arrayOf(id),
            ).use { c ->
                if (!c.moveToFirst()) null
                else listOf(
                    c.getString(0), c.getLong(1), c.getString(2), c.getLong(3), c.getString(4),
                    if (c.isNull(5)) null else c.getString(5), ttlFrom(c.getLong(6), c.getLong(3)),
                )
            } ?: return@tx false
            d.execSQL("UPDATE messages SET mstate = $M_READY, status = $PENDING WHERE id = ?", arrayOf<Any>(id))
            queue(
                d, id, row[0] as String, "m",
                mediaContent(d, row[1] as Long, row[2] as String, row[3] as Long, JSONObject(row[4] as String), row[5] as String?, row[6] as Long),
            )
            true
        }
    }

    @Synchronized
    fun mediaUploadFailed(ctx: Context, id: String) {
        db(ctx).execSQL(
            "UPDATE messages SET mstate = $M_FAILED WHERE id = ? AND dir = $MINE AND mstate = $M_SENDING",
            arrayOf<Any>(id),
        )
    }

    /** للتنزيل: رقم الملف وحجمه (رسالة واصلة لسا ما نزلت). */
    @Synchronized
    fun downloadInfo(ctx: Context, id: String): Map<String, Any?>? {
        val d = db(ctx)
        return d.rawQuery(
            "SELECT media, mstate FROM messages WHERE id = ? AND dir = $IN AND deleted = 0 AND media IS NOT NULL",
            arrayOf(id),
        ).use { c ->
            if (!c.moveToFirst() || c.getInt(1) == M_READY) return null
            val md = JSONObject(c.getString(0))
            mapOf("id" to id, "mid" to md.optString("mid"), "size" to md.optLong("size"), "kind" to md.optString("k"))
        }
    }

    /**
     * نزل الملف (لسا مشفّر) بملف مؤقت: منتأكد من توقيعه بالمفتاح يلي إجا بالرسالة،
     * ومنحفظه مشفّر. إذا التوقيع غلط (حدا لعب فيه): منرفضه.
     */
    @Synchronized
    fun mediaDownloaded(ctx: Context, id: String, tempPath: String): Boolean {
        appDir = ctx.filesDir
        val d = db(ctx)
        val temp = File(tempPath)
        try {
            if (!temp.exists() || !temp.canonicalPath.startsWith(ctx.cacheDir.canonicalPath)) return false
            val md = mediaOf(d, id)?.let { JSONObject(it) } ?: return false
            val key = b64d(md.optString("key"))
            if (temp.length() != md.optLong("size") || !MediaCrypto.verify(temp, key)) return false
            val dest = File(Media.storeDir(ctx), md.optString("mid") + ".enc")
            if (!temp.renameTo(dest)) {
                temp.copyTo(dest, overwrite = true)
            }
            d.execSQL("UPDATE messages SET mstate = $M_READY WHERE id = ?", arrayOf<Any>(id))
            return true
        } finally {
            temp.delete()
        }
    }

    /** الملف ما عاد موجود عالسيرفر (انمسح أو خلصت مدته). */
    @Synchronized
    fun mediaGone(ctx: Context, id: String) {
        db(ctx).execSQL("UPDATE messages SET mstate = $M_FAILED WHERE id = ? AND dir = $IN AND mstate != $M_READY", arrayOf<Any>(id))
    }

    private fun readyMedia(ctx: Context, id: String): Pair<File, ByteArray>? {
        appDir = ctx.filesDir
        val d = db(ctx)
        val md = d.rawQuery("SELECT media FROM messages WHERE id = ? AND mstate = $M_READY AND deleted = 0", arrayOf(id)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) JSONObject(c.getString(0)) else null
        } ?: return null
        val f = encFile(md.optString("mid")) ?: return null
        if (!f.exists()) return null
        return f to b64d(md.optString("key"))
    }

    /** صورة مفكوكة بالذاكرة بس (للعرض). */
    @Synchronized
    fun mediaBytes(ctx: Context, id: String): ByteArray? {
        val (f, key) = readyMedia(ctx, id) ?: return null
        if (f.length() > 16L * 1024 * 1024) return null
        val out = ByteArrayOutputStream(f.length().toInt())
        MediaCrypto.decrypt(f, key, out)
        return out.toByteArray()
    }

    /** صوت/فيديو: نسخة مفكوكة مؤقتة بـ cache (بتنمسح بعد التشغيل). */
    @Synchronized
    fun mediaPlainFile(ctx: Context, id: String, ext: String): File? {
        val (f, key) = readyMedia(ctx, id) ?: return null
        val out = File(Media.playDir(ctx), UUID.randomUUID().toString() + "." + ext)
        try {
            out.outputStream().use { MediaCrypto.decrypt(f, key, it) }
        } catch (e: Exception) {
            out.delete() // ما منترك نص فيديو مفكوك
            throw e
        }
        return out
    }

    // ───────────── الدفعة ٤: الرسائل المؤقتة ─────────────

    internal fun ttlOf(d: SQLiteDatabase, peer: String): Long =
        d.rawQuery("SELECT ttl FROM contacts WHERE peer = ?", arrayOf(peer)).use { c ->
            if (c.moveToFirst()) c.getLong(0) else 0L
        }

    /** مدة رسالة مني من وقت حذفها (لإعادة إرسالها بنفس المدة). */
    internal fun ttlFrom(expires: Long, ts: Long): Long =
        if (expires <= 0) 0L else ((expires - ts) / 1000).coerceIn(1, MAX_TTL)

    private fun ttlLabel(ttl: Long): String = when (ttl) {
        86_400L -> "٢٤ ساعة"
        604_800L -> "٧ أيام"
        7_776_000L -> "٩٠ يوماً"
        else -> ""
    }

    private fun ttlText(ttl: Long, mine: Boolean): String = when {
        ttl == 0L && mine -> "⏱ أوقفتَ الرسائل المؤقتة."
        ttl == 0L -> "⏱ أوقف الطرف الآخر الرسائل المؤقتة."
        mine -> "⏱ فعّلتَ الرسائل المؤقتة: الرسائل الجديدة تُحذف بعد ${ttlLabel(ttl)}."
        else -> "⏱ فعّل الطرف الآخر الرسائل المؤقتة: الرسائل الجديدة تُحذف بعد ${ttlLabel(ttl)}."
    }

    /**
     * غيّرت مدة الرسائل المؤقتة: منحفظها، منكتب سطر بالمحادثة، ومنبعتها للطرف التاني
     * (مشفّرة، بالدور متل أي رسالة، فبتوصل بالترتيب الصح).
     */
    @Synchronized
    fun setTtl(ctx: Context, peer: String, ttl: Long): Boolean {
        val d = db(ctx)
        if (ttl !in TTL_CHOICES) return false
        if (Groups.isGroup(peer)) return false
        val st = stateOf(d, peer) ?: return false
        if (st == STATE_BLOCKED) return false
        if (ttlOf(d, peer) == ttl) return true
        return tx(d) {
            d.execSQL("UPDATE contacts SET ttl = ? WHERE peer = ?", arrayOf<Any>(ttl, peer))
            addSystem(d, peer, ttlText(ttl, mine = true))
            queue(
                d, UUID.randomUUID().toString(), peer, "d",
                JSONObject().put("k", "d").put("s", ttl).put("ts", System.currentTimeMillis()),
            )
            true
        }
    }

    /** بيمسح الرسائل يلي خلصت مدتها (فعلياً، مع ملفاتها). بيرجّع المحادثات يلي تغيّرت. */
    private fun sweepIn(d: SQLiteDatabase): List<String> {
        val now = System.currentTimeMillis()
        val rows = d.rawQuery(
            "SELECT id, peer, media FROM messages WHERE expires > 0 AND expires <= ? LIMIT 2000",
            arrayOf(now.toString()),
        ).use { c ->
            val out = mutableListOf<Triple<String, String, String?>>()
            while (c.moveToNext()) out.add(Triple(c.getString(0), c.getString(1), if (c.isNull(2)) null else c.getString(2)))
            out
        }
        if (rows.isEmpty()) return emptyList()
        val peers = rows.map { it.second }.distinct()
        tx(d) {
            for ((id, _, _) in rows) {
                d.delete("messages", "id = ?", arrayOf(id))
                d.delete("outbox", "id = ?", arrayOf(id))
                Mutakhaffi.drop(d, id)
            }
            for (p in peers) recountUnread(d, p)
        }
        for ((_, _, media) in rows) if (media != null) dropMediaFile(media)
        return peers
    }

    @Synchronized
    fun sweep(ctx: Context): List<String> {
        appDir = ctx.filesDir
        return sweepIn(db(ctx))
    }

    /** أقرب وقت رح تنحذف فيه رسالة (لحتى فلاتر تعرف إمتى تحدّث). ٠ = ما في. */
    @Synchronized
    fun nextExpiry(ctx: Context): Long =
        db(ctx).rawQuery("SELECT MIN(expires) FROM messages WHERE expires > 0", arrayOf<String>()).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else 0L
        }

    // ───────────── الدفعة ٣: إشارات المكالمات (مشفّرة من طرف لطرف) ─────────────

    /**
     * بيشفّر إشارة مكالمة (عرض/جواب/إنهاء) بنفس جلسة سيغنال مع الشخص. ما بتنحفظ
     * ولا بتدخل الدور: بتمرق مباشرة عبر الاتصال. السيرفر ما بيشوف شي منها
     * (ولا حتى عناوين الشبكة)، فما بيقدر يتنصّت أو يتدخّل بالمكالمة.
     */
    @Synchronized
    fun seal(ctx: Context, peer: String, json: String): String? {
        val d = db(ctx)
        if (!uuidRe.matches(peer)) return null
        if (stateOf(d, peer) != STATE_OK) return null
        if (safetyOf(d, peer) == SAFETY_CHANGED) return null
        val store = VaultStore(d)
        if (!store.containsSession(addr(peer))) return null
        return tx(d) {
            val cipher = SessionCipher(store, addr(me(d)), addr(peer))
            val m = cipher.encrypt(pad(json.toByteArray(Charsets.UTF_8)))
            val type = if (m.type == CiphertextMessage.PREKEY_TYPE) TYPE_PREKEY else TYPE_NORMAL
            val ser = m.serialize()
            val out = ByteArray(ser.size + 1)
            out[0] = type.toByte()
            System.arraycopy(ser, 0, out, 1, ser.size)
            b64(out)
        }
    }

    /** بيفك إشارة مكالمة. null إذا ما انفكت، أو من حدا مش من جهات اتصالي. */
    @Synchronized
    fun openSealed(ctx: Context, from: String, body: String): String? {
        val d = db(ctx)
        if (!uuidRe.matches(from)) return null
        if (stateOf(d, from) != STATE_OK) return null
        if (safetyOf(d, from) == SAFETY_CHANGED) return null
        val raw = try {
            b64d(body)
        } catch (_: Exception) {
            return null
        }
        if (raw.size < 2) return null
        val ct = raw.copyOfRange(1, raw.size)
        d.beginTransaction()
        try {
            val store = VaultStore(d)
            val cipher = SessionCipher(store, addr(me(d)), addr(from))
            val oldIdentity = store.getIdentity(addr(from))
            val plain = try {
                when (raw[0].toInt()) {
                    TYPE_PREKEY -> cipher.decrypt(PreKeySignalMessage(ct))
                    TYPE_NORMAL -> cipher.decrypt(SignalMessage(ct))
                    else -> return null
                }
            } catch (_: Exception) {
                return null
            }
            val newIdentity = store.getIdentity(addr(from))
            val changed = oldIdentity != null && newIdentity != null && oldIdentity != newIdentity
            if (changed) identityChanged(d, from)
            d.setTransactionSuccessful()
            // مكالمة بمفتاح جديد من شخص تحقّقنا منه: ما منرنّ لحتى نأكّد رمز الأمان
            if (changed && safetyOf(d, from) == SAFETY_CHANGED) return null
            return String(unpad(plain), Charsets.UTF_8)
        } finally {
            d.endTransaction()
        }
    }

    /** سطر بالمحادثة عن مكالمة («مكالمة صوتية · ٢:٣١» / «مكالمة فائتة»). */
    @Synchronized
    fun addCallLog(ctx: Context, peer: String, text: String) {
        val d = db(ctx)
        if (stateOf(d, peer) == null) return
        tx(d) { addSystem(d, peer, text.take(80), prefix = "call-") }
    }

    /** اسم الشخص للعرض (إشعار المكالمة). */
    @Synchronized
    fun titleOf(ctx: Context, peer: String): String {
        val c = contactIn(db(ctx), peer) ?: return "رَسيل"
        return (c["name"] as? String)?.takeIf { it.isNotBlank() } ?: (c["phone"] as? String) ?: "مستخدم رَسيل"
    }

    /** كم شي ناطر ينبعت (للفحص). */
    @Synchronized
    fun pendingCount(ctx: Context): Int =
        db(ctx).rawQuery("SELECT COUNT(*) FROM outbox", arrayOf<String>()).use { c ->
            if (c.moveToFirst()) c.getInt(0) else 0
        }
}
