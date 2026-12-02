package app.rasil

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Base64
import android.util.Log
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * الإشعارات (المرحلة ١.٧).
 *
 * كيف بتشتغل:
 * 1. السيرفر بيبعت «تنبيه فاضي» عبر FCM (ولا نص ولا اسم ولا رقم) لما توصل رسالة
 *    والتطبيق مسكّر.
 * 2. هالتنبيه بيصحّي التطبيق بالخلفية (PushService)، فمنسحب الرسائل من الصندوق
 *    (POST /v1/inbox)، منفكّها هون على الموبايل، ومنحفظها بالخزنة.
 * 3. منعرض إشعار «رسالة جديدة» باسم المرسل. نص الرسالة ما بيطلع بالإشعار (خصوصية).
 *
 * إعدادات Firebase بتجي من GitHub Secrets وقت البناء (BuildConfig). إذا مش موجودة،
 * التطبيق بيشتغل عادي بدون إشعارات.
 */
object Push {

    private const val TAG = "RasilPush"
    private const val SERVER = "https://rasil-server.rasil-app.workers.dev"
    private const val CHANNEL = "messages"
    private const val MAX_ROUNDS = 8 // ٨ دفعات × ٥٠ رسالة بالكتير لكل تنبيه

    /** التطبيق قدّام المستخدم هلأ؟ (وقتها ما منعرض إشعار، بس منحدّث الشاشة) */
    @Volatile
    var visible = false

    /** بتنادي فلاتر لتعيد قراءة المحادثات (بتنحط من MainActivity). */
    @Volatile
    var onChanged: (() -> Unit)? = null

    val enabled: Boolean
        get() = BuildConfig.FIREBASE_APP_ID.isNotEmpty() &&
            BuildConfig.FIREBASE_API_KEY.isNotEmpty() &&
            BuildConfig.FIREBASE_PROJECT_ID.isNotEmpty() &&
            BuildConfig.FIREBASE_SENDER_ID.isNotEmpty()

    /** بيبلّش Firebase (مرة وحدة، من RasilApp). */
    fun init(ctx: Context) {
        appCtx = ctx.applicationContext
        createChannel(ctx)
        if (!enabled) return
        try {
            if (FirebaseApp.getApps(ctx).isEmpty()) {
                val options = FirebaseOptions.Builder()
                    .setApplicationId(BuildConfig.FIREBASE_APP_ID)
                    .setApiKey(BuildConfig.FIREBASE_API_KEY)
                    .setProjectId(BuildConfig.FIREBASE_PROJECT_ID)
                    .setGcmSenderId(BuildConfig.FIREBASE_SENDER_ID)
                    .build()
                FirebaseApp.initializeApp(ctx, options)
            }
        } catch (e: Exception) {
            Log.w(TAG, "firebase init: ${e.javaClass.simpleName}")
        }
    }

    @Volatile
    private var appCtx: Context? = null

    /** رمز FCM لهالموبايل (لحتى نبعته للسيرفر). null إذا الإشعارات مطفية. */
    fun token(done: (String?) -> Unit) {
        val ctx = appCtx
        if (ctx == null || !enabled || FirebaseApp.getApps(ctx).isEmpty()) {
            done(null)
            return
        }
        try {
            FirebaseMessaging.getInstance().token.addOnCompleteListener { t ->
                done(if (t.isSuccessful) t.result else null)
            }
        } catch (e: Exception) {
            done(null)
        }
    }

