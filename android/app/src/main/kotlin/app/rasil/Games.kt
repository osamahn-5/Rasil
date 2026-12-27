package app.rasil

import android.content.ContentValues
import android.content.Context
import net.zetetic.database.sqlcipher.SQLiteDatabase
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * الألعاب بالدور جوّا المحادثة (المرحلة ٧.٢).
 *
 * اللعبة = رسالة وحدة (fx = [Chat.FX_GAME])، وحالتها بـ body:
 *   {"g":"xo","f":أنا الأول؟,"m":[حركات],"a":جولاتي,"b":جولاته}
 * كل حركة بتنبعت برسالة مشفّرة عادية (k = "g") فيها **كل** الحركات لهلأ، فالمستلم
 * بيقارنها بلعبته وبيرفض أي شي غلط (GameRules.kt). السيرفر ما بيعرف إنها لعبة.
 * الكلفة: رسالة وحدة لكل حركة.
 */
object Games {

    private fun state(body: String): JSONObject? = try {
        JSONObject(body).takeIf { it.optString("g") == XoRules.NAME }
    } catch (_: Exception) {
        null
    }

    private fun movesOf(o: JSONObject): List<Int>? {
        val a = o.optJSONArray("m") ?: return emptyList()
        if (a.length() > 9) return null
        return (0 until a.length()).map { a.optInt(it, -1) }
    }

    /** للقائمة والإشعار والاقتباس. */
    const val LABEL = "🎮 لعبة إكس أو"

    /** حالة لعبة من نسخة احتياطية (null = مش صالحة). */
    fun clean(body: String): String? {
        val s = state(body) ?: return null
        val m = movesOf(s) ?: return null
        if (!XoRules.legal(m)) return null
        return pack(s.optBoolean("f"), m, s.optInt("a").coerceIn(0, 9999), s.optInt("b").coerceIn(0, 9999))
    }

    private fun pack(first: Boolean, m: List<Int>, a: Int, b: Int): String =
        JSONObject().put("g", XoRules.NAME).put("f", first).put("m", JSONArray(m)).put("a", a).put("b", b).toString()

    private class Row(val body: String, val c: Long, val ts: Long, val expires: Long)

    private fun row(d: SQLiteDatabase, peer: String, id: String): Row? =
        d.rawQuery(
            "SELECT body, c, ts, expires FROM messages WHERE id = ? AND peer = ? AND fx = ${Chat.FX_GAME} AND deleted = 0",
            arrayOf(id, peer),
        ).use { q -> if (q.moveToFirst()) Row(q.getString(0), q.getLong(1), q.getLong(2), q.getLong(3)) else null }

    /** «f» عند المستلم: المرسل هو الأول؟ */
    private fun wire(d: SQLiteDatabase, id: String, r: Row): JSONObject {
        val s = JSONObject(r.body)
        val o = JSONObject()
            .put("k", "g")
            .put("id", id)
            .put("g", XoRules.NAME)
            .put("f", s.optBoolean("f"))
            .put("m", s.optJSONArray("m") ?: JSONArray())
            .put("c", r.c)
            .put("ts", r.ts)
            .put("p", Chat.metaText(d, "phone") ?: "")
            .put("n", Chat.metaText(d, "name") ?: "")
        val ttl = Chat.ttlFrom(r.expires, r.ts)
        if (ttl > 0) o.put("e", ttl)
        return o
    }

    /** جولات سابقة مع هالشخص من عندي: (ربحت، ربح)، ومين كان الأول بآخر وحدة. */
    private fun score(d: SQLiteDatabase, peer: String): Triple<Int, Int, Boolean?> =
        d.rawQuery(
            "SELECT body FROM messages WHERE peer = ? AND fx = ${Chat.FX_GAME} AND deleted = 0 ORDER BY pos DESC LIMIT 1",
            arrayOf(peer),
        ).use { q ->
            val s = (if (q.moveToFirst()) state(q.getString(0)) else null) ?: return Triple(0, 0, null)
            var a = s.optInt("a")
            var b = s.optInt("b")
            val first = s.optBoolean("f")
            when (XoRules.result(movesOf(s) ?: emptyList())) {
                XoRules.FIRST -> if (first) a++ else b++
                XoRules.SECOND -> if (first) b++ else a++
            }
            Triple(a, b, first)
        }

