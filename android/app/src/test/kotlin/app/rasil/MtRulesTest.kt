package app.rasil

import app.rasil.MtRules.Ev
import app.rasil.MtRules.Phase
import app.rasil.MtRules.State
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random

class MtRulesTest {
    private val id = "game-1"
    private val s1 = "0123456789abcdef0123456789abcdef"
    private val s2 = "fedcba9876543210fedcba9876543210"
    private val word = "تفاح"
    private val ops = listOf("موز", "برتقال", word, "خوخ", "كرز", "تين", "رز", "خبز", "لبن", "عسل")

    /** لعبة ماشية: كل حدث بيمرق من can و reduce سوا، ولازم يتفقوا. */
    private inner class Game(val n: Int, val imps: List<Int>, laps: Int = 2) {
        val all = ArrayList<Ev>()
        var now = 1000L
        val pairs = MtRules.order(n, laps, imps.toSet(), Random(n * 31L + laps))
        val s: State get() = MtRules.reduce(id, all)!!

        init {
            all += Ev("p0", "new", now, list = listOf("food", "animal"), laps = laps, hint = true)
            for (i in 1 until n) yes(Ev("p$i", "j", 0))
        }

        fun begin(): Game {
            yes(startEv())
            return this
        }

        fun startEv() = Ev(
            "p0", "s", 0, list = (0 until n).map { "p$it" }, pairs = pairs, k = imps.size, cat = "food",
            hi = MtRules.commitImps(id, s1, imps), hw = MtRules.commitWord(id, s2, word),
        )

        fun yes(e: Ev) = send(e, true)
        fun no(e: Ev) = send(e, false)

        private fun send(e: Ev, ok: Boolean) {
            now += 1000
            val ev = if (e.ts == 0L) e.copy(ts = now) else e
            val before = s
            assertEquals(ok, MtRules.can(before, ev))
            all += ev
            if (!ok) assertEquals(before, s)
        }

        fun talk() {
            while (s.phase == Phase.ASK) {
                val t = s.turns[s.turn]
                yes(Ev("p${t.from}", "q", 0, i = s.turn, x = "شو لونه؟"))
                yes(Ev("p${t.to}", "a", 0, i = s.turn, x = "أحمر"))
            }
        }

        fun toVote(): Game {
            begin()
            yes(Ev("p0", "vo", 0))
            return this
        }

        fun vote(p: Int, vararg to: Int) = yes(Ev("p$p", "v", 0, nums = to.toList()))
        fun open(op: List<String> = emptyList()) = Ev("p0", "o", 0, nums = imps, salt = s1, list = op)
        fun end(w: String = word) = Ev("p0", "f", 0, word = w, salt = s2)
        fun leave(p: Int) = yes(Ev("p$p", "l", 0))
        fun phase(p: Phase) = assertEquals(p, s.phase)
    }

    // ---------- ألعاب كاملة ----------

    @Test
    fun fullGameOfThreeRightGuess() {
        val g = Game(3, listOf(1)).begin()
        g.phase(Phase.ASK)
        g.talk()
        g.phase(Phase.VOTE)
        assertEquals(-1, g.s.turn)
        g.vote(0, 1)
        g.vote(1, 2)
        g.vote(2, 1)
        g.phase(Phase.COUNT)
        assertEquals(listOf(1), g.s.accused)
        g.no(g.open()) // انكشف: الخيارات لازمة
        g.yes(g.open(ops))
        g.phase(Phase.GUESS)
        g.no(Ev("p0", "g", 0, i = 2)) // مش متخفّي
        g.no(Ev("p1", "g", 0, i = 10))
        g.no(Ev("p1", "g", 0, i = -1))
        g.yes(Ev("p1", "g", 0, i = 2))
        g.phase(Phase.REVEAL)
        g.yes(g.end())
        g.phase(Phase.DONE)
        assertEquals(listOf(1, 2, 1), g.s.gains)
        assertEquals(false, g.s.civWin)
        assertEquals(word, g.s.word)
        for (t in listOf("z", "l", "j", "f", "o", "vo")) g.no(Ev("p0", t, 0))
    }

