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
 * 3. منبعت علامة «وصلت» من الخلفية، ومنعرض إشعار متل واتساب: اسم المرسل ونص الرسائل.
 *    عالشاشة المقفولة النص بيتخبّى (حسب إعدادات الموبايل).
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

    private class Pulled(val msgs: List<JSONObject>, val more: Boolean, val sent: List<JSONObject>)

    private fun post(id: String, secret: String, ack: List<String>, send: JSONObject?): Pulled? {
        val conn = URL("$SERVER/v1/inbox").openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 15000
            conn.readTimeout = 20000
            conn.doOutput = true
            val auth = Base64.encodeToString("$id:$secret".toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
            conn.setRequestProperty("authorization", "Basic $auth")
            conn.setRequestProperty("content-type", "application/json")
            val req = JSONObject().put("ack", JSONArray(ack))
            if (send != null) req.put("send", JSONArray().put(send))
            conn.outputStream.use { it.write(req.toString().toByteArray(Charsets.UTF_8)) }
            if (conn.responseCode != 200) return null
            val text = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            val j = JSONObject(text)
            fun list(k: String): List<JSONObject> {
                val arr = j.optJSONArray(k) ?: return emptyList()
                return (0 until arr.length()).map { arr.getJSONObject(it) }
            }
            return Pulled(list("msgs"), j.optBoolean("more"), list("sent"))
        } finally {
            conn.disconnect()
        }
    }

    private val permanentErrors = setOf("not_on_rasil", "bad_to", "bad_body", "bad_id")

    /**
     * التنبيه وصل:
     * 1. منسحب كل الرسائل الناطرة، منفكّها ومنحفظها.
     * 2. منبعت يلي ناطر عنا (أهمها علامة «وصلت»، فالمرسل بيشوف الصحّين فوراً
     *    حتى لو ما فتحنا التطبيق). الـ ack الأخير بيروح مع أول رسالة (طلب أقل).
     * 3. منعرض الإشعار.
     * synchronized: إذا إجا تنبيهين ورا بعض، التاني بيستنّى الأول.
     */
    @Synchronized
    fun fetchAndNotify(ctx: Context) {
        // التطبيق مفتوح قدّام المستخدم: الاتصال الدايم بيستلم الرسائل هو (بالترتيب،
        // ومع معرفة المحادثة المفتوحة). ما منستلم من هون حتى ما يصير تضارب.
        if (visible && onChanged != null) {
            onChanged?.invoke()
            return
        }
        val creds = try {
            Vault.credentials(ctx)
        } catch (e: Exception) {
            null
        } ?: return
        val id = creds["account_id"] ?: return
        val secret = creds["auth_secret"] ?: return

        // ١. الاستلام
        val newFrom = LinkedHashSet<String>()
        val touched = LinkedHashSet<String>()
        var ack = listOf<String>()
        var rounds = 0
        while (rounds++ < MAX_ROUNDS) {
            val r = try {
                post(id, secret, ack, null)
            } catch (e: Exception) {
                null
            } ?: break
            ack = emptyList()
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
                    // انحذفت أو انعدّلت: منحدّث إشعاره (بلا صوت)
                    "delete", "edit" -> touched.add(from)
                }
                got.add(mid)
            }
            ack = got
            // إذا ما في ولا وحدة جديدة، أو خلصت الدفعات، منوقف
            if (got.isEmpty() || !r.more) break
        }

        // ٢. الإرسال من الخلفية (وحدة ورا التانية، ١٠ بالكتير)
        var sends = 0
        while (sends++ < 10) {
            val row = try {
                Chat.nextOutgoing(ctx)
            } catch (e: Exception) {
                null
            } ?: break
            // ما في جلسة: بدها جلب مفاتيح، بتنعمل لما ينفتح التطبيق
            if (row["need_session"] == true) break
            val mid = row["id"] as? String ?: break
            val msg = JSONObject()
                .put("id", mid)
                .put("to", row["peer"] as? String ?: break)
                .put("body", row["body"] as? String ?: break)
            if (row["push"] == false) msg.put("push", false)
            val r = try {
                post(id, secret, ack, msg)
            } catch (e: Exception) {
                null
            } ?: break
            ack = emptyList()
            val res = r.sent.firstOrNull() ?: break
            try {
                if (res.optBoolean("ok")) {
                    Chat.markSent(ctx, mid)
                } else if (res.optString("error") in permanentErrors) {
                    Chat.markFailed(ctx, mid)
                } else {
                    break // «جرّب بعدين»: التطبيق بيكمّل لما ينفتح
                }
            } catch (e: Exception) {
                break
            }
        }

        // إذا لسا في ack ما انبعت (ما كان في شي نبعته)
        if (ack.isNotEmpty()) {
            try {
                post(id, secret, ack, null)
            } catch (_: Exception) {
            }
        }

        if (newFrom.isEmpty() && touched.isEmpty()) return
        onChanged?.invoke()
        if (!visible) {
            for (peer in newFrom) show(ctx, peer, alert = true)
            for (peer in touched) if (peer !in newFrom) show(ctx, peer, alert = false)
        }
    }

    /** المستخدم قرأ المحادثة: منشيل إشعارها. */
    fun cancel(ctx: Context, peer: String) {
        try {
            ctx.getSystemService(NotificationManager::class.java)?.cancel(peer.hashCode())
        } catch (_: Exception) {
        }
    }

    private fun countText(n: Int): String = when {
        n <= 1 -> "رسالة جديدة"
        n == 2 -> "رسالتان جديدتان"
        n <= 10 -> "$n رسائل جديدة"
        else -> "$n رسالة جديدة"
    }

    @Suppress("DEPRECATION")
    private fun builder(ctx: Context): android.app.Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) {
            android.app.Notification.Builder(ctx, CHANNEL)
        } else {
            android.app.Notification.Builder(ctx).setPriority(android.app.Notification.PRIORITY_HIGH)
        }

    /**
     * إشعار متل واتساب: اسم المرسل، ونص آخر الرسائل يلي ما انقرت (لحد ٦ سطور).
     * عالشاشة المقفولة بيبيّن «رسالة جديدة» بس (بدون النص)، حسب إعدادات الموبايل.
     */
    private fun show(ctx: Context, peer: String, alert: Boolean) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val c = try {
            Chat.contact(ctx, peer)
        } catch (e: Exception) {
            null
        }
        val (lines, total) = try {
            Chat.unreadPreview(ctx, peer, 6)
        } catch (e: Exception) {
            emptyList<String>() to 0
        }
        if (lines.isEmpty() || total <= 0) {
            cancel(ctx, peer) // ما ضل شي جديد (انحذف): منشيل الإشعار
            return
        }
        // محظور أو طلب مراسلة متجاهل: ما في إشعار. طلب جديد: عنوانه بيقول إنو طلب
        val state = (c?.get("state") as? Int) ?: Chat.STATE_OK
        if (state == Chat.STATE_BLOCKED) return
        val title = (c?.get("name") as? String)?.takeIf { it.isNotBlank() }
            ?: (c?.get("phone") as? String)
            ?: "رَسيل"
        val shownTitle = if (state == Chat.STATE_REQUEST) "طلب مراسلة: $title" else title
        val clean = lines.map { it.replace('\n', ' ').take(300) }

        val open = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("peer", peer)
        val pi = PendingIntent.getActivity(
            ctx,
            peer.hashCode(),
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        // نسخة الشاشة المقفولة: بدون نص الرسائل
        val public = builder(ctx)
            .setSmallIcon(R.drawable.ic_stat_rasil)
            .setColor(0xFF2F7BFF.toInt())
            .setContentTitle("رَسيل")
            .setContentText(countText(total))
            .build()

        val b = builder(ctx)
            .setSmallIcon(R.drawable.ic_stat_rasil)
            .setColor(0xFF2F7BFF.toInt())
            .setContentTitle(shownTitle)
            .setContentText(clean.last())
            .setOnlyAlertOnce(!alert)
            .setNumber(total)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .setCategory(android.app.Notification.CATEGORY_MESSAGE)
            .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
        if (clean.size > 1 || total > 1) {
            val style = android.app.Notification.InboxStyle().setBigContentTitle(shownTitle)
            for (line in clean) style.addLine(line)
            if (total > clean.size) style.setSummaryText(countText(total))
            b.setStyle(style)
        } else {
            b.setStyle(android.app.Notification.BigTextStyle().bigText(clean.last()))
        }
        try {
            ctx.getSystemService(NotificationManager::class.java)?.notify(peer.hashCode(), b.build())
        } catch (_: SecurityException) {
        }
    }
}
