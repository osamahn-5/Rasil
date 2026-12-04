package app.rasil

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {

    // التشفير بيشتغل بخيط لحالو، لحتى الواجهة ما تعلّق
    private val worker = Executors.newSingleThreadExecutor()

    // الإشعارات (١.٧): المحادثة يلي لازم تنفتح لما المستخدم يضغط على إشعار
    private var pendingPeer: String? = null
    private var pushChannel: MethodChannel? = null

    private fun peerFrom(intent: Intent?): String? =
        intent?.getStringExtra("peer")?.takeIf { Regex("^[0-9a-f-]{36}$").matches(it) }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val peer = peerFrom(intent) ?: return
        intent.removeExtra("peer")
        // التطبيق شغّال: منقول لفلاتر يفتح المحادثة فوراً
        pushChannel?.invokeMethod("open", peer)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/crypto")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "selfTest" -> worker.execute {
                        val out = CryptoCheck.run().toMutableMap()
                        // فحص الخزنة المشفّرة على الموبايل (١.٤)
                        @Suppress("UNCHECKED_CAST")
                        val steps = (out["steps"] as List<String>).toMutableList()
                        var ok = out["ok"] == true
                        for ((good, text) in Vault.check(applicationContext)) {
                            steps.add(text)
                            if (!good) ok = false
                        }
                        out["steps"] = steps
                        out["ok"] = ok
                        runOnUiThread { result.success(out) }
                    }
                    else -> result.notImplemented()
                }
            }

        // الخزنة المشفّرة: المفاتيح الخاصة وبيانات الحساب (١.٤).
        // كل شي بخيط لحالو، والأخطاء بترجع لفلاتر برمز مفهوم.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/vault")
            .setMethodCallHandler { call, result ->
                val ctx = applicationContext
                worker.execute {
                    try {
                        val out: Any? = when (call.method) {
                            "state" -> Vault.state(ctx)
                            "setPending" -> {
                                Vault.setPending(
                                    ctx,
                                    call.argument<String>("phone") ?: "",
                                    call.argument<String>("ticket") ?: "",
                                )
                                true
                            }
                            "prepareKeys" -> Vault.prepareKeys(ctx)
                            "credentials" -> Vault.credentials(ctx)
                            "finish" -> {
                                Vault.finish(
                                    ctx,
                                    call.argument<String>("account_id") ?: "",
                                    call.argument<String>("name") ?: "",
                                )
                                true
                            }
                            "setName" -> {
                                Vault.setName(ctx, call.argument<String>("name") ?: "")
                                true
                            }
                            "reset" -> {
                                Vault.reset(ctx)
                                true
                            }
                            else -> {
                                runOnUiThread { result.notImplemented() }
                                return@execute
                            }
                        }
                        runOnUiThread { result.success(out) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("vault", e.javaClass.simpleName, null) }
                    }
                }
            }

        // المحادثات والرسائل المشفّرة (١.٦ب). نفس خيط الخزنة، فما في تضارب.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/chat")
            .setMethodCallHandler { call, result ->
                val ctx = applicationContext
                worker.execute {
                    try {
                        val out: Any? = when (call.method) {
                            "findByPhone" -> Chat.findByPhone(ctx, call.argument<String>("phone") ?: "")
                            "startSession" -> Chat.startSession(
                                ctx,
                                call.argument<Map<String, Any?>>("bundle") ?: emptyMap(),
                                call.argument<String>("phone") ?: "",
                            )
                            "queueText" -> Chat.queueText(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<String>("text") ?: "",
                                call.argument<String>("replyTo"),
                            )
                            // الدفعة ١
                            "editMessage" -> Chat.editMessage(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<String>("id") ?: "",
                                call.argument<String>("text") ?: "",
                            )
                            "deleteForAll" -> Chat.deleteForAll(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<String>("id") ?: "",
                            )
                            "deleteForMe" -> Chat.deleteForMe(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<String>("id") ?: "",
                            )
                            "accept" -> Chat.accept(ctx, call.argument<String>("peer") ?: "")
                            "setBlocked" -> Chat.setBlocked(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<Boolean>("blocked") ?: false,
                            )
                            "ignore" -> Chat.ignore(ctx, call.argument<String>("peer") ?: "")
                            "peersToSync" -> Chat.peersToSync(ctx)
                            "peersSynced" -> {
                                Chat.peersSynced(ctx)
                                true
                            }
                            "seenPolicy" -> Chat.seenPolicy(ctx)
                            "setSeenPolicy" -> {
                                Chat.setSeenPolicy(ctx, call.argument<String>("policy") ?: "")
                                true
                            }
                            "nextOutgoing" -> Chat.nextOutgoing(ctx)
                            "markSent" -> {
                                Chat.markSent(ctx, call.argument<String>("id") ?: "")
                                true
                            }
                            "markFailed" -> {
                                Chat.markFailed(ctx, call.argument<String>("id") ?: "")
                                true
                            }
                            "receive" -> Chat.receive(
                                ctx,
                                call.argument<String>("from") ?: "",
                                call.argument<String>("id") ?: "",
                                call.argument<String>("body") ?: "",
                                call.argument<String>("open"),
                            )
                            "markRead" -> {
                                val peer = call.argument<String>("peer") ?: ""
                                Push.cancel(ctx, peer) // قرأها: إشعاره ما عاد إلو لزوم
                                Chat.markRead(ctx, peer)
                            }
                            "contact" -> Chat.contact(ctx, call.argument<String>("peer") ?: "")
                            "chats" -> Chat.chats(ctx)
                            "messages" -> Chat.messages(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<Int>("limit") ?: 300,
                            )
                            "pendingCount" -> Chat.pendingCount(ctx)
                            else -> {
                                runOnUiThread { result.notImplemented() }
                                return@execute
                            }
                        }
                        runOnUiThread { result.success(out) }
                    } catch (e: Throwable) {
                        val code = e.message?.takeIf { it.length < 40 } ?: ""
                        runOnUiThread { result.error("chat", e.javaClass.simpleName, code) }
                    }
                }
            }

        // الإشعارات (١.٧): رمز FCM، طلب الموافقة، وتنبيه فلاتر لما توصل رسائل بالخلفية
        pendingPeer = peerFrom(intent)
        intent?.removeExtra("peer")
        val push = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/push")
        pushChannel = push
        push.setMethodCallHandler { call, result ->
            when (call.method) {
                "token" -> Push.token { t -> runOnUiThread { result.success(t) } }
                // فتح التطبيق من إشعار: أي محادثة لازم تنفتح (مرة وحدة)
                "initialPeer" -> {
                    result.success(pendingPeer)
                    pendingPeer = null
                }
                "askPermission" -> {
                    Push.askPermission(this)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        Push.onChanged = {
            runOnUiThread {
                try {
                    push.invokeMethod("changed", null)
                } catch (_: Exception) {
                }
            }
        }

        // أدوات الجهاز: معرّف الجهاز (لحدود التسجيل)، فتح رابط، ومجلد ملفات التطبيق
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // معرّف خاص برَسيل على هالموبايل (بيختلف من تطبيق لتطبيق).
                    // السيرفر بيخزّنه مشفّر (hash) بس، ولحدود المحاولات بس.
                    "deviceId" -> result.success(
                        Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: ""
                    )
                    "filesDir" -> result.success(filesDir.absolutePath)
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (!url.startsWith("https://t.me/")) {
                            result.success(false)
                        } else {
                            try {
                                startActivity(
                                    Intent(Intent.ACTION_VIEW, Uri.parse(url))
                                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                )
                                result.success(true)
                            } catch (e: ActivityNotFoundException) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onResume() {
        super.onResume()
        Push.visible = true
        // المستخدم فتح التطبيق: الإشعارات القديمة ما عاد إلها لزوم
        Push.clearAll(applicationContext)
    }

    override fun onPause() {
        Push.visible = false
        super.onPause()
    }

    override fun onDestroy() {
        Push.onChanged = null
        pushChannel = null
        worker.shutdown()
        super.onDestroy()
    }
}
