package app.rasil

/**
 * قوانين الألعاب (المرحلة ٧.٢)، بلا أندرويد ولا تخزين، فبتنفحص بـ GameRulesTest.
 * كل موبايل بيطبّقها لحاله على كل حركة واصلة: ما منصدّق الطرف التاني.
 */
object XoRules {
    const val NAME = "xo"
    const val ONGOING = -1
    const val FIRST = 0
    const val SECOND = 1
    const val DRAW = 2

    private val lines = listOf(
        listOf(0, 1, 2), listOf(3, 4, 5), listOf(6, 7, 8),
        listOf(0, 3, 6), listOf(1, 4, 7), listOf(2, 5, 8),
        listOf(0, 4, 8), listOf(2, 4, 6),
    )

    /** [moves]: خانات بالترتيب (الأول، التاني، الأول…). */
    fun result(moves: List<Int>): Int {
        for (who in 0..1) {
            val mine = moves.filterIndexed { i, _ -> i % 2 == who }
            if (lines.any { mine.containsAll(it) }) return who
        }
        return if (moves.size >= 9) DRAW else ONGOING
    }

    /** لعبة ممكنة فعلاً: خانات صح، بلا تكرار، وما في حركة بعد ما خلصت. */
    fun legal(moves: List<Int>): Boolean =
        moves.size <= 9 && moves.all { it in 0..8 } && moves.toSet().size == moves.size &&
            (moves.isEmpty() || result(moves.dropLast(1)) == ONGOING)

    /** دوري هلأ؟ */
    fun myTurn(moves: List<Int>, iAmFirst: Boolean): Boolean =
        result(moves) == ONGOING && (moves.size % 2 == 0) == iAmFirst

    /**
     * وصلت من الطرف التاني قائمة حركات. منقبلها بس إذا هي لعبتي نفسها + حركة وحدة
     * قانونية، وكان دوره هو. (مكررة، قديمة، غشّ، أو حركة عني: لأ)
     */
    fun accepts(mine: List<Int>, incoming: List<Int>, iAmFirst: Boolean): Boolean =
        incoming.size == mine.size + 1 && incoming.subList(0, mine.size) == mine &&
            legal(incoming) && result(mine) == ONGOING && !myTurn(mine, iAmFirst)
}