    @Test
    fun wrongGuessCiviliansWin() {
        val g = Game(3, listOf(1)).toVote()
        g.vote(0, 1)
        g.vote(1, 2)
        g.vote(2, 1)
        g.yes(g.open(ops))
        g.yes(Ev("p1", "g", 0, i = 0))
        g.no(Ev("p1", "g", 0, i = 2)) // مرة وحدة
        g.yes(g.end())
        assertEquals(listOf(2, 0, 2), g.s.gains)
        assertEquals(true, g.s.civWin)
    }

    @Test
    fun tieSavesTheImposter() {
        val g = Game(3, listOf(1)).toVote()
        g.vote(0, 1)
        g.vote(1, 2)
        g.vote(2, 0)
        assertEquals(emptyList<Int>(), g.s.accused)
        g.no(g.open(ops)) // ما حدا انكشف: بلا خيارات
        g.yes(g.open())
        g.phase(Phase.REVEAL)
        g.yes(g.end())
        assertEquals(listOf(1, 3, 0), g.s.gains)
        assertEquals(false, g.s.civWin)
    }

    @Test
    fun sixPlayersOneCaughtOneSafe() {
        val g = Game(6, listOf(1, 4), laps = 3).begin()
        g.talk()
        assertEquals(18, g.s.turns.count { it.state == 1 && it.q != null && it.a != null })
        g.vote(0, 1, 2)
        g.vote(1, 2, 3)
        g.vote(2, 1, 4)
        g.vote(3, 1, 2)
        g.vote(4, 2, 0)
        g.vote(5, 1, 3)
        // p1 = ٤، p2 = ٤
        assertEquals(listOf(1, 2), g.s.accused)
        g.yes(g.open(ops))
        assertEquals(listOf(1), g.s.caught)
        g.no(Ev("p4", "g", 0, i = 2)) // نجا، ما بيخمّن
        g.yes(Ev("p0", "gc", 0)) // ما خمّن = غلط
        g.yes(g.end())
        assertEquals(listOf(1, 0, 2, 1, 3, 1), g.s.gains)
        assertEquals(false, g.s.civWin)
    }

    @Test
    fun tieAtTheCutOnlyDropsTheTied() {
        val g = Game(6, listOf(1, 4)).toVote()
        g.vote(0, 1, 2)
        g.vote(1, 2, 3)
        g.vote(2, 1, 3)
        g.vote(3, 1, 0)
        g.vote(4, 1, 0)
        g.vote(5, 1, 4)
        assertEquals(listOf(1), g.s.accused) // p1 = ٥، والباقي متعادلين ع ٢
    }

    @Test
    fun twelvePlayersFourImposters() {
        val imps = listOf(2, 5, 7, 11)
        val g = Game(12, imps).begin()
        g.talk()
        for (p in 0 until 12) g.vote(p, *(imps + 0 + 1).filter { it != p }.take(4).toIntArray())
        assertEquals(imps, g.s.accused)
        g.yes(g.open(ops))
        imps.forEachIndexed { n, p ->
            g.phase(Phase.GUESS)
            g.yes(Ev("p$p", "g", 0, i = 3 + n))
        }
        g.yes(g.end())
        assertEquals(true, g.s.civWin)
        assertEquals((0 until 12).map { if (it in imps) 0 else 5 }, g.s.gains)
    }

    @Test
    fun nineAndThreeImpostersOneKnows() {
        val g = Game(9, listOf(0, 1, 2)).toVote()
        for (p in 0 until 9) g.vote(p, *listOf(0, 1, 2, 3).filter { it != p }.take(3).toIntArray())
        assertEquals(listOf(0, 1, 2), g.s.accused)
        g.yes(g.open(ops))
        g.yes(Ev("p0", "g", 0, i = 0)) // حتى الصاحب
        g.no(Ev("p0", "g", 0, i = 2)) // مرة وحدة
        g.yes(Ev("p1", "g", 0, i = 2))
        g.yes(Ev("p2", "g", 0, i = 1))
        g.yes(g.end())
        assertEquals(false, g.s.civWin)
        assertEquals(listOf(0, 2, 0, 3, 3, 3, 3, 3, 3), g.s.gains)
    }

    // ---------- اللوبي والبداية ----------

