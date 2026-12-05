package app.rasil

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference

/**
 * شاشة «مكالمة واردة» وهي بتطلع فوق قفل الشاشة (الدفعة ٣).
 *
 * شاشة صغيرة أصلية (مش فلاتر): بتنفتح فوراً حتى لو الموبايل مقفول بكلمة سر،
 * لأنو `showWhenLocked` و`turnScreenOn` محطوطين بملف الـ Manifest نفسه.
 * رد ← بتفتح التطبيق على المكالمة (فوق القفل كمان). رفض ← بيرفض من الخلفية.
 * ما في أي محتوى خاص هون غير اسم المتصل (متل أي تطبيق مكالمات).
 */
class IncomingCallActivity : Activity() {

    companion object {
        private var current: WeakReference<IncomingCallActivity>? = null

        /** المتصل لغى، أو انرد من مكان تاني: منسكّر الشاشة. */
        fun close() {
            current?.get()?.let { a -> a.runOnUiThread { a.finish() } }
        }
    }

    private var from = ""
    private var cid = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        current = WeakReference(this)
        if (Build.VERSION.SDK_INT < 27) {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        from = intent.getStringExtra("from") ?: ""
        cid = intent.getStringExtra("cid") ?: ""
        val video = intent.getBooleanExtra("video", false)
        val name = intent.getStringExtra("name") ?: "رَسيل"
        if (from.isEmpty()) {
            finish()
            return
        }

        val d = resources.displayMetrics.density
        fun px(v: Int) = (v * d).toInt()
        fun circle(color: Int) = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(color)
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(Color.rgb(11, 20, 38))
            setPadding(px(24), px(96), px(24), px(64))
            layoutDirection = android.view.View.LAYOUT_DIRECTION_RTL
        }
        val avatar = TextView(this).apply {
            text = name.replace(Regex("[+\\s]"), "").take(1).ifEmpty { "ر" }
            textSize = 40f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            background = circle(Color.rgb(47, 123, 255))
        }
        root.addView(avatar, LinearLayout.LayoutParams(px(110), px(110)))
        root.addView(TextView(this).apply {
            text = name
            textSize = 26f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setPadding(0, px(20), 0, px(6))
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        root.addView(TextView(this).apply {
            text = if (video) "مكالمة فيديو واردة…" else "مكالمة صوتية واردة…"
            textSize = 16f
            setTextColor(Color.argb(180, 255, 255, 255))
            gravity = Gravity.CENTER
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        root.addView(TextView(this).apply {
            text = "🔒 مشفّرة من طرف لطرف"
            textSize = 12f
            setTextColor(Color.argb(140, 255, 255, 255))
            gravity = Gravity.CENTER
            setPadding(0, px(8), 0, 0)
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        root.addView(android.view.View(this), LinearLayout.LayoutParams(1, 0, 1f))

        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        fun button(label: String, color: Int, onTap: () -> Unit) = Button(this).apply {
            text = label
            textSize = 16f
            setTextColor(Color.WHITE)
            isAllCaps = false
            background = circle(color)
            setOnClickListener { onTap() }
        }
        val lp = LinearLayout.LayoutParams(px(84), px(84)).apply { setMargins(px(36), 0, px(36), 0) }
        row.addView(button("رد", Color.rgb(46, 173, 91)) { accept() }, lp)
        row.addView(button("رفض", Color.rgb(217, 68, 59)) { decline() }, lp)
        root.addView(row, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        setContentView(root)
    }

    private fun accept() {
        Push.cancelCall(applicationContext)
        startActivity(
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("call", "accept"),
        )
        finish()
    }

    private fun decline() {
        val ctx = applicationContext
        val f = from
        val c = cid
        Thread { Push.declineFromNotification(ctx, f, c) }.start()
        finish()
    }

    override fun onDestroy() {
        if (current?.get() === this) current = null
        super.onDestroy()
    }
}
