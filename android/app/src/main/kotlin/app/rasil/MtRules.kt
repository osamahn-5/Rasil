package app.rasil

import java.security.MessageDigest
import java.util.Collections
import java.util.Random

/**
 * قوانين «متخفّي» (٧.٢ب)، بلا أندرويد ولا تخزين، فبتنفحص بـ MtRulesTest.
 * العقد: docs/games/MUTAKHAFFI.md. كل موبايل بيعيد اللعبة من أحداثها لحاله، وكل حدث
 * جاي من موبايل غيرنا = مشبوه: يا بينطبق كامل يا بينتجاهل كامل، وما في شي بيرمي خطأ.
 */
object MtRules {
    const val NAME = "mt"
    const val MIN = 3
    const val MAX = 16
    const val MAX_IMPS = 4
    const val IDLE_MS = 180_000L
    const val MAX_TEXT = 300
    const val OPTIONS = 10

    /** أكبر قفزة لـ [State.last] من حدث واحد: ساعة مزوّرة بالمستقبل ما بتقفل زر الإنهاء للأبد. */
    const val MAX_JUMP_MS = 600_000L

    private const val MAX_LAPS = 3
    private const val SAME_GROUP = 6
    private const val MAX_CATS = 32
    private const val MAX_SCORES = 64
    private const val MAX_POINTS = 9999
    private const val MAX_ID = 128
    private const val MAX_WORD = 60
    private const val MAX_TS = Long.MAX_VALUE / 4

    enum class Phase { LOBBY, ASK, VOTE, COUNT, GUESS, REVEAL, DONE, CLOSED }

    /** حدث بعد فك التشفير. الحقول يلي مش موجودة = القيمة الافتراضية. */
    data class Ev(
        val from: String,
        val type: String,
        val ts: Long,
        val i: Int = -1, // الدور، أو w بـ g
        val x: String = "", // النص، أو p بـ x
        val list: List<String> = emptyList(), // cats بـ new، pl بـ s، op بـ o
        val nums: List<Int> = emptyList(), // to بـ v، im بـ o
        val pairs: List<Pair<Int, Int>> = emptyList(),
        val k: Int = 0,
        val laps: Int = 0,
        val hint: Boolean = false,
        val cat: String = "",
        val hi: String = "",
        val hw: String = "",
        val salt: String = "", // s1 أو s2
        val word: String = "",
        val scores: Map<String, Int> = emptyMap(),
    )

    /** [state]: 0 ناطر، 1 خلص، 2 انتخطّى. */
    data class Turn(val from: Int, val to: Int, val q: String?, val a: String?, val state: Int)

    data class State(
        val id: String,
        val host: String,
        val phase: Phase,
        val cats: List<String>,
        val laps: Int,
        val hint: Boolean,
        val scores: Map<String, Int>,
        val players: List<String>, // باللوبي: المنضمّين (والصاحب أولهن)
        val left: Set<Int> = emptySet(),
        val k: Int = 0,
        val cat: String = "",
        val turns: List<Turn> = emptyList(),
        val turn: Int = -1, // -1 = ما في دور
        val votes: Map<Int, List<Int>> = emptyMap(), // سرّية لحد `o`: الواجهة ما بتشوفها قبل
        val imps: List<Int> = emptyList(), // من `o`
        val accused: List<Int> = emptyList(), // جاهزة من أول COUNT (الصاحب بيحتاجها لـ `o`)
        val caught: List<Int> = emptyList(), // من `o`، ومعهن يلي طلع بعد التصويت
        val options: List<String> = emptyList(),
        val guesses: Map<Int, Int> = emptyMap(),
        val word: String? = null,
        val gains: List<Int> = emptyList(),
        val civWin: Boolean? = null,
        val last: Long = 0,
        val hi: String = "",
        val hw: String = "",
        val quit: Set<Int> = emptySet(), // طلعوا قبل ما يتسكّر التصويت: برّا الحساب كله
    )

    /** بيعيد اللعبة من الأول. قبل أول `new` صحيح ما في لعبة (null). */
    fun reduce(id: String, events: List<Ev>): State? {
        var s: State? = null
        for (e in events) s = if (s == null) open(id, e) else step(s, e) ?: s
        return s
    }