    @Test
    fun noNewNoGame() {
        assertNull(MtRules.reduce(id, emptyList()))
        assertNull(MtRules.reduce(id, listOf(Ev("a", "j", 1), Ev("a", "z", 1))))
        val ok = Ev("a", "new", 1, list = listOf("food"), laps = 2)
        assertEquals(listOf("a"), MtRules.reduce(id, listOf(ok))!!.players)
        for (bad in listOf(
            ok.copy(from = " "), ok.copy(laps = 0), ok.copy(laps = 4), ok.copy(list = emptyList()),
            ok.copy(list = listOf("food", "food")), ok.copy(list = listOf("")), ok.copy(list = List(500) { "c$it" }),
        )) assertNull(MtRules.reduce(id, listOf(bad)))
        // new تاني ما بيسرق اللعبة
        assertEquals("a", MtRules.reduce(id, listOf(ok, ok.copy(from = "b")))!!.host)
    }

    @Test
    fun scoresAreCleaned() {
        val e = Ev("a", "new", 1, list = listOf("food"), laps = 1)
        fun of(m: Map<String, Int>) = MtRules.reduce(id, listOf(e.copy(scores = m)))!!.scores
        assertEquals(
            mapOf("a" to 0, "b" to 9999),
            of(mapOf("a" to 0, "b" to 9999, "c" to -1, "d" to 10000, "" to 3, "x".repeat(999) to 1)),
        )
        assertEquals(emptyMap<String, Int>(), of((0..5000).associate { "u$it" to 1 }))
    }

    @Test
    fun lobbyInAndOut() {
        val g = Game(3, listOf(1))
        g.no(Ev("p1", "j", 0))
        g.no(Ev("p9", "l", 0))
        g.leave(2)
        assertEquals(listOf("p0", "p1"), g.s.players)
        g.no(g.startEv()) // p2 طلع
        g.yes(Ev("p2", "j", 0))
        g.no(Ev("p1", "x", 0, x = "p2"))
        g.no(Ev("p0", "x", 0, x = "p0"))
        g.yes(Ev("p0", "x", 0, x = "p2"))
        g.yes(Ev("p2", "j", 0))
        g.yes(Ev("p7", "j", 0)) // الصاحب ما شافه: مش بـ pl
        g.yes(g.startEv())
        assertEquals(listOf("p0", "p1", "p2"), g.s.players)
        g.no(Ev("p7", "l", 0))
        g.no(Ev("p8", "j", 0))
        val full = Game(16, listOf(1))
        full.no(Ev("p16", "j", 0))
        val shut = Game(3, listOf(1))
        shut.leave(0)
        shut.phase(Phase.CLOSED)
    }

    @Test
    fun badStarts() {
        val g = Game(6, listOf(1, 4))
        val e = g.startEv()
        val self = e.pairs.toMutableList().also { it[0] = it[0].first to it[0].first }
        val twice = e.pairs.toMutableList().also { it[0] = it[1] }
        val out = e.pairs.toMutableList().also { it[0] = it[0].first to 6 }
        for (bad in listOf(
            e.copy(from = "p1"), e.copy(k = 0), e.copy(k = 3), e.copy(k = -1), e.copy(cat = "job"), e.copy(cat = ""),
            e.copy(list = e.list.dropLast(1)), e.copy(list = e.list.dropLast(1) + "p0"),
            e.copy(list = e.list.dropLast(1) + "zz"), e.copy(list = listOf("p0", "p1")), e.copy(list = emptyList()),
            e.copy(list = (1..6).map { "p$it" }), e.copy(list = List(100_000) { "p0" }),
            e.copy(pairs = e.pairs.drop(1)), e.copy(pairs = e.pairs.take(6)), e.copy(pairs = emptyList()),
            e.copy(pairs = self), e.copy(pairs = twice), e.copy(pairs = out),
            e.copy(pairs = e.pairs.reversed().drop(1) + (-1 to 0)),
            e.copy(hi = ""), e.copy(hw = "z".repeat(64)), e.copy(hi = e.hi.uppercase()), e.copy(hw = e.hw + "0"),
        )) g.no(bad)
        g.yes(e)
        g.no(e)
    }

    // ---------- الأدوار ----------