    /** لعبة جديدة. الأول بيتبدّل كل جولة (أول مرة: يلي دعا). */
    fun start(ctx: Context, peer: String): String = synchronized(Chat) {
        val d = Chat.db(ctx)
        check(!Groups.isGroup(peer)) { "group" }
        Chat.tx(d) {
            check(Chat.stateOf(d, peer) == Chat.STATE_OK) { "state" }
            val c = d.rawQuery("SELECT next_c FROM contacts WHERE peer = ?", arrayOf(peer)).use { q ->
                if (q.moveToFirst()) q.getLong(0) else throw IllegalStateException("no_contact")
            }
            d.execSQL("UPDATE contacts SET next_c = next_c + 1 WHERE peer = ?", arrayOf<Any>(peer))
            val (a, b, lastFirst) = score(d, peer)
            val id = UUID.randomUUID().toString()
            val now = System.currentTimeMillis()
            val pos = Chat.nextPos(d, peer)
            val ttl = Chat.ttlOf(d, peer)
            d.insert("messages", null, ContentValues().apply {
                put("id", id)
                put("peer", peer)
                put("dir", Chat.MINE)
                put("c", c)
                put("body", pack(lastFirst?.not() ?: true, emptyList(), a, b))
                put("ts", now)
                put("status", Chat.PENDING)
                put("pos", pos)
                put("fx", Chat.FX_GAME)
                if (ttl > 0) put("expires", now + ttl * 1000)
            })
            Chat.touch(d, peer, pos, now)
            Chat.queue(d, id, peer, "g", wire(d, id, row(d, peer, id)!!))
            id
        }
    }

    /** لعبت بخانة. false = مش دوري، أو الخانة مليانة، أو خلصت. */
    fun play(ctx: Context, peer: String, id: String, cell: Int): Boolean = synchronized(Chat) {
        val d = Chat.db(ctx)
        Chat.tx(d) {
            if (Chat.stateOf(d, peer) != Chat.STATE_OK) return@tx false
            val r = row(d, peer, id) ?: return@tx false
            val s = state(r.body) ?: return@tx false
            val m = movesOf(s) ?: return@tx false
            if (!XoRules.myTurn(m, s.optBoolean("f")) || !XoRules.legal(m + cell)) return@tx false
            save(d, id, s, m + cell)
            Chat.queue(d, UUID.randomUUID().toString(), peer, "g", wire(d, id, row(d, peer, id)!!))
            true
        }
    }

    private fun save(d: SQLiteDatabase, id: String, s: JSONObject, m: List<Int>) = d.execSQL(
        "UPDATE messages SET body = ? WHERE id = ?",
        arrayOf<Any>(pack(s.optBoolean("f"), m, s.optInt("a"), s.optInt("b")), id),
    )