    /** أندرويد ١٣ وأحدث: لازم المستخدم يوافق على الإشعارات. منسأله مرة. */
    fun askPermission(activity: Activity) {
        if (Build.VERSION.SDK_INT < 33) return
        if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        val prefs = activity.getSharedPreferences("push", Context.MODE_PRIVATE)
        if (prefs.getBoolean("asked", false)) return
        prefs.edit().putBoolean("asked", true).apply()
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 71)
    }

    private fun createChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        if (nm.getNotificationChannel(CHANNEL) != null) return
        val ch = NotificationChannel(CHANNEL, "الرسائل", NotificationManager.IMPORTANCE_HIGH)
        ch.description = "إشعار عند وصول رسالة جديدة"
        nm.createNotificationChannel(ch)
    }

    fun clearAll(ctx: Context) {
        try {
            ctx.getSystemService(NotificationManager::class.java)?.cancelAll()
        } catch (_: Exception) {
        }
    }

    // ───────────── بعد التنبيه: سحب الرسائل وفكّها ─────────────

    private class Pulled(val msgs: List<JSONObject>, val more: Boolean)

    private fun pull(id: String, secret: String, ack: List<String>): Pulled? {
        val conn = URL("$SERVER/v1/inbox").openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 15000
            conn.readTimeout = 20000
            conn.doOutput = true
            val auth = Base64.encodeToString("$id:$secret".toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
            conn.setRequestProperty("authorization", "Basic $auth")
            conn.setRequestProperty("content-type", "application/json")
            val body = JSONObject().put("ack", JSONArray(ack)).toString().toByteArray(Charsets.UTF_8)
            conn.outputStream.use { it.write(body) }
            if (conn.responseCode != 200) return null
            val text = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            val j = JSONObject(text)
            val arr = j.optJSONArray("msgs") ?: JSONArray()
            return Pulled((0 until arr.length()).map { arr.getJSONObject(it) }, j.optBoolean("more"))
        } finally {
            conn.disconnect()
        }
    }

    /**
     * التنبيه وصل: منسحب كل الرسائل الناطرة، منفكّها ومنحفظها، ومنعرض إشعار.
     * synchronized: إذا إجا تنبيهين ورا بعض، التاني بيستنّى الأول.
     */
    @Synchronized
    fun fetchAndNotify(ctx: Context) {
        val creds = try {
            Vault.credentials(ctx)
        } catch (e: Exception) {
            null
        } ?: return
        val id = creds["account_id"] ?: return
        val secret = creds["auth_secret"] ?: return

        val newFrom = LinkedHashSet<String>()
        var ack = listOf<String>()
        var rounds = 0
        while (rounds++ < MAX_ROUNDS) {
            val r = try {
                pull(id, secret, ack)
            } catch (e: Exception) {
                null
            } ?: break
            if (r.msgs.isEmpty()) break
            val got = mutableListOf<String>()
            for (m in r.msgs) {
                val mid = m.optString("id")
                val from = m.optString("from")
                val body = m.optString("body")
                if (mid.isEmpty()) continue
                val res = try {
                    Chat.receive(ctx, from, mid, body, null)
                } catch (e: Exception) {
                    continue // ما انحفظت: بلا ack، بترجع توصل
                }
                when (res["kind"]) {
                    // ما قدرنا نفكها: منتركها بالصندوق، والتطبيق لما ينفتح بيصلّح الجلسة
                    "bad" -> continue
                    "text" -> newFrom.add(from)
                }
                got.add(mid)
            }
            ack = got
            // إذا ما في ولا وحدة جديدة نأكّدها، ما في داعي نكمّل (تفادي الدوران)
            if (got.isEmpty()) break
            if (!r.more) {
                // آخر دفعة: منأكّد يلي استلمناه وخلصنا
                try {
                    pull(id, secret, ack)
                } catch (_: Exception) {
                }
                break
            }
        }

        if (newFrom.isEmpty()) return
        onChanged?.invoke()
        if (!visible) for (peer in newFrom) show(ctx, peer)
    }

    private fun countText(n: Int): String = when {
        n <= 1 -> "رسالة جديدة"
        n == 2 -> "رسالتان جديدتان"
        n <= 10 -> "$n رسائل جديدة"
        else -> "$n رسالة جديدة"
    }

    private fun show(ctx: Context, peer: String) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val c = try {
            Chat.contact(ctx, peer)
        } catch (e: Exception) {
            null
        }
        val unread = (c?.get("unread") as? Int) ?: 1
        if (unread <= 0) return
        val title = (c?.get("name") as? String)?.takeIf { it.isNotBlank() }
            ?: (c?.get("phone") as? String)
            ?: "رَسيل"

        val open = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("peer", peer)
        val pi = PendingIntent.getActivity(
            ctx,
            peer.hashCode(),
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) {
            android.app.Notification.Builder(ctx, CHANNEL)
        } else {
            android.app.Notification.Builder(ctx).setPriority(android.app.Notification.PRIORITY_HIGH)
        }
        val n = b.setSmallIcon(R.drawable.ic_stat_rasil)
            .setColor(0xFF2F7BFF.toInt())
            .setContentTitle(title)
            .setContentText(countText(unread))
            .setNumber(unread)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .setCategory(android.app.Notification.CATEGORY_MESSAGE)
            .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
            .build()
        try {
            ctx.getSystemService(NotificationManager::class.java)?.notify(peer.hashCode(), n)
        } catch (_: SecurityException) {
        }
    }
}