    @Test
    fun onlyTheCurrentTurn() {
        val g = Game(6, listOf(1, 4)).begin()
        val t = g.s.turns[0]
        val asker = "p${t.from}"
        val target = "p${t.to}"
        val other = (1..5).first { it != t.from && it != t.to }.let { "p$it" }
        g.no(Ev(target, "q", 0, i = 0, x = "?"))
        g.no(Ev(asker, "q", 0, i = 1, x = "?"))
        g.no(Ev(asker, "q", 0, i = 0, x = "  "))
        g.no(Ev(asker, "q", 0, i = 0, x = "س".repeat(301)))
        g.yes(Ev(asker, "q", 0, i = 0, x = "س".repeat(300)))
        g.no(Ev(asker, "q", 0, i = 0, x = "تاني"))
        g.no(Ev(asker, "a", 0, i = 0, x = "?"))
        g.no(Ev(other, "d", 0, i = 0))
        g.no(Ev("stranger", "d", 0, i = 0))
        g.no(Ev("p1", "v", 0, nums = listOf(2, 3)))
        g.yes(Ev(target, "a", 0, i = 0, x = "جواب"))
        assertEquals(1, g.s.turn)
        g.no(Ev(asker, "d", 0, i = 0)) // دور خلص
        // جواب بلا سؤال مكتوب (السؤال بالصوت)
        g.yes(Ev("p${g.s.turns[1].to}", "a", 0, i = 1, x = "جواب"))
        g.yes(Ev("p${g.s.turns[2].from}", "d", 0, i = 2))
        assertEquals(1, g.s.turns[2].state)
        while (g.s.turns[g.s.turn].let { it.from == 0 || it.to == 0 }) g.yes(Ev("p0", "d", 0, i = g.s.turn))
        val at = g.s.turn
        g.yes(Ev("p0", "d", 0, i = at)) // الصاحب بيتخطّى دور غيره
        assertEquals(2, g.s.turns[at].state)
        g.no(Ev("p1", "vo", 0))
        g.yes(Ev("p0", "vo", 0))
        assertTrue(g.s.turns.all { it.state != 0 })
        g.phase(Phase.VOTE)
    }

    @Test
    fun leavingWhileAsking() {
        val g = Game(6, listOf(1, 4)).begin()
        val gone = g.s.turns[0].from.takeIf { it != 0 } ?: g.s.turns[0].to
        g.leave(gone)
        g.no(Ev("p$gone", "l", 0))
        assertTrue(g.s.turns.all { (it.from == gone || it.to == gone) == (it.state == 2) })
        g.talk()
        g.phase(Phase.VOTE)
        g.no(Ev("p$gone", "v", 0, nums = listOf(0, (1..5).first { it != gone })))
        // أقل من ٣ = انتهت
        val h = Game(3, listOf(1)).begin()
        h.leave(2)
        h.phase(Phase.CLOSED)
        assertNull(h.s.civWin)
        assertEquals(emptyList<Int>(), h.s.gains)
        val k = Game(6, listOf(1, 4)).begin()
        k.yes(Ev("p0", "x", 0, x = "p3"))
        assertEquals(setOf(3), k.s.left)
        k.leave(0)
        k.phase(Phase.CLOSED)
    }

    // ---------- التصويت ----------

    @Test
    fun badVotes() {
        val g = Game(6, listOf(1, 4)).toVote()
        for (bad in listOf(
            emptyList(), listOf(1), listOf(1, 1), listOf(1, 2, 3), listOf(0, 1), listOf(-1, 1), listOf(1, 6),
            List(100_000) { it },
        )) g.no(Ev("p0", "v", 0, nums = bad))
        g.no(Ev("p6", "v", 0, nums = listOf(1, 2)))
        g.vote(0, 1, 4)
        g.no(Ev("p0", "v", 0, nums = listOf(2, 3)))
        g.leave(5)
        g.no(Ev("p1", "v", 0, nums = listOf(5, 2))) // طلع
        g.vote(1, 0, 2)
        g.no(Ev("p0", "vc", 0)) // ٢ من ٥
        g.vote(2, 0, 1)
        g.no(Ev("p1", "vc", 0))
        g.yes(Ev("p0", "vc", 0))
        g.phase(Phase.COUNT)
        g.no(Ev("p3", "v", 0, nums = listOf(1, 2)))
    }

