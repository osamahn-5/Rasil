package app.rasil

import android.content.ContentValues
import android.content.Context
import net.zetetic.database.sqlcipher.SQLiteDatabase
import org.json.JSONArray
import org.json.JSONObject
import java.security.SecureRandom
import java.util.UUID

/**
 * لعبة «متخفّي» بالمجموعات (٧.٢ب): الربط بين القوانين (MtRules.kt) والخزنة والرسائل.
 * العقد: docs/games/MUTAKHAFFI.md.
 *
 * - اللعبة = رسالة وحدة بالمحادثة (fx = [Chat.FX_MT]، رقمها = رقم اللعبة)، وbody تبعها = شو
 *   لازم يبيّن هلأ (JSON)، ومنعيد حسابه بعد كل تغيير.
 * - الحالة ما منخزّنها: منعيدها كل مرة من الأحداث (mtevents) حسب رقم السيرفر، فالكل عنده
 *   نفس الشي مهما كان ترتيب الوصول. أحداثي يلي لسا ما انبعتت بتنحط بالآخر.
 * - الأسرار (mtsecret): دوري، وإذا أنا صاحب الجولة سرّها. سر الجولة ما بيطلع من هالملف أبداً:
 *   لا لفلاتر، ولا للّوغ، ولا للإشعار، ولا للنسخة الاحتياطية.
 * - الدور بيوصل برسالة ثنائية (gr) فيها بصمة الكلمة: منستعمله بس إذا هو من صاحب الجولة
 *   وبصمته نفس بصمة البداية المقبولة. هيك دور من حدا تاني، أو من بداية انرفضت، ما بيأثّر.
 *
 * كل النداءات والخزنة مقفولة على Chat (متل المجموعات).
 */
object Mutakhaffi {

    const val LABEL = "🎭 لعبة متخفّي"
    private const val START_TEXT = "🎭 بدأت الجولة. اكتشف دورك السري"
    private const val VOTE_TEXT = "🎭 حان وقت التصويت"
    private const val CAUGHT_TEXT = "🎭 كشفوك! لك فرصة أخيرة"
    private const val ASK_TEXT = "🎭 حان دورك لطرح سؤال"
    private const val ANSWER_TEXT = "🎭 حان دورك للإجابة"

    /** نوع بصندوق الإرسال: حدث لعبة بيصحّي الأعضاء (new, s, o). الباقي «g» وبلا تنبيه. */
    const val KIND_PUSH = "gp"

    // حدود: عضو مزعج ما لازم يقدر ينفّخ الخزنة
    private const val MAX_GROUP = 50
    private const val MAX_EVENTS = 600
    private const val MAX_HOST_EVENTS = 150 // بيقدر يتخطّى ٤٨ دور ويشيل ١٥ لاعب
    private const val MAX_PLAYER_EVENTS = 30
    private const val MAX_LOBBIES = 3
    private const val MAX_ROLES = 12 // أدوار من نفس العضو بنفس المجموعة
    private const val MAX_WORD = 60
    private const val USED_WORDS = 60
    private const val KEEP_MS = 7L * 24 * 3600 * 1000
    private const val LOBBY_MS = 6L * 3600 * 1000
    private const val ROLE_EVERY_MS = 15_000L
    private const val ANSWER_EVERY_MS = 10_000L
    private const val LOCKED_WAIT_MS = 120_000L
    private const val RETRY_MS = 8_000L
    private const val GAP_WAIT_MS = 30_000L
    private const val GAP_CHECK_MS = 15_000L
    private const val MAX_TRIES = 5

    private val types = setOf("new", "j", "l", "s", "q", "a", "d", "vo", "vc", "v", "o", "g", "gc", "f", "x", "z")
    private val keyRe = Regex("^[a-z0-9_]{1,24}$")
    private val hashRe = Regex("^[0-9a-f]{64}$")
    private val saltRe = Regex("^[0-9a-f]{32}$")

    private val random = SecureRandom()

    // بالذاكرة بس (إذا التطبيق وقف، منجرّب من الأول)
    private val asked = HashMap<String, Long>()
    private val answered = HashMap<String, Long>()
    private val failedAt = HashMap<String, Long>()
    private val heldAt = HashMap<String, Pair<Long, Long>>() // (من إمتى، آخر فحص)
    private val tries = HashMap<String, Int>()

    fun createTables(d: SQLiteDatabase) {
        // seq فاضي = حدث مني لسا ما أخد رقم من السيرفر. ts = وقت وصوله لعندي
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS mtevents (id TEXT PRIMARY KEY, game TEXT NOT NULL, gid TEXT NOT NULL, " +
                "seq INTEGER, sender TEXT NOT NULL, body TEXT NOT NULL, ts INTEGER NOT NULL)"
        )
        d.execSQL("CREATE INDEX IF NOT EXISTS mtevents_game ON mtevents(game)")
        d.execSQL("CREATE INDEX IF NOT EXISTS mtevents_gid ON mtevents(gid, seq)")
        // sender: مين بعت الدور (أنا إذا أنا الصاحب). c: بصمة الكلمة. due: لازم نفحص إذا في شي آلي
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS mtsecret (game TEXT NOT NULL, gid TEXT NOT NULL, sender TEXT NOT NULL, c TEXT NOT NULL, " +
                "role TEXT NOT NULL, host TEXT, due INTEGER NOT NULL DEFAULT 0, ts INTEGER NOT NULL, PRIMARY KEY (game, sender, c))"
        )
        // أرقام رسائلي بالمجموعات يلي أكبر من آخر شي وصلني (بتنمسح لما أوصل لها)
        d.execSQL("CREATE TABLE IF NOT EXISTS mtsent (gid TEXT NOT NULL, seq INTEGER NOT NULL, PRIMARY KEY (gid, seq))")
    }

    fun clear(d: SQLiteDatabase) {
        for (t in listOf("mtevents", "mtsecret", "mtsent")) d.execSQL("DELETE FROM $t")
        d.execSQL("DELETE FROM meta WHERE k LIKE 'mtw:%'")
        for (m in listOf(asked, answered, failedAt)) m.clear()
        heldAt.clear()
        tries.clear()
    }

    // ───────────── الحدث: JSON ⇄ Ev ─────────────

    /** عدد المتخفّين اسمه kn: الحقل k محجوز لنوع الرسالة بالظرف (وn، p لاسم المرسل ورقمه). */
    private fun wire(e: MtRules.Ev): JSONObject {
        val o = JSONObject().put("e", e.type).put("ts", e.ts)
        when (e.type) {
            "new" -> o.put("cats", JSONArray(e.list)).put("laps", e.laps).put("hint", e.hint)
                .put("sc", JSONObject().also { s -> for ((p, n) in e.scores) s.put(p, n) })
            "s" -> o.put("pl", JSONArray(e.list)).put("kn", e.k).put("cat", e.cat).put("hi", e.hi).put("hw", e.hw)
                .put("ask", JSONArray().also { a -> for ((f, t) in e.pairs) a.put(JSONArray().put(f).put(t)) })
            "q", "a" -> o.put("i", e.i).put("x", e.x)
            "d" -> o.put("i", e.i)
            "v" -> o.put("to", JSONArray(e.nums))
            "o" -> o.put("im", JSONArray(e.nums)).put("s1", e.salt).also { if (e.list.isNotEmpty()) it.put("op", JSONArray(e.list)) }
            "g" -> o.put("w", e.i)
            "f" -> o.put("w", e.word).put("s2", e.salt)
            "x" -> o.put("p", e.x)
        }
        return o
    }

    private fun texts(a: JSONArray?, max: Int, len: Int): List<String>? {
        if (a == null || a.length() > max) return null
        return (0 until a.length()).map { i -> (a.opt(i) as? String)?.takeIf { it.isNotBlank() && it.length <= len } ?: return null }
    }

    /** أرقام من ٠ لـ [top] (مش شاملة). */
    private fun ints(a: JSONArray?, max: Int, top: Int): List<Int>? {
        if (a == null || a.length() > max) return null
        return (0 until a.length()).map { i -> num(a.opt(i))?.takeIf { it in 0 until top } ?: return null }
    }

    private fun num(v: Any?): Int? = (v as? Number)?.toDouble()?.takeIf { it % 1.0 == 0.0 && it in -1e9..1e9 }?.toInt()

    private fun pairs(a: JSONArray?, max: Int): List<Pair<Int, Int>>? {
        if (a == null || a.length() > max) return null
        return (0 until a.length()).map { i ->
            val p = a.optJSONArray(i)?.takeIf { it.length() == 2 }?.let { ints(it, 2, MtRules.MAX) } ?: return null
            p[0] to p[1]
        }
    }

