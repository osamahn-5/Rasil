package app.rasil

import android.content.ContentValues
import android.content.Context
import net.zetetic.database.sqlcipher.SQLiteDatabase
import org.json.JSONObject
import org.signal.libsignal.protocol.DuplicateMessageException
import org.signal.libsignal.protocol.IdentityKey
import org.signal.libsignal.protocol.NoSessionException
import org.signal.libsignal.protocol.SessionBuilder
import org.signal.libsignal.protocol.SessionCipher
import org.signal.libsignal.protocol.ecc.ECPublicKey
import org.signal.libsignal.protocol.groups.GroupCipher
import org.signal.libsignal.protocol.groups.GroupSessionBuilder
import org.signal.libsignal.protocol.kem.KEMPublicKey
import org.signal.libsignal.protocol.message.CiphertextMessage
import org.signal.libsignal.protocol.message.PreKeySignalMessage
import org.signal.libsignal.protocol.message.SenderKeyDistributionMessage
import org.signal.libsignal.protocol.message.SignalMessage
import org.signal.libsignal.protocol.state.PreKeyBundle
import java.util.UUID

/**
 * المجموعات (الدفعة ٦). كل شي بالخزنة المشفّرة، والتشفير بـ Sender Keys من libsignal:
 *
 * - كل عضو إلو «مفتاح مرسل» لكل مجموعة (رقم توزيع dist). أول ما يبعت رسالة، بيبعت
 *   مفتاحه لكل عضو ما وصله (رسالة ثنائية مشفّرة عادية {k:'gk', g, d, dist, n, p}).
 *   بعدها كل رسالة بالمجموعة بتنشفّر مرة وحدة، مهما كان عدد الأعضاء.
 * - إذا حدا انطرد أو طلع: كل واحد بيعمل مفتاح جديد (dist جديد) وبيبعته للباقيين بس،
 *   فالطالع ما بيقدر يقرا شي جديد.
 * - إذا وصلتني رسالة من حدا ما عندي مفتاحه: بتنحفظ مقفولة (gpending) وبطلب منه مفتاحه
 *   ({k:'gkr', g})، ولما يوصل بتنفتح وبتنحط بمكانها.
 *
 * المحادثة نفسها: صف بـ contacts (peer = رقم المجموعة g…، kind = 1) ورسائلها بجدول
 * messages متل العادة، مع عمود sender (مين بعت). الترتيب حسب رقم السيرفر (seq)، فهو
 * نفسه عند كل الأعضاء.
 *
 * جوّا التشفير: نص {k:'t', x, ts, q, n, p}، وسائط {k:'m', md, x, ...}، تعديل {k:'e'}،
 * حذف {k:'x'}، اسم المجموعة {k:'gn', x} (من مشرف بس). أحداث السيرفر (إضافة، إزالة…)
 * مش مشفّرة لأنو السيرفر بيعرفها أصلاً (هو بيوصّل الرسائل).
 *
 * كل النداءات على خيط الخزنة الوحيد، ومنقفل على Chat نفسه (نفس الخزنة).
 */
object Groups {

    val gidRe = Regex("^g[0-9a-f]{32}$")
    const val KIND_GROUP = 1
    private const val TYPE_SENDER_KEY = 5
    const val ROLE_MEMBER = 0
    const val ROLE_ADMIN = 1
    private const val MAX_MEMBERS = 256
    private const val MAX_NAME = 60
    private const val KEY_REQ_EVERY_MS = 10L * 60 * 1000
    /** أنواع الرسائل الثنائية بتاعة المجموعات، جاهزة لـ SQL. */
    private val pairKinds = Chat.GROUP_KINDS.joinToString(", ") { "'$it'" }
    private val nameRe = Regex("⟦([0-9a-f-]{36})⟧")

    fun isGroup(peer: String?) = peer != null && gidRe.matches(peer)

    fun createTables(d: SQLiteDatabase) {
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS groups (gid TEXT PRIMARY KEY, me_role INTEGER NOT NULL DEFAULT 0, " +
                "active INTEGER NOT NULL DEFAULT 1, dist TEXT, last INTEGER NOT NULL DEFAULT 0, " +
                "need_info INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL DEFAULT 0)"
        )
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS group_members (gid TEXT NOT NULL, peer TEXT NOT NULL, " +
                "role INTEGER NOT NULL DEFAULT 0, name TEXT, phone TEXT, keysent TEXT, PRIMARY KEY (gid, peer))"
        )
        // رسائل مجموعة ما قدرنا نفتحها لسا (ما وصلنا مفتاح مرسلها)
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS gpending (id TEXT PRIMARY KEY, gid TEXT NOT NULL, seq INTEGER NOT NULL, " +
                "sender TEXT NOT NULL, body TEXT NOT NULL, at INTEGER NOT NULL)"
        )
        d.execSQL("CREATE TABLE IF NOT EXISTS gkreq (gid TEXT NOT NULL, peer TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (gid, peer))")
    }

    fun clear(d: SQLiteDatabase) {
        for (t in listOf("groups", "group_members", "gpending", "gkreq")) d.execSQL("DELETE FROM $t")
    }

    // ───────────── أدوات ─────────────

    private class G(val gid: String, val meRole: Int, val active: Boolean, val dist: String?, val last: Long, val needInfo: Boolean)

    private fun group(d: SQLiteDatabase, g: String): G? =
        d.rawQuery("SELECT gid, me_role, active, dist, last, need_info FROM groups WHERE gid = ?", arrayOf(g)).use { c ->
            if (!c.moveToFirst()) null
            else G(c.getString(0), c.getInt(1), c.getInt(2) == 1, if (c.isNull(3)) null else c.getString(3), c.getLong(4), c.getInt(5) == 1)
        }