    /** نفس الفحص بالظبط قبل ما نبعت. */
    fun can(s: State, e: Ev): Boolean = step(s, e) != null

    fun maxImps(n: Int): Int = (n / 3).coerceIn(0, MAX_IMPS)

    // ---------- الأحداث ----------

    private fun open(id: String, e: Ev): State? {
        if (e.type != "new" || !okId(e.from) || e.laps !in 1..MAX_LAPS) return null
        if (e.list.size !in 1..MAX_CATS || !e.list.all { okId(it) } || !distinct(e.list)) return null
        // نقاط خربانة بتنشال لحالها، ما بتوقّف اللعبة
        val pts = e.scores.filter { (who, p) -> okId(who) && p in 0..MAX_POINTS }
        return State(
            id, e.from, Phase.LOBBY, e.list.toList(), e.laps, e.hint,
            if (pts.size > MAX_SCORES) emptyMap() else pts, listOf(e.from), last = cleanTs(e.ts),
        )
    }

    /** null = حدث غلط (مرسل، مرحلة، أو قيمة) وما بيصير شي. */
    private fun step(s: State, e: Ev): State? {
        if (s.phase == Phase.DONE || s.phase == Phase.CLOSED) return null
        val next = when (e.type) {
            "j" -> join(s, e)
            "l" -> drop(s, s.players.indexOf(e.from))
            "x" -> if (e.from == s.host && e.x != s.host) drop(s, s.players.indexOf(e.x)) else null
            "z" -> end(s, e)
            "s" -> start(s, e)
            "q", "a", "d" -> talk(s, e)
            "vo" -> if (s.phase == Phase.ASK && e.from == s.host) toNext(skip(s) { true }) else null
            "v" -> vote(s, e)
            "vc" -> if (s.phase == Phase.VOTE && e.from == s.host && s.votes.size * 2 >= present(s)) count(s) else null
            "o" -> unmask(s, e)
            "g" -> guess(s, e)
            "gc" -> if (s.phase == Phase.GUESS && e.from == s.host) s.copy(phase = Phase.REVEAL) else null
            "f" -> finish(s, e)
            else -> null
        } ?: return null
        // `last` ما بترجع لورا، وما بتقفز أكتر من MAX_JUMP_MS بالحدث
        return next.copy(last = maxOf(s.last, minOf(cleanTs(e.ts), s.last + MAX_JUMP_MS)))
    }

    private fun join(s: State, e: Ev): State? =
        if (s.phase != Phase.LOBBY || !okId(e.from) || e.from in s.players || s.players.size >= MAX) null
        else s.copy(players = s.players + e.from)

    private fun start(s: State, e: Ev): State? {
        val n = e.list.size
        if (s.phase != Phase.LOBBY || e.from != s.host || n !in MIN..MAX) return null
        // بـ players اللوبي بس المنضمّين هلأ. يلي انضم والصاحب ما شافه بيضل برّا.
        if (!distinct(e.list) || s.host !in e.list || !s.players.containsAll(e.list)) return null
        if (e.k !in 1..maxImps(n) || e.cat !in s.cats || !okHash(e.hi) || !okHash(e.hw)) return null
        if (e.pairs.size != n * s.laps || !e.pairs.chunked(n).all { fairLap(it, n) }) return null
        return s.copy(
            phase = Phase.ASK, players = e.list.toList(), k = e.k, cat = e.cat, hi = e.hi, hw = e.hw,
            turns = e.pairs.map { (f, t) -> Turn(f, t, null, null, 0) }, turn = 0,
        )
    }

    private fun fairLap(lap: List<Pair<Int, Int>>, n: Int): Boolean =
        lap.all { (f, t) -> f in 0 until n && t in 0 until n && f != t } &&
            lap.map { it.first }.toSet().size == n && lap.map { it.second }.toSet().size == n

