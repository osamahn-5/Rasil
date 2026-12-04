package app.rasil

import android.app.Activity
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import androidx.media3.common.MediaItem
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import java.io.File

/**
 * عرض فيديو (الدفعة ٢). الملف المفكوك مؤقت (بـ cache)، وبينمسح أول ما تسكّر الشاشة.
 * FLAG_SECURE: ما في لقطة شاشة ولا بيبيّن بقائمة التطبيقات الأخيرة.
 */
@androidx.annotation.OptIn(markerClass = [androidx.media3.common.util.UnstableApi::class])
class VideoActivity : Activity() {

    private var player: ExoPlayer? = null
    private var path: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        val p = intent.getStringExtra("path")
        val f = p?.let { File(it) }
        if (f == null || !f.exists() || !f.canonicalPath.startsWith(cacheDir.canonicalPath)) {
            finish()
            return
        }
        path = p
        val view = PlayerView(this)
        view.setBackgroundColor(Color.BLACK)
        setContentView(view)
        val exo = ExoPlayer.Builder(this).build()
        view.player = exo
        exo.setMediaItem(MediaItem.fromUri(Uri.fromFile(f)))
        exo.prepare()
        exo.play()
        player = exo
    }

    override fun onStop() {
        super.onStop()
        player?.pause()
    }

    override fun onDestroy() {
        player?.release()
        player = null
        path?.let { File(it).delete() }
        super.onDestroy()
    }
}