    @Test
    fun fewLeftVoteForFewer() {
        // ٤ متخفّين وضل ٣ لاعبين: كل واحد بيقدر يصوّت ع ٢ بس
        val g = Game(12, listOf(0, 1, 2, 3)).toVote()
        for (p in 3 until 12) g.leave(p)
        g.no(Ev("p0", "v", 0, nums = listOf(1, 2, 3, 4)))
        g.vote(0, 1, 2)
        g.vote(1, 0, 2)
        g.vote(2, 0, 1)
        assertEquals(emptyList<Int>(), g.s.accused.filter { it > 2 })
        g.yes(g.open(ops))
        g.phase(Phase.GUESS)
    }

    @Test
    fun quitterInVoteTakesNothing() {
        // p1 متخفّي صوّت وهرب: صوته ملغي، ما بياخد مكان، ونقاطه ٠
        val g = Game(6, listOf(1, 4)).toVote()
        g.vote(1, 2, 3)
        g.vote(0, 1, 4)
        g.vote(2, 1, 4)
        g.vote(3, 1, 4)
        g.leave(1)
        assertEquals(setOf(0, 2, 3), g.s.votes.keys)
        g.vote(4, 2, 0)
        g.leave(5) // آخر واحد ناطرينه: بيتسكّر لحاله
        g.phase(Phase.COUNT)
        assertEquals(listOf(4), g.s.accused) // p1 مش بينهن رغم إنو عليه ٣ أصوات
        g.yes(g.open(ops))
        assertEquals(listOf(4), g.s.caught)
        g.yes(Ev("p4", "g", 0, i = 0))
        g.yes(g.end())
        assertEquals(true, g.s.civWin) // الهربان ما بينقذ رفيقه
        assertEquals(listOf(3, 0, 3, 3, 0, 0), g.s.gains)
    }

    @Test
    fun allImpostersQuitMeansNoGame() {
        val g = Game(6, listOf(1, 4)).toVote()
        g.leave(1)
        g.leave(4)
        g.vote(0, 2, 3)
        g.vote(2, 0, 3)
        g.vote(3, 0, 2)
        g.vote(5, 0, 2)
        g.yes(g.open())
        g.phase(Phase.CLOSED)
        assertEquals(emptyList<Int>(), g.s.gains)
    }

    // ---------- الطلوع بعد التصويت ----------

    private fun counted(): Game {
        val g = Game(3, listOf(1)).toVote()
        g.vote(0, 1)
        g.vote(1, 2)
        g.vote(2, 1)
        return g
    }

    @Test
    fun leavingInCountChangesNothing() {
        // المكشوف هرب: مع خيارات أو بلاها (الرسالة كانت عالطريق) منكمّل، وبيخسر
        for (op in listOf(ops, emptyList())) {
            val g = counted()
            g.leave(1)
            g.leave(2) // ضل الصاحب لحاله، والنتيجة محفوظة
            g.phase(Phase.COUNT)
            g.no(g.open(ops.take(9)))
            g.yes(g.open(op))
            g.phase(Phase.REVEAL)
            g.no(Ev("p1", "g", 0, i = 2))
            g.yes(g.end())
            assertEquals(listOf(2, 0, 2), g.s.gains)
            assertEquals(true, g.s.civWin)
        }
    }

    @Test
    fun leavingInGuessAndReveal() {
        val g = counted()
        g.yes(g.open(ops))
        g.leave(1) // ما خمّن
        g.phase(Phase.REVEAL)
        g.yes(g.end())
        assertEquals(listOf(2, 0, 2), g.s.gains)
        val h = counted()
        h.yes(h.open(ops))
        h.yes(Ev("p1", "g", 0, i = 2))
        h.leave(1) // خمّن صح وطلع: النتيجة صارت
        h.leave(2)
        h.yes(h.end())
        assertEquals(listOf(1, 2, 1), h.s.gains)
        for (stage in 0..2) {
            val x = counted()
            if (stage > 0) x.yes(x.open(ops))
            if (stage > 1) x.yes(Ev("p1", "g", 0, i = 2))
            x.leave(0)
            x.phase(Phase.CLOSED)
        }
    }

    // ---------- غش الصاحب ----------

