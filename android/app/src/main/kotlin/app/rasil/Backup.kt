package app.rasil

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.provider.DocumentsContract
import net.zetetic.database.sqlcipher.SQLiteDatabase
import org.json.JSONObject
import org.signal.libsignal.messagebackup.AccountEntropyPool
import org.signal.libsignal.protocol.kdf.HKDF
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.BufferedReader
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.Deflater
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * النسخة الاحتياطية المشفّرة (الدفعة ٨). محلية بالكامل: ولا طلب للسيرفر، والملف بينحفظ
 * وين ما بدو المستخدم (الموبايل، Google Drive…). يلي عنده الملف بلا الرمز ما بيشوف شي.
 *
 * الرمز: ٦٤ حرف ورقم من libsignal (AccountEntropyPool، نفس يلي بيستعمله سيغنال)، بيتولّد
 * هون وما بيطلع من الموبايل. الرمز ← BackupKey (libsignal) ← HKDF مع salt لكل ملف.
 *
 * شو جوّا الملف: جهات الاتصال، المحادثات، أسماء أعضاء المجموعات، الرسائل، والوسائط (اختياري).
 * شو **ما** بينحفظ أبداً:
 * - مفاتيح Signal (الهوية والجلسات) وكلمة سر الجهاز: التسجيل من جديد بيعمل مفاتيح جديدة،
 *   فملف مسروق مع رمزه بيكشف القديم بس، وما بيخلّي حدا ينتحل الحساب أو يقرا الجديد.
 * - الرسائل المؤقتة (انوعد صاحبها إنها بتنمسح).
 * - علامة «تم التحقق»: رمز الأمان بيتغيّر مع المفاتيح الجديدة، فلازم مقارنة جديدة.
 */
object Backup {

    private const val VERSION = 1
    private const val PAGE = 400
    private val mediaRe = Regex("^media/([0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})\\.enc$")
    private val idRe = Regex("^[A-Za-z0-9-]{8,80}$")

    /** خطأ مفهوم لفلاتر. */
    class Fail(val code: String) : Exception(code)

    private val busy = AtomicBoolean(false)

    @Volatile private var done = 0L
    @Volatile private var total = 0L

    fun progress(): Map<String, Any> = mapOf("busy" to busy.get(), "done" to done, "total" to total)

    private inline fun <T> exclusive(block: () -> T): T {
        if (!busy.compareAndSet(false, true)) throw Fail("busy")
        done = 0
        total = 0
        try {
            return block()
        } finally {
            busy.set(false)
        }
    }

    // ───────────── الرمز ─────────────

    private fun putMeta(d: SQLiteDatabase, k: String, v: String) =
        d.execSQL("INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)", arrayOf<Any>(k, v.toByteArray(Charsets.UTF_8)))

    /** الرمز (بيتولّد أول مرة، وبيضل نفسه لكل النسخ الجاية). محفوظ بالخزنة المشفّرة. */
    fun code(ctx: Context): String = synchronized(Chat) {
        val d = Chat.db(ctx)
        Chat.metaText(d, "backup_code") ?: AccountEntropyPool.generate().also { putMeta(d, "backup_code", it) }
    }

    /** المستخدم قال إنه حفظ الرمز عنده. */
    fun confirmCode(ctx: Context) = synchronized(Chat) { putMeta(Chat.db(ctx), "backup_ok", "1") }

    fun info(ctx: Context): Map<String, Any?> {
        val (ready, last) = synchronized(Chat) {
            val d = Chat.db(ctx)
            (Chat.metaText(d, "backup_ok") != null) to (Chat.metaText(d, "backup_at")?.toLongOrNull() ?: 0L)
        }
        val media = Media.storeDir(ctx).listFiles()?.filter { it.name.endsWith(".enc") }?.sumOf { it.length() } ?: 0L
        return mapOf("ready" to ready, "last" to last, "media" to media)
    }

    private class Keys(val file: ByteArray, val check: ByteArray)

    private fun derive(code: String, salt: ByteArray): Keys {
        val root = AccountEntropyPool.deriveBackupKey(code).serialize()
        val out = HKDF.deriveSecrets(root, salt, "Rasil backup v1".toByteArray(Charsets.US_ASCII), 64 + BackupFile.CHECK)
        root.fill(0)
        return Keys(out.copyOf(64), out.copyOfRange(64, 64 + BackupFile.CHECK))
    }

    // ───────────── الحفظ ─────────────