    /**
     * من JSON واصل (أو من الخزنة). كل حقل إله حد، والغلط = null. المرسل دايماً من الظرف
     * ([from])، مش من جوّا الرسالة. القوانين نفسها بـ MtRules.
     */
    private fun parse(o: JSONObject, from: String): MtRules.Ev? {
        val type = o.optString("e")
        if (type !in types) return null
        val e = MtRules.Ev(from, type, o.optLong("ts", 0).coerceIn(0, Long.MAX_VALUE / 4))
        return when (type) {
            "new" -> {
                val cats = texts(o.optJSONArray("cats"), 16, 24)?.distinct()?.filter { keyRe.matches(it) } ?: return null
                val sc = HashMap<String, Int>()
                o.optJSONObject("sc")?.takeIf { it.length() <= MAX_GROUP }?.let { s ->
                    for (p in s.keys()) if (Chat.uuidRe.matches(p)) num(s.opt(p))?.let { sc[p] = it.coerceIn(0, 9999) }
                }
                e.copy(list = cats, laps = num(o.opt("laps")) ?: return null, hint = o.optBoolean("hint"), scores = sc)
            }
            "s" -> e.copy(
                list = texts(o.optJSONArray("pl"), MtRules.MAX, 36)?.takeIf { l -> l.all { Chat.uuidRe.matches(it) } } ?: return null,
                k = num(o.opt("kn")) ?: return null,
                cat = o.optString("cat").takeIf { keyRe.matches(it) } ?: return null,
                pairs = pairs(o.optJSONArray("ask"), MtRules.MAX * 3) ?: return null,
                hi = o.optString("hi").takeIf { hashRe.matches(it) } ?: return null,
                hw = o.optString("hw").takeIf { hashRe.matches(it) } ?: return null,
            )
            "q", "a" -> e.copy(
                i = num(o.opt("i")) ?: return null,
                x = o.optString("x").trim().take(MtRules.MAX_TEXT).ifEmpty { return null },
            )
            "d" -> e.copy(i = num(o.opt("i")) ?: return null)
            "v" -> e.copy(nums = ints(o.optJSONArray("to"), MtRules.MAX_IMPS, MtRules.MAX) ?: return null)
            "o" -> e.copy(
                nums = ints(o.optJSONArray("im"), MtRules.MAX_IMPS, MtRules.MAX) ?: return null,
                salt = o.optString("s1").takeIf { saltRe.matches(it) } ?: return null,
                list = if (o.has("op")) texts(o.optJSONArray("op"), MtRules.OPTIONS, MAX_WORD) ?: return null else emptyList(),
            )
            "g" -> e.copy(i = num(o.opt("w")) ?: return null)
            "f" -> e.copy(
                word = (o.opt("w") as? String)?.takeIf { it.isNotBlank() && it.length <= MAX_WORD } ?: return null,
                salt = o.optString("s2").takeIf { saltRe.matches(it) } ?: return null,
            )
            "x" -> e.copy(x = o.optString("p").takeIf { Chat.uuidRe.matches(it) } ?: return null)
            else -> e
        }
    }

    // ───────────── الحالة ─────────────

    /** [confirmed]: بس يلي أخد رقم من السيرفر (الشي الآلي عند الصاحب ما بينبنى على شي ممكن يفشل). */
    private fun state(d: SQLiteDatabase, game: String, confirmed: Boolean = false): MtRules.State? {
        val evs = d.rawQuery(
            "SELECT sender, body FROM mtevents WHERE game = ?" + (if (confirmed) " AND seq IS NOT NULL" else "") +
                " ORDER BY (seq IS NULL), seq, rowid",
            arrayOf(game),
        ).use { c ->
            val out = mutableListOf<MtRules.Ev>()
            while (c.moveToNext()) parse(JSONObject(c.getString(1)), c.getString(0))?.let { out.add(it) }
            out
        }
        return MtRules.reduce(game, evs)
    }

    /** بطاقة اللعبة بالمحادثة (مش محذوفة). */
    private fun card(d: SQLiteDatabase, g: String, game: String): String? =
        d.rawQuery(
            "SELECT body FROM messages WHERE id = ? AND peer = ? AND fx = ${Chat.FX_MT} AND deleted = 0",
            arrayOf(game, g),
        ).use { c -> if (c.moveToFirst()) c.getString(0) else null }

    private fun over(p: MtRules.Phase) = p == MtRules.Phase.DONE || p == MtRules.Phase.CLOSED

    /** دوري: بس يلي بعته صاحب هالجولة، وبصمته بصمة البداية المقبولة. */
    private fun role(d: SQLiteDatabase, st: MtRules.State): JSONObject? {
        if (st.hw.isEmpty()) return null
        return d.rawQuery("SELECT role FROM mtsecret WHERE game = ? AND sender = ? AND c = ?", arrayOf(st.id, st.host, st.hw)).use { c ->
            if (c.moveToFirst()) JSONObject(c.getString(0)) else null
        }
    }

    /** سر الجولة (أنا الصاحب). ممنوع يطلع من هالملف. */
    private class Secret(val imps: List<Int>, val s1: String, val s2: String, val word: String, val tip: String, val options: List<String>)