    @Test
    fun hostCannotChangeTheSecret() {
        val g = counted()
        val o = g.open(ops)
        for (bad in listOf(
            o.copy(nums = listOf(2)), o.copy(nums = listOf(1, 2)), o.copy(nums = emptyList()), o.copy(nums = listOf(9)),
            o.copy(salt = s2), o.copy(salt = ""), o.copy(salt = s1.uppercase()), o.copy(from = "p1"),
            o.copy(list = ops.dropLast(1) + ops[0]), o.copy(list = ops.dropLast(1) + " "), o.copy(list = ops + "زيادة"),
            o.copy(list = ops.dropLast(1) + (ops[0] + " ")), o.copy(list = ops.dropLast(1) + "\uD800"),
            o.copy(list = ops.dropLast(1) + "x".repeat(100_000)),
        )) g.no(bad)
        g.no(g.end())
        g.yes(o)
        g.no(g.end())
        g.yes(Ev("p1", "g", 0, i = 0))
        for (bad in listOf(
            g.end("موز"), g.end(""), g.end("تفاحة"), g.end().copy(salt = s1), g.end().copy(from = "p1"),
        )) g.no(bad)
        g.yes(g.end())
    }

    @Test
    fun wordMustBeAnOption() {
        val g = counted()
        g.yes(g.open(ops.map { if (it == word) "عنب" else it }))
        g.yes(Ev("p1", "g", 0, i = 0))
        g.no(g.end())
        g.yes(Ev("p0", "z", 0)) // ما بتعلق: بتنتهي بلا نقاط
        g.phase(Phase.CLOSED)
    }

    @Test
    fun commitmentsMatchTheContract() {
        assertEquals(MtRules.commitImps(id, s1, listOf(4, 1)), MtRules.commitImps(id, s1, listOf(1, 4)))
        // printf '%s' 'i|0123456789abcdef0123456789abcdef|game-1|1,4' | sha256sum
        assertEquals("8e856e7b030c7e68d971d63292e957ce87f3ca76bbd28e964b634ae181bf5343", MtRules.commitImps(id, s1, listOf(4, 1)))
        assertEquals("3f643411facd44c9b02eb2e57b37a387c8f0702088573f85349def7f88a18cfe", MtRules.commitWord(id, s2, word))
    }

    // ---------- الإنهاء والساعة ----------

    @Test
    fun endingWhenIdle() {
        val g = Game(4, listOf(1)).begin()
        val last = g.s.last
        g.no(Ev("p1", "z", last + MtRules.IDLE_MS - 1))
        g.no(Ev("stranger", "z", last + MtRules.IDLE_MS))
        g.no(Ev("p1", "z", Long.MIN_VALUE))
        val alone = g.all.toList()
        g.yes(Ev("p1", "z", last + MtRules.IDLE_MS))
        g.phase(Phase.CLOSED)
        val s = MtRules.reduce(id, alone)!!
        assertTrue(MtRules.can(s, Ev("p0", "z", 0))) // الصاحب بأي وقت
        val left = MtRules.reduce(id, alone + Ev("p1", "l", last))!!
        assertFalse(MtRules.can(left, Ev("p1", "z", last + MtRules.IDLE_MS * 2)))
        assertTrue(MtRules.can(left, Ev("p2", "z", Long.MAX_VALUE)))
    }

    @Test
    fun forgedClocks() {
        val g = Game(4, listOf(1)).begin()
        val t = g.s.turns[0]
        val last = g.s.last
        g.yes(Ev("p${t.from}", "q", Long.MAX_VALUE, i = 0, x = "?"))
        assertEquals(last + MtRules.MAX_JUMP_MS, g.s.last) // مش للأبد
        g.yes(Ev("p${t.to}", "a", Long.MIN_VALUE, i = 0, x = "?"))
        assertEquals(last + MtRules.MAX_JUMP_MS, g.s.last) // ولا لورا
    }

    // ---------- تخريب عشوائي ----------