    /** سؤال وجواب و«سُئل بالصوت»: الدور الحالي بس. */
    private fun talk(s: State, e: Ev): State? {
        if (s.phase != Phase.ASK || e.i != s.turn) return null
        val t = s.turns.getOrNull(s.turn) ?: return null
        val asker = e.from == s.players[t.from]
        val target = e.from == s.players[t.to]
        val done = when (e.type) {
            "q" -> if (asker && t.q == null && okText(e.x)) t.copy(q = e.x) else null
            "a" -> if (target && okText(e.x)) t.copy(a = e.x, state = 1) else null
            else -> if (asker || target) t.copy(state = 1) else if (e.from == s.host) t.copy(state = 2) else null
        } ?: return null
        return toNext(s.copy(turns = s.turns.toMutableList().also { it[s.turn] = done }))
    }

    private fun skip(s: State, which: (Turn) -> Boolean): State =
        s.copy(turns = s.turns.map { if (it.state == 0 && which(it)) it.copy(state = 2) else it })

    /** أول دور ناطر، وإذا خلصوا: التصويت. */
    private fun toNext(s: State): State {
        val i = s.turns.indexOfFirst { it.state == 0 }
        return if (i >= 0) s.copy(turn = i) else s.copy(turn = -1, phase = Phase.VOTE)
    }

    private fun vote(s: State, e: Ev): State? {
        val me = playing(s, e.from)
        if (s.phase != Phase.VOTE || me < 0 || me in s.votes) return null
        if (e.nums.size != minOf(s.k, present(s) - 1) || e.nums.toSet().size != e.nums.size) return null
        if (!e.nums.all { it in s.players.indices && it != me && it !in s.left }) return null
        return countIfAll(s.copy(votes = s.votes + (me to e.nums.toList())))
    }

    private fun countIfAll(s: State): State = if (s.votes.size >= present(s)) count(s) else s

    /** سكّر التصويت: من هون الأصوات والمتّهمين ثابتين، مين ما طلع. */
    private fun count(s: State): State = s.copy(phase = Phase.COUNT, accused = accused(s))

    /** أعلى k. يلي طلع قبل التسكير ما بياخد مكان متّهم، والتعادل على آخر مكان نجاة. */
    private fun accused(s: State): List<Int> {
        val got = s.votes.values.flatten().filter { it !in s.quit }.groupingBy { it }.eachCount()
        val sorted = got.values.sortedDescending()
        val next = sorted.getOrElse(s.k) { 0 } // أول واحد برّا: لازم يكون عندك أكتر منه
        return got.filterValues { it > next }.keys.sorted()
    }

    private fun unmask(s: State, e: Ev): State? {
        if (s.phase != Phase.COUNT || e.from != s.host || e.nums.size != s.k || !okSalt(e.salt)) return null
        if (!e.nums.all { it in s.players.indices } || e.nums.toSet().size != s.k) return null
        if (commitImps(s.id, e.salt, e.nums) != s.hi) return null
        val imps = e.nums.sorted()
        val caught = s.accused.filter { it in imps }
        val canGuess = caught.any { it !in s.left }
        // لازم ١٠ إذا في مين يخمّن، وممنوعة إذا ما انكشف حدا. وإذا المكشوف طلع والرسالة
        // عالطريق مننقبلها بالحالتين، أحسن ما تعلق اللعبة.
        val okOp = if (e.list.isEmpty()) !canGuess else caught.isNotEmpty() && okOptions(e.list)
        if (!okOp) return null
        val open = s.copy(imps = imps, caught = caught, options = e.list.toList())
        // كل المتخفّين طلعوا قبل التسكير: ما في لعبة نحسبها
        if (s.quit.containsAll(imps)) return open.copy(phase = Phase.CLOSED)
        return open.copy(phase = if (canGuess) Phase.GUESS else Phase.REVEAL)
    }

    private fun guess(s: State, e: Ev): State? {
        val me = playing(s, e.from)
        if (s.phase != Phase.GUESS || me !in s.caught || me in s.guesses || e.i !in s.options.indices) return null
        return revealIfAll(s.copy(guesses = s.guesses + (me to e.i)))
    }

    private fun revealIfAll(s: State): State =
        if (s.caught.all { it in s.left || it in s.guesses }) s.copy(phase = Phase.REVEAL) else s

