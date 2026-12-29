package app.rasil

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Base64
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.effect.Presentation
import androidx.media3.transformer.AudioEncoderSettings
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

/**
 * تجهيز الوسائط قبل التشفير (الدفعة ٢): الضغط، الصورة المصغّرة، والمدة.
 *
 * - الصورة: بدقتها الأصلية (لحد ١٦ ميغابكسل، أكبر من هيك بتنزل لـ ١٦ حتى ما يعلق
 *   الموبايل)، JPEG جودة ٨٢. إعادة الترميز بتشيل كل البيانات المخفية بالصورة
 *   (متل مكان التصوير GPS) — حماية للخصوصية.
 * - الفيديو: بدقته وإطاراته الأصلية، H.264 بمعدّل محسوب حسب الدقة (حوالي ٠٫٠٦ بت
 *   لكل بكسل، بين ١٫٢ و٨ ميغابت) + صوت AAC ٩٦ كيلوبت. ٥ دقايق بالكتير، والمعدّل بينزل
 *   لحاله إذا لازم ليضل الملف تحت ٩٥ ميغا.
 * - الصوت: AAC أحادي ٣٢ كيلوبت (حوالي ٢٤٠ كيلو للدقيقة، صوت واضح). ١٥ دقيقة بالكتير.
 * - صورة مصغّرة صغيرة كتير (حوالي ٢-٤ كيلو) بتروح جوّا الرسالة المشفّرة،
 *   فالطرف التاني بيشوف شكل الصورة/الفيديو فوراً قبل التنزيل.
 */
@androidx.annotation.OptIn(markerClass = [androidx.media3.common.util.UnstableApi::class])
object Media {

    const val MAX_PIXELS = 16_000_000L

    /**
     * جودة الصور والفيديو يلي ببعتها (من الإعدادات، الافتراضي «عالية»):
     * - high: الدقة الأصلية (صورة لحد ١٦ ميغابكسل، فيديو بدقته وإطاراته).
     * - medium: صورة لحد ٢٥٦٠ بكسل أطول ضلع، فيديو لحد 1080p (أقصر ضلع ١٠٨٠).
     * - low (موفّرة): صورة ١٦٠٠ بكسل، فيديو 480p بحوالي ١ ميغابت.
     * الضغط بيصير عند المرسل لأنو الملف مشفّر من طرف لطرف (السيرفر ما بيقدر يصغّره).
     */
    fun quality(ctx: Context): String =
        ctx.getSharedPreferences("media", Context.MODE_PRIVATE).getString("quality", "high") ?: "high"

    private fun imageMaxPixels(q: String): Long = when (q) {
        "low" -> 1600L * 1200
        "medium" -> 2560L * 1920
        else -> MAX_PIXELS
    }
    const val MAX_VIDEO_MS = 5 * 60 * 1000L
    const val MAX_VOICE_MS = 15 * 60 * 1000L
    const val MAX_FILE = 95L * 1024 * 1024

    fun prepDir(ctx: Context) = File(ctx.cacheDir, "prep").apply { mkdirs() }
    fun playDir(ctx: Context) = File(ctx.cacheDir, "play").apply { mkdirs() }
    fun storeDir(ctx: Context) = File(ctx.filesDir, "media").apply { mkdirs() }

    // الدفعة ٤: نسخة مفكوكة من ملف (مستند) لتطبيق تاني يفتحه. بتنمسح بعد ساعة وعند كل تشغيل.
    fun openDir(ctx: Context) = File(ctx.cacheDir, "open").apply { mkdirs() }

    /**
     * وقت بلّش التطبيق (RasilApp.onCreate): منمسح كل الملفات المؤقتة غير المشفّرة.
     * - play/: نسخ مفكوكة للعرض، وما في شي عم يشتغل لسا (العملية جديدة).
     * - prep/: صور/فيديو/صوت جاهزين للإرسال. addMedia بيشفّرهم فوراً لـ media/ وبيمسحهم،
     *   والرفع المعلّق (pendingUploads) بيشتغل من النسخة المشفّرة بس. يعني ملف بـ prep/
     *   ما إلو لزوم بعد ما العملية ماتت (حتى ملف الكاميرا: cameraFile بيضيع معها).
     */
    fun purgeTempOnStart(ctx: Context) {
        for (n in listOf("prep", "play", "open", "backup")) {
            try {
                File(ctx.cacheDir, n).listFiles()?.forEach { it.deleteRecursively() }
            } catch (_: Exception) {
            }
        }
    }