    @Test
    fun hostileEventsNeverBreakIt() {
        val r = Random(7)
        val types = listOf("new", "j", "l", "x", "z", "s", "q", "a", "d", "vo", "v", "vc", "o", "g", "gc", "f", "", "؟؟")
        val junk = listOf("", " ", "p0", "p1", "food", word, "\uD800", "x".repeat(5000), s1, s2)
        val ends = HashMap<Phase, Int>()
        repeat(3000) { round ->
            val n = 3 + r.nextInt(14)
            val k = 1 + r.nextInt(MtRules.maxImps(n))
            val g = Game(n, MtRules.pickImps(n, k, r), 1 + r.nextInt(3))
            var s = if (round % 10 == 0) MtRules.reduce(id, g.all.take(1 + r.nextInt(n)))!! else MtRules.reduce(id, g.all + g.startEv())!!
            val log = ArrayList(if (s.phase == Phase.LOBBY) g.all.take(s.players.size) else g.all + g.startEv())
            fun int() = if (r.nextInt(8) == 0) listOf(-1, 16, Int.MAX_VALUE, Int.MIN_VALUE)[r.nextInt(4)] else r.nextInt(n)
            repeat(60) {
                val wild = Ev(
                    "p${r.nextInt(n + 1)}", types[r.nextInt(types.size)],
                    if (r.nextInt(5) == 0) r.nextLong() else 5000L + it, i = if (r.nextBoolean()) s.turn else int(),
                    x = junk[r.nextInt(junk.size)], list = List(r.nextInt(12)) { junk[r.nextInt(junk.size)] },
                    nums = List(r.nextInt(5)) { int() }, pairs = List(r.nextInt(50)) { int() to int() },
                    k = int(), laps = int(), cat = junk[r.nextInt(junk.size)], hi = junk[r.nextInt(junk.size)],
                    salt = if (r.nextBoolean()) s1 else s2, word = junk[r.nextInt(junk.size)],
                    scores = mapOf(junk[r.nextInt(junk.size)] to r.nextInt()),
                )
                // نص الأحداث معقولة لحتى نوصل لكل المراحل
                val p = r.nextInt(n)
                val e = if (r.nextBoolean()) wild else when (s.phase) {
                    Phase.LOBBY -> if (r.nextInt(3) == 0) g.startEv() else Ev("p$p", "j", 6000)
                    Phase.ASK -> if (r.nextInt(20) == 0) Ev("p0", "vo", 6000) else Ev("p$p", "d", 6000, i = s.turn)
                    Phase.VOTE -> Ev("p$p", "v", 6000, nums = MtRules.pickImps(n, k, r))
                    Phase.COUNT -> g.open(if (r.nextBoolean()) ops else emptyList())
                    Phase.GUESS -> Ev("p$p", "g", 6000, i = r.nextInt(10))
                    else -> g.end()
                }
                if (e.type == "z" && r.nextInt(10) != 0) return@repeat
                val ok = MtRules.can(s, e)
                log += e
                val next = MtRules.reduce(id, log)!!
                if (!ok) assertEquals(s, next)
                check(s, next)
                s = next
            }
            ends[s.phase] = (ends[s.phase] ?: 0) + 1
            assertEquals(s, MtRules.reduce(id, log))
        }
        assertTrue("$ends", (ends[Phase.DONE] ?: 0) > 100 && (ends[Phase.CLOSED] ?: 0) > 100)
    }

    /** شروط لازم تضل صحيحة بعد أي حدث. */
    private fun check(a: State, b: State) {
        assertTrue(b.last >= a.last && b.last - a.last <= MtRules.MAX_JUMP_MS)
        assertEquals(a.host, b.host)
        assertTrue(b.phase.ordinal >= a.phase.ordinal)
        assertTrue(b.left.containsAll(a.left) && b.left.containsAll(b.quit))
        if (b.phase == Phase.LOBBY || b.players != a.players) return
        val here = b.players.size - b.left.size
        assertTrue(b.turns.size == b.laps * b.players.size || b.turns.isEmpty())
        assertEquals(b.phase == Phase.ASK, b.turn >= 0)
        if (b.phase == Phase.ASK) {
            val t = b.turns[b.turn]
            assertTrue(t.state == 0 && t.from !in b.left && t.to !in b.left)
            assertTrue(b.turns.take(b.turn).all { it.state != 0 })
        }
        if (b.phase == Phase.ASK || b.phase == Phase.VOTE) assertTrue(here >= 3 && b.votes.size < here && b.accused.isEmpty())
        assertTrue(b.votes.all { (p, to) -> p !in to && to.toSet().size == to.size && p !in b.quit })
        assertTrue(b.accused.size <= b.k)
        if (b.phase == Phase.GUESS) assertTrue(b.caught.any { it !in b.left && it !in b.guesses })
        assertEquals(b.phase == Phase.DONE, b.gains.isNotEmpty())
        if (b.phase == Phase.DONE) {
            assertEquals(b.players.size, b.gains.size)
            assertTrue(b.gains.all { it in 0..MtRules.MAX_IMPS + 1 } && b.word == word && b.imps.size == b.k)
            assertTrue(b.quit.all { b.gains[it] == 0 })
            if (b.civWin == true) assertTrue(b.imps.all { b.gains[it] == 0 })
        } else {
            assertTrue(b.civWin == null && b.word == null)
        }
    }

