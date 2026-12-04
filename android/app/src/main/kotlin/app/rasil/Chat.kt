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
    private const val MAX_TEXT = 4000
    private const val TYPE_PREKEY = 3
    private const val TYPE_NORMAL = 2

    // حالات رسائلي
    const val PENDING = 0
    const val SENT = 1
    const val DELIVERED = 2
    const val READ = 3
    const val FAILED = -1

    // نوع الرسالة بالجدول
    private const val IN = 0
    private const val MINE = 1
    private const val SYSTEM = 2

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
        repairOrder(d)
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
            for (peer in peers) {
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
                d.execSQL(
                    "UPDATE contacts SET last_pos = ? WHERE peer = ?",
                    arrayOf<Any>(ids.size.toDouble(), peer),
                )
            }
            d.execSQL("INSERT OR REPLACE INTO meta (k, v) VALUES ('chat_order_v2', X'31')")
            d.setTransactionSuccessful()
        } finally {
            d.endTransaction()
        }
    }

    /** حساب جديد = مفاتيح جديدة: كل المحادثات القديمة ما عاد فينا نكمّلها. */
    fun clear(d: SQLiteDatabase) {
        VaultStore.clear(d)
        for (t in listOf("contacts", "messages", "outbox", "failed_in")) d.execSQL("DELETE FROM $t")
    }

    // ───────────── أدوات ─────────────

    private fun db(ctx: Context) = Vault.database(ctx)

    private fun me(d: SQLiteDatabase): String = metaText(d, "account_id") ?: throw IllegalStateException("not_registered")

    private fun metaText(d: SQLiteDatabase, k: String): String? =
        d.rawQuery("SELECT v FROM meta WHERE k = ?", arrayOf(k)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) String(c.getBlob(0), Charsets.UTF_8) else null
        }

    private fun addr(id: String) = SignalProtocolAddress(id, VaultStore.DEVICE_ID)

    private fun <T> tx(d: SQLiteDatabase, block: () -> T): T {
        d.beginTransaction()
        try {
            val r = block()
            d.setTransactionSuccessful()
            return r
        } finally {
            d.endTransaction()
        }
    }

    private fun b64d(s: String): ByteArray = Base64.decode(s, Base64.DEFAULT)
    private fun b64(b: ByteArray): String = Base64.encodeToString(b, Base64.NO_WRAP)

    private val uuidRe = Regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")

    private fun pad(plain: ByteArray): ByteArray {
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

    private fun nextPos(d: SQLiteDatabase, peer: String): Double =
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

    private fun touch(d: SQLiteDatabase, peer: String, pos: Double, ts: Long) {
        d.execSQL(
            "UPDATE contacts SET last_pos = MAX(last_pos, ?), last_ts = MAX(last_ts, ?) WHERE peer = ?",
            arrayOf<Any>(pos, ts, peer),
        )
    }

    private fun addSystem(d: SQLiteDatabase, peer: String, text: String) {
        val pos = nextPos(d, peer)
        val now = System.currentTimeMillis()
        d.insert("messages", null, ContentValues().apply {
            put("id", "sys-" + UUID.randomUUID())
            put("peer", peer)
            put("dir", SYSTEM)
            put("body", text)
            put("ts", now)
            put("status", 0)
            put("pos", pos)
        })
        touch(d, peer, pos, now)
    }

    private fun queue(d: SQLiteDatabase, id: String, peer: String, kind: String, content: JSONObject) {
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
    private fun queueIds(d: SQLiteDatabase, peer: String, kind: String, base: JSONObject, ids: List<String>) {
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
            ensureContact(d, peer, phone, null, verified = true)
            if (old != null && old != identity) {
                addSystem(d, peer, "تغيّر مفتاح الأمان لهذه المحادثة، ربما أعاد التسجيل.")
            }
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
            contactIn(d, peer)!!
        }
    }

    /** رسالة نصية جديدة: بتنحفظ فوراً (بتطلع عالشاشة) وبتستنّى دورها لتنبعت. */
    @Synchronized
    fun queueText(ctx: Context, peer: String, text: String): Map<String, Any?> {
        val d = db(ctx)
        val body = text.trim().take(MAX_TEXT)
        require(body.isNotEmpty()) { "empty" }
        return tx(d) {
            val c = d.rawQuery("SELECT next_c FROM contacts WHERE peer = ?", arrayOf(peer)).use { cur ->
                if (cur.moveToFirst()) cur.getLong(0) else throw IllegalStateException("no_contact")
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
            })
            touch(d, peer, pos, now)
            queue(d, id, peer, "t", textContent(d, c, body, now))
            mapOf("id" to id, "peer" to peer, "dir" to MINE, "body" to body, "ts" to now, "status" to PENDING)
        }
    }

    private fun textContent(d: SQLiteDatabase, c: Long, body: String, ts: Long) = JSONObject()
        .put("k", "t")
        .put("c", c)
        .put("x", body)
        .put("ts", ts)
        .put("p", metaText(d, "phone") ?: "")
        .put("n", metaText(d, "name") ?: "")

    /**
     * أول شي بالدور: بيتشفّر وبيرجع جاهز للإرسال.
     * إذا ما في جلسة مع الشخص: {need_session, peer, phone} (فلاتر بتجيب مفاتيحه وبترجع).
     */
    @Synchronized
    fun nextOutgoing(ctx: Context): Map<String, Any?>? {
        val d = db(ctx)
        val row = d.rawQuery("SELECT id, peer, content, kind FROM outbox ORDER BY seq LIMIT 1", arrayOf<String>())
            .use { c -> if (c.moveToFirst()) listOf(c.getString(0), c.getString(1), c.getString(2), c.getString(3)) else null }
            ?: return null
        val (id, peer, content, kind) = row
        return tx(d) {
            val store = VaultStore(d)
            if (!store.containsSession(addr(peer))) {
                val phone = d.rawQuery("SELECT phone FROM contacts WHERE peer = ? AND verified = 1", arrayOf(peer)).use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null
                }
                return@tx mapOf("need_session" to true, "id" to id, "peer" to peer, "phone" to phone)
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
            mapOf("id" to id, "peer" to peer, "body" to b64(out), "push" to (kind == "t"))
        }
    }

    /** السيرفر قال «انبعتت». */
    @Synchronized
    fun markSent(ctx: Context, id: String) {
        val d = db(ctx)
        tx(d) {
            d.delete("outbox", "id = ?", arrayOf(id))
            d.execSQL("UPDATE messages SET status = MAX(status, $SENT) WHERE id = ? AND dir = $MINE", arrayOf<Any>(id))
        }
    }

    /** ما في أمل تنبعت (الرقم ما عاد على رَسيل مثلاً). */
    @Synchronized
    fun markFailed(ctx: Context, id: String) {
        val d = db(ctx)
        tx(d) {
            d.delete("outbox", "id = ?", arrayOf(id))
            d.execSQL("UPDATE messages SET status = $FAILED WHERE id = ? AND dir = $MINE AND status = $PENDING", arrayOf<Any>(id))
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
                addSystem(d, from, "تغيّر مفتاح الأمان لهذه المحادثة، ربما أعاد التسجيل.")
            }
            val result = handle(d, from, id, unpadJson(plain), openPeer)
            d.setTransactionSuccessful()
            return result
        } finally {
            d.endTransaction()
        }
    }

    private fun unpadJson(plain: ByteArray): JSONObject? = try {
        JSONObject(String(unpad(plain), Charsets.UTF_8))
    } catch (_: Exception) {
        null
    }

    private fun handle(d: SQLiteDatabase, from: String, id: String, m: JSONObject?, openPeer: String?): Map<String, Any?> {
        if (m == null) return mapOf("kind" to "ignored", "peer" to from)
        when (m.optString("k")) {
            "t" -> {
                val text = m.optString("x").take(MAX_TEXT)
                if (text.isEmpty()) return mapOf("kind" to "ignored", "peer" to from)
                val c = m.optLong("c", 0)
                val now = System.currentTimeMillis()
                // وقت المرسل، بس مو بالمستقبل (ساعة موبايله ممكن تكون غلط)
                val ts = m.optLong("ts", now).coerceIn(0, now)
                val phone = m.optString("p").takeIf { it.startsWith("+") && it.length in 8..16 }
                val name = m.optString("n").trim().takeIf { it.isNotEmpty() }
                ensureContact(d, from, phone, name, verified = false)
                val pos = incomingPos(d, from, c)
                val open = openPeer == from
                d.insert("messages", null, ContentValues().apply {
                    put("id", id)
                    put("peer", from)
                    put("dir", IN)
                    put("c", c)
                    put("body", text)
                    put("ts", ts)
                    put("status", if (open) 1 else 0)
                    put("pos", pos)
                })
                touch(d, from, pos, ts)
                if (!open) d.execSQL("UPDATE contacts SET unread = unread + 1 WHERE peer = ?", arrayOf<Any>(from))
                // علامة وحدة بس: إذا المحادثة مفتوحة «انقرت» مباشرة (بدون «وصلت»)
                val s = if (open) "r" else "d"
                queueIds(d, from, "r$s", JSONObject().put("k", "r").put("s", s), listOf(id))
                return mapOf("kind" to "text", "peer" to from, "id" to id)
            }
            "r" -> {
                val status = when (m.optString("s")) {
                    "d" -> DELIVERED
                    "r" -> READ
                    else -> return mapOf("kind" to "ignored", "peer" to from)
                }
                val ids = m.optJSONArray("ids") ?: JSONArray()
                for (i in 0 until minOf(ids.length(), 400)) {
                    d.execSQL(
                        "UPDATE messages SET status = MAX(status, $status) WHERE id = ? AND peer = ? AND dir = $MINE",
                        arrayOf<Any>(ids.getString(i), from),
                    )
                }
                return mapOf("kind" to "receipt", "peer" to from)
            }
            "rt" -> {
                // الطرف التاني ما قدر يفك رسائل منا: منرجّعها عالدور بنفس أرقامها
                val ids = m.optJSONArray("ids") ?: JSONArray()
                var n = 0
                for (i in 0 until minOf(ids.length(), 400)) {
                    val mid = ids.getString(i)
                    d.rawQuery(
                        "SELECT c, body, ts FROM messages WHERE id = ? AND peer = ? AND dir = $MINE",
                        arrayOf(mid, from),
                    ).use { c ->
                        if (c.moveToFirst()) {
                            queue(d, mid, from, "t", textContent(d, c.getLong(0), c.getString(1), c.getLong(2)))
                            n++
                        }
                    }
                }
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
                for (chunk in ids.chunked(400)) {
                    queueIds(d, peer, "rr", JSONObject().put("k", "r").put("s", "r"), chunk)
                }
            }
            ids.size
        }
    }

    private fun contactIn(d: SQLiteDatabase, peer: String): Map<String, Any?>? =
        d.rawQuery("SELECT peer, phone, name, unread, verified FROM contacts WHERE peer = ?", arrayOf(peer)).use { c ->
            if (!c.moveToFirst()) null
            else mapOf(
                "peer" to c.getString(0),
                "phone" to (if (c.isNull(1)) null else c.getString(1)),
                "name" to (if (c.isNull(2)) null else c.getString(2)),
                "unread" to c.getInt(3),
                "verified" to (c.getInt(4) == 1),
            )
        }

    @Synchronized
    fun contact(ctx: Context, peer: String): Map<String, Any?>? = contactIn(db(ctx), peer)

    /** قائمة الدردشات: الأحدث فوق، مع آخر رسالة. */
    @Synchronized
    fun chats(ctx: Context): List<Map<String, Any?>> {
        val d = db(ctx)
        return d.rawQuery(
            "SELECT c.peer, c.phone, c.name, c.unread, m.body, m.ts, m.dir, m.status FROM contacts c " +
                "LEFT JOIN messages m ON m.id = (SELECT id FROM messages WHERE peer = c.peer ORDER BY pos DESC LIMIT 1) " +
                "ORDER BY c.last_ts DESC LIMIT 500",
            arrayOf<String>(),
        ).use { c ->
            val out = mutableListOf<Map<String, Any?>>()
            while (c.moveToNext()) {
                out.add(mapOf(
                    "peer" to c.getString(0),
                    "phone" to (if (c.isNull(1)) null else c.getString(1)),
                    "name" to (if (c.isNull(2)) null else c.getString(2)),
                    "unread" to c.getInt(3),
                    "last" to (if (c.isNull(4)) null else c.getString(4)),
                    "ts" to (if (c.isNull(5)) 0L else c.getLong(5)),
                    "dir" to (if (c.isNull(6)) -1 else c.getInt(6)),
                    "status" to (if (c.isNull(7)) 0 else c.getInt(7)),
                ))
            }
            out
        }
    }

    /** آخر رسائل المحادثة، بالترتيب (الأقدم أول). */
    @Synchronized
    fun messages(ctx: Context, peer: String, limit: Int): List<Map<String, Any?>> {
        val d = db(ctx)
        val n = limit.coerceIn(1, 1000)
        return d.rawQuery(
            "SELECT id, peer, dir, body, ts, status FROM (" +
                "SELECT id, peer, dir, body, ts, status, pos FROM messages WHERE peer = ? ORDER BY pos DESC LIMIT $n" +
                ") ORDER BY pos ASC",
            arrayOf(peer),
        ).use { c ->
            val out = mutableListOf<Map<String, Any?>>()
            while (c.moveToNext()) out.add(messageMap(c))
            out
        }
    }

    /**
     * للإشعار (١.٧): آخر الرسائل يلي ما انقرت من هالشخص (الأقدم أول)، وعددها كلها.
     */
    @Synchronized
    fun unreadPreview(ctx: Context, peer: String, limit: Int): Pair<List<String>, Int> {
        val d = db(ctx)
        val lines = d.rawQuery(
            "SELECT body FROM (SELECT body, pos FROM messages WHERE peer = ? AND dir = $IN AND status = 0 " +
                "ORDER BY pos DESC LIMIT ${limit.coerceIn(1, 20)}) ORDER BY pos ASC",
            arrayOf(peer),
        ).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }
        val total = d.rawQuery(
            "SELECT COUNT(*) FROM messages WHERE peer = ? AND dir = $IN AND status = 0",
            arrayOf(peer),
        ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
        return lines to total
    }

    /** كم شي ناطر ينبعت (للفحص). */
    @Synchronized
    fun pendingCount(ctx: Context): Int =
        db(ctx).rawQuery("SELECT COUNT(*) FROM outbox", arrayOf<String>()).use { c ->
            if (c.moveToFirst()) c.getInt(0) else 0
        }
}
