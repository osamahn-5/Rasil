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

    private class Pulled(
        val msgs: List<JSONObject>,
        val more: Boolean,
        val sent: List<JSONObject>,
        val ring: JSONObject?,
        val gp: List<String> = emptyList(),
    )

    private fun post(id: String, secret: String, ack: List<String>, send: JSONObject?, call: JSONObject? = null): Pulled? {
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
            if (call != null) req.put("call", JSONArray().put(call))
            conn.outputStream.use { it.write(req.toString().toByteArray(Charsets.UTF_8)) }
            if (conn.responseCode != 200) return null
            val text = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            val j = JSONObject(text)
            fun list(k: String): List<JSONObject> {
                val arr = j.optJSONArray(k) ?: return emptyList()
                return (0 until arr.length()).map { arr.getJSONObject(it) }
            }
            val gp = j.optJSONArray("gp")?.let { a -> (0 until a.length()).map { a.optString(it) } }
                ?.filter { Groups.isGroup(it) } ?: emptyList()
            return Pulled(list("msgs"), j.optBoolean("more"), list("sent"), j.optJSONObject("ring"), gp)
        } finally {
            conn.disconnect()
        }
    }

    /** الدفعة ٦: سحب رسائل مجموعة من الخلفية. null إذا فشل. */
    private fun pullGroup(id: String, secret: String, g: String, after: Long): Pair<List<JSONObject>, Boolean>? {
        val conn = URL("$SERVER/v1/groups/pull").openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 15000
            conn.readTimeout = 20000
            conn.doOutput = true
            val auth = Base64.encodeToString("$id:$secret".toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
            conn.setRequestProperty("authorization", "Basic $auth")
            conn.setRequestProperty("content-type", "application/json")
            conn.outputStream.use { it.write(JSONObject().put("g", g).put("after", after).toString().toByteArray(Charsets.UTF_8)) }
            if (conn.responseCode == 404) return emptyList<JSONObject>() to false // ما عدت عضو
            if (conn.responseCode != 200) return null
            val j = JSONObject(conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() })
            val arr = j.optJSONArray("msgs") ?: return emptyList<JSONObject>() to false
            return (0 until arr.length()).map { arr.getJSONObject(it) } to j.optBoolean("more")
        } finally {
            conn.disconnect()
        }
    }

    private fun jsonToMap(o: JSONObject): Map<String, Any?> {
        val out = mutableMapOf<String, Any?>()
        for (k in o.keys()) {
            val v = o.opt(k)
            out[k] = when (v) {
                is JSONArray -> (0 until v.length()).map { v.opt(it) }
                JSONObject.NULL -> null
                else -> v
            }
        }
        return out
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
        val turns = LinkedHashMap<String, String>()
        var played = false // حركة لعبة بلا إشعار: الشاشة لازم تتحدّث
        val mtRounds = LinkedHashMap<String, String>() // مجموعة ← لعبة متخفّي فيها شي إلي
        var ack = listOf<String>()
        var rounds = 0
        val groupsToPull = LinkedHashSet<String>()
        while (rounds++ < MAX_ROUNDS) {
            val r = try {
                post(id, secret, ack, null)
            } catch (e: Exception) {
                null
            } ?: break
            ack = emptyList()
            groupsToPull.addAll(r.gp)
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
                    // المرحلة ٧: لعب الطرف التاني
                    "turn" -> {
                        played = true
                        (res["text"] as? String)?.let { turns[from] = it }
                    }
                    // مفتاح مجموعة وصل وفتح رسائل كانت ناطرة
                    "gkey" -> if (((res["opened"] as? Number)?.toInt() ?: 0) > 0) (res["peer"] as? String)?.let { newFrom.add(it) }
                }
                got.add(mid)
            }
            ack = got
            // إذا ما في ولا وحدة جديدة، أو خلصت الدفعات، منوقف
            if (got.isEmpty() || !r.more) break
        }

        // ١ب. الدفعة ٦: المجموعات يلي فيها جديد (بالترتيب، من آخر رقم عندي)
        for (g in groupsToPull.take(20)) {
            var after = try {
                Groups.lastSeq(ctx, g)
            } catch (_: Exception) {
                break
            }
            var gr = 0
            while (gr++ < 5) {
                val (msgs, more) = try {
                    pullGroup(id, secret, g, after)
                } catch (_: Exception) {
                    null
                } ?: break
                for (m in msgs) {
                    val res = try {
                        Groups.receive(
                            ctx, g, m.optLong("seq"), m.optString("id"),
                            m.optString("from").ifEmpty { null }, m.optString("body").ifEmpty { null },
                            m.optJSONObject("sys")?.let { jsonToMap(it) }, null, true,
                        )
                    } catch (_: Exception) {
                        break
                    }
                    when (res["kind"]) {
                        "text" -> newFrom.add(g)
                        "delete", "edit" -> touched.add(g)
                        "turn" -> {
                            played = true
                            if (res["text"] != null) ((res["ids"] as? List<*>)?.firstOrNull() as? String)?.let { mtRounds[g] = it }
                        }
                        "joined" -> simple(ctx, g, "رَسيل", "أُضفتَ إلى مجموعة «${Chat.titleOf(ctx, g)}».")
                        "gcall" -> {
                            val at = (res["at"] as? Number)?.toLong() ?: 0L
                            if (res["mine"] != true && System.currentTimeMillis() - at < 120_000L) {
                                val video = res["video"] == true
                                simple(ctx, g, Chat.titleOf(ctx, g), if (video) "🎥 مكالمة فيديو جماعية: اضغط للانضمام" else "📞 مكالمة جماعية: اضغط للانضمام")
                            }
                        }
                    }
                }
                after = try {
                    Groups.lastSeq(ctx, g)
                } catch (_: Exception) {
                    break
                }
                if (!more || msgs.isEmpty()) break
            }
        }

        // ٢. الإرسال من الخلفية (وحدة ورا التانية، ١٠ بالكتير). رسائل المجموعات بتستنّى التطبيق
        var sends = 0
        while (sends++ < 10) {
            val row = try {
                Chat.nextOutgoing(ctx, skipGroups = true)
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

        // متخفّي: النص حسب آخر حالة (ممكن دوري مرق بنفس السحبة)
        for ((g, game) in mtRounds) {
            try {
                Mutakhaffi.notice(ctx, g, game)?.let { turns[g] = it }
            } catch (_: Exception) {
            }
        }
        if (newFrom.isEmpty() && touched.isEmpty() && turns.isEmpty() && !played) return
        onChanged?.invoke()
        if (!visible) {
            // رسالة جديدة منه كمان: إشعارها بيكفي
            for ((peer, text) in turns) if (peer !in newFrom) simple(ctx, peer, Chat.titleOf(ctx, peer), text)
            for (peer in newFrom) show(ctx, peer, alert = true)
            for (peer in touched) if (peer !in newFrom) show(ctx, peer, alert = false)
        }
    }

    // ───────────── الدفعة ٣: مكالمة واردة والتطبيق مسكّر ─────────────

    private const val CALL_CHANNEL = "calls"
    private const val CALL_NOTIFY_ID = 7_000_001
    private const val LIVE_NOTIFY_ID = 7_000_003
    private const val RING_MS = 45_000L

    /** إشارة مكالمة وصلت بالخلفية وفلاتر شغّالة (مثلاً المتصل لغى): منوصّلها إلها. */
    @Volatile
    var onCallSignal: ((String) -> Unit)? = null

    /** آخر عرض مكالمة واصل بالخلفية (فلاتر بتاخده لما تفتح). */
    @Volatile
    private var pendingCall: Pair<String, Long>? = null

    fun takePendingCall(): String? {
        val p = pendingCall ?: return null
        pendingCall = null
        return if (System.currentTimeMillis() - p.second < RING_MS) p.first else null
    }

    /** المرحلة ٧.٣: آخر دعوة سبورة أو مشاهدة وصلت بالخلفية (فلاتر بتاخدها لما تفتح). */
    @Volatile
    private var pendingLive: Pair<String, Long>? = null

    /** الدعوة وعمرها بالميلي ثانية، أو null إذا خلصت. */
    fun takePendingLive(ctx: Context): Pair<String, Long>? {
        val p = pendingLive ?: return null
        pendingLive = null
        try {
            ctx.getSystemService(NotificationManager::class.java)?.cancel(LIVE_NOTIFY_ID)
        } catch (_: Exception) {
        }
        val age = System.currentTimeMillis() - p.second
        return if (age in 0 until RING_MS) p.first to age else null
    }

    /** دعوة: إشعار عادي (بلا رنين ولا شاشة كاملة)، وبيختفي لحاله مع نهاية الدعوة. */
    private fun showLive(ctx: Context, from: String, sig: JSONObject) {
        if (sig.optString("op") != "inv") return
        val what = when (sig.optString("kind")) {
            "board" -> "دعوة إلى السبورة المشتركة"
            "watch" -> "دعوة إلى المشاهدة معاً"
            else -> return
        }
        pendingLive = JSONObject().put("from", from).put("sig", sig).toString() to System.currentTimeMillis()
        val name = try {
            Chat.titleOf(ctx, from)
        } catch (_: Exception) {
            "رَسيل"
        }
        simple(ctx, from, name, what, LIVE_NOTIFY_ID, RING_MS)
    }

    private fun createCallChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = ctx.getSystemService(NotificationManager::class.java) ?: return
        if (nm.getNotificationChannel(CALL_CHANNEL) != null) return
        val ch = NotificationChannel(CALL_CHANNEL, "المكالمات", NotificationManager.IMPORTANCE_HIGH)
        ch.description = "رنين المكالمات الواردة"
        ch.setSound(
            android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_RINGTONE),
            android.media.AudioAttributes.Builder()
                .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        ch.enableVibration(true)
        ch.vibrationPattern = longArrayOf(0, 800, 800, 800, 800)
        nm.createNotificationChannel(ch)
    }

    /**
     * تنبيه مكالمة وصل (FCM {t:'c'}): منجيب الرنّة المشفّرة من الصندوق، منفكّها،
     * ومنعرض إشعار مكالمة بشاشة كاملة (رد / رفض).
     */
    @Synchronized
    fun incomingCall(ctx: Context) {
        if (visible && onChanged != null) {
            // التطبيق مفتوح: الاتصال الدايم بيجيب الرنّة لحاله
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
        val r = try {
            post(id, secret, emptyList(), null)
        } catch (e: Exception) {
            null
        } ?: return
        val ring = r.ring ?: return
        val from = ring.optString("from")
        val plain = Chat.openSealed(ctx, from, ring.optString("body")) ?: return
        val sig = try {
            JSONObject(plain)
        } catch (_: Exception) {
            return
        }
        if (sig.optString("k") == "end") {
            // المتصل لغى قبل ما نرد: منوقّف الرنين ومنشيل الإشعار فوراً
            val pend = pendingCall
            val wasRinging = pend != null && try {
                JSONObject(pend.first).optJSONObject("sig")?.optString("cid") == sig.optString("cid")
            } catch (_: Exception) {
                false
            }
            pendingCall = null
            cancelCall(ctx)
            Media.ring(ctx, false)
            onCallSignal?.invoke(JSONObject().put("from", from).put("sig", sig).toString())
            if (wasRinging) {
                try {
                    Chat.addCallLog(ctx, from, "📞 مكالمة فائتة")
                } catch (_: Exception) {
                }
            }
            return
        }
        if (sig.optString("k") == "live") {
            showLive(ctx, from, sig)
            return
        }
        if (sig.optString("k") != "offer") return
        // منحفظه لفلاتر (من وين إجا + الإشارة)
        pendingCall = JSONObject().put("from", from).put("sig", sig).toString() to System.currentTimeMillis()
        showCall(ctx, from, sig.optBoolean("video"), sig.optString("cid"))
    }

    private fun showCall(ctx: Context, from: String, video: Boolean, cid: String) {
        createCallChannel(ctx)
        val name = try {
            Chat.titleOf(ctx, from)
        } catch (_: Exception) {
            "رَسيل"
        }
        fun open(action: String, code: Int) = PendingIntent.getActivity(
            ctx,
            code,
            Intent(ctx, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("call", action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        // شاشة «مكالمة واردة» الأصلية: بتطلع فوق القفل فوراً (حتى مع كلمة سر)
        val incoming = PendingIntent.getActivity(
            ctx,
            75,
            Intent(ctx, IncomingCallActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
                .putExtra("from", from)
                .putExtra("cid", cid)
                .putExtra("video", video)
                .putExtra("name", name),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val decline = PendingIntent.getBroadcast(
            ctx,
            73,
            Intent(ctx, CallDeclineReceiver::class.java).putExtra("from", from).putExtra("cid", cid),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        fun callBuilder() = if (Build.VERSION.SDK_INT >= 26) {
            android.app.Notification.Builder(ctx, CALL_CHANNEL)
        } else {
            android.app.Notification.Builder(ctx).setPriority(android.app.Notification.PRIORITY_MAX)
        }
        // نسخة الشاشة المقفولة: بدون اسم المتصل
        val public = callBuilder()
            .setSmallIcon(R.drawable.ic_stat_rasil)
            .setColor(0xFF2F7BFF.toInt())
            .setContentTitle("رَسيل: مكالمة واردة")
            .setCategory(android.app.Notification.CATEGORY_CALL)
            .addAction(android.app.Notification.Action.Builder(null, "رفض", decline).build())
            .addAction(android.app.Notification.Action.Builder(null, "رد", open("accept", 74)).build())
            .build()
        val b = callBuilder()
        b.setSmallIcon(R.drawable.ic_stat_rasil)
            .setColor(0xFF2F7BFF.toInt())
            .setContentTitle(name)
            .setContentText(if (video) "مكالمة فيديو واردة…" else "مكالمة صوتية واردة…")
            .setCategory(android.app.Notification.CATEGORY_CALL)
            .setOngoing(true)
            .setAutoCancel(true)
            .setContentIntent(incoming)
            .setFullScreenIntent(incoming, true)
            .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
            .addAction(android.app.Notification.Action.Builder(null, "رفض", decline).build())
            .addAction(android.app.Notification.Action.Builder(null, "رد", open("accept", 74)).build())
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(RING_MS)
        try {
            ctx.getSystemService(NotificationManager::class.java)?.notify(CALL_NOTIFY_ID, b.build())
        } catch (_: SecurityException) {
        }

    }

    fun cancelCall(ctx: Context) {
        IncomingCallActivity.close()
        try {
            ctx.getSystemService(NotificationManager::class.java)?.cancel(CALL_NOTIFY_ID)
        } catch (_: Exception) {
        }
    }

    /** «رفض» من الإشعار: منبعت «إنهاء» مشفّر للمتصل عبر الصندوق (بدون فتح التطبيق). */
    fun declineFromNotification(ctx: Context, from: String, cid: String) {
        cancelCall(ctx)
        pendingCall = null
        val creds = try {
            Vault.credentials(ctx)
        } catch (e: Exception) {
            null
        } ?: return
        val id = creds["account_id"] ?: return
        val secret = creds["auth_secret"] ?: return
        val sealed = Chat.seal(ctx, from, JSONObject().put("k", "end").put("cid", cid).put("why", "declined").toString()) ?: return
        try {
            post(id, secret, emptyList(), null, JSONObject().put("to", from).put("body", sealed).put("end", true))
        } catch (_: Exception) {
        }
        try {
            Chat.addCallLog(ctx, from, "📞 مكالمة مرفوضة")
        } catch (_: Exception) {
        }
    }

    /** الدفعة ٦: إشعار بسيط لمحادثة (مكالمة جماعية بلّشت، انضفت لمجموعة). */
    private fun simple(ctx: Context, peer: String, title: String, text: String, notifyId: Int = peer.hashCode(), timeout: Long = 0) {
        if (visible) return
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val c = try {
            Chat.contact(ctx, peer)
        } catch (_: Exception) {
            null
        }
        if (c?.get("muted") == true) return
        val hidden = c?.get("hidden") == true
        val open = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (!hidden) open.putExtra("peer", peer)
        val pi = PendingIntent.getActivity(
            ctx, peer.hashCode(), open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val public = builder(ctx)
            .setSmallIcon(R.drawable.ic_stat_rasil)
            .setColor(0xFF2F7BFF.toInt())
            .setContentTitle("رَسيل")
            .setContentText("إشعار جديد")
            .build()
        val n = builder(ctx)
            .setSmallIcon(R.drawable.ic_stat_rasil)
            .setColor(0xFF2F7BFF.toInt())
            .setContentTitle(if (hidden) "رَسيل" else title)
            .setContentText(if (hidden) "إشعار جديد" else text)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .setCategory(android.app.Notification.CATEGORY_MESSAGE)
            .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
            .apply { if (timeout > 0 && Build.VERSION.SDK_INT >= 26) setTimeoutAfter(timeout) }
            .build()
        try {
            ctx.getSystemService(NotificationManager::class.java)?.notify(notifyId, n)
        } catch (_: SecurityException) {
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
        // محادثة مكتومة: الرسائل انحفظت وانعملها ack عادي، بس بلا إشعار (متل واتساب).
        // المكالمات ما بتمر من هون (incomingCall)، فبترن حتى لو مكتومة.
        if (c?.get("muted") == true) return
        // محادثة مخفية: إشعار عام بلا اسم ولا نص، وما بيفتح المحادثة (بتنفتح من «المحادثات المخفية» بقفل الموبايل)
        if (c?.get("hidden") == true) {
            val openApp = Intent(ctx, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val piApp = PendingIntent.getActivity(
                ctx, peer.hashCode(), openApp,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val n = builder(ctx)
                .setSmallIcon(R.drawable.ic_stat_rasil)
                .setColor(0xFF2F7BFF.toInt())
                .setContentTitle("رَسيل")
                .setContentText(countText(total))
                .setOnlyAlertOnce(!alert)
                .setAutoCancel(true)
                .setContentIntent(piApp)
                .setCategory(android.app.Notification.CATEGORY_MESSAGE)
                .setWhen(System.currentTimeMillis())
                .setShowWhen(true)
                .build()
            try {
                ctx.getSystemService(NotificationManager::class.java)?.notify(peer.hashCode(), n)
            } catch (_: SecurityException) {
            }
            return
        }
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
