package app.rasil

import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.sqrt

/** مؤثرات اللاسلكي: خشّة برّا المحادثة، والصوت الأصلي بالضبط جوّاها. */
class RadioFxTest {
    private val rate = 32_000

    private fun sine(freq: Double, sec: Double, amp: Double = 0.3) =
        ShortArray((rate * sec).toInt()) { (sin(2 * PI * freq * it / rate) * amp * 32767).toInt().toShort() }

    private fun rms(s: ShortArray, from: Int = 0, to: Int = s.size): Double {
        var sum = 0.0
        for (i in from until to) sum += (s[i] / 32768.0) * (s[i] / 32768.0)
        return sqrt(sum / (to - from))
    }

    @Test
    fun clearLeavesVoiceUntouched() {
        val s = sine(500.0, 1.0)
        val copy = s.copyOf()
        RadioFx(rate, true).process(s, s.size)
        assertTrue(s.contentEquals(copy))
    }

    @Test
    fun radioAddsStaticToSilence() {
        val s = ShortArray(rate)
        RadioFx(rate, false).process(s, s.size)
        assertTrue("rms ${rms(s)}", rms(s) in 0.01..0.25)
    }

    @Test
    fun onlySpeechBandPasses() {
        // صوت خارج مجال السمّاعة ما بيمرق، وصوت الحكي بيمرق
        val low = sine(80.0, 1.0)
        val mid = sine(1200.0, 1.0)
        RadioFx(rate, false).process(low, low.size)
        RadioFx(rate, false).process(mid, mid.size)
        assertTrue("${rms(mid)} vs ${rms(low)}", rms(mid) > rms(low) * 3)
    }

    @Test
    fun openingChatFadesStaticOut() {
        val fx = RadioFx(rate, false)
        val a = ShortArray(rate)
        fx.process(a, a.size)
        fx.clear = true
        val b = ShortArray(rate)
        fx.process(b, b.size)
        val end = (RadioFx.FADE * rate).toInt() + 2
        assertTrue(rms(b, 0, 2000) > 0.005) // مش قطع فجائي
        assertTrue(rms(b, end, b.size) == 0.0)
    }

    @Test
    fun cuesAreShortAndNotClipped() {
        for (clear in listOf(true, false)) {
            val fx = RadioFx(rate, clear)
            for (c in listOf(fx.intro(), fx.outro())) {
                assertTrue(c.size < rate / 2)
                assertTrue(c.none { it.toInt() >= 32767 || it.toInt() <= -32767 })
                assertTrue(rms(c) > 0.01)
            }
        }
    }
}
