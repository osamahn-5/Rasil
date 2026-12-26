package app.rasil

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.nio.ByteOrder

/**
 * مشغّل اللاسلكي: بيفك ملف الصوت قطعة قطعة، بيمرّره على [RadioFx]، وبيشغّله.
 * الملف ما بينقرا كله بالذاكرة. [clear] بيتغيّر والصوت شغّال (فتح/سكّر محادثة المرسل).
 *
 * [onEnd] بينادى مرة وحدة من خيط التشغيل: false = ما قدر يشغّل ولا شي
 * (وقتها منرجع للمشغّل العادي، فالرسالة ما بتضيع). ما بينادى إذا وقّفناه نحنا.
 */
class WalkiePlayer(private val file: File, clear: Boolean, private val onEnd: (Boolean) -> Unit) {

    @Volatile var clear = clear
        set(v) {
            field = v
            fx?.clear = v
        }

    @Volatile private var fx: RadioFx? = null
    @Volatile private var stopped = false
    @Volatile private var paused = false
    @Volatile private var track: AudioTrack? = null
    @Volatile private var rate = 0
    @Volatile private var introFrames = 0
    @Volatile var durationMs = 0
        private set
    private var written = 0L

    val playing get() = !paused && !stopped

    val positionMs: Int
        get() {
            val r = rate
            if (r == 0) return 0
            val head = try {
                (track?.playbackHeadPosition ?: 0).toLong()
            } catch (_: Exception) {
                0L
            }
            return ((head - introFrames).coerceAtLeast(0) * 1000 / r).toInt().coerceAtMost(durationMs)
        }

    fun start() {
        Thread({ run() }, "rasil-walkie").start()
    }

    fun pause() {
        paused = true
        try {
            track?.pause()
        } catch (_: Exception) {
        }
    }

    fun resume() {
        paused = false
        try {
            track?.play()
        } catch (_: Exception) {
        }
    }

    /** ما بيستنّى الخيط: هو بيوقف لحاله وبينظّف. */
    fun stop() {
        stopped = true
        try {
            track?.pause() // بيفك write إذا ناطرة
        } catch (_: Exception) {
        }
    }

    private fun run() {
        val ok = try {
            decode()
            written > 0
        } catch (_: Throwable) {
            written > 0 // اشتغل جزء منه: ما منعيده من الأول
        }
        val t = track
        track = null
        try {
            t?.release()
        } catch (_: Exception) {
        }
        if (!stopped) {
            stopped = true
            onEnd(ok)
        }
    }

    private fun decode() {
        val ex = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            ex.setDataSource(file.absolutePath)
            val index = (0 until ex.trackCount).first {
                ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            }
            ex.selectTrack(index)
            val format = ex.getTrackFormat(index)
            durationMs = (format.getLong(MediaFormat.KEY_DURATION) / 1000).toInt()
            val c = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec = c
            c.configure(format, null, null, 0)
            c.start()
            val info = MediaCodec.BufferInfo()
            var channels = 1
            var inputDone = false
            var outputDone = false
            while (!stopped && !outputDone) {
                if (!inputDone) {
                    val i = c.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val n = ex.readSampleData(c.getInputBuffer(i)!!, 0)
                        if (n < 0) {
                            c.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            c.queueInputBuffer(i, 0, n, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }
                val o = c.dequeueOutputBuffer(info, 10_000)
                if (o < 0) continue
                if (info.size > 0) {
                    if (fx == null) {
                        val f = c.outputFormat
                        channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        open(f.getInteger(MediaFormat.KEY_SAMPLE_RATE))
                    }
                    val b = c.getOutputBuffer(o)!!
                    b.position(info.offset)
                    b.limit(info.offset + info.size)
                    val s = b.order(ByteOrder.nativeOrder()).asShortBuffer()
                    val pcm = ShortArray(s.remaining() / channels) { s.get(it * channels) }
                    fx!!.process(pcm, pcm.size)
                    write(pcm)
                }
                outputDone = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                c.releaseOutputBuffer(o, false)
            }
            if (stopped) return
            fx?.let { write(it.outro()) }
            drain()
        } finally {
            try {
                codec?.release()
            } catch (_: Exception) {
            }
            ex.release()
        }
    }

    private fun open(r: Int) {
        val min = AudioTrack.getMinBufferSize(r, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        check(min > 0) { "bad_rate" }
        val t = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setSampleRate(r)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .build(),
            )
            // مخزن صغير (~٠.٢ ثانية): الصوت بيصفى فوراً لما تنفتح المحادثة
            .setBufferSizeInBytes(maxOf(min, r * 2 / 5))
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        track = t
        rate = r
        val f = RadioFx(r, clear)
        fx = f
        f.clear = clear // تغيّرت بهاللحظة؟
        if (!paused) t.play()
        val intro = f.intro()
        introFrames = intro.size
        write(intro)
    }

    private fun write(s: ShortArray) {
        val t = track ?: return
        var at = 0
        while (at < s.size && !stopped) {
            if (paused) {
                Thread.sleep(30)
                continue
            }
            val n = t.write(s, at, minOf(s.size - at, rate / 25))
            check(n >= 0) { "write" }
            if (n == 0) Thread.sleep(10)
            at += n
            written += n
        }
    }

    /** منستنّى لحتى ينسمع آخر شي انكتب. */
    private fun drain() {
        val t = track ?: return
        if (written < t.bufferSizeInFrames) t.stop() // أقصر من المخزن: بلا stop ما بيبلّش أصلاً
        var last = -1
        var same = 0
        while (!stopped && same < 15) {
            val head = t.playbackHeadPosition
            if (head >= written) return
            if (!paused) {
                same = if (head == last) same + 1 else 0
                last = head
            }
            Thread.sleep(20)
        }
    }
}
