package app.rasil

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.util.concurrent.Executor

/**
 * المرحلة ٧.٤: مشغّل «مشاهدة معاً». نفس VideoActivity بس الصورة بتطلع جوّا شاشة فلاتر (Texture)،
 * لحتى نتحكم فيه بدقة ونحط فوقه التفاعلات.
 * نفس القواعد: الملف المفكوك مؤقت بـ cache/play وبينمسح مع التسكير، والشاشة FLAG_SECURE ([secure]).
 * كل شي بالخيط الرئيسي إلا فك التشفير (بـ [worker]).
 */
@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class WatchPlayer(
    private val ctx: Context,
    private val textures: TextureRegistry,
    private val worker: Executor,
    private val secure: (Boolean) -> Unit,
    private val keepOn: (Boolean) -> Unit,
) : MethodChannel.MethodCallHandler {

    private val main = Handler(Looper.getMainLooper())
    private var exo: ExoPlayer? = null
    private var surface: TextureRegistry.SurfaceProducer? = null
    private var file: File? = null
    private var failed = false

    /** رقم الفتحة: إذا سكّرنا وقت فك التشفير، النتيجة بتنمسح وما بتنفتح. */
    private var gen = 0

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val p = exo
        when (call.method) {
            "open" -> return open(call.argument<String>("id") ?: "", result)
            "close" -> {
                close()
                return result.success(null)
            }
            "state" -> {}
            "play" -> {
                p?.play()
                if (p != null) keepOn(true)
            }
            "pause" -> {
                p?.pause()
                if (p != null) keepOn(false)
            }
            "seek" -> p?.seekTo((call.argument<Number>("ms")?.toLong() ?: 0L).coerceAtLeast(0L))
            "speed" -> p?.setPlaybackSpeed((call.argument<Number>("x")?.toFloat() ?: 1f).coerceIn(0.5f, 2f))
            else -> return result.notImplemented()
        }
        result.success(state())
    }

    private fun open(id: String, result: MethodChannel.Result) {
        close()
        val mine = gen
        secure(true)
        worker.execute {
            val f = try {
                Chat.mediaPlainFile(ctx, id, "mp4")
            } catch (_: Throwable) {
                null
            }
            main.post {
                if (mine != gen || f == null) {
                    f?.delete()
                    if (mine == gen) close()
                    result.success(null)
                } else {
                    file = f
                    try {
                        start(f)
                        result.success(state())
                    } catch (_: Exception) {
                        close()
                        result.success(null)
                    }
                }
            }
        }
    }

    private fun start(f: File) {
        val s = textures.createSurfaceProducer()
        surface = s
        val p = ExoPlayer.Builder(ctx).build()
        exo = p
        p.addListener(object : Player.Listener {
            override fun onPlayerError(error: PlaybackException) {
                failed = true
            }
        })
        // التطبيق راح للخلفية ورجع: فلاتر بيبدّل السطح
        s.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() {
                exo?.setVideoSurface(s.surface)
            }

            override fun onSurfaceCleanup() {
                exo?.setVideoSurface(null)
            }
        })
        p.setVideoSurface(s.surface)
        p.setMediaItem(MediaItem.fromUri(Uri.fromFile(f)))
        p.playWhenReady = false
        p.prepare()
    }

    private fun state(): Map<String, Any?>? {
        val p = exo ?: return null
        val s = surface ?: return null
        val v = p.videoSize
        return mapOf(
            "tex" to s.id(),
            "ready" to (p.playbackState == Player.STATE_READY || p.playbackState == Player.STATE_ENDED),
            "ended" to (p.playbackState == Player.STATE_ENDED),
            "playing" to p.playWhenReady,
            "pos" to p.currentPosition.coerceAtLeast(0L),
            "dur" to p.duration.coerceAtLeast(0L), // TIME_UNSET سالب
            "speed" to p.playbackParameters.speed.toDouble(),
            "w" to v.width,
            "h" to v.height,
            // ImageReader ما بيلفّ الصورة لحاله: فلاتر بيلفّها
            "rot" to if (s.handlesCropAndRotation()) 0 else (p.videoFormat?.rotationDegrees ?: 0),
            "failed" to failed,
        )
    }

    fun close() {
        gen++
        val open = exo != null || surface != null
        exo?.release()
        exo = null
        surface?.release()
        surface = null
        file?.delete() // النسخة المفكوكة المؤقتة ما بتضل
        file = null
        failed = false
        if (open) keepOn(false)
        secure(false)
    }
}