    private fun secret(d: SQLiteDatabase, st: MtRules.State): Secret? {
        val o = d.rawQuery("SELECT host FROM mtsecret WHERE game = ? AND sender = ? AND c = ?", arrayOf(st.id, st.host, st.hw)).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) JSONObject(c.getString(0)) else null
        } ?: return null
        return Secret(
            ints(o.optJSONArray("im"), MtRules.MAX_IMPS, MtRules.MAX) ?: return null,
            o.optString("s1"), o.optString("s2"), o.optString("w"), o.optString("h"),
            texts(o.optJSONArray("op"), MtRules.OPTIONS, MAX_WORD) ?: return null,
        )
    }

    // ───────────── العرض ─────────────

    /** شو بيبيّن على هالموبايل (الأسماء بتنحط وقت القراءة). ما فيه ولا شي سرّي غير دوري أنا. */
    private fun view(d: SQLiteDatabase, st: MtRules.State): JSONObject {
        val me = st.players.indexOf(Chat.me(d))
        val done = st.phase == MtRules.Phase.DONE
        val open = done || st.phase == MtRules.Phase.GUESS || st.phase == MtRules.Phase.REVEAL
        val mine = if (me >= 0 && st.phase != MtRules.Phase.LOBBY) role(d, st) else null
        val nul = JSONObject.NULL
        return JSONObject()
            .put("g", MtRules.NAME)
            .put("ph", st.phase.name.lowercase())
            .put("host", st.host)
            .put("me", me)
            .put("cats", JSONArray(st.cats))
            .put("cat", st.cat.ifEmpty { null } ?: nul)
            .put("laps", st.laps)
            .put("hint", st.hint)
            .put("k", maxOf(st.k, 1))
            .put("max", maxOf(MtRules.maxImps(st.players.size), 1))
            .put("pl", JSONArray().also { a ->
                st.players.forEachIndexed { i, p ->
                    a.put(JSONObject().put("id", p).put("pts", st.scores[p] ?: 0).put("left", i in st.left).put("me", i == me))
                }
            })
            .put("role", mine?.optString("r")?.ifEmpty { null } ?: nul)
            .put("word", (if (done) st.word else mine?.optString("w")?.ifEmpty { null }) ?: nul)
            .put("tip", mine?.optString("h")?.ifEmpty { null } ?: nul)
            .put("turns", JSONArray().also { a ->
                for (t in st.turns) a.put(JSONObject().put("f", t.from).put("t", t.to).put("q", t.q ?: nul).put("a", t.a ?: nul).put("s", t.state))
            })
            .put("turn", st.turn)
            .put("voted", JSONArray(st.votes.keys.sorted()))
            .put("myVote", JSONArray(st.votes[me] ?: emptyList<Int>()))
            .put("votes", JSONArray().also { a -> if (open) for ((v, to) in st.votes.toSortedMap()) a.put(JSONArray().put(v).put(JSONArray(to))) })
            .put("imps", JSONArray(if (open) st.imps else emptyList<Int>()))
            .put("accused", JSONArray(if (open) st.accused else emptyList<Int>()))
            .put("caught", JSONArray(if (open) st.caught else emptyList<Int>()))
            .put("op", JSONArray(if (open) st.options else emptyList<String>()))
            .put("guessed", JSONArray(st.guesses.keys.sorted()))
            .put("myGuess", st.guesses[me] ?: -1)
            .put("guess", JSONArray().also { a -> if (done) for ((p, w) in st.guesses.toSortedMap()) a.put(JSONArray().put(p).put(w)) })
            .put("gain", JSONArray(if (done) st.gains else emptyList<Int>()))
            .put("win", if (!done || st.civWin == null) nul else if (st.civWin) "c" else "i")
            .put("last", minOf(st.last, System.currentTimeMillis()))
            .put("idle", MtRules.IDLE_MS)
            .put("why", if (st.phase == MtRules.Phase.LOBBY && syncing(d, st)) "sync" else nul)
    }

    /** بيعيد حساب البطاقة. true = تغيّر شي. */
    private fun refresh(d: SQLiteDatabase, g: String, game: String): Boolean {
        val old = card(d, g, game) ?: return false
        val st = state(d, game) ?: return false
        d.execSQL("UPDATE mtsecret SET due = 1 WHERE game = ? AND host IS NOT NULL", arrayOf<Any>(game))
        val now = view(d, st).toString()
        if (now == old) return false
        d.execSQL("UPDATE messages SET body = ? WHERE id = ?", arrayOf<Any>(now, game))
        // الكلمة انكشفت: ما منرجع نختارها قريباً بهالمجموعة
        if (st.phase == MtRules.Phase.DONE) st.word?.let { useWord(d, g, it) }
        return true
    }

    /** البطاقة لفلاتر: نفسها مع أسماء اللاعبين. */
    internal fun render(d: SQLiteDatabase, g: String, body: String): String? = try {
        val o = JSONObject(body)
        val pl = o.getJSONArray("pl")
        for (i in 0 until pl.length()) pl.getJSONObject(i).let { it.put("name", Groups.nameIn(d, g, it.optString("id"))) }
        o.toString()
    } catch (_: Exception) {
        null
    }

    private fun isOver(body: String): Boolean = try {
        JSONObject(body).optString("ph") in setOf("done", "closed")
    } catch (_: Exception) {
        true
    }

    /** نفس البطاقة بس «منتهية»، بلا دور ولا كلمة. */
    private fun closed(body: String): String = try {
        val o = JSONObject(body)
        for (k in listOf("role", "word", "tip", "why")) o.put(k, JSONObject.NULL)
        for (k in listOf("turns", "voted", "myVote", "votes", "imps", "accused", "caught", "op", "guessed", "guess", "gain")) o.put(k, JSONArray())
        o.put("ph", "closed").put("turn", -1).put("myGuess", -1).put("win", JSONObject.NULL).toString()
    } catch (_: Exception) {
        EMPTY
    }

    private val EMPTY = "{\"g\":\"mt\",\"ph\":\"closed\",\"host\":\"\",\"me\":-1,\"cats\":[],\"pl\":[]}"

    // ───────────── الإشعار ─────────────

    /** شو المطلوب مني هلأ (بلا دور ولا كلمة). */
    private fun need(st: MtRules.State?, me: String): String? {
        val i = st?.players?.indexOf(me) ?: return null
        if (i < 0 || i in st.left) return null
        return when (st.phase) {
            MtRules.Phase.ASK -> st.turns.getOrNull(st.turn)?.let { if (it.from == i && it.q == null) ASK_TEXT else if (it.to == i && it.q != null) ANSWER_TEXT else null }
            MtRules.Phase.VOTE -> if (i in st.votes) null else VOTE_TEXT
            MtRules.Phase.GUESS -> if (i in st.caught && i !in st.guesses) CAUGHT_TEXT else null
            else -> null
        }
    }

    /** نص الإشعار بعد ما خلص السحب بالخلفية: حسب الحالة الأخيرة، مش حسب كل حدث لحاله. */
    fun notice(ctx: Context, g: String, game: String): String? = synchronized(Chat) {
        val d = Chat.db(ctx)
        if (card(d, g, game) == null) return null
        val st = state(d, game) ?: return null
        val me = Chat.me(d)
        val i = st.players.indexOf(me)
        need(st, me) ?: if (st.phase == MtRules.Phase.ASK && i >= 0 && i !in st.left) START_TEXT else null
    }

    // ───────────── الإرسال ─────────────

    private fun content(d: SQLiteDatabase, game: String, e: MtRules.Ev): JSONObject {
        val o = wire(e).put("k", "g").put("g", MtRules.NAME).put("id", game).put("n", Chat.metaText(d, "name") ?: "")
        if (e.type != "x") o.put("p", Chat.metaText(d, "phone") ?: "") // بـ x: p = اللاعب يلي انشال
        return o
    }

    private fun send(d: SQLiteDatabase, g: String, game: String, e: MtRules.Ev) {
        val id = if (e.type == "new") game else UUID.randomUUID().toString()
        d.insert("mtevents", null, ContentValues().apply {
            put("id", id)
            put("game", game)
            put("gid", g)
            put("sender", e.from)
            put("body", wire(e).toString())
            put("ts", System.currentTimeMillis())
        })
        Chat.queue(d, id, g, if (e.type in setOf("new", "s", "o")) KIND_PUSH else "g", content(d, game, e))
        refresh(d, g, game)
    }

    /** نقاط آخر لعبة خلصت بهالمجموعة (للأعضاء الحاليين بس). */
    private fun scores(d: SQLiteDatabase, g: String): Map<String, Int> {
        val body = d.rawQuery(
            "SELECT body FROM messages WHERE peer = ? AND fx = ${Chat.FX_MT} AND deleted = 0 ORDER BY pos DESC LIMIT 50",
            arrayOf(g),
        ).use { c ->
            var out: JSONObject? = null
            while (out == null && c.moveToNext()) out = JSONObject(c.getString(0)).takeIf { it.optString("ph") == "done" }
            out
        } ?: return emptyMap()
        val pl = body.optJSONArray("pl") ?: return emptyMap()
        val gain = body.optJSONArray("gain") ?: JSONArray()
        val members = Groups.memberIds(d, g).toSet()
        val out = LinkedHashMap<String, Int>()
        for (i in 0 until pl.length()) {
            val p = pl.optJSONObject(i) ?: continue
            val id = p.optString("id")
            if (id in members) out[id] = (p.optInt("pts") + gain.optInt(i)).coerceIn(0, 9999)
        }
        return out
    }

    /** بطاقات مفتوحة (لوبي) لنفس الشخص من قريب. sender فاضي = أنا. */
    private fun lobbies(d: SQLiteDatabase, g: String, who: String): Int =
        d.rawQuery(
            "SELECT m.body FROM mtevents e JOIN messages m ON m.id = e.game WHERE e.gid = ? AND e.sender = ? AND e.id = e.game " +
                "AND e.ts >= ? AND m.deleted = 0 LIMIT 50",
            arrayOf(g, who, (System.currentTimeMillis() - LOBBY_MS).toString()),
        ).use { c ->
            var n = 0
            while (c.moveToNext()) if (JSONObject(c.getString(0)).optString("ph") == "lobby") n++
            n
        }

    /** لعبة جديدة. بيرجّع رقمها. */
    fun start(ctx: Context, g: String, cats: List<String>, laps: Int, hint: Boolean): String = synchronized(Chat) {
        val d = Chat.db(ctx)
        check(Groups.isActive(d, g)) { "not_member" }
        check(Groups.memberIds(d, g).size <= MAX_GROUP) { "big_group" }
        val known = words(ctx)
        val list = cats.distinct().filter { it in known }
        check(list.isNotEmpty()) { "no_words" }
        Chat.tx(d) {
            purge(d)
            val me = Chat.me(d)
            check(lobbies(d, g, me) < MAX_LOBBIES) { "too_many" }
            val id = UUID.randomUUID().toString()
            val now = System.currentTimeMillis()
            val sc = scores(d, g)
            val pos = Chat.nextPos(d, g)
            d.insert("messages", null, ContentValues().apply {
                put("id", id)
                put("peer", g)
                put("dir", Chat.MINE)
                put("body", EMPTY)
                put("ts", now)
                put("status", Chat.PENDING)
                put("pos", pos)
                put("fx", Chat.FX_MT)
            })
            Chat.touch(d, g, pos, now)
            send(d, g, id, MtRules.Ev(me, "new", now, list = list, laps = laps.coerceIn(1, 3), hint = hint, scores = sc))
            id
        }
    }

    /** حركة من فلاتر. false = مش مسموحة هلأ (نفس القوانين يلي عند الكل). */
    fun act(ctx: Context, g: String, game: String, act: String, i: Int, text: String, nums: List<Int>, p: String, k: Int): Boolean =
        synchronized(Chat) {
            val d = Chat.db(ctx)
            Chat.tx(d) {
                if (!Groups.isActive(d, g) || card(d, g, game) == null) return@tx false
                val st = state(d, game) ?: return@tx false
                val me = Chat.me(d)
                val now = System.currentTimeMillis()
                val e = when (act) {
                    "role" -> return@tx askRole(d, g, st, me)
                    "begin" -> return@tx begin(ctx, d, g, st, me, k)
                    "join" -> {
                        // حاظر لاعب فيها: ما رح شوف حركاته، فاللعبة ما بتزبط
                        check(st.players.none { Chat.stateOf(d, it) == Chat.STATE_BLOCKED }) { "blocked_member" }
                        MtRules.Ev(me, "j", now)
                    }
                    "leave" -> MtRules.Ev(me, if (st.host == me) "z" else "l", now)
                    "ask" -> MtRules.Ev(me, "q", now, i = i, x = text.trim().take(MtRules.MAX_TEXT))
                    "answer" -> MtRules.Ev(me, "a", now, i = i, x = text.trim().take(MtRules.MAX_TEXT))
                    "done" -> MtRules.Ev(me, "d", now, i = i)
                    "openVote" -> MtRules.Ev(me, "vo", now)
                    "vote" -> MtRules.Ev(me, "v", now, nums = nums)
                    "closeVote" -> MtRules.Ev(me, "vc", now)
                    "guess" -> MtRules.Ev(me, "g", now, i = i)
                    "closeGuess" -> MtRules.Ev(me, "gc", now)
                    "kick" -> MtRules.Ev(me, "x", now, x = p)
                    "end" -> MtRules.Ev(me, "z", now)
                    else -> return@tx false
                }
                if (!MtRules.can(st, e)) return@tx false
                send(d, g, game, e)
                true
            }
        }

    /**
     * البداية (أنا الصاحب): منختار الكلمة والمتخفّين والترتيب، منخبّي السر، منبعت لكل لاعب
     * دوره برسالة خاصة (أول)، وبعدها البداية للكل ببصمات بس.
     */
    private fun begin(ctx: Context?, d: SQLiteDatabase, g: String, st: MtRules.State, me: String, want: Int, upTo: Int = 0): Boolean {
        if (st.phase != MtRules.Phase.LOBBY || st.host != me) return false
        // يلي طلع من المجموعة، أو يلي حظرته أنا (ما بيوصله شي مني): ما بيلعب
        val pl = st.players.filter { it == me || (Groups.isMember(d, g, it) && Chat.stateOf(d, it) != Chat.STATE_BLOCKED) }
        // [upTo]: إعادة لحالها، وممكن العدد المسموح صار أقل
        val k = if (upTo > 0) minOf(upTo, MtRules.maxImps(pl.size)) else want
        if (pl.size < MtRules.MIN || k !in 1..MtRules.maxImps(pl.size)) return false
        val pick = pickWord(ctx, d, g, st.cats) ?: return false
        val imps = MtRules.pickImps(pl.size, k, random)
        val s1 = salt()
        val s2 = salt()
        val hw = MtRules.commitWord(st.id, s2, pick.word)
        val e = MtRules.Ev(
            me, "s", System.currentTimeMillis(), list = pl, k = k, cat = pick.cat,
            pairs = MtRules.order(pl.size, st.laps, imps.toSet(), random),
            hi = MtRules.commitImps(st.id, s1, imps), hw = hw,
        )
        if (!MtRules.can(st, e)) return false
        // مع التلميح المتخفّي بيعرف المجموعة: خيارات من برّاها بتنشال فوراً، فمناخدهن كلهن منها
        val options = if (st.hint) MtRules.options(pick.word, listOf(pick.word), pick.group, random)
        else MtRules.options(pick.word, pick.group, pick.all, random)
        val sec = Secret(imps, s1, s2, pick.word, if (st.hint) pick.hint else "", options)
        d.insertWithOnConflict("mtsecret", null, ContentValues().apply {
            put("game", st.id)
            put("gid", g)
            put("sender", me)
            put("c", hw)
            put("role", roleOf(sec, pl.indexOf(me)).toString())
            put(
                "host",
                JSONObject().put("im", JSONArray(imps)).put("s1", s1).put("s2", s2).put("w", sec.word).put("h", sec.tip)
                    .put("op", JSONArray(sec.options)).toString(),
            )
            put("ts", System.currentTimeMillis())
        }, SQLiteDatabase.CONFLICT_REPLACE)
        useWord(d, g, sec.word)
        pl.forEachIndexed { i, p -> if (p != me) sendRole(d, g, st.id, hw, sec, i, p) }
        send(d, g, st.id, e)
        return true
    }

    /** دور لاعب. الكلمة ما بتنحط أبداً بدور المتخفّي. */
    private fun roleOf(sec: Secret, i: Int): JSONObject =
        if (i in sec.imps) JSONObject().put("r", "i").also { if (sec.tip.isNotEmpty()) it.put("h", sec.tip) }
        else JSONObject().put("r", "c").put("w", sec.word)

    private fun sendRole(d: SQLiteDatabase, g: String, game: String, hw: String, sec: Secret, i: Int, to: String) {
        Chat.queue(
            d, UUID.randomUUID().toString(), to, "gr",
            roleOf(sec, i).put("k", "gr").put("g", g).put("id", game).put("c", hw),
        )
    }

    /** ما وصلني دوري: بطلبه من الصاحب (مرة كل ١٥ ثانية بالكتير). */
    private fun askRole(d: SQLiteDatabase, g: String, st: MtRules.State, me: String): Boolean {
        val i = st.players.indexOf(me)
        if (i < 0 || i in st.left || st.host == me || st.phase == MtRules.Phase.LOBBY || over(st.phase) || role(d, st) != null) return false
        if (Chat.stateOf(d, st.host) == Chat.STATE_BLOCKED || !Groups.isMember(d, g, st.host)) return false
        if (!every(asked, st.id, ROLE_EVERY_MS)) return false
        Chat.queue(d, UUID.randomUUID().toString(), st.host, "grr", JSONObject().put("k", "grr").put("g", g).put("id", st.id))
        return true
    }

    /** الساعة ممكن ترجع لورا: وقتها منسمح. */
    private fun every(m: HashMap<String, Long>, key: String, ms: Long): Boolean {
        val now = System.currentTimeMillis()
        val last = m[key]
        if (last != null && now - last in 0 until ms) return false
        if (m.size > 500) m.clear()
        m[key] = now
        return true
    }

    private fun salt(): String = ByteArray(16).also { random.nextBytes(it) }
        .joinToString("") { b -> (b.toInt() and 0xff).toString(16).padStart(2, '0') }

    // ───────────── الاستلام ─────────────

    /** حدث لعبة من عضو (من Groups.content). [id] رقم الرسالة، [from] من الظرف. */
    internal fun onEvent(d: SQLiteDatabase, g: String, seq: Long, id: String, from: String, m: JSONObject, openPeer: String?): Map<String, Any?> {
        val ignored = mapOf("kind" to "ignored", "peer" to g)
        val game = m.optString("id")
        if (!Chat.uuidRe.matches(game) || !Chat.uuidRe.matches(id) || !Groups.isActive(d, g)) return ignored
        // الوقت متل ما كتبه المرسل، بلا مقارنة بساعتي: الكل لازم يخزّن نفس الشي، وإلا «سكون ٣ دقايق»
        // بينحسب غير على كل موبايل. القفزات الكبيرة القوانين بتحدّها (MAX_JUMP_MS)
        val e = parse(m, from) ?: return ignored
        if ((e.type == "new") != (id == game)) return ignored // ما حدا بيبعت دعوة باسم لعبة غيره
        if (d.rawQuery("SELECT 1 FROM mtevents WHERE id = ?", arrayOf(id)).use { it.moveToFirst() }) return ignored
        // رسالة انفتحت متأخرة من حدا طلع من المجموعة بعدها: لسا محسوبة
        val member = Groups.isMember(d, g, from) || d.rawQuery(
            "SELECT 1 FROM mtevents WHERE game = ? AND sender = ? AND id LIKE 'sys-%' AND seq > ?", arrayOf(game, from, seq.toString()),
        ).use { it.moveToFirst() }

        if (e.type == "new") {
            if (!member || MtRules.reduce(game, listOf(e)) == null) return ignored
            purge(d)
            if (lobbies(d, g, from) >= MAX_LOBBIES) {
                d.delete("mtevents", "game = ?", arrayOf(game))
                return ignored
            }
            val now = System.currentTimeMillis()
            val ts = e.ts.coerceIn(0, now)
            val open = openPeer == g
            d.insert("messages", null, ContentValues().apply {
                put("id", id)
                put("peer", g)
                put("sender", from)
                put("dir", Chat.IN)
                put("c", seq)
                put("body", EMPTY)
                put("ts", ts)
                put("status", if (open) 1 else 0)
                put("pos", seq.toDouble())
                put("fx", Chat.FX_MT)
            })
            Chat.touch(d, g, seq.toDouble(), ts)
            if (!open) d.execSQL("UPDATE contacts SET unread = unread + 1 WHERE peer = ?", arrayOf<Any>(g))
            store(d, g, game, id, seq, from, e)
            refresh(d, g, game)
            // الدعوة كانت مقفولة وانفتحت متأخرة: ممكن الجولة بلّشت ودوري ناقص
            state(d, game)?.let { askRole(d, g, it, Chat.me(d)) }
            return mapOf("kind" to "text", "peer" to g, "id" to id)
        }

        val before = state(d, game)
        if (card(d, g, game) == null || before == null) {
            // لعبة ما منعرفها (انحذفت، أو انضفت بعدها): منتجاهل. إلا إذا دعوتها لسا مقفولة عندي
            // (ناطرة مفتاح صاحبها): منحفظ الحدث لحتى تنفتح، وإلا حالتي بتضل ناقصة للأبد
            val locked = d.rawQuery("SELECT 1 FROM gpending WHERE id = ? AND gid = ?", arrayOf(game, g)).use { it.moveToFirst() }
            if (locked && member && room(d, game, from, false)) store(d, g, game, id, seq, from, e)
            return ignored
        }
        // على المؤكد بس: حركة مني لسا ما انبعتت (متل «إنهاء» بلا نت) ممكن تنرفض، وما لازم ترمي حركات غيري
        val sure = state(d, game, confirmed = true) ?: return ignored
        if (!member && from !in sure.players) return ignored
        if (from != sure.host && sure.phase != MtRules.Phase.LOBBY && from !in sure.players) return ignored
        if (!room(d, game, from, from == before.host)) return ignored
        store(d, g, game, id, seq, from, e)
        val me = Chat.me(d)
        // بداية فيها حدا أنا حاظره (انضم وما شفته): ما بقدر العب معه ولا تابع
        if (e.type == "s" && from == sure.host && e.list.any { it !in sure.players && Chat.stateOf(d, it) == Chat.STATE_BLOCKED }) {
            bail(d, g, game, me in e.list)
            return mapOf("kind" to "turn", "peer" to g, "ids" to listOf(game), "text" to null)
        }
        val changed = refresh(d, g, game)
        val after = state(d, game)
        val began = after != null && before.phase == MtRules.Phase.LOBBY && after.phase != MtRules.Phase.LOBBY && !over(after.phase)
        val asking = began && askRole(d, g, after!!, me)
        if (!changed && !asking) return ignored
        val now = need(after, me)
        val text = if (began && now == null && after!!.phase == MtRules.Phase.ASK && me in after.players) START_TEXT
        else now.takeIf { it != need(before, me) || began }
        return mapOf("kind" to "turn", "peer" to g, "ids" to listOf(game), "text" to text)
    }

    private fun store(d: SQLiteDatabase, g: String, game: String, id: String, seq: Long, from: String, e: MtRules.Ev) {
        d.insertWithOnConflict("mtevents", null, ContentValues().apply {
            put("id", id)
            put("game", game)
            put("gid", g)
            put("seq", seq)
            put("sender", from)
            put("body", wire(e).toString())
            put("ts", System.currentTimeMillis())
        }, SQLiteDatabase.CONFLICT_IGNORE)
    }

    /** في محل لحدث جديد من هالعضو؟ (الطبيعي ما بيقرب من الحد) */
    private fun room(d: SQLiteDatabase, game: String, from: String, host: Boolean): Boolean =
        d.rawQuery("SELECT COUNT(*), SUM(sender = ?) FROM mtevents WHERE game = ?", arrayOf(from, game)).use { c ->
            c.moveToFirst() && c.getInt(0) < MAX_EVENTS && c.getInt(1) < (if (host) MAX_HOST_EVENTS else MAX_PLAYER_EVENTS)
        }

    /** دوري وصل (gr، رسالة ثنائية). ممكن يسبق البداية أو حتى الدعوة: منحفظه، ومنتأكد منه وقت الاستعمال. */
    internal fun onRole(d: SQLiteDatabase, from: String, m: JSONObject): Map<String, Any?> {
        val ignored = mapOf("kind" to "ignored", "peer" to from)
        val g = m.optString("g")
        val game = m.optString("id")
        val c = m.optString("c")
        if (!Groups.isGroup(g) || !Chat.uuidRe.matches(game) || !hashRe.matches(c) || from == Chat.me(d)) return ignored
        if (!Groups.isActive(d, g) || !Groups.isMember(d, g, from)) return ignored
        val role = when (m.optString("r")) {
            "i" -> JSONObject().put("r", "i").also { o ->
                m.optString("h").takeIf { it.isNotBlank() && it.length <= MAX_WORD }?.let { o.put("h", it) }
            }
            "c" -> JSONObject().put("r", "c")
                .put("w", (m.opt("w") as? String)?.takeIf { it.isNotBlank() && it.length <= MAX_WORD } ?: return ignored)
            else -> return ignored
        }
        val known = d.rawQuery("SELECT 1 FROM messages WHERE id = ?", arrayOf(game)).use { it.moveToFirst() }
        if (known) {
            if (card(d, g, game) == null) return ignored // محذوفة، أو رقم رسالة تانية
            val st = state(d, game) ?: return ignored
            if (st.host != from || over(st.phase)) return ignored
        }
        // حد لكل عضو: منشيل الأقدم
        d.execSQL(
            "DELETE FROM mtsecret WHERE gid = ? AND sender = ? AND host IS NULL AND rowid NOT IN " +
                "(SELECT rowid FROM mtsecret WHERE gid = ? AND sender = ? AND host IS NULL ORDER BY rowid DESC LIMIT ${MAX_ROLES - 1})",
            arrayOf<Any>(g, from, g, from),
        )
        // الأول بيضل: ما بيتغيّر الدور بعد ما وصل لنفس البداية
        d.insertWithOnConflict("mtsecret", null, ContentValues().apply {
            put("game", game)
            put("gid", g)
            put("sender", from)
            put("c", c)
            put("role", role.toString())
            put("ts", System.currentTimeMillis())
        }, SQLiteDatabase.CONFLICT_IGNORE)
        if (!refresh(d, g, game)) return ignored
        return mapOf("kind" to "turn", "peer" to g, "ids" to listOf(game), "text" to null)
    }

    /** لاعب ما وصله دوره (grr): منرجّع نبعته، إذا أنا الصاحب وهو بعده عم يلعب. */
    internal fun onRoleRequest(d: SQLiteDatabase, from: String, m: JSONObject): Map<String, Any?> {
        val ignored = mapOf("kind" to "ignored", "peer" to from)
        val g = m.optString("g")
        val game = m.optString("id")
        if (!Groups.isGroup(g) || !Chat.uuidRe.matches(game) || !Groups.isActive(d, g) || !Groups.isMember(d, g, from)) return ignored
        if (card(d, g, game) == null) return ignored
        val st = state(d, game) ?: return ignored
        val i = st.players.indexOf(from)
        if (st.host != Chat.me(d) || i < 0 || i in st.left || st.phase == MtRules.Phase.LOBBY || over(st.phase)) return ignored
        val sec = secret(d, st) ?: return ignored
        if (!every(answered, "$game|$from", ANSWER_EVERY_MS)) return ignored
        sendRole(d, g, game, st.hw, sec, i, from)
        return mapOf("kind" to "retry", "peer" to from)
    }

    // ───────────── جواب السيرفر على أحداثي ─────────────

    /** حدثي أخد رقمه: هلأ صار بمكانه الصح بين أحداث الباقيين. */
    internal fun sent(d: SQLiteDatabase, id: String, seq: Long) {
        // كل شي إلي أخد رقم بمجموعة (رسالة، تعديل، حركة…): لحتى نميّز رقمي من رقم ناقص
        val to = d.rawQuery("SELECT peer FROM outbox WHERE id = ?", arrayOf(id)).use { c -> if (c.moveToFirst()) c.getString(0) else null }
        if (seq > 0 && Groups.isGroup(to)) {
            d.execSQL("INSERT OR IGNORE INTO mtsent (gid, seq) VALUES (?, ?)", arrayOf<Any>(to!!, seq))
            d.execSQL("DELETE FROM mtsent WHERE gid = ? AND seq <= ?", arrayOf<Any>(to, Groups.lastOf(d, to)))
        }
        val (g, game) = mine(d, id) ?: return
        val n = if (seq > 0) seq else Groups.lastOf(d, g)
        d.execSQL("UPDATE mtevents SET seq = ? WHERE id = ?", arrayOf<Any>(n, id))
        refresh(d, g, game)
    }

    /** ما في أمل ينبعت: منشيله (والآلي بيرجع ينجرّب لحاله بـ [tick]). */
    internal fun failed(d: SQLiteDatabase, id: String) {
        val (g, game) = mine(d, id) ?: return
        d.delete("mtevents", "id = ?", arrayOf(id))
        failedAt[game] = System.currentTimeMillis()
        if (id == game) {
            card(d, g, game)?.let { d.execSQL("UPDATE messages SET body = ? WHERE id = ?", arrayOf<Any>(closed(it), game)) }
            drop(d, game)
        } else {
            refresh(d, g, game)
        }
    }

    /** حدث مني لسا بلا رقم: (المجموعة، اللعبة). */
    private fun mine(d: SQLiteDatabase, id: String): Pair<String, String>? =
        d.rawQuery("SELECT gid, game FROM mtevents WHERE id = ? AND seq IS NULL", arrayOf(id)).use { c ->
            if (c.moveToFirst()) c.getString(0) to c.getString(1) else null
        }

    /** كل شي بعتّه أنا بالمجموعة بين رقمين (رسائلي ما بترجعلي، فمش فجوة). */
    internal fun mineBetween(d: SQLiteDatabase, g: String, after: Long, before: Long): Long =
        d.rawQuery(
            "SELECT COUNT(*) FROM mtsent WHERE gid = ? AND seq > ? AND seq < ?",
            arrayOf(g, after.toString(), before.toString()),
        ).use { c -> if (c.moveToFirst()) c.getLong(0) else 0L }

    // ───────────── الآلي عند صاحب الجولة ─────────────

    /**
     * حدا طلع أو انشال من المجموعة: السيرفر خبّر الكل بنفس الرقم، فمنعتبره خروج من كل لعبة
     * بمكانه بالترتيب. الكل بيوصل لنفس النتيجة، حتى لو يلي طلع هو صاحب الجولة (بتنتهي).
     */
    internal fun memberGone(d: SQLiteDatabase, g: String, seq: Long, id: String, who: String, at: Long) {
        // gpending: دعوة لسا مقفولة رقمها رقم اللعبة. لما تنفتح لازم يكون خروجه محسوب
        val games = d.rawQuery(
            "SELECT DISTINCT game FROM mtevents WHERE gid = ? UNION SELECT id FROM (SELECT id FROM gpending WHERE gid = ? ORDER BY seq DESC LIMIT 100)",
            arrayOf(g, g),
        ).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }
        val e = MtRules.Ev(who, "l", at.coerceIn(0, Long.MAX_VALUE / 4))
        for (game in games) {
            store(d, g, game, "$id:$game", seq, who, e)
            refresh(d, g, game)
        }
    }

    /**
     * حظرت حدا: ما عاد شوف حركاته، فما بقدر تابع لعبة هو فيها. إذا أنا الصاحب بشيله،
     * وإلا بطلع أنا ([bail]).
     */
    internal fun blocked(d: SQLiteDatabase, who: String) {
        val me = Chat.me(d)
        val games = d.rawQuery("SELECT DISTINCT game, gid FROM mtevents", arrayOf<String>()).use { c ->
            val out = mutableListOf<Pair<String, String>>()
            while (c.moveToNext()) out.add(c.getString(0) to c.getString(1))
            out
        }
        for ((game, g) in games) {
            if (!Groups.isActive(d, g) || card(d, g, game) == null) continue
            val st = state(d, game) ?: continue
            val i = st.players.indexOf(who)
            if (over(st.phase) || i < 0 || i in st.left) continue
            // لوبي وما انضمّيت: البطاقة بتضل، وإذا جرّبت انضم بيطلع السبب (blocked_member)
            if (st.phase == MtRules.Phase.LOBBY && me !in st.players) continue
            val e = MtRules.Ev(me, "x", System.currentTimeMillis(), x = who)
            if (st.host != me) bail(d, g, game, me in st.players) else if (MtRules.can(st, e)) send(d, g, game, e)
        }
    }

    /** ما بقدر تابع هاللعبة: منقول للباقيين إني طلعت، والبطاقة بتتسكّر عندي مع السبب. */
    private fun bail(d: SQLiteDatabase, g: String, game: String, playing: Boolean) {
        val body = card(d, g, game) ?: return
        drop(d, game)
        d.execSQL("UPDATE messages SET body = ? WHERE id = ?", arrayOf<Any>(JSONObject(closed(body)).put("why", "blocked").toString(), game))
        if (playing) {
            val e = MtRules.Ev(Chat.me(d), "l", System.currentTimeMillis())
            Chat.queue(d, UUID.randomUUID().toString(), g, "g", content(d, game, e))
        }
    }

    /**
     * أي جولة إلي لازمها شي آلي (كشف، الكلمة، بداية انرفضت): منحطه بالدور.
     * بينفحص بعد كل استلام وقبل كل إرسال، ومنبنيه على الأحداث المؤكدة بس، فإذا ضاع
     * أو فشل بيرجع ينعمل. true = في شي جديد لازم ينبعت.
     */
    internal fun tick(d: SQLiteDatabase, g: String? = null, ctx: Context? = null): Boolean {
        val rows = d.rawQuery(
            "SELECT DISTINCT game, gid FROM mtsecret WHERE due = 1 AND host IS NOT NULL" + (if (g != null) " AND gid = ?" else "") + " LIMIT 20",
            if (g != null) arrayOf(g) else arrayOf<String>(),
        ).use { c ->
            val out = mutableListOf<Pair<String, String>>()
            while (c.moveToNext()) out.add(c.getString(0) to c.getString(1))
            out
        }
        var any = false
        for ((game, gid) in rows) {
            d.execSQL("UPDATE mtsecret SET due = 0 WHERE game = ?", arrayOf<Any>(game))
            val r = try {
                auto(ctx, d, gid, game)
            } catch (_: Exception) {
                false // لعبة خربانة ما لازم توقّف الاستلام ولا الإرسال
            }
            when (r) {
                true -> any = true // refresh رجّع due = 1
                null -> d.execSQL("UPDATE mtsecret SET due = 1 WHERE game = ? AND host IS NOT NULL", arrayOf<Any>(game))
                false -> Unit
            }
        }
        return any
    }

    /** true = حطّينا شي بالدور، false = ما في داعي، null = مو هلأ (منرجع منفحص). */
    private fun auto(ctx: Context?, d: SQLiteDatabase, g: String, game: String): Boolean? {
        if (!Groups.isActive(d, g) || card(d, g, game) == null) return false
        val sure = state(d, game, confirmed = true) ?: return false
        val now = state(d, game) ?: return false
        val me = Chat.me(d)
        if (sure.phase == MtRules.Phase.LOBBY && now.phase == MtRules.Phase.LOBBY) return restart(ctx, d, g, now, me)
        if (sure.phase == MtRules.Phase.LOBBY || over(sure.phase) || over(now.phase)) return false
        val sec = secret(d, sure) ?: return false
        if (System.currentTimeMillis() - (failedAt[game] ?: 0L) in 0 until RETRY_MS) return null

        fun go(e: MtRules.Ev, key: String): Boolean {
            // انرفض كذا مرة (ما لازم يصير): ما منضل نبعت للأبد
            val n = tries["$game|$key"] ?: 0
            if (n >= MAX_TRIES || !MtRules.can(now, e)) return false
            if (tries.size > 500) tries.clear()
            tries["$game|$key"] = n + 1
            send(d, g, game, e)
            return true
        }

        val at = System.currentTimeMillis()
        val asking = sure.phase == MtRules.Phase.ASK || sure.phase == MtRules.Phase.VOTE
        // ما ضل ولا متخفّي: ما في لعبة نكمّلها
        if (asking && now.phase == sure.phase && sec.imps.all { it in now.left && it in sure.left }) return go(MtRules.Ev(me, "z", at), "z")
        // في رقم قبل آخر حدث باللعبة وما وصلني (صوت أو خروج عالطريق): ممكن يغيّر النتيجة. منستنّاه
        if (missing(d, g, game)) return null
        val stuck = sure.players.filterIndexed { i, _ -> i !in sure.left && (i !in sure.votes || (i in sure.caught && i !in sure.guesses)) }
        val closing = sure.phase == MtRules.Phase.COUNT || sure.phase == MtRules.Phase.REVEAL
        // سكّرت بلا جواب لاعب، وعندي منه رسالة مقفولة جديدة: ممكن تكون صوته أو تخمينه
        if (closing && stuck.isNotEmpty() && locked(d, g, stuck)) return null
        // الكلمة طلعت مني، وبعدها حدث متأخر رجّع الجولة لورا: ما منكمّل والكلمة معروفة، منهيها
        if (sure.phase != MtRules.Phase.REVEAL && told(d, game, me)) return go(MtRules.Ev(me, "z", at), "z")
        if (sure.phase == MtRules.Phase.COUNT && now.phase == MtRules.Phase.COUNT) {
            val caught = sure.accused.any { it in sec.imps && it !in sure.left }
            return go(MtRules.Ev(me, "o", at, nums = sec.imps, salt = sec.s1, list = if (caught) sec.options else emptyList()), "o")
        }
        if (sure.phase == MtRules.Phase.REVEAL && now.phase == MtRules.Phase.REVEAL) {
            return go(MtRules.Ev(me, "f", at, word = sec.word, salt = sec.s2), "f")
        }
        return false
    }

    /**
     * بدايتي وصلت للسيرفر وما مشيت (لاعب طلع قبلها بلحظة): منبلّش من جديد مع الباقيين، بكلمة
     * وأدوار جديدة (القدام بيعرفوا الكلمة القديمة). الدور القديم ما بينفع: بصمته غير.
     */
    private fun restart(ctx: Context?, d: SQLiteDatabase, g: String, st: MtRules.State, me: String): Boolean? {
        val k = d.rawQuery("SELECT body FROM mtevents WHERE game = ? AND sender = ? AND seq IS NOT NULL ORDER BY seq DESC", arrayOf(st.id, me)).use { c ->
            var n = 0
            while (n == 0 && c.moveToNext()) n = parse(JSONObject(c.getString(0)), me)?.takeIf { it.type == "s" }?.k ?: 0
            n
        }
        if (k == 0) {
            // البداية ما وصلت أصلاً (فشلت): الصاحب بيبلّش بإيده
            d.delete("mtsecret", "game = ? AND host IS NOT NULL", arrayOf(st.id))
            return false
        }
        if (library == null && ctx == null) return null
        d.delete("mtsecret", "game = ? AND host IS NOT NULL", arrayOf(st.id))
        val n = (tries["${st.id}|s"] ?: 0) + 1
        tries["${st.id}|s"] = n
        // ما ضل عدد كافي: بيضل اللوبي مفتوح والصاحب بيقرر
        return n <= MAX_TRIES && begin(ctx, d, g, st, me, 0, k)
    }

    /**
     * ناقصني رقم تحت أعلى حدث باللعبة؟ (بعتت وأخدت رقم قبل ما يوصلني يلي قبلي). رسائلي أنا
     * محسوبة كلها، فالفجوة حقيقية. إذا طوّلت (إطار ضاع) ما منعلّق للأبد.
     */
    private fun missing(d: SQLiteDatabase, g: String, game: String): Boolean {
        val top = d.rawQuery("SELECT MAX(seq) FROM mtevents WHERE game = ?", arrayOf(game)).use { c -> if (c.moveToFirst()) c.getLong(0) else 0L }
        val seen = Groups.lastOf(d, g)
        if (top <= seen + 1 || mineBetween(d, g, seen, top) >= top - seen - 1) return false
        if (heldAt.size > 200) heldAt.clear()
        // كل ما وصل شي منرجع نعدّ: السحب شغّال
        val now = System.currentTimeMillis()
        // والوقت بينحسب بس ونحنا شغّالين: رجعنا من الخلفية = عدّاد جديد، لحتى يلحق السحب
        val since = heldAt["$game|$seen"]?.takeIf { now - it.second in 0..GAP_CHECK_MS }?.first ?: now
        heldAt["$game|$seen"] = since to now
        return now - since in 0 until GAP_WAIT_MS
    }

    /** بعتت الكلمة (f) من قبل؟ */
    private fun told(d: SQLiteDatabase, game: String, me: String): Boolean =
        d.rawQuery("SELECT body FROM mtevents WHERE game = ? AND sender = ?", arrayOf(game, me)).use { c ->
            var yes = false
            while (!yes && c.moveToNext()) yes = JSONObject(c.getString(0)).optString("e") == "f"
            yes
        }

    /** بدت الجولة وأنا فيها، بس انضمام لاعب لسا مقفول عندي: البطاقة بتقول «sync» بدل ما تضل لوبي بلا تفسير. */
    private fun syncing(d: SQLiteDatabase, st: MtRules.State): Boolean {
        val pl = d.rawQuery("SELECT body FROM mtevents WHERE game = ? AND sender = ? AND seq IS NOT NULL ORDER BY seq DESC", arrayOf(st.id, st.host)).use { c ->
            var out: List<String>? = null
            while (out == null && c.moveToNext()) out = parse(JSONObject(c.getString(0)), st.host)?.takeIf { it.type == "s" }?.list
            out
        } ?: return false
        val unseen = pl.filter { it !in st.players }
        if (Chat.me(d) !in pl || unseen.isEmpty()) return false
        return d.rawQuery("SELECT 1 FROM gpending p JOIN mtevents e ON e.gid = p.gid WHERE e.id = ? AND p.sender IN (${unseen.joinToString(",") { "?" }}) LIMIT 1", (listOf(st.id) + unseen).toTypedArray())
            .use { it.moveToFirst() }
    }

    private fun locked(d: SQLiteDatabase, g: String, who: List<String>): Boolean =
        d.rawQuery(
            "SELECT 1 FROM gpending WHERE gid = ? AND at > ? AND sender IN (${who.joinToString(",") { "?" }}) LIMIT 1",
            (listOf(g, (System.currentTimeMillis() - LOCKED_WAIT_MS).toString()) + who).toTypedArray(),
        ).use { it.moveToFirst() }

    // ───────────── الحذف والتنظيف ─────────────

    /** اللعبة انحذفت (عندي أو عند الجميع): أحداثها وأسرارها، ويلي ناطر ينبعت منها. */
    internal fun drop(d: SQLiteDatabase, game: String) {
        if (!Chat.uuidRe.matches(game)) return
        d.execSQL("DELETE FROM outbox WHERE id IN (SELECT id FROM mtevents WHERE game = ? AND seq IS NULL AND id != game)", arrayOf<Any>(game))
        d.execSQL("DELETE FROM outbox WHERE kind IN ('gr', 'grr') AND content LIKE ?", arrayOf<Any>("%\"id\":\"$game\"%"))
        d.delete("mtevents", "game = ?", arrayOf(game))
        d.delete("mtsecret", "game = ?", arrayOf(game))
    }

    /**
     * حذفت البطاقة من عندي والجولة شغّالة: ما بقدر كمّل، فمنقول للباقيين إني طلعت
     * (أو منهي الجولة إذا أنا صاحبها) بدل ما يضلوا ناطريني.
     */
    internal fun forget(d: SQLiteDatabase, g: String, game: String) {
        if (card(d, g, game) == null) return
        val st = if (Groups.isActive(d, g)) state(d, game, confirmed = true) else null
        val me = Chat.me(d)
        drop(d, game)
        if (st == null) return
        val e = MtRules.Ev(me, if (st.host == me) "z" else "l", System.currentTimeMillis())
        if (MtRules.can(st, e)) Chat.queue(d, UUID.randomUUID().toString(), g, "g", content(d, game, e))
    }

    /** طلعت من المجموعة: الجولات المفتوحة بتتسكّر عندي. */
    internal fun left(d: SQLiteDatabase, g: String) {
        for ((id, body) in cards(d, "peer = ?", arrayOf(g))) {
            if (!isOver(body)) d.execSQL("UPDATE messages SET body = ? WHERE id = ?", arrayOf<Any>(closed(body), id))
        }
        d.delete("mtevents", "gid = ?", arrayOf(g))
        d.delete("mtsecret", "gid = ?", arrayOf(g))
        d.delete("mtsent", "gid = ?", arrayOf(g))
    }

    internal fun deleteGroup(d: SQLiteDatabase, g: String) {
        d.delete("mtevents", "gid = ?", arrayOf(g))
        d.delete("mtsecret", "gid = ?", arrayOf(g))
        d.delete("mtsent", "gid = ?", arrayOf(g))
        d.delete("meta", "k = ?", arrayOf("mtw:$g"))
    }

    private fun cards(d: SQLiteDatabase, where: String, args: Array<String>): List<Pair<String, String>> =
        d.rawQuery("SELECT id, body FROM messages WHERE fx = ${Chat.FX_MT} AND deleted = 0 AND $where", args).use { c ->
            val out = mutableListOf<Pair<String, String>>()
            while (c.moveToNext()) out.add(c.getString(0) to c.getString(1))
            out
        }

    /** ألعاب ما تحرّكت من أسبوع: البطاقة بتكفي (وإذا ما خلصت، بتتسكّر). */
    private fun purge(d: SQLiteDatabase) {
        val old = System.currentTimeMillis() - KEEP_MS
        // rawQuery بيبعت نصوص، وMAX(ts) مش عمود: بلا CAST المقارنة بتصير رقم مع نص (دايماً صح)
        val games = d.rawQuery("SELECT game FROM mtevents GROUP BY game HAVING MAX(ts) < CAST(? AS INTEGER) LIMIT 100", arrayOf(old.toString())).use { c ->
            val out = mutableListOf<String>()
            while (c.moveToNext()) out.add(c.getString(0))
            out
        }
        for (game in games) {
            for ((id, body) in cards(d, "id = ?", arrayOf(game))) {
                if (!isOver(body)) d.execSQL("UPDATE messages SET body = ? WHERE id = ?", arrayOf<Any>(closed(body), id))
            }
            drop(d, game)
        }
        d.execSQL("DELETE FROM mtsecret WHERE ts < ? AND game NOT IN (SELECT game FROM mtevents)", arrayOf<Any>(old))
    }

    // ───────────── الكلمات ─────────────

    private class Pick(val cat: String, val word: String, val hint: String, val group: List<String>, val all: List<String>)

    /** الفئة ← مجموعاتها (التلميح، الكلمات). */
    @Volatile
    private var library: Map<String, List<Pair<String, List<String>>>>? = null

    private fun words(ctx: Context): Map<String, List<Pair<String, List<String>>>> {
        library?.let { return it }
        val o = JSONObject(ctx.assets.open("mutakhaffi.json").use { String(it.readBytes(), Charsets.UTF_8) })
        val out = LinkedHashMap<String, List<Pair<String, List<String>>>>()
        val cats = o.getJSONArray("cats")
        for (i in 0 until cats.length()) {
            val c = cats.getJSONObject(i)
            val gs = c.getJSONArray("groups")
            out[c.getString("key")] = (0 until gs.length()).map { j ->
                val x = gs.getJSONObject(j)
                val w = x.getJSONArray("words")
                x.getString("hint") to (0 until w.length()).map { w.getString(it) }
            }
        }
        library = out
        return out
    }

    private fun usedWords(d: SQLiteDatabase, g: String): List<String> =
        Chat.metaText(d, "mtw:$g")?.split('\n')?.filter { it.isNotEmpty() } ?: emptyList()

    private fun useWord(d: SQLiteDatabase, g: String, word: String) {
        val list = (usedWords(d, g).filter { it != word } + word.replace('\n', ' ')).takeLast(USED_WORDS)
        d.execSQL("INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)", arrayOf<Any>("mtw:$g", list.joinToString("\n").toByteArray(Charsets.UTF_8)))
    }

    private fun pickWord(ctx: Context?, d: SQLiteDatabase, g: String, cats: List<String>): Pick? {
        val known = library ?: words(ctx ?: return null)
        val keys = cats.filter { it in known }
        if (keys.isEmpty()) return null
        val key = keys[random.nextInt(keys.size)]
        val groups = known.getValue(key)
        val all = groups.flatMap { it.second }
        val used = usedWords(d, g).toSet()
        val fresh = all.filter { it !in used }.ifEmpty { all }
        if (fresh.isEmpty()) return null
        val word = fresh[random.nextInt(fresh.size)]
        val (hint, group) = groups.first { word in it.second }
        return Pick(key, word, hint, group, all)
    }

    // ───────────── النسخة الاحتياطية ─────────────

    /** للحفظ: لعبة ما خلصت بتنحفظ «منتهية» بلا دور ولا كلمة. */
    internal fun export(body: String): String {
        val done = try {
            JSONObject(body).optString("ph") == "done"
        } catch (_: Exception) {
            false
        }
        return if (done) body else closed(body)
    }

    /**
     * للاستعادة: منبني البطاقة من جديد حقل حقل (الملف ممكن يكون ملعوب فيه). مش لعبة خلصت
     * صح = بطاقة منتهية. [who]: حسابي القديم ← الجديد.
     */
    internal fun clean(body: String, me: String, who: (String) -> String): String = try {
        rebuild(JSONObject(body), me, who).toString()
    } catch (_: Exception) {
        EMPTY
    }

    private fun rebuild(o: JSONObject, me: String, who: (String) -> String): JSONObject {
        require(o.optString("g") == MtRules.NAME)
        val nul = JSONObject.NULL
        fun id(s: String) = if (Chat.uuidRe.matches(s)) who(s) else ""
        val src = o.optJSONArray("pl") ?: JSONArray()
        val pl = (0 until minOf(src.length(), MtRules.MAX)).mapNotNull { src.optJSONObject(it) }
        val ids = pl.map { id(it.optString("id")) }
        val sound = src.length() == ids.size && ids.none { it.isEmpty() } && ids.toSet().size == ids.size
        val n = if (sound) ids.size else 0
        val mine = if (sound) ids.indexOf(me) else -1
        fun idx(k: String, max: Int) = ints(o.optJSONArray(k), max, n)?.takeIf { it.toSet().size == it.size }
        fun word(v: Any?) = (v as? String)?.takeIf { it.isNotBlank() && it.length <= MAX_WORD }
        val base = JSONObject()
            .put("g", MtRules.NAME)
            .put("ph", "closed")
            .put("host", id(o.optString("host")))
            .put("me", mine)
            .put("cats", JSONArray((texts(o.optJSONArray("cats"), 16, 24) ?: emptyList()).filter { keyRe.matches(it) }))
            .put("cat", o.optString("cat").takeIf { keyRe.matches(it) && it != "null" } ?: nul)
            .put("laps", o.optInt("laps", 2).coerceIn(1, 3))
            .put("hint", o.optBoolean("hint"))
            .put("k", o.optInt("k", 1).coerceIn(1, MtRules.MAX_IMPS))
            .put("max", maxOf(MtRules.maxImps(n), 1))
            .put("pl", JSONArray().also { a ->
                if (sound) pl.forEachIndexed { i, p ->
                    a.put(JSONObject().put("id", ids[i]).put("pts", p.optInt("pts").coerceIn(0, 9999)).put("left", p.optBoolean("left")).put("me", i == mine))
                }
            })
            .put("last", o.optLong("last").coerceIn(0, System.currentTimeMillis()))
            .put("idle", MtRules.IDLE_MS)
        val shut = closed(base.toString())
        if (o.optString("ph") != "done" || n < MtRules.MIN) return JSONObject(shut)

        // خلصت: كل قسم لازم يكون مفهوم، وإلا منعتبرها منتهية بس
        val k = base.getInt("k")
        val imps = idx("imps", MtRules.MAX_IMPS)?.takeIf { it.size == k }
        val accused = idx("accused", MtRules.MAX)
        val caught = idx("caught", MtRules.MAX_IMPS)
        val gain = ints(o.optJSONArray("gain"), MtRules.MAX, 100)?.takeIf { it.size == n }
        val word = word(o.opt("word"))
        val win = o.optString("win").takeIf { it == "c" || it == "i" }
        val op = (o.optJSONArray("op") ?: JSONArray()).let { texts(it, MtRules.OPTIONS, MAX_WORD) }
        val turns = JSONArray()
        val ts = o.optJSONArray("turns") ?: JSONArray()
        var ok = ts.length() <= MtRules.MAX * 3
        for (i in 0 until minOf(ts.length(), MtRules.MAX * 3)) {
            val t = ts.optJSONObject(i)
            val f = num(t?.opt("f")) ?: -1
            val to = num(t?.opt("t")) ?: -1
            if (t == null || f !in 0 until n || to !in 0 until n || f == to) {
                ok = false
                break
            }
            fun text(v: Any?): Any = (v as? String)?.take(MtRules.MAX_TEXT)?.takeIf { it.isNotBlank() } ?: nul
            turns.put(JSONObject().put("f", f).put("t", to).put("q", text(t.opt("q"))).put("a", text(t.opt("a"))).put("s", t.optInt("s").coerceIn(0, 2)))
        }
        val votes = JSONArray()
        val vs = o.optJSONArray("votes") ?: JSONArray()
        val voted = LinkedHashMap<Int, List<Int>>()
        for (i in 0 until minOf(vs.length(), n)) {
            val v = vs.optJSONArray(i) ?: continue
            val p = num(v.opt(0))?.takeIf { it in 0 until n } ?: continue
            val to = ints(v.optJSONArray(1), MtRules.MAX_IMPS, n) ?: continue
            if (p !in voted) votes.put(JSONArray().put(p).put(JSONArray(to)))
            voted.getOrPut(p) { to }
        }
        if (!ok || imps == null || accused == null || caught == null || gain == null || word == null || win == null || op == null) return JSONObject(shut)
        val guess = LinkedHashMap<Int, Int>()
        for ((p, w) in pairs(o.optJSONArray("guess"), MtRules.MAX_IMPS) ?: emptyList()) if (p < n && w < op.size) guess[p] = w
        val role = o.optString("role").takeIf { it == "i" || it == "c" }
        return base.put("ph", "done")
            .put("role", role ?: nul)
            .put("word", word)
            .put("tip", word(o.opt("tip")) ?: nul)
            .put("turns", turns)
            .put("turn", -1)
            .put("voted", JSONArray(voted.keys.sorted()))
            .put("myVote", JSONArray(voted[mine] ?: emptyList<Int>()))
            .put("votes", votes)
            .put("imps", JSONArray(imps))
            .put("accused", JSONArray(accused))
            .put("caught", JSONArray(caught))
            .put("op", JSONArray(op))
            .put("guessed", JSONArray(guess.keys.sorted()))
            .put("myGuess", guess[mine] ?: -1)
            .put("guess", JSONArray().also { a -> for ((p, w) in guess) a.put(JSONArray().put(p).put(w)) })
            .put("gain", JSONArray(gain))
            .put("win", win)
    }
}