    /** ملفات مؤقتة قديمة (أكتر من ساعة): منمسحها. */
    fun cleanTemp(ctx: Context) {
        val old = System.currentTimeMillis() - 60 * 60 * 1000
        for (d in listOf(prepDir(ctx), playDir(ctx), openDir(ctx))) {
            d.listFiles()?.forEach { if (it.lastModified() < old) it.deleteRecursively() }
        }
    }

    private fun thumbOf(src: Bitmap): String {
        val side = 64
        val scale = side.toFloat() / maxOf(src.width, src.height)
        val w = maxOf(1, (src.width * scale).toInt())
        val h = maxOf(1, (src.height * scale).toInt())
        val small = Bitmap.createScaledBitmap(src, w, h, true)
        val out = ByteArrayOutputStream()
        small.compress(Bitmap.CompressFormat.JPEG, 45, out)
        if (small !== src) small.recycle()
        return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
    }

    private fun orientation(ctx: Context, uri: Uri): Int {
        if (Build.VERSION.SDK_INT < 24) return 0
        return try {
            ctx.contentResolver.openInputStream(uri)?.use { s ->
                when (ExifInterface(s).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270
                    else -> 0
                }
            } ?: 0
        } catch (_: Exception) {
            0
        }
    }

    /** المرحلة ٧.٣: صورة من فلاتر (السبورة). الملف المؤقت غير المشفّر بينمسح فوراً. */
    fun preparePng(ctx: Context, png: ByteArray): Map<String, Any?> {
        require(png.size in 1..(8 shl 20)) { "bad_image" }
        val f = File(prepDir(ctx), UUID.randomUUID().toString() + ".png")
        try {
            f.writeBytes(png)
            return prepareImage(ctx, Uri.fromFile(f))
        } finally {
            f.delete()
        }
    }

    /** صورة من المعرض أو الكاميرا ← JPEG مضغوط بملف مؤقت. */
    fun prepareImage(ctx: Context, uri: Uri): Map<String, Any?> {
        val cr = ctx.contentResolver
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        cr.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        require(bounds.outWidth > 0 && bounds.outHeight > 0) { "bad_image" }
        // الدقة الأصلية، إلا إذا الصورة أكبر من ١٦ ميغابكسل
        val maxPx = imageMaxPixels(quality(ctx))
        var sample = 1
        while (bounds.outWidth.toLong() * bounds.outHeight / ((sample * 2L) * (sample * 2L)) >= maxPx) sample *= 2
        var bmp = cr.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: throw IllegalArgumentException("bad_image")
        val pixels = bmp.width.toLong() * bmp.height
        val rot = orientation(ctx, uri)
        if (pixels > maxPx || rot != 0) {
            val m = Matrix()
            if (pixels > maxPx) {
                val s = kotlin.math.sqrt(maxPx.toDouble() / pixels).toFloat()
                m.postScale(s, s)
            }
            if (rot != 0) m.postRotate(rot.toFloat())
            val t = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
            if (t !== bmp) bmp.recycle()
            bmp = t
        }
        val out = File(prepDir(ctx), UUID.randomUUID().toString() + ".jpg")
        val jpegQ = when (quality(ctx)) {
            "low" -> 72
            "medium" -> 78
            else -> 82
        }
        FileOutputStream(out).use { bmp.compress(Bitmap.CompressFormat.JPEG, jpegQ, it) }
        val thumb = thumbOf(bmp)
        val w = bmp.width
        val h = bmp.height
        bmp.recycle()
        return mapOf(
            "kind" to "image", "path" to out.absolutePath, "mime" to "image/jpeg",
            "w" to w, "h" to h, "dur" to 0, "thumb" to thumb, "size" to out.length(),
        )
    }