    private fun members(d: SQLiteDatabase, g: String): List<String> =
        d.rawQuery("SELECT peer FROM group_members WHERE gid = ?", arrayOf(g)).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }

    internal fun isMember(d: SQLiteDatabase, g: String, peer: String): Boolean =
        d.rawQuery("SELECT 1 FROM group_members WHERE gid = ? AND peer = ?", arrayOf(g, peer)).use { it.moveToFirst() }

    /** للألعاب: الأعضاء (وأنا منهن)، والمجموعة شغّالة وأنا فيها، وآخر رقم وصلني. */
    internal fun memberIds(d: SQLiteDatabase, g: String): List<String> = members(d, g)
    internal fun isActive(d: SQLiteDatabase, g: String): Boolean = isGroup(g) && group(d, g)?.active == true && isMember(d, g, Chat.me(d))
    internal fun lastOf(d: SQLiteDatabase, g: String): Long = group(d, g)?.last ?: 0L

    private fun roleOf(d: SQLiteDatabase, g: String, peer: String): Int? =
        d.rawQuery("SELECT role FROM group_members WHERE gid = ? AND peer = ?", arrayOf(g, peer)).use { c ->
            if (c.moveToFirst()) c.getInt(0) else null
        }

    private fun putMember(d: SQLiteDatabase, g: String, peer: String, role: Int) {
        if (!Chat.uuidRe.matches(peer)) return
        d.execSQL(
            "INSERT INTO group_members (gid, peer, role) VALUES (?, ?, ?) ON CONFLICT(gid, peer) DO UPDATE SET role = excluded.role",
            arrayOf<Any>(g, peer, role),
        )
    }

    /** صف المجموعة (وصف المحادثة) إذا مش موجودين. */
    private fun ensureGroup(d: SQLiteDatabase, g: String, name: String? = null) {
        d.insertWithOnConflict("groups", null, ContentValues().apply {
            put("gid", g)
            put("created", System.currentTimeMillis())
        }, SQLiteDatabase.CONFLICT_IGNORE)
        d.insertWithOnConflict("contacts", null, ContentValues().apply {
            put("peer", g)
            put("kind", KIND_GROUP)
            put("state", Chat.STATE_OK)
            put("verified", 1)
            put("name", (name ?: "مجموعة").take(MAX_NAME))
            put("last_ts", System.currentTimeMillis())
        }, SQLiteDatabase.CONFLICT_IGNORE)
    }

    /** مفتاح مرسل جديد بالمرة الجاية (حدا طلع أو انطرد): الطالع ما بيقدر يقرا الجديد. */
    private fun rotate(d: SQLiteDatabase, g: String) {
        d.execSQL("UPDATE groups SET dist = NULL WHERE gid = ?", arrayOf<Any>(g))
        d.execSQL("UPDATE group_members SET keysent = NULL WHERE gid = ?", arrayOf<Any>(g))
        // مفاتيح طالعة لسا بالدور: ما عاد إلها لزوم
        d.execSQL("DELETE FROM outbox WHERE kind = 'gk' AND content LIKE ?", arrayOf<Any>("%\"g\":\"$g\"%"))
    }

    /** اسم شخص للعرض جوّا مجموعة: «أنت»، أو اسمه عندي، أو يلي كتبه هو، أو رقمه. */
    fun nameIn(d: SQLiteDatabase, g: String, peer: String): String {
        if (peer == Chat.metaText(d, "account_id")) return "أنت"
        val contact = d.rawQuery("SELECT name, phone FROM contacts WHERE peer = ? AND kind = 0", arrayOf(peer)).use { c ->
            if (c.moveToFirst()) (if (c.isNull(0)) null else c.getString(0)) to (if (c.isNull(1)) null else c.getString(1)) else null
        }
        contact?.first?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
        val mem = d.rawQuery("SELECT name, phone FROM group_members WHERE gid = ? AND peer = ?", arrayOf(g, peer)).use { c ->
            if (c.moveToFirst()) (if (c.isNull(0)) null else c.getString(0)) to (if (c.isNull(1)) null else c.getString(1)) else null
        }
        mem?.first?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
        contact?.second?.let { return it }
        mem?.second?.let { return it }
        return "عضو"
    }

    /** سطور النظام بالمجموعة فيها ⟦رقم الحساب⟧: منبدّلها بالاسم وقت العرض (الاسم ممكن يوصل بعدين). */
    fun render(d: SQLiteDatabase, g: String, text: String): String =
        if (!text.contains('⟦')) text else nameRe.replace(text) { nameIn(d, g, it.groupValues[1]) }

    private fun ph(id: String) = "⟦$id⟧"

    private fun joinNames(ids: List<String>): String = when (ids.size) {
        0 -> ""
        1 -> ph(ids[0])
        else -> ids.dropLast(1).joinToString("، ") { ph(it) } + " و" + ph(ids.last())
    }

    /** سطر بالمحادثة بمكانه حسب رقم السيرفر. */
    private fun sysLine(d: SQLiteDatabase, g: String, text: String, seq: Long, idPrefix: String = "sys-", id: String? = null) {
        val now = System.currentTimeMillis()
        val pos = if (seq > 0) seq.toDouble() else Chat.nextPos(d, g)
        d.insertWithOnConflict("messages", null, ContentValues().apply {
            put("id", id ?: (idPrefix + UUID.randomUUID()))
            put("peer", g)
            put("dir", Chat.SYSTEM)
            put("body", text)
            put("ts", now)
            put("status", 0)
            put("pos", pos)
        }, SQLiteDatabase.CONFLICT_IGNORE)
        Chat.touch(d, g, pos, now)
    }

    private fun myName(d: SQLiteDatabase) = Chat.metaText(d, "name") ?: ""
    private fun myPhone(d: SQLiteDatabase) = Chat.metaText(d, "phone") ?: ""

    // ───────────── الإنشاء والإدارة (من فلاتر) ─────────────

    /**
     * السيرفر عمل المجموعة: منحفظها هون، ومنبعت اسمها (مشفّر) لأعضائها.
     * [members]: يلي انضافوا فعلاً (جهات الاتصال يلي قبلوا).
     */
    fun createLocal(ctx: Context, g: String, name: String, members: List<String>): Map<String, Any?>? {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        require(isGroup(g)) { "bad_group" }
        val clean = name.trim().take(MAX_NAME).ifEmpty { "مجموعة" }
        val me = Chat.me(d)
        Chat.tx(d) {
            ensureGroup(d, g, clean)
            d.execSQL("UPDATE contacts SET name = ? WHERE peer = ?", arrayOf<Any>(clean, g))
            d.execSQL("UPDATE groups SET me_role = $ROLE_ADMIN, active = 1 WHERE gid = ?", arrayOf<Any>(g))
            putMember(d, g, me, ROLE_ADMIN)
            for (m in members.distinct().take(MAX_MEMBERS - 1)) if (m != me) putMember(d, g, m, ROLE_MEMBER)
            sysLine(d, g, "أنشأتَ المجموعة «$clean».", 0)
            // الاسم بيوصل للأعضاء مشفّر (السيرفر ما بيعرفه)
            Chat.queue(d, UUID.randomUUID().toString(), g, "gn", JSONObject().put("k", "gn").put("x", clean).put("ts", System.currentTimeMillis()))
            Chat.contactIn(d, g)
        }
        }
    }

    /** تغيير اسم المجموعة (مشرف بس). */
    fun rename(ctx: Context, g: String, name: String): Boolean {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        val grp = group(d, g) ?: return false
        if (!grp.active || grp.meRole != ROLE_ADMIN) return false
        val clean = name.trim().take(MAX_NAME)
        if (clean.isEmpty()) return false
        Chat.tx(d) {
            d.execSQL("UPDATE contacts SET name = ? WHERE peer = ?", arrayOf<Any>(clean, g))
            sysLine(d, g, "غيّرتَ اسم المجموعة إلى «$clean».", 0)
            Chat.queue(d, UUID.randomUUID().toString(), g, "gn", JSONObject().put("k", "gn").put("x", clean).put("ts", System.currentTimeMillis()))
        }
        true
        }
    }

    /**
     * بعد ما ضفت أعضاء: منرجّع نبعت الاسم (مشفّر) لحتى يوصل للجداد. بلا سطر بالمحادثة،
     * والقدام ما بيتغيّر عندهم شي (نفس الاسم).
     */
    fun resendName(ctx: Context, g: String): Boolean {
        return synchronized(Chat) {
            val d = Chat.db(ctx)
            val grp = group(d, g) ?: return false
            if (!grp.active || grp.meRole != ROLE_ADMIN) return false
            val name = d.rawQuery("SELECT name FROM contacts WHERE peer = ?", arrayOf(g)).use { c ->
                if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null
            } ?: return false
            Chat.queue(d, UUID.randomUUID().toString(), g, "gn", JSONObject().put("k", "gn").put("x", name).put("ts", System.currentTimeMillis()))
            true
        }
    }

    /**
     * مجموعة أنا عضو فيها عالسيرفر بس مش عندي (رجعت ركّبت التطبيق): منعملها من جديد
     * من قائمة السيرفر. الرسائل القديمة ما بتنفتح (مفاتيح جديدة)، والجديدة بتنفتح لما
     * يوصلني مفتاح كل عضو (بطلبه لحالي).
     */
    fun adopt(ctx: Context, g: String, list: List<Map<String, Any?>>, last: Long): Boolean {
        return synchronized(Chat) {
            val d = Chat.db(ctx)
            if (!isGroup(g) || group(d, g) != null) return false
            val me = Chat.me(d)
            val want = list.mapNotNull { m ->
                val id = m["id"] as? String ?: return@mapNotNull null
                if (!Chat.uuidRe.matches(id)) null else id to ((m["role"] as? Number)?.toInt() ?: 0)
            }.take(MAX_MEMBERS)
            if (want.none { it.first == me }) return false
            // محادثتها موجودة بلا المجموعة = رجعت من نسخة احتياطية
            val restored = d.rawQuery("SELECT 1 FROM messages WHERE peer = ? LIMIT 1", arrayOf(g)).use { it.moveToFirst() }
            Chat.tx(d) {
                ensureGroup(d, g)
                // أعضاء من النسخة طلعوا من المجموعة بعدها: ما لازم يوصلهن مفتاحي
                val now = want.map { it.first }.toSet()
                for (p in members(d, g)) if (p !in now) d.delete("group_members", "gid = ? AND peer = ?", arrayOf(g, p))
                for ((p, r) in want) putMember(d, g, p, if (r == ROLE_ADMIN) ROLE_ADMIN else ROLE_MEMBER)
                val mine = want.firstOrNull { it.first == me }?.second == ROLE_ADMIN
                d.execSQL(
                    "UPDATE groups SET active = 1, last = ?, me_role = ? WHERE gid = ?",
                    arrayOf<Any>(last, if (mine) ROLE_ADMIN else ROLE_MEMBER, g),
                )
                val line = "sys-" + UUID.randomUUID()
                sysLine(
                    d, g,
                    if (restored) "رجعتَ إلى هذه المجموعة. ما أُرسل بعد آخر نسخة احتياطية وقبل الآن غير متاح."
                    else "رجعتَ إلى هذه المجموعة. الرسائل الأقدم من هذا الجهاز غير متاحة.",
                    0, id = line,
                )
                // قبل أول رسالة جديدة (رقمها last + 1) وبعد كل القديم
                d.execSQL("UPDATE messages SET pos = ? WHERE id = ?", arrayOf<Any>(last + 0.5, line))
            }
            true
        }
    }

    /** محادثات مجموعات بلا مجموعة (رجعت من نسخة احتياطية): فلاتر بتسأل السيرفر عنها. */
    fun orphans(ctx: Context): List<String> = synchronized(Chat) {
        Chat.db(ctx).rawQuery(
            "SELECT peer FROM contacts WHERE kind = $KIND_GROUP AND peer NOT IN (SELECT gid FROM groups) LIMIT 200",
            arrayOf<String>(),
        ).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }
    }

    /** مجموعة من النسخة ما عدت عضو فيها: بتضل للقراءة بس. */
    fun restoreLeft(ctx: Context, g: String) {
        synchronized(Chat) {
            val d = Chat.db(ctx)
            if (!isGroup(g) || Chat.stateOf(d, g) == null) return
            d.insertWithOnConflict("groups", null, ContentValues().apply {
                put("gid", g)
                put("active", 0)
                put("created", System.currentTimeMillis())
            }, SQLiteDatabase.CONFLICT_IGNORE)
        }
    }

    /** عضو من نسخة احتياطية: اسمه ورقمه للعرض. إذا المجموعة عندي فعلاً ما منضيف أعضاء. */
    internal fun restoreMember(d: SQLiteDatabase, g: String, peer: String, name: String?, phone: String?) {
        if (group(d, g) == null) {
            d.insertWithOnConflict("group_members", null, ContentValues().apply {
                put("gid", g)
                put("peer", peer)
            }, SQLiteDatabase.CONFLICT_IGNORE)
        }
        if (name != null) d.execSQL("UPDATE group_members SET name = ? WHERE gid = ? AND peer = ? AND name IS NULL", arrayOf<Any>(name, g, peer))
        if (phone != null) d.execSQL("UPDATE group_members SET phone = ? WHERE gid = ? AND peer = ? AND phone IS NULL", arrayOf<Any>(phone, g, peer))
    }

    private fun mutedGroup(d: SQLiteDatabase, g: String): Boolean =
        d.rawQuery("SELECT muted FROM contacts WHERE peer = ?", arrayOf(g)).use { c -> c.moveToFirst() && c.getInt(0) == 1 }

    /** معلومات المجموعة: الاسم، دوري، والأعضاء (المشرفين أول). */
    fun info(ctx: Context, g: String): Map<String, Any?>? {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        val grp = group(d, g) ?: return null
        val name = d.rawQuery("SELECT name, muted FROM contacts WHERE peer = ?", arrayOf(g)).use { c ->
            if (c.moveToFirst()) (if (c.isNull(0)) "مجموعة" else c.getString(0)) to (c.getInt(1) == 1) else "مجموعة" to false
        }
        val me = Chat.me(d)
        val list = d.rawQuery("SELECT peer, role FROM group_members WHERE gid = ? ORDER BY role DESC, rowid", arrayOf(g)).use { c ->
            val out = mutableListOf<Map<String, Any?>>()
            while (c.moveToNext()) {
                val p = c.getString(0)
                val st = Chat.stateOf(d, p)
                out.add(mapOf(
                    "peer" to p,
                    "role" to c.getInt(1),
                    "name" to nameIn(d, g, p),
                    "me" to (p == me),
                    "contact" to (st == Chat.STATE_OK),
                ))
            }
            out
        }
        mapOf(
            "gid" to g,
            "name" to name.first,
            "muted" to name.second,
            "active" to grp.active,
            "role" to grp.meRole,
            "need_info" to grp.needInfo,
            "last" to grp.last,
            "members" to list,
        )
        }
    }

    /** قائمة الأعضاء من السيرفر (ginfo): بتصحّح يلي عندي (بتحافظ عالأسماء والمفاتيح). */
    fun setMembers(ctx: Context, g: String, list: List<Map<String, Any?>>): Boolean {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        val grp = group(d, g) ?: return false
        val me = Chat.me(d)
        val want = list.mapNotNull { m ->
            val id = m["id"] as? String ?: return@mapNotNull null
            if (!Chat.uuidRe.matches(id)) null else id to ((m["role"] as? Number)?.toInt() ?: 0)
        }.take(MAX_MEMBERS).toMap()
        if (me !in want) return false
        Chat.tx(d) {
            val have = members(d, g).toSet()
            var removed = false
            for (p in have) if (p !in want) {
                d.delete("group_members", "gid = ? AND peer = ?", arrayOf(g, p))
                removed = true
            }
            for ((p, r) in want) putMember(d, g, p, if (r == ROLE_ADMIN) ROLE_ADMIN else ROLE_MEMBER)
            d.execSQL(
                "UPDATE groups SET need_info = 0, active = 1, me_role = ? WHERE gid = ?",
                arrayOf<Any>(if (want[me] == ROLE_ADMIN) ROLE_ADMIN else ROLE_MEMBER, g),
            )
            if (removed && grp.active) rotate(d, g)
        }
        true
        }
    }

    /** طلعت أو انطردت: المحادثة بتضل (للقراءة)، بس ما عاد فيني أبعت. */
    fun markLeft(ctx: Context, g: String) {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        Chat.tx(d) { left(d, g) }
        }
    }

    private fun left(d: SQLiteDatabase, g: String) {
        d.execSQL("UPDATE groups SET active = 0, dist = NULL WHERE gid = ?", arrayOf<Any>(g))
        d.delete("outbox", "peer = ?", arrayOf(g))
        d.execSQL("DELETE FROM outbox WHERE kind IN ($pairKinds) AND content LIKE ?", arrayOf<Any>("%\"g\":\"$g\"%"))
        d.execSQL(
            "UPDATE messages SET status = ${Chat.FAILED} WHERE peer = ? AND dir = ${Chat.MINE} AND status = ${Chat.PENDING}",
            arrayOf<Any>(g),
        )
        d.delete("gpending", "gid = ?", arrayOf(g))
        Mutakhaffi.left(d, g)
    }

    /** حذف المجموعة من عندي (بعد ما طلعت منها). */
    fun deleteLocal(ctx: Context, g: String): Boolean {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        val grp = group(d, g) ?: return false
        if (grp.active) return false
        Chat.tx(d) {
            d.rawQuery("SELECT media FROM messages WHERE peer = ? AND media IS NOT NULL", arrayOf(g)).use { c ->
                while (c.moveToNext()) Chat.dropMediaFile(c.getString(0))
            }
            d.delete("messages", "peer = ?", arrayOf(g))
            d.delete("outbox", "peer = ?", arrayOf(g))
            d.delete("contacts", "peer = ?", arrayOf(g))
            d.delete("group_members", "gid = ?", arrayOf(g))
            d.delete("gpending", "gid = ?", arrayOf(g))
            d.delete("gkreq", "gid = ?", arrayOf(g))
            d.delete("groups", "gid = ?", arrayOf(g))
            Mutakhaffi.deleteGroup(d, g)
        }
        true
        }
    }

    /** آخر رقم سيرفر عالجته بهالمجموعة (للسحب). */
    fun lastSeq(ctx: Context, g: String): Long {
        return synchronized(Chat) {
        group(Chat.db(ctx), g)?.last ?: 0L
        }
    }

    // ───────────── الإرسال ─────────────

    /**
     * رسالة مجموعة على راس الدور (من Chat.nextOutgoing، جوّا transaction).
     * - المجموعة مش موجودة أو طلعت منها: الرسالة بتفشل (null = كمّل للجاية).
     * - في أعضاء ما وصلهن مفتاحي: منحط رسائل المفاتيح بالدور (بتنبعت أول)، ومنرجّع «retry».
     * - وإلا: منشفّرها مرة وحدة بمفتاح المرسل.
     */
    internal fun outgoing(d: SQLiteDatabase, id: String, g: String, content: String, kind: String): Map<String, Any?>? {
        val grp = group(d, g)
        if (grp == null || !grp.active) {
            d.delete("outbox", "id = ?", arrayOf(id))
            d.execSQL(
                "UPDATE messages SET status = ${Chat.FAILED} WHERE id = ? AND dir = ${Chat.MINE} AND status = ${Chat.PENDING}",
                arrayOf<Any>(id),
            )
            Mutakhaffi.failed(d, id)
            return null
        }
        val me = Chat.me(d)
        val store = VaultStore(d)
        var dist = grp.dist
        if (dist == null) {
            dist = UUID.randomUUID().toString()
            d.execSQL("UPDATE groups SET dist = ? WHERE gid = ?", arrayOf<Any>(dist, g))
        }
        val queued = "q:$dist"
        val missing = d.rawQuery(
            "SELECT peer FROM group_members WHERE gid = ? AND peer != ? AND (keysent IS NULL OR (keysent != ? AND keysent != ?)) LIMIT 300",
            arrayOf(g, me, dist, queued),
        ).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }
        if (missing.isNotEmpty()) {
            val skdm = GroupSessionBuilder(store).create(Chat.addr(me), UUID.fromString(dist))
            val keyMsg = JSONObject()
                .put("k", "gk")
                .put("g", g)
                .put("dist", dist)
                .put("d", Chat.b64(skdm.serialize()))
                .put("n", myName(d))
                .put("p", myPhone(d))
            for (m in missing) {
                if (Chat.stateOf(d, m) == Chat.STATE_BLOCKED) {
                    // محظور عندي: ما منبعتله شي، ورسائله بالمجموعة ما رح تنفتح عندي
                    d.execSQL("UPDATE group_members SET keysent = ? WHERE gid = ? AND peer = ?", arrayOf<Any>(dist, g, m))
                    continue
                }
                Chat.queue(d, UUID.randomUUID().toString(), m, "gk", keyMsg)
                d.execSQL("UPDATE group_members SET keysent = ? WHERE gid = ? AND peer = ?", arrayOf<Any>(queued, g, m))
            }
            return mapOf("retry" to true)
        }
        // لسا في مفاتيح بالدور لهالمجموعة (ما انبعتت): بتنبعت أول (الدور بيحطها قدّام)
        val pendingKeys = d.rawQuery(
            "SELECT 1 FROM outbox o LEFT JOIN contacts c ON c.peer = o.peer WHERE o.kind = 'gk' AND o.content LIKE ? " +
                "AND IFNULL(c.safety, 0) != ${Chat.SAFETY_CHANGED} LIMIT 1",
            arrayOf("%\"g\":\"$g\"%"),
        ).use { it.moveToFirst() }
        if (pendingKeys) return mapOf("retry" to true)
        val m = GroupCipher(store, Chat.addr(me)).encrypt(UUID.fromString(dist), Chat.pad(content.toByteArray(Charsets.UTF_8)))
        val ser = m.serialize()
        val out = ByteArray(ser.size + 1)
        out[0] = TYPE_SENDER_KEY.toByte()
        System.arraycopy(ser, 0, out, 1, ser.size)
        d.execSQL("UPDATE outbox SET tried = 1 WHERE id = ?", arrayOf<Any>(id))
        return mapOf(
            "id" to id,
            "peer" to g,
            "group" to true,
            "body" to Chat.b64(out),
            // الاسم والحذف والتعديل ما بيصحّوا حدا (الحذف بيحدّث الإشعار لما يفتح)
            // اللعبة: بس الدعوة والبداية والكشف
            "push" to (kind == "t" || kind == "m" || kind == Mutakhaffi.KIND_PUSH),
        )
    }

    /** رسالة مفتاح (gk) انبعتت: هالعضو صار عنده مفتاحي. */
    internal fun keySent(d: SQLiteDatabase, peer: String, content: String) {
        val o = try {
            JSONObject(content)
        } catch (_: Exception) {
            return
        }
        val g = o.optString("g")
        val dist = o.optString("dist")
        if (!isGroup(g) || dist.isEmpty()) return
        d.execSQL(
            "UPDATE group_members SET keysent = ? WHERE gid = ? AND peer = ? AND (keysent IS NULL OR keysent = ?)",
            arrayOf<Any>(dist, g, peer, "q:$dist"),
        )
    }

    /** رسالتي بالمجموعة انبعتت: مكانها الصح حسب رقم السيرفر. */
    internal fun placeMine(d: SQLiteDatabase, id: String, seq: Long) {
        if (seq <= 0) return
        d.execSQL("UPDATE messages SET pos = ? WHERE id = ? AND dir = ${Chat.MINE}", arrayOf<Any>(seq.toDouble(), id))
        d.rawQuery("SELECT peer FROM messages WHERE id = ?", arrayOf(id)).use { c ->
            if (c.moveToFirst()) Chat.touch(d, c.getString(0), seq.toDouble(), System.currentTimeMillis())
        }
    }

    /** الأعضاء يلي لازم نعمل جلسة معهن (ما في جلسة ثنائية) لحتى يوصلهن مفتاحي. */
    fun needSessions(ctx: Context, g: String): List<String> {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        val store = VaultStore(d)
        val peers = d.rawQuery(
            "SELECT DISTINCT peer FROM outbox WHERE kind IN ($pairKinds) AND content LIKE ? LIMIT 400",
            arrayOf("%\"g\":\"$g\"%"),
        ).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }
        peers.filter { Chat.uuidRe.matches(it) && !store.containsSession(Chat.addr(it)) }.take(50)
        }
    }

    /** جلسات جديدة من مفاتيح أعضاء (بدون ما نعملهن «جهات اتصال»). بيرجّع يلي نجحوا. */
    fun startSessions(ctx: Context, bundles: List<Map<String, Any?>>): List<String> {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        val me = Chat.me(d)
        val ok = mutableListOf<String>()
        for (b in bundles) {
            try {
                val peer = b["account_id"] as? String ?: continue
                if (!Chat.uuidRe.matches(peer) || peer == me) continue
                Chat.tx(d) {
                    val store = VaultStore(d)
                    if (!store.containsSession(Chat.addr(peer))) {
                        SessionBuilder(store, Chat.addr(peer), Chat.addr(me)).process(bundleOf(b))
                    }
                }
                ok.add(peer)
            } catch (_: Exception) {
            }
        }
        ok
        }
    }

    @Suppress("UNCHECKED_CAST")
    internal fun bundleOf(b: Map<String, Any?>): PreKeyBundle {
        val signed = b["signed_prekey"] as Map<String, Any?>
        val kyber = b["kyber_prekey"] as Map<String, Any?>
        val one = b["one_time_prekey"] as Map<String, Any?>?
        return PreKeyBundle(
            (b["registration_id"] as Number).toInt(),
            VaultStore.DEVICE_ID,
            (one?.get("id") as Number?)?.toInt() ?: PreKeyBundle.NULL_PRE_KEY_ID,
            one?.let { ECPublicKey(Chat.b64d(it["public_key"] as String)) },
            (signed["id"] as Number).toInt(),
            ECPublicKey(Chat.b64d(signed["public_key"] as String)),
            Chat.b64d(signed["signature"] as String),
            IdentityKey(Chat.b64d(b["identity_key"] as String)),
            (kyber["id"] as Number).toInt(),
            KEMPublicKey(Chat.b64d(kyber["public_key"] as String)),
            Chat.b64d(kyber["signature"] as String),
        )
    }

    /** أعضاء ما قدرنا نجيب مفاتيحهن (مش على رَسيل): منشيل رسائل مفاتيحهن من الدور. */
    fun dropKeyRows(ctx: Context, g: String, ids: List<String>) {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        Chat.tx(d) {
            for (p in ids) {
                d.execSQL(
                    "DELETE FROM outbox WHERE peer = ? AND kind IN ($pairKinds) AND content LIKE ?",
                    arrayOf<Any>(p, "%\"g\":\"$g\"%"),
                )
                val dist = group(d, g)?.dist ?: continue
                d.execSQL("UPDATE group_members SET keysent = ? WHERE gid = ? AND peer = ?", arrayOf<Any>(dist, g, p))
            }
        }
        }
    }

    // ───────────── الاستلام: رسائل ثنائية خاصة بالمجموعات (من Chat.handle) ─────────────

    /** مفتاح مرسل وصلني من عضو (gk). بعدها منفتح رسائله يلي كانت ناطرة. */
    internal fun onSenderKey(d: SQLiteDatabase, from: String, m: JSONObject, openPeer: String?): Map<String, Any?> {
        val g = m.optString("g")
        // حتى لو حدث «انضفت» لسا ما وصل (بيوصل من طريق تاني): منحفظ المفتاح، ما بيضر
        if (!isGroup(g)) return mapOf("kind" to "ignored", "peer" to from)
        try {
            val skdm = SenderKeyDistributionMessage(Chat.b64d(m.optString("d")))
            GroupSessionBuilder(VaultStore(d)).process(Chat.addr(from), skdm)
        } catch (_: Exception) {
            return mapOf("kind" to "ignored", "peer" to from)
        }
        if (isMember(d, g, from)) {
            val n = m.optString("n").trim().take(MAX_NAME).takeIf { it.isNotEmpty() }
            val p = m.optString("p").takeIf { it.startsWith("+") && it.length in 8..16 }
            if (n != null) d.execSQL("UPDATE group_members SET name = ? WHERE gid = ? AND peer = ?", arrayOf<Any>(n, g, from))
            if (p != null) d.execSQL("UPDATE group_members SET phone = ? WHERE gid = ? AND peer = ?", arrayOf<Any>(p, g, from))
        }
        d.delete("gkreq", "gid = ? AND peer = ?", arrayOf(g, from))
        val opened = retryPending(d, g, from, openPeer)
        Mutakhaffi.tick(d, g)
        return mapOf("kind" to "gkey", "peer" to g, "opened" to opened)
    }

    /** عضو طلب مفتاحي (ما قدر يفتح رسالة مني): منبعتله ياه من جديد. */
    internal fun onKeyRequest(d: SQLiteDatabase, from: String, m: JSONObject): Map<String, Any?> {
        val g = m.optString("g")
        val grp = if (isGroup(g)) group(d, g) else null
        if (grp == null || !grp.active || !isMember(d, g, from) || grp.dist == null) {
            return mapOf("kind" to "ignored", "peer" to from)
        }
        // منرجّع نبعتله بالمرة الجاية يلي منبعت فيها، أو هلأ إذا في شي بالدور
        d.execSQL("UPDATE group_members SET keysent = NULL WHERE gid = ? AND peer = ?", arrayOf<Any>(g, from))
        val me = Chat.me(d)
        val skdm = GroupSessionBuilder(VaultStore(d)).create(Chat.addr(me), UUID.fromString(grp.dist))
        Chat.queue(
            d, UUID.randomUUID().toString(), from, "gk",
            JSONObject().put("k", "gk").put("g", g).put("dist", grp.dist).put("d", Chat.b64(skdm.serialize()))
                .put("n", myName(d)).put("p", myPhone(d)),
        )
        d.execSQL("UPDATE group_members SET keysent = ? WHERE gid = ? AND peer = ?", arrayOf<Any>("q:${grp.dist}", g, from))
        return mapOf("kind" to "retry", "peer" to from)
    }

    /** بطلب مفتاح عضو (مرة كل ١٠ دقايق بالكتير لكل عضو بكل مجموعة). */
    private fun requestKey(d: SQLiteDatabase, g: String, sender: String) {
        val last = d.rawQuery("SELECT at FROM gkreq WHERE gid = ? AND peer = ?", arrayOf(g, sender)).use { c ->
            if (c.moveToFirst()) c.getLong(0) else 0L
        }
        val now = System.currentTimeMillis()
        if (now - last < KEY_REQ_EVERY_MS) return
        if (Chat.stateOf(d, sender) == Chat.STATE_BLOCKED) return
        d.execSQL("INSERT OR REPLACE INTO gkreq (gid, peer, at) VALUES (?, ?, ?)", arrayOf<Any>(g, sender, now))
        Chat.queue(d, UUID.randomUUID().toString(), sender, "gkr", JSONObject().put("k", "gkr").put("g", g))
    }

    private fun retryPending(d: SQLiteDatabase, g: String, from: String, openPeer: String?): Int {
        val rows = d.rawQuery(
            "SELECT id, seq, body FROM gpending WHERE gid = ? AND sender = ? ORDER BY seq LIMIT 500",
            arrayOf(g, from),
        ).use { c ->
            val out = mutableListOf<Triple<String, Long, String>>()
            while (c.moveToNext()) out.add(Triple(c.getString(0), c.getLong(1), c.getString(2)))
            out
        }
        var n = 0
        for ((id, seq, body) in rows) {
            val r = decryptAndStore(d, g, seq, id, from, body, openPeer, keep = false)
            if (r["kind"] != "pending") {
                d.delete("gpending", "id = ?", arrayOf(id))
                if (r["kind"] == "text") n++
            }
        }
        return n
    }

    // ───────────── الاستلام: رسائل وأحداث المجموعة ─────────────

    /**
     * رسالة أو حدث من المجموعة (بالترتيب). [pulled] = جاي من سحب (السيرفر بيضمن إنو ما في
     * شي ناقص قبله)، وإلا فوري (إذا في فجوة: منرجّع «gap» وفلاتر بتسحب من آخر رقم).
     */
    fun receive(
        ctx: Context,
        g: String,
        seq: Long,
        id: String,
        from: String?,
        body: String?,
        sys: Map<String, Any?>?,
        openPeer: String?,
        pulled: Boolean,
    ): Map<String, Any?> {
        return synchronized(Chat) { receiveIn(ctx, g, seq, id, from, body, sys, openPeer, pulled) }
    }

    private fun receiveIn(
        ctx: Context,
        g: String,
        seq: Long,
        id: String,
        from: String?,
        body: String?,
        sys: Map<String, Any?>?,
        openPeer: String?,
        pulled: Boolean,
    ): Map<String, Any?> {
        val d = Chat.db(ctx)
        if (!isGroup(g) || seq <= 0 || id.length !in 8..64) return mapOf("kind" to "ignored")
        val me = Chat.me(d)
        val sysObj = sys?.let { JSONObject(it) }
        d.beginTransaction()
        try {
            val grp = group(d, g)
            if (grp == null) {
                // مجموعة جديدة عليّ: بس إذا الحدث بيقول إني انضفت
                val op = sysObj?.optString("op")
                val ids = sysObj?.optJSONArray("ids")?.let { a -> (0 until a.length()).map { a.optString(it) } } ?: emptyList()
                if (sysObj == null || op !in setOf("create", "add") || me !in ids) {
                    d.setTransactionSuccessful()
                    // مجموعة مش عندي (رجعت ركّبت التطبيق؟): فلاتر بتسأل السيرفر وبتعملها
                    return mapOf("kind" to "unknown", "peer" to g)
                }
                ensureGroup(d, g)
            } else {
                if (seq <= grp.last) {
                    d.setTransactionSuccessful()
                    return mapOf("kind" to "dup", "peer" to g)
                }
                if (!pulled && grp.last > 0 && seq > grp.last + 1) {
                    // رسائلي أنا ما بترجعلي (السيرفر ما بيبعتلي رسالتي): إذا الناقص كله رسائلي، ما في فجوة
                    if (Mutakhaffi.mineBetween(d, g, grp.last, seq) < seq - grp.last - 1) {
                        d.setTransactionSuccessful()
                        return mapOf("kind" to "gap", "peer" to g, "last" to grp.last)
                    }
                }
            }
            d.execSQL("UPDATE groups SET last = MAX(last, ?) WHERE gid = ?", arrayOf<Any>(seq, g))
            var res = if (sysObj != null) {
                event(d, g, seq, id, sysObj, me).also { gamesLeft(d, g, seq, id, sysObj, me) }
            } else if (from != null && body != null && Chat.uuidRe.matches(from)) {
                val active = group(d, g)?.active == true
                if (from == me || !active) mapOf("kind" to "ignored", "peer" to g)
                else decryptAndStore(d, g, seq, id, from, body, openPeer, keep = true)
            } else {
                mapOf("kind" to "ignored", "peer" to g)
            }
            // جولة إلي لازمها كشف أو كلمة: انحطت بالدور، و«turn» بتخلّي فلاتر تبعت
            if (Mutakhaffi.tick(d, g, ctx) && res["kind"] in setOf("ignored", "sys", "blocked")) res = res + ("kind" to "turn")
            d.setTransactionSuccessful()
            return res
        } finally {
            d.endTransaction()
        }
    }

    private fun decryptAndStore(
        d: SQLiteDatabase,
        g: String,
        seq: Long,
        id: String,
        from: String,
        body: String,
        openPeer: String?,
        keep: Boolean,
    ): Map<String, Any?> {
        val seen = d.rawQuery("SELECT 1 FROM messages WHERE id = ?", arrayOf(id)).use { it.moveToFirst() }
        if (seen) return mapOf("kind" to "dup", "peer" to g)
        if (Chat.stateOf(d, from) == Chat.STATE_BLOCKED) return mapOf("kind" to "blocked", "peer" to g)
        val raw = try {
            Chat.b64d(body)
        } catch (_: Exception) {
            return mapOf("kind" to "ignored", "peer" to g)
        }
        if (raw.size < 2 || raw[0].toInt() != TYPE_SENDER_KEY) return mapOf("kind" to "ignored", "peer" to g)
        val ct = raw.copyOfRange(1, raw.size)
        val plain = try {
            GroupCipher(VaultStore(d), Chat.addr(from)).decrypt(ct)
        } catch (_: DuplicateMessageException) {
            return mapOf("kind" to "dup", "peer" to g)
        } catch (e: NoSessionException) {
            // ما عندي مفتاحه لسا: منحفظها مقفولة ومنطلب مفتاحه
            if (keep) {
                d.insertWithOnConflict("gpending", null, ContentValues().apply {
                    put("id", id)
                    put("gid", g)
                    put("seq", seq)
                    put("sender", from)
                    put("body", body)
                    put("at", System.currentTimeMillis())
                }, SQLiteDatabase.CONFLICT_IGNORE)
                requestKey(d, g, from)
            }
            return mapOf("kind" to "pending", "peer" to g)
        } catch (e: Exception) {
            // مفتاح قديم (عمل مفتاح جديد وما وصلني)، أو رسالة خربانة
            if (keep) {
                d.insertWithOnConflict("gpending", null, ContentValues().apply {
                    put("id", id)
                    put("gid", g)
                    put("seq", seq)
                    put("sender", from)
                    put("body", body)
                    put("at", System.currentTimeMillis())
                }, SQLiteDatabase.CONFLICT_IGNORE)
                requestKey(d, g, from)
            }
            return mapOf("kind" to "pending", "peer" to g)
        }
        val m = Chat.unpadJson(plain) ?: return mapOf("kind" to "ignored", "peer" to g)
        return content(d, g, seq, id, from, m, openPeer)
    }

    private fun content(d: SQLiteDatabase, g: String, seq: Long, id: String, from: String, m: JSONObject, openPeer: String?): Map<String, Any?> {
        // اسمه ورقمه (يلي كتبهن هو، غير موثّقين): للعرض بس
        if (isMember(d, g, from)) {
            m.optString("n").trim().take(MAX_NAME).takeIf { it.isNotEmpty() }?.let {
                d.execSQL("UPDATE group_members SET name = ? WHERE gid = ? AND peer = ?", arrayOf<Any>(it, g, from))
            }
            m.optString("p").takeIf { it.startsWith("+") && it.length in 8..16 }?.let {
                d.execSQL("UPDATE group_members SET phone = ? WHERE gid = ? AND peer = ?", arrayOf<Any>(it, g, from))
            }
        }
        when (m.optString("k")) {
            "t", "m" -> {
                val text = m.optString("x").take(Chat.MAX_TEXT)
                val media = if (m.optString("k") == "m") {
                    Chat.parseMedia(m.optJSONObject("md")) ?: return mapOf("kind" to "ignored", "peer" to g)
                } else {
                    null
                }
                if (text.isEmpty() && media == null) return mapOf("kind" to "ignored", "peer" to g)
                val now = System.currentTimeMillis()
                val ts = m.optLong("ts", now).coerceIn(0, now)
                val open = openPeer == g
                val replyTo = m.optString("q").takeIf { Chat.uuidRe.matches(it) }
                val pos = seq.toDouble()
                d.insert("messages", null, ContentValues().apply {
                    put("id", id)
                    put("peer", g)
                    put("sender", from)
                    put("dir", Chat.IN)
                    put("c", seq)
                    put("body", text)
                    put("ts", ts)
                    put("status", if (open) 1 else 0)
                    put("pos", pos)
                    if (replyTo != null) put("reply_to", replyTo)
                    if (media == null) put("fx", Chat.fxOf(m.optInt("fx")))
                    if (media != null) {
                        put("media", media.toString())
                        put("mstate", Chat.M_REMOTE)
                    }
                })
                Chat.touch(d, g, pos, ts)
                if (!open) d.execSQL("UPDATE contacts SET unread = unread + 1 WHERE peer = ?", arrayOf<Any>(g))
                // لاسلكي المجموعات: بيشتغل لحاله بس إذا المرسل عضو، والمجموعة فعّالة ومش مكتومة
                val walkie = media?.optBoolean("w") == true && from != Chat.me(d) &&
                    isMember(d, g, from) && group(d, g)?.active == true && !mutedGroup(d, g)
                return mapOf("kind" to "text", "peer" to g, "id" to id, "media" to media?.optString("k"), "walkie" to walkie)
            }
            "e" -> {
                val target = m.optString("id")
                val text = m.optString("x").trim().take(Chat.MAX_TEXT)
                if (!Chat.uuidRe.matches(target) || text.isEmpty()) return mapOf("kind" to "ignored", "peer" to g)
                val since = System.currentTimeMillis() - Chat.EDIT_WINDOW_MS - Chat.EDIT_GRACE_MS
                d.execSQL(
                    "UPDATE messages SET body = ?, edited = 1 WHERE id = ? AND peer = ? AND sender = ? AND dir = ${Chat.IN} AND deleted = 0 AND media IS NULL " +
                        "AND fx NOT IN (${Chat.FX_GAME}, ${Chat.FX_MT}) AND ts >= ?",
                    arrayOf<Any>(text, target, g, from, since),
                )
                return mapOf("kind" to "edit", "peer" to g, "ids" to listOf(target))
            }
            "x" -> {
                val target = m.optString("id")
                if (!Chat.uuidRe.matches(target)) return mapOf("kind" to "ignored", "peer" to g)
                val since = System.currentTimeMillis() - Chat.EDIT_WINDOW_MS - Chat.EDIT_GRACE_MS
                val gone = d.rawQuery(
                    "SELECT media FROM messages WHERE id = ? AND peer = ? AND sender = ? AND dir = ${Chat.IN} AND ts >= ?",
                    arrayOf(target, g, from, since.toString()),
                ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null }
                d.execSQL(
                    "UPDATE messages SET body = '', edited = 0, deleted = 1, status = MAX(status, 1), media = NULL " +
                        "WHERE id = ? AND peer = ? AND sender = ? AND dir = ${Chat.IN} AND ts >= ?",
                    arrayOf<Any>(target, g, from, since),
                )
                if (gone != null) Chat.dropMediaFile(gone)
                // كانت لعبة متخفّي: أحداثها وأسرارها كمان
                val out = d.rawQuery("SELECT 1 FROM messages WHERE id = ? AND peer = ? AND sender = ? AND deleted = 1", arrayOf(target, g, from))
                    .use { it.moveToFirst() }
                if (out) Mutakhaffi.drop(d, target)
                Chat.recountUnread(d, g)
                return mapOf("kind" to "delete", "peer" to g, "ids" to listOf(target))
            }
            // ٧.٢ب: حدث بلعبة متخفّي
            "g" -> return if (m.optString("g") == MtRules.NAME) Mutakhaffi.onEvent(d, g, seq, id, from, m, openPeer)
            else mapOf("kind" to "ignored", "peer" to g)
            "gn" -> {
                // اسم المجموعة: بس من مشرف
                if (roleOf(d, g, from) != ROLE_ADMIN) return mapOf("kind" to "ignored", "peer" to g)
                val name = m.optString("x").trim().take(MAX_NAME)
                if (name.isEmpty()) return mapOf("kind" to "ignored", "peer" to g)
                val old = d.rawQuery("SELECT name FROM contacts WHERE peer = ?", arrayOf(g)).use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null
                }
                if (old != name) {
                    d.execSQL("UPDATE contacts SET name = ? WHERE peer = ?", arrayOf<Any>(name, g))
                    // أول مرة بيوصلني الاسم (انضفت جديد): بلا سطر
                    if (old != null && old != "مجموعة") sysLine(d, g, "${ph(from)} سمّى المجموعة «$name».", seq)
                }
                return mapOf("kind" to "sys", "peer" to g)
            }
        }
        return mapOf("kind" to "ignored", "peer" to g)
    }

    /** عضو تاني طلع أو انشال: ألعاب المجموعة لازم تعرف (بنفس الرقم عند الكل). */
    private fun gamesLeft(d: SQLiteDatabase, g: String, seq: Long, id: String, s: JSONObject, me: String) {
        val out = when (s.optString("op")) {
            "leave" -> listOf(s.optString("by"))
            "remove" -> s.optJSONArray("ids")?.let { a -> (0 until a.length()).map { a.optString(it) } } ?: emptyList()
            else -> return
        }
        for (p in out.distinct()) if (p != me && Chat.uuidRe.matches(p)) Mutakhaffi.memberGone(d, g, seq, "$id:$p", p, s.optLong("at"))
    }

    /** حدث من السيرفر (إنشاء، إضافة، إزالة، خروج، مشرف، مكالمة). */
    private fun event(d: SQLiteDatabase, g: String, seq: Long, id: String, s: JSONObject, me: String): Map<String, Any?> {
        val by = s.optString("by").takeIf { Chat.uuidRe.matches(it) }
        val ids = s.optJSONArray("ids")?.let { a -> (0 until a.length()).map { a.optString(it) }.filter { Chat.uuidRe.matches(it) } } ?: emptyList()
        val grp = group(d, g) ?: return mapOf("kind" to "ignored", "peer" to g)
        when (s.optString("op")) {
            "create" -> {
                if (me !in ids) return mapOf("kind" to "ignored", "peer" to g)
                for (p in ids) putMember(d, g, p, if (p == by) ROLE_ADMIN else ROLE_MEMBER)
                d.execSQL(
                    "UPDATE groups SET active = 1, me_role = ? WHERE gid = ?",
                    arrayOf<Any>(if (by == me) ROLE_ADMIN else ROLE_MEMBER, g),
                )
                if (by != me && by != null) sysLine(d, g, "${ph(by)} أنشأ المجموعة وأضافك.", seq)
                return mapOf("kind" to if (by == me) "sys" else "joined", "peer" to g)
            }
            "add" -> {
                if (me in ids) {
                    // انضفت (أو رجعت انضفت): القائمة الكاملة بتجي من السيرفر (ginfo)
                    d.execSQL("UPDATE groups SET active = 1, me_role = 0, need_info = 1, dist = NULL WHERE gid = ?", arrayOf<Any>(g))
                    d.delete("group_members", "gid = ?", arrayOf(g))
                    putMember(d, g, me, ROLE_MEMBER)
                    if (by != null) putMember(d, g, by, ROLE_ADMIN)
                    sysLine(d, g, if (by != null) "${ph(by)} أضافك إلى المجموعة." else "انضممتَ إلى المجموعة.", seq)
                    return mapOf("kind" to "joined", "peer" to g)
                }
                for (p in ids) putMember(d, g, p, ROLE_MEMBER)
                sysLine(d, g, "${by?.let { ph(it) } ?: "مشرف"} أضاف ${joinNames(ids)}.", seq)
                return mapOf("kind" to "sys", "peer" to g)
            }
            "remove" -> {
                if (me in ids) {
                    left(d, g)
                    sysLine(d, g, "${by?.let { ph(it) } ?: "مشرف"} أزالك من المجموعة.", seq)
                    return mapOf("kind" to "removed", "peer" to g)
                }
                for (p in ids) d.delete("group_members", "gid = ? AND peer = ?", arrayOf(g, p))
                if (grp.active) rotate(d, g)
                sysLine(d, g, "${by?.let { ph(it) } ?: "مشرف"} أزال ${joinNames(ids)}.", seq)
                return mapOf("kind" to "sys", "peer" to g)
            }
            "leave" -> {
                if (by == null) return mapOf("kind" to "ignored", "peer" to g)
                if (by == me) {
                    left(d, g)
                    sysLine(d, g, "غادرتَ المجموعة.", seq)
                    return mapOf("kind" to "removed", "peer" to g)
                }
                // الاسم قبل ما نشيله من القائمة
                val name = nameIn(d, g, by)
                d.delete("group_members", "gid = ? AND peer = ?", arrayOf(g, by))
                if (grp.active) rotate(d, g)
                sysLine(d, g, "$name غادر المجموعة.", seq)
                return mapOf("kind" to "sys", "peer" to g)
            }
            "role" -> {
                val who = s.optString("id").takeIf { Chat.uuidRe.matches(it) } ?: return mapOf("kind" to "ignored", "peer" to g)
                val role = if (s.optInt("role") == ROLE_ADMIN) ROLE_ADMIN else ROLE_MEMBER
                if (isMember(d, g, who)) putMember(d, g, who, role)
                if (who == me) d.execSQL("UPDATE groups SET me_role = ? WHERE gid = ?", arrayOf<Any>(role, g))
                val text = when {
                    role == ROLE_ADMIN && by == null -> "${ph(who)} أصبح مشرفاً على المجموعة."
                    role == ROLE_ADMIN -> "${ph(by!!)} عيّن ${ph(who)} مشرفاً."
                    else -> "${by?.let { ph(it) } ?: "مشرف"} أزال الإشراف عن ${ph(who)}."
                }
                sysLine(d, g, text, seq)
                return mapOf("kind" to "sys", "peer" to g)
            }
            "call" -> {
                val cid = s.optString("cid")
                val video = s.optBoolean("video")
                if (by != null) {
                    sysLine(d, g, "${if (video) "🎥" else "📞"} ${ph(by)} بدأ مكالمة جماعية.", seq, id = "call-g$seq-$cid".take(64))
                }
                return mapOf(
                    "kind" to "gcall", "peer" to g, "cid" to cid, "by" to by, "video" to video,
                    "at" to s.optLong("at"), "mine" to (by == me),
                )
            }
            "callend" -> {
                val dur = s.optLong("dur").coerceIn(0, 24L * 3600)
                val mm = dur / 60
                val ss = dur % 60
                sysLine(d, g, "📞 انتهت المكالمة الجماعية · $mm:${ss.toString().padStart(2, '0')}", seq, id = "call-e$seq".take(64))
                return mapOf("kind" to "gcallend", "peer" to g, "cid" to s.optString("cid"))
            }
        }
        return mapOf("kind" to "ignored", "peer" to g)
    }

    // ───────────── المكالمة الجماعية: إشارات مشفّرة ثنائياً ─────────────

    /**
     * بيشفّر إشارة مكالمة جماعية لعضو (جلسة سيغنال الثنائية). بس لعضو بنفس المجموعة،
     * ومش محظور، وما تغيّر رمز أمانه بعد التحقق. null = ما في جلسة (لازم مفاتيح).
     */
    fun seal(ctx: Context, g: String, peer: String, json: String): String? {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        if (!Chat.uuidRe.matches(peer) || !isMember(d, g, peer)) return null
        if (group(d, g)?.active != true) return null
        if (Chat.stateOf(d, peer) == Chat.STATE_BLOCKED) return null
        if (Chat.safetyOf(d, peer) == Chat.SAFETY_CHANGED) return null
        val store = VaultStore(d)
        if (!store.containsSession(Chat.addr(peer))) return null
        Chat.tx(d) {
            val m = SessionCipher(store, Chat.addr(Chat.me(d)), Chat.addr(peer)).encrypt(Chat.pad(json.toByteArray(Charsets.UTF_8)))
            val type = if (m.type == CiphertextMessage.PREKEY_TYPE) Chat.TYPE_PREKEY else Chat.TYPE_NORMAL
            val ser = m.serialize()
            val out = ByteArray(ser.size + 1)
            out[0] = type.toByte()
            System.arraycopy(ser, 0, out, 1, ser.size)
            Chat.b64(out)
        }
        }
    }

    fun open(ctx: Context, g: String, from: String, body: String): String? {
        return synchronized(Chat) {
        val d = Chat.db(ctx)
        if (!Chat.uuidRe.matches(from) || !isMember(d, g, from)) return null
        if (Chat.stateOf(d, from) == Chat.STATE_BLOCKED) return null
        if (Chat.safetyOf(d, from) == Chat.SAFETY_CHANGED) return null
        val raw = try {
            Chat.b64d(body)
        } catch (_: Exception) {
            return null
        }
        if (raw.size < 2) return null
        val ct = raw.copyOfRange(1, raw.size)
        d.beginTransaction()
        try {
            val cipher = SessionCipher(VaultStore(d), Chat.addr(Chat.me(d)), Chat.addr(from))
            val plain = try {
                when (raw[0].toInt()) {
                    Chat.TYPE_PREKEY -> cipher.decrypt(PreKeySignalMessage(ct))
                    Chat.TYPE_NORMAL -> cipher.decrypt(SignalMessage(ct))
                    else -> return null
                }
            } catch (_: Exception) {
                return null
            }
            d.setTransactionSuccessful()
            val m = Chat.unpadJson(plain) ?: return null
            return m.toString()
        } finally {
            d.endTransaction()
        }
        }
    }

    /** أعضاء من القائمة ما في جلسة معهن (للمكالمة الجماعية). */
    fun withoutSession(ctx: Context, ids: List<String>): List<String> {
        return synchronized(Chat) {
        val store = VaultStore(Chat.db(ctx))
        ids.filter { Chat.uuidRe.matches(it) && !store.containsSession(Chat.addr(it)) }.take(50)
        }
    }

    /** الإشعار: مجموعات وصل فيها جديد (للعنوان: اسم المجموعة). */
    internal fun isGroupPeer(d: SQLiteDatabase, peer: String): Boolean =
        isGroup(peer) && d.rawQuery("SELECT 1 FROM groups WHERE gid = ?", arrayOf(peer)).use { it.moveToFirst() }
}