    private fun finish(s: State, e: Ev): State? {
        if (s.phase != Phase.REVEAL || e.from != s.host || !okWord(e.word) || !okSalt(e.salt)) return null
        if (s.options.isNotEmpty() && e.word !in s.options) return null
        if (commitWord(s.id, e.salt, e.word) != s.hw) return null
        fun knew(p: Int) = s.guesses[p]?.let { s.options[it] == e.word } ?: false
        // متخفّي هرب قبل التسكير = خسران، وما بيربّح رفقاته
        val civWin = s.imps.all { it in s.quit || (it in s.caught && !knew(it)) }
        val gains = s.players.indices.map { p ->
            when {
                p in s.quit -> 0
                p !in s.imps -> s.votes[p].orEmpty().count { it in s.imps } + if (civWin) 1 else 0
                p !in s.caught -> 3
                knew(p) -> 2
                else -> 0
            }
        }
        return s.copy(phase = Phase.DONE, word = e.word, gains = gains, civWin = civWin)
    }

    /**
     * لاعب طلع أو انشال. قبل تسكير التصويت: صوته بينلغى وما إله نقاط. بعده: الأصوات
     * انحسبت خلص، فمنكمّل بلاه مهما ضل (المكشوف يلي ما خمّن = غلط) والنتيجة ما بتتغيّر.
     */
    private fun drop(s: State, p: Int): State? {
        if (p < 0 || p in s.left) return null
        if (s.players[p] == s.host) return close(s)
        if (s.phase == Phase.LOBBY) return s.copy(players = s.players - s.players[p])
        val out = s.copy(left = s.left + p)
        return when (s.phase) {
            Phase.ASK, Phase.VOTE -> {
                val early = out.copy(quit = out.left, votes = out.votes - p)
                when {
                    present(early) < MIN -> close(early)
                    s.phase == Phase.ASK -> toNext(skip(early) { it.from == p || it.to == p })
                    else -> countIfAll(early)
                }
            }
            Phase.GUESS -> revealIfAll(out)
            else -> out
        }
    }

    private fun end(s: State, e: Ev): State? {
        val idle = playing(s, e.from) >= 0 && cleanTs(e.ts) - s.last >= IDLE_MS
        return if (e.from == s.host || idle) close(s) else null
    }

    private fun close(s: State): State = s.copy(phase = Phase.CLOSED, turn = -1)

    private fun present(s: State): Int = s.players.size - s.left.size

    /** رقمه إذا بعده عم يلعب، وإلا -1. */
    private fun playing(s: State, who: String): Int = s.players.indexOf(who).let { if (it in s.left) -1 else it }

    // ---------- فحص القيم ----------

    private fun cleanTs(ts: Long): Long = ts.coerceIn(0, MAX_TS)
    private fun distinct(l: List<String>): Boolean = l.toSet().size == l.size
    private fun okId(x: String): Boolean = x.length <= MAX_ID && x.isNotBlank()
    private fun okText(x: String): Boolean = x.length <= MAX_TEXT && x.isNotBlank()
    private fun hex(x: String, n: Int): Boolean = x.length == n && x.all { it in '0'..'9' || it in 'a'..'f' }
    private fun okHash(x: String): Boolean = hex(x, 64)
    private fun okSalt(x: String): Boolean = hex(x, 32)

    /** نص UTF-16 مكسور بيصير «?» بالبصمة، يعني كلمتين ببصمة وحدة: مرفوض. */
    private fun okWord(x: String): Boolean =
        x.length <= MAX_WORD && x.isNotBlank() && String(x.toByteArray(Charsets.UTF_8), Charsets.UTF_8) == x

    private fun okOptions(l: List<String>): Boolean =
        l.size == OPTIONS && l.all { okWord(it) } && distinct(l.map { it.trim() })

    // ---------- تجهيز الجولة (عند الصاحب بس) ----------

    /**
     * ترتيب الأسئلة: بكل لفّة كل واحد بيسأل مرة وبينسأل مرة. إذا متخفّي بأول سؤال
     * منعيد الخلط مرة وحدة باحتمال النص.
     */
    fun order(n: Int, laps: Int, imps: Set<Int>, r: Random): List<Pair<Int, Int>> {
        if (n < 2 || laps < 1) return emptyList()
        val first = arrange(n, laps, r)
        val exposed = first[0].first in imps || first[0].second in imps
        return if (exposed && r.nextBoolean()) arrange(n, laps, r) else first
    }