    /**
     * الدفعة ٤: أي ملف (PDF، Word، APK، ZIP…) بدون ضغط: منسخه متل ما هو لمجلد مؤقت.
     * التشفير بيصير بعدها مباشرة بـ addMedia (متل الصور).
     */
    fun prepareFile(ctx: Context, uri: Uri): Map<String, Any?> {
        val cr = ctx.contentResolver
        var name: String? = null
        var size = -1L
        try {
            cr.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME, android.provider.OpenableColumns.SIZE), null, null, null)
                ?.use { c ->
                    if (c.moveToFirst()) {
                        if (!c.isNull(0)) name = c.getString(0)
                        if (!c.isNull(1)) size = c.getLong(1)
                    }
                }
        } catch (_: Exception) {
        }
        if (size > MAX_FILE) throw IllegalArgumentException("too_big")
        val out = File(prepDir(ctx), UUID.randomUUID().toString() + ".bin")
        var copied = 0L
        try {
            (cr.openInputStream(uri) ?: throw IllegalArgumentException("bad_file")).use { input ->
                FileOutputStream(out).use { os ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        copied += n
                        if (copied > MAX_FILE) throw IllegalArgumentException("too_big")
                        os.write(buf, 0, n)
                    }
                }
            }
        } catch (e: Exception) {
            out.delete()
            throw e
        }
        if (copied <= 0) {
            out.delete()
            throw IllegalArgumentException("bad_file")
        }
        val mime = (cr.getType(uri) ?: "application/octet-stream").take(40)
        return mapOf(
            "kind" to "file", "path" to out.absolutePath, "mime" to mime,
            "name" to (Chat.safeName(name) ?: "ملف"), "w" to 0, "h" to 0, "dur" to 0, "size" to copied,
        )
    }

    /** ملف مفكوك بمجلد مؤقت باسمه الأصلي، لتطبيق تاني يفتحه (عبر FileProvider). */
    fun openCopy(ctx: Context, plain: File, name: String): File {
        val dir = File(openDir(ctx), UUID.randomUUID().toString()).apply { mkdirs() }
        val dest = File(dir, name)
        if (!plain.renameTo(dest)) {
            plain.copyTo(dest, overwrite = true)
            plain.delete()
        }
        return dest
    }

    /** نسخة بمجلد التنزيلات (Download/Rasil). المستخدم طلبها بإيده. */
    fun saveToDownloads(ctx: Context, plain: File, name: String, mime: String): Boolean {
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                val values = android.content.ContentValues().apply {
                    put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(android.provider.MediaStore.MediaColumns.MIME_TYPE, mime.ifEmpty { "application/octet-stream" })
                    put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH, "Download/Rasil")
                    put(android.provider.MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = ctx.contentResolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: return false
                ctx.contentResolver.openOutputStream(uri)?.use { os -> plain.inputStream().use { it.copyTo(os) } }
                values.clear()
                values.put(android.provider.MediaStore.MediaColumns.IS_PENDING, 0)
                ctx.contentResolver.update(uri, values, null, null)
            } else {
                @Suppress("DEPRECATION")
                val base = android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_DOWNLOADS)
                val dir = File(base, "Rasil").apply { mkdirs() }
                var out = File(dir, name)
                var i = 1
                while (out.exists() && i < 100) {
                    out = File(dir, "(${i++}) $name")
                }
                plain.inputStream().use { input -> out.outputStream().use { input.copyTo(it) } }
            }
            return true
        } catch (e: Exception) {
            return false
        } finally {
            plain.delete()
        }
    }

    private class VideoInfo(val dur: Long, val thumb: String?, val w: Int, val h: Int, val fps: Float)

    /** مدة الفيديو، صورته المصغّرة، دقته وإطاراته. */
    private fun videoInfo(ctx: Context, uri: Uri): VideoInfo? {
        val mmr = MediaMetadataRetriever()
        return try {
            mmr.setDataSource(ctx, uri)
            val d = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            val t = mmr.getFrameAtTime(0)?.let { f -> thumbOf(f).also { f.recycle() } }
            val w = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 1280
            val h = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 720
            val fps = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_CAPTURE_FRAMERATE)?.toFloatOrNull()
                ?.takeIf { it in 1f..240f } ?: 30f
            VideoInfo(d, t, w, h, fps)
        } catch (e: Exception) {
            null
        } finally {
            try {
                mmr.release()
            } catch (_: Exception) {
            }
        }
    }

    /** فيديو ← H.264 مضغوط (على الخيط الرئيسي، بالخلفية). done(نتيجة، أو خطأ). */
    fun prepareVideo(ctx: Context, uri: Uri, done: (Map<String, Any?>?, String?) -> Unit) {
        val info = videoInfo(ctx, uri) ?: return done(null, "bad_video")
        val dur = info.dur
        val thumb = info.thumb
        // معدّل حسب الدقة الأصلية (~٠٫٠٦ بت/بكسل)، وبينزل إذا لازم ليضل الملف تحت الحد
        val q = quality(ctx)
        // أقصر ضلع حسب الجودة (عالية = الأصلية)
        val shortSide = minOf(info.w, info.h)
        val maxShort = when (q) {
            "low" -> 480
            "medium" -> 1080
            else -> Int.MAX_VALUE
        }
        val scale = if (shortSide > maxShort) maxShort.toDouble() / shortSide else 1.0
        val outPixels = (info.w * scale) * (info.h * scale)
        val fps = minOf(info.fps, if (q == "low") 30f else 60f)
        val bpp = if (q == "low") 0.045 else 0.06
        val wanted = (outPixels * fps * bpp).toLong()
            .coerceIn(if (q == "low") 500_000L else 1_200_000L, if (q == "low") 1_200_000L else 8_000_000L)
        val budget = ((MAX_FILE * 8 * 0.9) / maxOf(dur / 1000.0, 1.0) - 96_000).toLong()
        val videoBitrate = minOf(wanted, budget).coerceAtLeast(600_000L).toInt()
        if (dur <= 0) return done(null, "bad_video")
        if (dur > MAX_VIDEO_MS + 1000) return done(null, "too_long")
        val out = File(prepDir(ctx), UUID.randomUUID().toString() + ".mp4")
        Handler(Looper.getMainLooper()).post {
            try {
                val encoders = DefaultEncoderFactory.Builder(ctx.applicationContext)
                    .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(videoBitrate).build())
                    .setRequestedAudioEncoderSettings(AudioEncoderSettings.Builder().setBitrate(96_000).build())
                    .build()
                val transformer = Transformer.Builder(ctx.applicationContext)
                    .setVideoMimeType(MimeTypes.VIDEO_H264)
                    .setAudioMimeType(MimeTypes.AUDIO_AAC)
                    .setEncoderFactory(encoders)
                    .addListener(object : Transformer.Listener {
                        override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                            if (out.length() <= 0) return done(null, "video_failed")
                            if (out.length() > MAX_FILE) {
                                out.delete()
                                return done(null, "too_big")
                            }
                            done(
                                mapOf(
                                    "kind" to "video", "path" to out.absolutePath, "mime" to "video/mp4",
                                    "w" to exportResult.width, "h" to exportResult.height, "dur" to dur,
                                    "thumb" to thumb, "size" to out.length(),
                                ),
                                null,
                            )
                        }

                        override fun onError(
                            composition: Composition,
                            exportResult: ExportResult,
                            exportException: ExportException,
                        ) {
                            out.delete()
                            done(null, "video_failed")
                        }
                    })
                    .build()
                // بدون تصغير: الدقة والإطارات الأصلية
                val item = if (scale < 1.0) {
                    EditedMediaItem.Builder(MediaItem.fromUri(uri))
                        .setEffects(Effects(listOf(), listOf(Presentation.createForShortSide(maxShort))))
                        .build()
                } else {
                    EditedMediaItem.Builder(MediaItem.fromUri(uri)).build()
                }
                transformer.start(item, out.absolutePath)
            } catch (e: Exception) {
                out.delete()
                done(null, "video_failed")
            }
        }
    }

    // ───────────── تسجيل الصوت ─────────────

    private var recorder: MediaRecorder? = null
    private var recFile: File? = null
    private var recStart = 0L

    fun recordStart(ctx: Context) {
        recordStop(cancel = true)
        val f = File(prepDir(ctx), UUID.randomUUID().toString() + ".m4a")
        @Suppress("DEPRECATION")
        val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(ctx) else MediaRecorder()
        try {
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioChannels(1)
            r.setAudioSamplingRate(32_000)
            r.setAudioEncodingBitRate(32_000)
            r.setMaxDuration(MAX_VOICE_MS.toInt())
            r.setOutputFile(f.absolutePath)
            r.prepare()
            r.start()
        } catch (e: Exception) {
            r.release()
            f.delete()
            throw IllegalStateException("record_failed")
        }
        recorder = r
        recFile = f
        recStart = SystemClock.elapsedRealtime()
    }

    /** مستوى الصوت هلأ (0..1) لرسم الموجة. */
    fun recordLevel(): Double = try {
        (recorder?.maxAmplitude ?: 0) / 32767.0
    } catch (_: Exception) {
        0.0
    }

    fun recordStop(cancel: Boolean): Map<String, Any?>? {
        val r = recorder ?: return null
        val f = recFile
        val dur = SystemClock.elapsedRealtime() - recStart
        recorder = null
        recFile = null
        var ok = true
        try {
            r.stop()
        } catch (_: Exception) {
            ok = false // أقصر من اللازم أو ما في صوت
        }
        r.release()
        if (f == null) return null
        if (cancel || !ok || dur < 800 || f.length() == 0L) {
            f.delete()
            return null
        }
        return mapOf(
            "kind" to "voice", "path" to f.absolutePath, "mime" to "audio/mp4",
            "w" to 0, "h" to 0, "dur" to minOf(dur, MAX_VOICE_MS), "thumb" to null, "size" to f.length(),
        )
    }

    // ───────────── تشغيل الصوت ─────────────

    private var player: MediaPlayer? = null
    private var playingId: String? = null
    private var playFile: File? = null

    // لاسلكي وصل هلأ: مشغّل لحاله فيه مؤثرات (WalkiePlayer). وحدة من التنتين بس بتكون شغّالة.
    private var walkie: WalkiePlayer? = null

    @Synchronized
    fun playWalkie(ctx: Context, id: String, file: File, clear: Boolean): Boolean {
        stop()
        lateinit var w: WalkiePlayer
        w = WalkiePlayer(file, clear) { ok -> walkieEnded(ctx, w, id, file, ok) }
        walkie = w
        playingId = id
        playFile = file
        w.start()
        return true
    }

    @Synchronized
    private fun walkieEnded(ctx: Context, w: WalkiePlayer, id: String, file: File, ok: Boolean) {
        if (walkie !== w) return // بلّش غيره
        if (ok) {
            stop()
        } else {
            // المؤثرات ما اشتغلت على هالموبايل: الصوت العادي أحسن من ولا شي
            walkie = null
            playFile = null
            play(ctx, id, file, 0)
        }
    }

    /** فتح/سكّر محادثة المرسل والصوت شغّال. */
    @Synchronized
    fun walkieClear(clear: Boolean) {
        walkie?.clear = clear
    }

    @Synchronized
    fun play(ctx: Context, id: String, file: File, from: Int): Boolean {
        stop()
        val p = MediaPlayer()
        return try {
            p.setDataSource(file.absolutePath)
            p.prepare()
            if (from > 0 && from < p.duration) p.seekTo(from)
            p.setOnCompletionListener { stop() }
            p.start()
            player = p
            playingId = id
            playFile = file
            true
        } catch (e: Exception) {
            p.release()
            file.delete()
            false
        }
    }

    @Synchronized
    fun pause() {
        walkie?.pause()
        try {
            player?.pause()
        } catch (_: Exception) {
        }
    }

    @Synchronized
    fun resume() {
        walkie?.resume()
        try {
            player?.start()
        } catch (_: Exception) {
        }
    }

    @Synchronized
    fun seek(ms: Int) {
        if (walkie != null) return // لاسلكي حي: ما فيه تقديم (بعد ما يخلص بيصير رسالة عادية)
        try {
            player?.seekTo(ms)
        } catch (_: Exception) {
        }
    }

    @Synchronized
    fun stop() {
        walkie?.stop()
        walkie = null
        val p = player
        player = null
        playingId = null
        try {
            p?.stop()
        } catch (_: Exception) {
        }
        p?.release()
        playFile?.delete() // النسخة المفكوكة المؤقتة ما بتضل
        playFile = null
    }

    // ───────────── الدفعة ٢: حفظ بالمعرض ─────────────

    /**
     * بيحفظ نسخة غير مشفّرة بمعرض الموبايل (Pictures/Rasil أو Movies/Rasil).
     * هي نسخة لبرّا التطبيق: المستخدم طلبها بإيده.
     */
    fun saveToGallery(ctx: Context, plain: File, video: Boolean): Boolean {
        try {
            val name = "Rasil_" + System.currentTimeMillis() + if (video) ".mp4" else ".jpg"
            val mime = if (video) "video/mp4" else "image/jpeg"
            if (Build.VERSION.SDK_INT >= 29) {
                val values = android.content.ContentValues().apply {
                    put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(android.provider.MediaStore.MediaColumns.MIME_TYPE, mime)
                    put(
                        android.provider.MediaStore.MediaColumns.RELATIVE_PATH,
                        if (video) "Movies/Rasil" else "Pictures/Rasil",
                    )
                    put(android.provider.MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val collection = if (video) {
                    android.provider.MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                } else {
                    android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                }
                val uri = ctx.contentResolver.insert(collection, values) ?: return false
                ctx.contentResolver.openOutputStream(uri)?.use { os -> plain.inputStream().use { it.copyTo(os) } }
                values.clear()
                values.put(android.provider.MediaStore.MediaColumns.IS_PENDING, 0)
                ctx.contentResolver.update(uri, values, null, null)
            } else {
                @Suppress("DEPRECATION")
                val base = android.os.Environment.getExternalStoragePublicDirectory(
                    if (video) android.os.Environment.DIRECTORY_MOVIES else android.os.Environment.DIRECTORY_PICTURES,
                )
                val dir = File(base, "Rasil").apply { mkdirs() }
                val out = File(dir, name)
                plain.inputStream().use { input -> out.outputStream().use { input.copyTo(it) } }
                android.media.MediaScannerConnection.scanFile(ctx, arrayOf(out.absolutePath), arrayOf(mime), null)
            }
            return true
        } catch (e: Exception) {
            return false
        } finally {
            plain.delete()
        }
    }

    // ───────────── الدفعة ٣: رنين المكالمة والتطبيق مفتوح ─────────────

    private var ringtone: android.media.Ringtone? = null

    fun ring(ctx: Context, on: Boolean) {
        try {
            ringtone?.stop()
        } catch (_: Exception) {
        }
        ringtone = null
        val vib = ctx.getSystemService(Context.VIBRATOR_SERVICE) as? android.os.Vibrator
        if (!on) {
            vib?.cancel()
            return
        }
        try {
            val uri = android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_RINGTONE)
            ringtone = android.media.RingtoneManager.getRingtone(ctx, uri)?.also {
                if (Build.VERSION.SDK_INT >= 28) it.isLooping = true
                it.play()
            }
        } catch (_: Exception) {
        }
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                vib?.vibrate(android.os.VibrationEffect.createWaveform(longArrayOf(0, 800, 800), 0))
            } else {
                @Suppress("DEPRECATION")
                vib?.vibrate(longArrayOf(0, 800, 800), 0)
            }
        } catch (_: Exception) {
        }
    }

    @Synchronized
    fun playState(): Map<String, Any?> {
        walkie?.let {
            return mapOf("id" to playingId, "pos" to it.positionMs, "dur" to it.durationMs, "playing" to it.playing)
        }
        val p = player ?: return mapOf("id" to null)
        return try {
            mapOf("id" to playingId, "pos" to p.currentPosition, "dur" to p.duration, "playing" to p.isPlaying)
        } catch (_: Exception) {
            mapOf("id" to null)
        }
    }
}