    /** بيكتب النسخة بالملف يلي اختاره المستخدم. إذا فشل: بيمسح الملف الناقص. */
    fun create(ctx: Context, uri: Uri, withMedia: Boolean): Map<String, Any?> = exclusive {
        try {
            write(ctx, uri, withMedia)
        } catch (e: Throwable) {
            try {
                DocumentsContract.deleteDocument(ctx.contentResolver, uri)
            } catch (_: Exception) {
            }
            throw e
        }
    }

    private fun write(ctx: Context, uri: Uri, withMedia: Boolean): Map<String, Any?> {
        val salt = BackupFile.newSalt()
        val keys = derive(code(ctx), salt)
        val now = System.currentTimeMillis()
        var messages = 0
        var files = 0
        val raw = ctx.contentResolver.openOutputStream(uri, "w") ?: throw Fail("write")
        raw.use { stream ->
            val buffered = BufferedOutputStream(stream, 256 * 1024)
            val enc = BackupFile.Writer(buffered, keys.file, salt, keys.check)
            val zip = ZipOutputStream(enc)
            val mids = LinkedHashSet<String>()
            // النصوص: والخزنة مقفولة علينا، فالنسخة لقطة وحدة متناسقة (ثواني)
            synchronized(Chat) {
                val d = Chat.db(ctx)
                val manifest = JSONObject()
                    .put("v", VERSION)
                    .put("at", now)
                    .put("account", Chat.me(d))
                    .put("phone", Chat.metaText(d, "phone") ?: "")
                zip.putNextEntry(ZipEntry("manifest.json"))
                zip.write(manifest.toString().toByteArray(Charsets.UTF_8))
                zip.closeEntry()
                dump(d, zip, "contacts", "contacts.jsonl", "1") {}
                dump(d, zip, "group_members", "members.jsonl", "1") { it.remove("keysent") }
                dump(d, zip, "messages", "messages.jsonl", "expires = 0") { o ->
                    messages++
                    // لعبة متخفّي شغّالة: بتنحفظ منتهية، بلا دوري ولا الكلمة
                    if (o.optInt("fx") == Chat.FX_MT && o.optInt("deleted") != 1) o.put("body", Mutakhaffi.export(o.optString("body")))
                    val md = o.optString("media")
                    if (withMedia && md.isNotEmpty()) mids.add(JSONObject(md).optString("mid"))
                }
            }
            // الوسائط: أصلاً مشفّرة (كل ملف بمفتاحه)، فما منضغطها. الخزنة هون مش مقفولة:
            // الرسائل بتضل توصل، وملف انمسح بهالوقت منتخطّاه.
            val dir = Media.storeDir(ctx)
            val list = mids.map { it to File(dir, "$it.enc") }
                .filter { mediaRe.matches("media/${it.first}.enc") && it.second.exists() }
            total = list.sumOf { it.second.length() }
            zip.setLevel(Deflater.NO_COMPRESSION)
            val buf = ByteArray(64 * 1024)
            for ((mid, f) in list) {
                val input = try {
                    f.inputStream()
                } catch (_: java.io.FileNotFoundException) {
                    continue
                }
                input.use {
                    zip.putNextEntry(ZipEntry("media/$mid.enc"))
                    while (true) {
                        val n = it.read(buf)
                        if (n < 0) break
                        zip.write(buf, 0, n)
                        done += n
                    }
                    zip.closeEntry()
                    files++
                }
            }
            zip.finish()
            enc.finish()
        }
        synchronized(Chat) { putMeta(Chat.db(ctx), "backup_at", now.toString()) }
        return mapOf("at" to now, "messages" to messages, "files" to files)
    }

    /** جدول كامل، سطر JSON لكل صف (على دفعات، فما بتتعبّى الذاكرة). */
    private fun dump(d: SQLiteDatabase, zip: ZipOutputStream, table: String, entry: String, where: String, each: (JSONObject) -> Unit) {
        zip.putNextEntry(ZipEntry(entry))
        var after = -1L
        while (true) {
            var n = 0
            d.rawQuery(
                "SELECT rowid AS rid_, * FROM $table WHERE rowid > ? AND $where ORDER BY rowid LIMIT $PAGE",
                arrayOf(after.toString()),
            ).use { c ->
                while (c.moveToNext()) {
                    n++
                    after = c.getLong(0)
                    val o = row(c)
                    each(o)
                    zip.write(o.toString().toByteArray(Charsets.UTF_8))
                    zip.write('\n'.code)
                }
            }
            if (n < PAGE) break
        }
        zip.closeEntry()
    }

