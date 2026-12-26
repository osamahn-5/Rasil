package app.rasil

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlin.math.tanh

/**
 * مؤثرات اللاسلكي: بتحوّل صوت عادي (PCM 16، قناة وحدة) لصوت جهاز لاسلكي، قطعة قطعة.
 *
 * - [clear] = false (المستلم مش فاتح محادثة المرسل): صوت مكتوم متل سمّاعة صغيرة، مع خشّة
 *   بتعلى بين الكلمات وبتوطى وقت الحكي (لحتى الكلام يضل مفهوم).
 * - [clear] = true (فاتح المحادثة): الصوت الأصلي متل ما هو.
 * التغيير بينهن تدريجي ([FADE] ثانية)، فإذا فتح المحادثة والصوت شغّال بيسمعه عم يصفى.
 *
 * كل الأصوات محسوبة هون (ما في ملفات صوت). بلا أندرويد، فبينفحص بـ RadioFxTest.
 */
class RadioFx(private val rate: Int, clear: Boolean) {

    @Volatile var clear: Boolean = clear

    /** قديش من صوت الراديو هلأ: ١ = راديو، ٠ = صافي. */
    private var wet = if (clear) 0.0 else 1.0
    private val step = 1.0 / (FADE * rate)

    private val voice = listOf(Biquad.high(rate, 420.0), Biquad.low(rate, 2700.0), Biquad.low(rate, 2700.0))
    private val hiss = listOf(Biquad.high(rate, 900.0), Biquad.low(rate, 4200.0))
    private var env = 0.0
    private val attack = 1 - exp(-1.0 / (0.005 * rate))
    private val release = 1 - exp(-1.0 / (0.18 * rate))
    private var crackle = 0.0
    private var seed = 0x2545F491

    private fun white(): Double {
        seed = seed xor (seed shl 13)
        seed = seed xor (seed ushr 17)
        seed = seed xor (seed shl 5)
        return seed / 2147483648.0
    }

    private fun static(): Double {
        var n = white()
        for (f in hiss) n = f.run(n)
        // طقطقة خفيفة كل فترة
        if (abs(white()) > 1 - 6.0 / rate) crackle = white() * 0.5
        crackle *= 0.86
        return n + crackle
    }

    /** بيغيّر أول [n] عيّنة بمكانها. */
    fun process(s: ShortArray, n: Int) {
        for (i in 0 until n) {
            val target = if (clear) 0.0 else 1.0
            wet = if (wet < target) minOf(target, wet + step) else maxOf(target, wet - step)
            val dry = s[i] / 32768.0
            // الفلاتر بتضل ماشية حتى والصوت صافي، فما في طقّة لما يرجع راديو
            var v = dry
            for (f in voice) v = f.run(v)
            val level = abs(v)
            env += (level - env) * if (level > env) attack else release
            if (wet == 0.0) continue
            val noise = static() * (NOISE_LOW + (NOISE_HIGH - NOISE_LOW) * (1 - minOf(1.0, env * 12)))
            val radio = tanh(v * 3.2) * 0.72 + noise
            s[i] = out(dry * (1 - wet) + radio * wet)
        }
    }

    /** قبل الكلام: «كشش» فتح الخط (راديو)، أو نغمة قصيرة هادية (صافي). */
    fun intro(): ShortArray = if (clear) tone(0.09, 880.0, 1175.0) else burst(0.32, 0.30)

    /** بعد الكلام: الخشّة بتعلى وبتنقطع فجأة متل ما بيترك الزر. */
    fun outro(): ShortArray = if (clear) tone(0.09, 1175.0, 880.0) else burst(0.38, 0.26)

    private fun burst(sec: Double, level: Double): ShortArray {
        val n = (sec * rate).toInt()
        val edge = (0.006 * rate)
        return ShortArray(n) { i ->
            val a = minOf(1.0, i / edge, (n - 1 - i) / edge)
            val key = if (i < rate * 0.012) sin(2 * PI * 190 * i / rate) * 0.5 else 0.0 // طقّة الزر
            out((static() * level * 1.6 + key) * a)
        }
    }

    private fun tone(sec: Double, f1: Double, f2: Double): ShortArray {
        val n = (sec * rate).toInt()
        var phase = 0.0
        return ShortArray(n) { i ->
            phase += 2 * PI * (if (i < n / 2) f1 else f2) / rate
            out(sin(phase) * 0.14 * sin(PI * i / (n - 1)))
        }
    }

    private fun out(x: Double): Short = (x.coerceIn(-1.0, 1.0) * 32767).toInt().toShort()

    /** فلتر بسيط من الدرجة التانية (معادلات RBJ المعروفة). */
    private class Biquad(private val b0: Double, private val b1: Double, private val b2: Double, private val a1: Double, private val a2: Double) {
        private var x1 = 0.0
        private var x2 = 0.0
        private var y1 = 0.0
        private var y2 = 0.0

        fun run(x: Double): Double {
            val y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = x
            y2 = y1
            y1 = if (abs(y) < 1e-15) 0.0 else y
            return y1
        }

        companion object {
            private fun make(rate: Int, freq: Double, high: Boolean): Biquad {
                val w = 2 * PI * minOf(freq, rate * 0.45) / rate
                val c = cos(w)
                val alpha = sin(w) / (2 * 0.7071)
                val a0 = 1 + alpha
                val b1 = if (high) -(1 + c) else 1 - c
                val b0 = abs(b1) / 2
                return Biquad(b0 / a0, b1 / a0, b0 / a0, -2 * c / a0, (1 - alpha) / a0)
            }

            fun high(rate: Int, freq: Double) = make(rate, freq, true)
            fun low(rate: Int, freq: Double) = make(rate, freq, false)
        }
    }

    companion object {
        const val FADE = 0.45
        private const val NOISE_LOW = 0.07
        private const val NOISE_HIGH = 0.22
    }
}