    /** لعبة جديدة أو حركة وصلت. [outer]: رقم الرسالة نفسها (= رقم اللعبة إذا كانت دعوة). */
    internal fun onGame(d: SQLiteDatabase, from: String, outer: String, o: JSONObject, openPeer: String?): Map<String, Any?> {
        val ignored = mapOf("kind" to "ignored", "peer" to from)
        // من جهة اتصال بس: غريب ما بيقدر يزعج بدعوات لعب
        if (Chat.stateOf(d, from) != Chat.STATE_OK) return ignored
        val id = o.optString("id")
        if (!Chat.uuidRe.matches(id) || o.optString("g") != XoRules.NAME) return ignored
        val m = movesOf(o) ?: return ignored
        if (!XoRules.legal(m)) return ignored
        val iAmFirst = !o.optBoolean("f")
        val open = openPeer == from

        val r = row(d, from, id)
        if (r != null) {
            val s = state(r.body) ?: return ignored
            val cur = movesOf(s) ?: return ignored
            if (s.optBoolean("f") != iAmFirst || !XoRules.accepts(cur, m, iAmFirst)) return ignored
            save(d, id, s, m)
            if (!open) d.execSQL("UPDATE contacts SET unread = unread + 1 WHERE peer = ?", arrayOf<Any>(from))
            val text = when (XoRules.result(m)) {
                XoRules.ONGOING -> "🎮 دورك في إكس أو"
                XoRules.DRAW -> "🎮 انتهت لعبة إكس أو بالتعادل"
                else -> "🎮 خسرت جولة إكس أو. هل تريد الثأر؟"
            }
            return mapOf("kind" to "turn", "peer" to from, "ids" to listOf(id), "text" to text)
        }

        if (outer != id) return ignored // حركة بلعبة ما عندي ياها (انحذفت)
        val now = System.currentTimeMillis()
        val ts = o.optLong("ts", now).coerceIn(0, now)
        val pos = Chat.nextPos(d, from)
        val ttl = o.optLong("e", 0).coerceIn(0, Chat.MAX_TTL)
        val (a, b, _) = score(d, from)
        d.insert("messages", null, ContentValues().apply {
            put("id", id)
            put("peer", from)
            put("dir", Chat.IN)
            put("c", o.optLong("c", 0))
            put("body", pack(iAmFirst, m, a, b))
            put("ts", ts)
            put("status", if (open) 1 else 0)
            put("pos", pos)
            put("fx", Chat.FX_GAME)
            if (ttl > 0) put("expires", now + ttl * 1000)
        })
        Chat.touch(d, from, pos, ts)
        if (!open) d.execSQL("UPDATE contacts SET unread = unread + 1 WHERE peer = ?", arrayOf<Any>(from))
        val s = if (open) "r" else "d"
        Chat.queueIds(d, from, "r$s", JSONObject().put("k", "r").put("s", s), listOf(id))
        return mapOf("kind" to "text", "peer" to from, "id" to id)
    }

    /**
     * الطرف التاني ضيّع رسائل منا (rt): منرجّع الدعوات المطلوبة، وآخر حركة إلنا
     * بأي لعبة لسا شغّالة (المكرر بينرفض عنده، فما في ضرر).
     */
    internal fun resend(d: SQLiteDatabase, peer: String, ids: List<String>): Int {
        var n = 0
        for (id in ids) {
            val r = row(d, peer, id) ?: continue
            val mine = d.rawQuery("SELECT 1 FROM messages WHERE id = ? AND dir = ${Chat.MINE}", arrayOf(id)).use { it.moveToFirst() }
            if (!mine) continue
            Chat.queue(d, id, peer, "g", wire(d, id, r))
            n++
        }
        val since = System.currentTimeMillis() - 7L * 24 * 3600 * 1000
        val live = d.rawQuery(
            "SELECT id FROM messages WHERE peer = ? AND fx = ${Chat.FX_GAME} AND deleted = 0 AND ts >= ? ORDER BY pos DESC LIMIT 3",
            arrayOf(peer, since.toString()),
        ).use { q ->
            val out = mutableListOf<String>()
            while (q.moveToNext()) out.add(q.getString(0))
            out
        }
        for (id in live) {
            if (id in ids) continue
            val r = row(d, peer, id) ?: continue
            val s = state(r.body) ?: continue
            val m = movesOf(s) ?: continue
            // آخر حركة مني؟
            if (m.isEmpty() || ((m.size - 1) % 2 == 0) != s.optBoolean("f")) continue
            Chat.queue(d, UUID.randomUUID().toString(), peer, "g", wire(d, id, r))
            n++
        }
        return n
    }
}