    // ---------- الترتيب والاختيار ----------

    @Test
    fun orderIsFairForEverySize() {
        val r = Random(11)
        for (n in 3..16) for (laps in 1..3) repeat(150) {
            val all = MtRules.order(n, laps, setOf(0), r)
            assertEquals(n * laps, all.size)
            for (lap in all.chunked(n)) {
                assertEquals(n, lap.map { it.first }.toSet().size)
                assertEquals(n, lap.map { it.second }.toSet().size)
                assertTrue(lap.all { (f, t) -> f != t && f in 0 until n && t in 0 until n })
            }
            if (n > 3 || laps < 3) assertEquals(all.size, all.toSet().size)
            for (i in 1 until all.size) {
                val (a, b) = all[i - 1] to all[i]
                assertTrue("$n $laps $all", a != b && (a.first != b.second || a.second != b.first) && a.second != b.second)
            }
        }
        for (n in -1..2) MtRules.order(n, 2, emptySet(), r)
        assertEquals(emptyList<Pair<Int, Int>>(), MtRules.order(5, -1, emptySet(), r))
    }

    @Test
    fun everyoneGetsTheSameChanceToStart() {
        val r = Random(5)
        val first = IntArray(5)
        repeat(20_000) { first[MtRules.order(5, 1, emptySet(), r)[0].first]++ }
        assertTrue(first.toList().toString(), first.all { it in 3700..4300 })
    }

    @Test
    fun imposterStartsLessButNotNever() {
        // ٦ لاعبين ومتخفّي واحد: الطبيعي p = ٢/٦، ومع إعادة وحدة بالنص = p/2 + p²/2 = ٠٫٢٢٢
        val r = Random(3)
        val runs = 40_000
        var hit = 0
        repeat(runs) {
            val (f, t) = MtRules.order(6, 2, setOf(2), r)[0]
            if (f == 2 || t == 2) hit++
        }
        val p = hit.toDouble() / runs
        assertTrue("$p", p > 0.212 && p < 0.232)
    }

    @Test
    fun picksImposters() {
        assertEquals(listOf(0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4, 4, 4), (0..16).map { MtRules.maxImps(it) })
        assertEquals(0, MtRules.maxImps(-9))
        val r = Random(1)
        val seen = IntArray(6)
        repeat(12_000) {
            val p = MtRules.pickImps(6, 2, r)
            assertTrue(p.size == 2 && p[0] < p[1])
            p.forEach { seen[it]++ }
        }
        assertTrue(seen.toList().toString(), seen.all { it in 3700..4300 })
        assertEquals(emptyList<Int>(), MtRules.pickImps(6, -1, r))
        assertEquals(6, MtRules.pickImps(6, 99, r).size)
    }

    @Test
    fun tenOptions() {
        val r = Random(2)
        val group = (1..12).map { "g$it" }
        val cat = group + (1..30).map { "c$it" }
        val at = IntArray(10)
        repeat(5000) {
            val o = MtRules.options("g3", group, cat, r)
            assertTrue(o.size == 10 && o.toSet().size == 10 && "g3" in o)
            assertEquals(6, o.count { it in group })
            at[o.indexOf("g3")]++
        }
        assertTrue(at.toList().toString(), at.all { it in 380..620 })
        // قوائم قصيرة أو مكررة
        assertEquals(10, MtRules.options("g3", group, group, r).toSet().size)
        assertEquals(10, MtRules.options("g3", listOf("g3"), cat, r).toSet().size)
        assertEquals(10, MtRules.options("g3", emptyList(), cat + cat, r).toSet().size)
        assertEquals(listOf("a", "b"), MtRules.options("a", listOf("a", "b", "b", " "), listOf("a", "b"), r).sorted())
    }
}