    private fun row(c: Cursor): JSONObject {
        val o = JSONObject()
        for (i in 1 until c.columnCount) {
            when (c.getType(i)) {
                Cursor.FIELD_TYPE_INTEGER -> o.put(c.getColumnName(i), c.getLong(i))
                Cursor.FIELD_TYPE_FLOAT -> o.put(c.getColumnName(i), c.getDouble(i))
                Cursor.FIELD_TYPE_STRING -> o.put(c.getColumnName(i), c.getString(i))
            }
        }
        return o
    }

    // ───────────── الاستعادة ─────────────

    private fun inbox(ctx: Context) = File(File(ctx.cacheDir, "backup").apply { mkdirs() }, "in.bak")

    fun drop(ctx: Context) {
        inbox(ctx).delete()
    }

    /** بينسخ الملف المختار لعنا (ممكن يكون من Drive) وبيتأكد إنه نسخة من رَسيل. */
    fun pick(ctx: Context, uri: Uri): Map<String, Any?> = exclusive {
        val f = inbox(ctx)
        try {
            val input = ctx.contentResolver.openInputStream(uri) ?: throw Fail("read")
            input.use { i ->
                FileOutputStream(f).use { o ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = i.read(buf)
                        if (n < 0) break
                        // ملف مش إلنا: منوقف من أول بايتات بدل ما ننسخه كله
                        if (done == 0L && n >= BackupFile.MAGIC.size &&
                            !buf.copyOf(BackupFile.MAGIC.size).contentEquals(BackupFile.MAGIC)
                        ) throw Fail("not_backup")
                        if (f.usableSpace < 32L * 1024 * 1024) throw Fail("no_space")
                        o.write(buf, 0, n)
                        done += n
                    }
                }
            }
            if (BackupFile.readHeader(f) == null) throw Fail("not_backup")
            mapOf("size" to f.length())
        } catch (e: Throwable) {
            f.delete()
            throw e
        }
    }

    /**
     * بيدمج النسخة مع يلي عندي (ما بيمسح شي موجود). كل النصوص بعملية وحدة: يا كلها يا ولا شي.
     * رمز غلط: الملف بيضل، فالمستخدم بيجرّب مرة تانية بلا ما يختاره من جديد.
     */
    fun restore(ctx: Context, rawCode: String): Map<String, Any?> = exclusive {
        val f = inbox(ctx)
        val head = (if (f.exists()) BackupFile.readHeader(f) else null) ?: throw Fail("not_backup")
        val code = BackupFile.cleanCode(rawCode)
        if (code.length != 64 || !AccountEntropyPool.isValid(code)) throw Fail("bad_code")
        val keys = derive(code, head.salt)
        if (!BackupFile.sameCheck(keys.check, head.check)) throw Fail("wrong_code")
        total = f.length() * 2 // نص للفحص، ونص للاستعادة
        if (!BackupFile.verify(f, keys.file) { done = it }) throw Fail("corrupt")
        if (Media.storeDir(ctx).usableSpace < f.length() + 32L * 1024 * 1024) throw Fail("no_space")

        val res = ZipInputStream(BufferedInputStream(BackupFile.open(f, keys.file), 256 * 1024)).use { zip ->
            val manifest = JSONObject(String(entry(zip, "manifest.json").readBytes(), Charsets.UTF_8))
            if (manifest.optInt("v") > VERSION) throw Fail("newer")
            val imp = synchronized(Chat) {
                val d = Chat.db(ctx)
                if (manifest.optString("phone") != (Chat.metaText(d, "phone") ?: "")) throw Fail("other_account")
                Chat.tx(d) {
                    Import(d, manifest.optString("account")).run {
                        lines(entry(zip, "contacts.jsonl"), this::contact)
                        lines(entry(zip, "members.jsonl"), this::member)
                        lines(entry(zip, "messages.jsonl"), this::message)
                        finish()
                        if (Chat.metaText(d, "backup_ok") == null) {
                            // نفس الرمز بيضل للنسخ الجاية، فما بيصير عنده رمزين
                            putMeta(d, "backup_code", code)
                            putMeta(d, "backup_ok", "1")
                        }
                        this
                    }
                }
            }
            val files = media(ctx, zip, imp.media)
            mapOf("messages" to imp.count, "chats" to imp.chats, "files" to files)
        }
        f.delete()
        res
    }

    private fun entry(zip: ZipInputStream, name: String): InputStream {
        if (zip.nextEntry?.name != name) throw Fail("corrupt")
        return zip
    }

    private fun lines(input: InputStream, each: (JSONObject) -> Unit) {
        // ما منسكّر القارئ: بيسكّر الـ zip كله. (نهاية القسم = نهاية القراءة)
        val r = BufferedReader(input.reader(Charsets.UTF_8))
        while (true) {
            val s = r.readLine() ?: break
            if (s.isNotEmpty()) each(JSONObject(s))
        }
    }

    private class Import(private val d: SQLiteDatabase, private val oldMe: String) {
        private val me = Chat.me(d)
        private val peers = HashSet<String>()

        /** محادثات فيها رسائل من قبل الاستعادة: لازم يترتّبوا مع القديم حسب الوقت. */
        private val mixed = d.rawQuery("SELECT DISTINCT peer FROM messages", arrayOf<String>()).use { c ->
            val out = HashSet<String>()
            while (c.moveToNext()) if (!Groups.isGroup(c.getString(0))) out.add(c.getString(0))
            out
        }
        private val touched = HashSet<String>()

        /** رقم الملف ← الرسائل يلي ناطرته. */
        val media = HashMap<String, MutableList<String>>()
        var count = 0
        val chats get() = touched.size

        private fun str(o: JSONObject, k: String, max: Int): String? = o.optString(k).take(max).ifEmpty { null }

        /** حسابي القديم (إذا انحذف ورجع انعمل برقم جديد) = أنا هلأ. */
        private fun who(id: String) = if (id == oldMe) me else id

        fun contact(o: JSONObject) {
            val peer = o.optString("peer")
            val group = Groups.isGroup(peer)
            if (!group && !Chat.uuidRe.matches(peer) || peer == me || peer == oldMe) return
            peers.add(peer)
            val state = o.optInt("state", Chat.STATE_OK)
                .takeIf { it in Chat.STATE_REQUEST..Chat.STATE_BLOCKED } ?: Chat.STATE_REQUEST
            val name = str(o, "name", 60)
            val phone = str(o, "phone", 20)
            val ttl = o.optLong("ttl").takeIf { it in Chat.TTL_CHOICES && !group } ?: 0L
            val v = ContentValues().apply {
                put("peer", peer)
                put("kind", if (group) Groups.KIND_GROUP else 0)
                put("phone", phone)
                put("name", name)
                put("verified", if (o.optInt("verified") == 1) 1 else 0)
                put("state", if (group) Chat.STATE_OK else state)
                put("muted", if (o.optInt("muted") == 1) 1 else 0)
                put("hidden", if (o.optInt("hidden") == 1) 1 else 0)
                put("ttl", ttl)
                put("last_ts", o.optLong("last_ts"))
            }
            if (d.insertWithOnConflict("contacts", null, v, SQLiteDatabase.CONFLICT_IGNORE) != -1L) return
            // موجود من قبل (راسلني بعد التسجيل الجديد): منكمّل الناقص بس. والمخفي والمكتوم
            // والمحظور لازم يرجعوا، وإلا بيبيّن شي كان مخبّى.
            d.execSQL(
                "UPDATE contacts SET hidden = MAX(hidden, ?), muted = MAX(muted, ?), " +
                    "state = CASE WHEN state = ${Chat.STATE_REQUEST} THEN ? ELSE state END WHERE peer = ?",
                arrayOf<Any>(v.getAsInteger("hidden"), v.getAsInteger("muted"), v.getAsInteger("state"), peer),
            )
            if (name != null) {
                d.execSQL(
                    "UPDATE contacts SET name = ? WHERE peer = ? AND (name IS NULL OR name = '' OR name = 'مجموعة')",
                    arrayOf<Any>(name, peer),
                )
            }
        }

        fun member(o: JSONObject) {
            val g = o.optString("gid")
            val p = who(o.optString("peer"))
            if (g !in peers || !Groups.isGroup(g) || !Chat.uuidRe.matches(p)) return
            Groups.restoreMember(d, g, p, str(o, "name", 60), str(o, "phone", 20))
        }

        fun message(o: JSONObject) {
            val id = o.optString("id")
            val peer = o.optString("peer")
            val dir = o.optInt("dir", -1)
            if (!idRe.matches(id) || peer !in peers || dir !in Chat.IN..Chat.SYSTEM || o.optLong("expires") != 0L) return
            val md = str(o, "media", 40_000)?.let { Chat.parseMedia(JSONObject(it)) }
            val body = o.optString("body").take(Chat.MAX_TEXT)
            // لعبة: حالتها لازم تكون قانونية (المحذوفة نصها فاضي)
            val game = md == null && o.optInt("fx") == Chat.FX_GAME && o.optInt("deleted") != 1
            // متخفّي: بس بمجموعة، ومنبني بطاقتها من جديد (body أطول من نص عادي)
            val mt = md == null && o.optInt("fx") == Chat.FX_MT && o.optInt("deleted") != 1
            if (mt && !Groups.isGroup(peer)) return
            val gameBody = if (game) Games.clean(body) ?: return else if (mt) Mutakhaffi.clean(o.optString("body"), me, this::who) else null
            val v = ContentValues().apply {
                put("id", id)
                put("peer", peer)
                put("dir", dir)
                put("c", o.optLong("c"))
                put("body", if (gameBody != null) gameBody else if (dir == Chat.SYSTEM && oldMe.isNotEmpty()) body.replace("⟦$oldMe⟧", "⟦$me⟧") else body)
                put("ts", o.optLong("ts"))
                put(
                    "status",
                    when (dir) {
                        Chat.IN -> 1 // مقروءة: ما منبعت علامات قراءة لرسائل قديمة
                        // كانت ناطرة تنبعت: دورها ما بينحفظ، فبتطلع «ما انبعتت»
                        Chat.MINE -> o.optInt("status").let { if (it in Chat.SENT..Chat.READ) it else Chat.FAILED }
                        else -> 0
                    },
                )
                put("pos", o.optDouble("pos", 0.0))
                put("edited", if (o.optInt("edited") == 1) 1 else 0)
                put("deleted", if (o.optInt("deleted") == 1) 1 else 0)
                str(o, "reply_to", 80)?.takeIf { idRe.matches(it) }?.let { put("reply_to", it) }
                str(o, "sender", 40)?.takeIf { Chat.uuidRe.matches(it) }?.let { put("sender", who(it)) }
                put("fx", if (game) Chat.FX_GAME else if (mt) Chat.FX_MT else if (md == null) Chat.fxOf(o.optInt("fx")) else 0)
                if (md != null) {
                    put("media", md.toString())
                    // لسا ما نزلت من السيرفر: ممكن تكون لسا هنيك. غير هيك ناطرة ملفها من النسخة
                    val remote = dir == Chat.IN && o.optInt("mstate") == Chat.M_REMOTE
                    put("mstate", if (remote) Chat.M_REMOTE else Chat.M_GONE)
                }
            }
            if (d.insertWithOnConflict("messages", null, v, SQLiteDatabase.CONFLICT_IGNORE) == -1L) return
            count++
            touched.add(peer)
            if (md != null) media.getOrPut(md.optString("mid")) { mutableListOf() }.add(id)
        }

        fun finish() {
            for (p in touched) {
                if (p in mixed) Chat.reorderByTime(d, p)
                d.execSQL(
                    "UPDATE contacts SET last_pos = (SELECT COALESCE(MAX(pos), 0) FROM messages WHERE peer = ?), " +
                        "last_ts = MAX(last_ts, (SELECT COALESCE(MAX(ts), 0) FROM messages WHERE peer = ?)) WHERE peer = ?",
                    arrayOf<Any>(p, p, p),
                )
            }
            // السيرفر لازم يعرف جهات اتصالي والمحظورين من جديد (طلب واحد مع الاتصال الجاي)
            Chat.peersDirty(d)
        }
    }

    /** ملفات الوسائط: كل ملف بينكتب جنب مكانه وبعدين بينتقل (ما في ملف ناقص إذا انقطعنا). */
    private fun media(ctx: Context, zip: ZipInputStream, wanted: Map<String, List<String>>): Int {
        val dir = Media.storeDir(ctx)
        val base = total / 2
        val buf = ByteArray(64 * 1024)
        var files = 0
        while (true) {
            val e = zip.nextEntry ?: break
            // الاسم لازم يكون رقم ملف بس (بلا مجلدات)، ومن رسالة استعدناها
            val mid = mediaRe.matchEntire(e.name)?.groupValues?.get(1) ?: continue
            val ids = wanted[mid] ?: continue
            val dest = File(dir, "$mid.enc")
            if (!dest.exists()) {
                val tmp = File(dir, "$mid.part")
                try {
                    FileOutputStream(tmp).use { o ->
                        while (true) {
                            val n = zip.read(buf)
                            if (n < 0) break
                            o.write(buf, 0, n)
                            done = minOf(total, maxOf(base, done) + n)
                        }
                    }
                    if (!tmp.renameTo(dest)) throw Fail("write")
                } finally {
                    tmp.delete()
                }
            }
            synchronized(Chat) {
                val d = Chat.db(ctx)
                for (id in ids) d.execSQL("UPDATE messages SET mstate = ${Chat.M_READY} WHERE id = ?", arrayOf<Any>(id))
            }
            files++
        }
        return files
    }
}