    private fun arrange(n: Int, laps: Int, r: Random): List<Pair<Int, Int>> {
        val out = ArrayList<Pair<Int, Int>>(n * laps)
        val used = HashSet<Pair<Int, Int>>()
        repeat(laps) {
            // كل الزوجيات خلصت (٣ لاعبين بتالت لفّة): منبلّش من جديد
            if (used.size >= n * (n - 1)) used.clear()
            val to = targets(n, used, r)
            val lap = (0 until n).map { it to to[it] }
            used += lap
            out += spread(lap, out.lastOrNull(), r)
        }
        return out
    }

    /** مين بيسأل مين: خلط عشوائي لحد ما يزبط، وإذا طوّل منبنيها بناء (دايماً في حل). */
    private fun targets(n: Int, used: Set<Pair<Int, Int>>, r: Random): List<Int> {
        fun ok(f: Int, t: Int) = f != t && (f to t) !in used
        val p = (0 until n).toMutableList()
        repeat(200) {
            Collections.shuffle(p, r)
            if (p.indices.all { ok(it, p[it]) }) return p
        }
        val asker = IntArray(n) { -1 } // مين بيسأل هالشخص
        fun place(f: Int, seen: BooleanArray): Boolean {
            for (t in p) {
                if (!ok(f, t) || seen[t]) continue
                seen[t] = true
                if (asker[t] < 0 || place(asker[t], seen)) {
                    asker[t] = f
                    return true
                }
            }
            return false
        }
        for (f in 0 until n) place(f, BooleanArray(n))
        return (0 until n).map { asker.indexOf(it) }
    }

    /** ترتيب اللفّة: أقل إزعاج من كم خلطة (رد السؤال فوراً، أو نفس الشخص مرتين ورا بعض). */
    private fun spread(lap: List<Pair<Int, Int>>, before: Pair<Int, Int>?, r: Random): List<Pair<Int, Int>> {
        var best = lap
        var low = Int.MAX_VALUE
        repeat(200) {
            val mix = lap.toMutableList().also { Collections.shuffle(it, r) }
            var bad = if (before == null) 0 else clash(before, mix[0])
            for (i in 1 until mix.size) bad += clash(mix[i - 1], mix[i])
            if (bad < low) {
                low = bad
                best = mix
            }
            if (low == 0) return best
        }
        return best
    }

    private fun clash(a: Pair<Int, Int>, b: Pair<Int, Int>): Int = when {
        a == b -> 16
        a.first == b.second && a.second == b.first -> 8
        a.second == b.second -> 4
        a.first == b.first -> 1
        else -> 0
    }

    fun pickImps(n: Int, k: Int, r: Random): List<Int> =
        (0 until n).toMutableList().also { Collections.shuffle(it, r) }.take(k.coerceAtLeast(0)).sorted()

    /** خيارات آخر فرصة: ٦ عالأكتر من نفس المجموعة (مع الكلمة) والباقي من الفئة. */
    fun options(word: String, group: List<String>, category: List<String>, r: Random): List<String> {
        fun mix(l: List<String>) = l.filter { okWord(it) }.toMutableList().also { Collections.shuffle(it, r) }
        val near = mix(group)
        val nearSet = near.map { it.trim() }.toSet()
        val far = mix(category).filter { it.trim() !in nearSet }
        // الفئة قصيرة: منكمّل من المجموعة نفسها ولو زادوا عن ٦
        val kin = near.filter { it.trim() != word.trim() }.distinctBy { it.trim() }
        val all = listOf(word) + kin.take(SAME_GROUP - 1) + far + kin.drop(SAME_GROUP - 1)
        return all.distinctBy { it.trim() }.take(OPTIONS).toMutableList().also { Collections.shuffle(it, r) }
    }

    // ---------- البصمات ----------

    fun commitImps(id: String, s1: String, imps: List<Int>): String =
        sha("i|" + s1 + "|" + id + "|" + imps.sorted().joinToString(","))

    fun commitWord(id: String, s2: String, word: String): String = sha("w|$s2|$id|$word")

    private fun sha(x: String): String =
        MessageDigest.getInstance("SHA-256").digest(x.toByteArray(Charsets.UTF_8))
            .joinToString("") { b -> (b.toInt() and 0xff).toString(16).padStart(2, '0') }
}
