package app.rasil

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {

    // التشفير بيشتغل بخيط لحالو، لحتى الواجهة ما تعلّق
    private val worker = Executors.newSingleThreadExecutor()

    // الدفعة ٨: النسخة الاحتياطية بخيط لحالها (ممكن تطول)، فالرسائل بتضل ماشية
    private val backupWorker = Executors.newSingleThreadExecutor()
    private var backupPick: MethodChannel.Result? = null
    private var backupMedia = true

    private fun runBackup(result: MethodChannel.Result, block: () -> Any?) {
        // الشاشة بتضل مضوّية لحتى أندرويد ما يوقّف التطبيق بالنص
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        backupWorker.execute {
            var out: Any? = null
            var err: String? = null
            try {
                out = block()
            } catch (e: Backup.Fail) {
                err = e.code
            } catch (e: Throwable) {
                err = if (filesDir.usableSpace < 32L * 1024 * 1024) "no_space" else "failed"
            }
            runOnUiThread {
                window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                if (err != null) result.error("backup", err, null) else result.success(out)
            }
        }
    }

    /** المستخدم بيختار وين ينحفظ الملف (91)، أو أي ملف نسترجع منه (92). */
    private fun pickBackup(intent: Intent, request: Int, result: MethodChannel.Result) {
        if (backupPick != null) {
            result.error("backup", "busy", null)
            return
        }
        backupPick = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent.addCategory(Intent.CATEGORY_OPENABLE), request)
        } catch (_: Exception) {
            backupPick = null
            result.error("backup", "no_app", null)
        }
    }

    // الدفعة ٢: اختيار صورة/فيديو أو تصوير (ناطرين جواب تطبيق تاني)
    private var pickResult: MethodChannel.Result? = null
    private var pickKind: String = "image"
    private var cameraFile: File? = null

    private fun finishPick(value: Any?, error: String? = null) {
        val r = pickResult ?: return
        pickResult = null
        runOnUiThread { if (error != null) r.error("media", error, null) else r.success(value) }
    }

    private fun startPick(kind: String, camera: Boolean, result: MethodChannel.Result) {
        if (pickResult != null) {
            result.error("media", "busy", null)
            return
        }
        pickResult = result
        pickKind = kind
        Media.cleanTemp(applicationContext)
        // الكاميرا: لأنو التطبيق بيطلب إذن الكاميرا (للمكالمات)، أندرويد بيطلبه كمان للتصوير
        if (camera && checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), 74)
            finishPick(null, "permission")
            return
        }
        try {
            val intent = if (camera) {
                val f = File(Media.prepDir(this), "cam_" + UUID.randomUUID() + if (kind == "video") ".mp4" else ".jpg")
                cameraFile = f
                val uri = FileProvider.getUriForFile(this, "app.rasil.files", f)
                Intent(if (kind == "video") MediaStore.ACTION_VIDEO_CAPTURE else MediaStore.ACTION_IMAGE_CAPTURE)
                    .putExtra(MediaStore.EXTRA_OUTPUT, uri)
                    .apply {
                        if (kind == "video") putExtra(MediaStore.EXTRA_DURATION_LIMIT, (Media.MAX_VIDEO_MS / 1000).toInt())
                    }
                    .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } else if (kind == "file") {
                // أي ملف: منتقي الملفات تبع النظام (ما بيحتاج إذن، والتطبيق بيشوف بس يلي اخترته)
                Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .setType("*/*")
                    .addCategory(Intent.CATEGORY_OPENABLE)
            } else if (Build.VERSION.SDK_INT >= 33) {
                // منتقي الصور الجديد: ما بيحتاج أي إذن، والتطبيق بيشوف بس يلي اخترته
                Intent(MediaStore.ACTION_PICK_IMAGES).setType(if (kind == "video") "video/*" else "image/*")
            } else {
                Intent(Intent.ACTION_GET_CONTENT)
                    .setType(if (kind == "video") "video/*" else "image/*")
                    .addCategory(Intent.CATEGORY_OPENABLE)
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, if (camera) 81 else 80)
        } catch (e: ActivityNotFoundException) {
            finishPick(null, "no_app")
        } catch (e: Exception) {
            finishPick(null, "failed")
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 90) {
            val r = authResult
            authResult = null
            r?.success(resultCode == RESULT_OK)
            return
        }
        if (requestCode == 91 || requestCode == 92) {
            val r = backupPick ?: return
            backupPick = null
            val file = if (resultCode == RESULT_OK) data?.data else null
            if (file == null) {
                r.success(null) // ألغى
                return
            }
            val app = applicationContext
            val withMedia = backupMedia
            runBackup(r) { if (requestCode == 91) Backup.create(app, file, withMedia) else Backup.pick(app, file) }
            return
        }
        if (requestCode != 80 && requestCode != 81) return
        val uri: Uri? = if (requestCode == 81) {
            cameraFile?.takeIf { resultCode == RESULT_OK && it.exists() && it.length() > 0 }?.let { Uri.fromFile(it) }
        } else {
            if (resultCode == RESULT_OK) data?.data else null
        }
        if (uri == null) {
            cameraFile?.delete()
            cameraFile = null
            finishPick(null) // ألغى
            return
        }
        val ctx = applicationContext
        val cam = cameraFile
        cameraFile = null
        if (pickKind == "file") {
            worker.execute {
                try {
                    finishPick(Media.prepareFile(ctx, uri))
                } catch (e: Exception) {
                    finishPick(null, if (e.message == "too_big") "too_big" else "bad_file")
                }
            }
        } else if (pickKind == "video") {
            Media.prepareVideo(ctx, uri) { out, err ->
                cam?.delete()
                if (out != null) finishPick(out) else finishPick(null, err ?: "video_failed")
            }
        } else {
            worker.execute {
                try {
                    finishPick(Media.prepareImage(ctx, uri))
                } catch (e: Exception) {
                    finishPick(null, "bad_image")
                } finally {
                    cam?.delete()
                }
            }
        }
    }

    // الدفعة ٥: قفل الموبايل (بصمة/رمز) قبل فتح المحادثات المخفية
    private var authResult: MethodChannel.Result? = null

    private fun deviceAuth(title: String, result: MethodChannel.Result) {
        val km = getSystemService(KEYGUARD_SERVICE) as? android.app.KeyguardManager
        if (km == null || !km.isDeviceSecure) {
            result.success("none") // الموبايل ما عليه قفل
            return
        }
        if (authResult != null) {
            result.success(false)
            return
        }
        @Suppress("DEPRECATION")
        val i = km.createConfirmDeviceCredentialIntent(title, "أكّد أنك صاحب الجهاز")
        if (i == null) {
            result.success("none")
            return
        }
        authResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(i, 90)
        } catch (_: Exception) {
            authResult = null
            result.success(false)
        }
    }

    // الإشعارات (١.٧): المحادثة يلي لازم تنفتح لما المستخدم يضغط على إشعار
    private var pendingPeer: String? = null
    private var pushChannel: MethodChannel? = null
    private var pendingCallAction: String? = null

    // رجع النت (أو تغيّرت الشبكة): منقول لفلاتر يتصل فوراً بدل ما يستنّى دوره
    private var deviceChannel: MethodChannel? = null
    private var netCallback: android.net.ConnectivityManager.NetworkCallback? = null

    private fun netUp() {
        runOnUiThread {
            try {
                deviceChannel?.invokeMethod("netUp", null)
            } catch (_: Exception) {
            }
        }
    }

    private fun watchNetwork() {
        if (netCallback != null) return
        val cm = getSystemService(CONNECTIVITY_SERVICE) as? android.net.ConnectivityManager ?: return
        val cb = object : android.net.ConnectivityManager.NetworkCallback() {
            // الشبكات يلي النت فيها مفحوص (validated) هلأ
            private val validated = java.util.Collections.synchronizedSet(mutableSetOf<android.net.Network>())

            override fun onAvailable(network: android.net.Network) = netUp()

            override fun onCapabilitiesChanged(network: android.net.Network, caps: android.net.NetworkCapabilities) {
                val ok = caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                // بس لما يصير «في نت فعلاً» (مش كل تغيير بقوة الإشارة)
                if (ok && validated.add(network)) netUp()
                if (!ok) validated.remove(network)
            }

            override fun onLost(network: android.net.Network) {
                validated.remove(network)
            }
        }
        try {
            if (Build.VERSION.SDK_INT >= 24) {
                cm.registerDefaultNetworkCallback(cb)
            } else {
                cm.registerNetworkCallback(
                    android.net.NetworkRequest.Builder()
                        .addCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET)
                        .build(),
                    cb,
                )
            }
            netCallback = cb
        } catch (_: Exception) {
            // بعض الأجهزة بترفض (حد أقصى للـ callbacks): منكمّل بدونها (الإعادة العادية بتشتغل)
        }
    }

    /** شاشة المكالمة فوق قفل الشاشة، وبتضوّي الشاشة (كل نسخ أندرويد). */
    private fun overLock(on: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(flags) else window.clearFlags(flags)
        }
        if (on) {
            // بعض الموبايلات القديمة ما بتضوّي الشاشة إلا بقفل «إيقاظ» قصير
            try {
                val pm = getSystemService(POWER_SERVICE) as android.os.PowerManager
                if (!pm.isInteractive) {
                    @Suppress("DEPRECATION")
                    pm.newWakeLock(
                        android.os.PowerManager.SCREEN_BRIGHT_WAKE_LOCK or android.os.PowerManager.ACQUIRE_CAUSES_WAKEUP,
                        "rasil:call",
                    ).acquire(5_000)
                }
            } catch (_: Exception) {
            }
        }
    }

    // المكالمة شغّالة؟ (لنافذة الفيديو الصغيرة لما المستخدم يطلع من التطبيق)
    private var callActive = false
    private var callVideo = false

    // المرحلة ٧.٤: مشغّل «مشاهدة معاً»
    private var watch: WatchPlayer? = null

    private fun enterPip(): Boolean {
        if (Build.VERSION.SDK_INT < 26) return false
        return try {
            enterPictureInPictureMode(
                android.app.PictureInPictureParams.Builder().setAspectRatio(android.util.Rational(9, 16)).build(),
            )
        } catch (_: Exception) {
            false
        }
    }

    // ضغط زر «الرئيسية» وسط مكالمة فيديو: منكمّلها بنافذة صغيرة (متل تيليغرام)
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (callActive && callVideo) enterPip()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        try {
            pushChannel?.invokeMethod("pip", isInPictureInPictureMode)
        } catch (_: Exception) {
        }
    }

    private fun openLockScreenPermission() {
        val pkg = packageName
        val m = Build.MANUFACTURER.lowercase()
        val tries = mutableListOf<Intent>()
        if (m.contains("xiaomi") || m.contains("redmi") || m.contains("poco")) {
            tries.add(
                Intent("miui.intent.action.APP_PERM_EDITOR")
                    .setClassName("com.miui.securitycenter", "com.miui.permcenter.permissions.PermissionsEditorActivity")
                    .putExtra("extra_pkgname", pkg),
            )
        }
        if (m.contains("vivo") || m.contains("iqoo")) {
            tries.add(
                Intent().setClassName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.SoftPermissionDetailActivity")
                    .putExtra("packagename", pkg),
            )
        }
        if (m.contains("oppo") || m.contains("realme") || m.contains("oneplus")) {
            tries.add(
                Intent().setClassName("com.coloros.safecenter", "com.coloros.safecenter.permission.PermissionAppAllPermissionActivity")
                    .putExtra("packageName", pkg),
            )
        }
        tries.add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$pkg")))
        for (i in tries) {
            try {
                startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (_: Exception) {
            }
        }
    }

    private fun peerFrom(intent: Intent?): String? =
        intent?.getStringExtra("peer")?.takeIf { Regex("^[0-9a-f-]{36}$").matches(it) || Groups.isGroup(it) }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra("call")?.let { action ->
            intent.removeExtra("call")
            pendingCallAction = action
            overLock(true)
            pushChannel?.invokeMethod("call", action)
            return
        }
        val peer = peerFrom(intent) ?: return
        intent.removeExtra("peer")
        // التطبيق شغّال: منقول لفلاتر يفتح المحادثة فوراً
        pushChannel?.invokeMethod("open", peer)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        // «منع لقطات الشاشة» إذا المستخدم مشغّلها (من أول لحظة، قبل ما يبيّن شي)
        applySecure(getSharedPreferences("ui", MODE_PRIVATE).getBoolean("secure", false))
        // جاي من «رد» على مكالمة والموبايل مقفول: منطلع فوق القفل من أول لحظة
        if (intent?.getStringExtra("call") != null) overLock(true)
    }

    /** FLAG_SECURE: بيخفي المحتوى من لقطات الشاشة وتسجيلها ومن قائمة التطبيقات الأخيرة. */
    private fun applySecure(on: Boolean) {
        val flag = android.view.WindowManager.LayoutParams.FLAG_SECURE
        if (on) window.addFlags(flag) else window.clearFlags(flag)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val keep = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        val w = WatchPlayer(
            applicationContext,
            flutterEngine.renderer,
            worker,
            // وقت المشاهدة: ممنوع لقطة الشاشة (متل VideoActivity)، وبعدها بيرجع إعداد المستخدم
            { on -> applySecure(on || getSharedPreferences("ui", MODE_PRIVATE).getBoolean("secure", false)) },
            { on -> if (on) window.addFlags(keep) else if (!callActive) window.clearFlags(keep) },
        )
        watch = w
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/watch").setMethodCallHandler(w)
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
                            "keysCheckDue" -> Vault.keysCheckDue(
                                ctx,
                                (call.argument<Number>("every_ms") ?: 86_400_000L).toLong(),
                            )
                            "keysChecked" -> {
                                Vault.keysChecked(ctx)
                                true
                            }
                            "newPreKeys" -> Vault.newPreKeys(ctx, call.argument<Int>("count") ?: 0)
                            "signedPreKeyAge" -> Vault.signedPreKeyAge(ctx)
                            "newSignedPreKey" -> Vault.newSignedPreKey(ctx)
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
                                // ملفات الوسائط (مشفّرة، بس ما عاد إلها لزوم) والمؤقتة، والإشعارات
                                try {
                                    File(ctx.filesDir, "media").deleteRecursively()
                                    for (n in listOf("prep", "play", "dl", "backup")) File(ctx.cacheDir, n).deleteRecursively()
                                } catch (_: Exception) {
                                }
                                Push.clearAll(ctx)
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

        // الدفعة ٨: النسخة الاحتياطية المشفّرة (Backup.kt). بلا أي طلب للسيرفر.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/backup")
            .setMethodCallHandler { call, result ->
                val ctx = applicationContext
                when (call.method) {
                    "progress" -> result.success(Backup.progress())
                    "create" -> {
                        backupMedia = call.argument<Boolean>("media") ?: true
                        val day = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
                        pickBackup(
                            Intent(Intent.ACTION_CREATE_DOCUMENT)
                                .setType("application/octet-stream")
                                .putExtra(Intent.EXTRA_TITLE, "Rasil-$day.rasilbackup"),
                            91, result,
                        )
                    }
                    "pick" -> pickBackup(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*"), 92, result)
                    "restore" -> {
                        val code = call.argument<String>("code") ?: ""
                        runBackup(result) { Backup.restore(ctx, code) }
                    }
                    "copyCode" -> {
                        // حسّاس: أندرويد ١٣+ ما بيعرضه بمعاينة الحافظة
                        val clip = android.content.ClipData.newPlainText("رَسيل", call.argument<String>("text") ?: "")
                        if (Build.VERSION.SDK_INT >= 33) {
                            clip.description.extras = android.os.PersistableBundle().apply {
                                putBoolean(android.content.ClipDescription.EXTRA_IS_SENSITIVE, true)
                            }
                        }
                        (getSystemService(CLIPBOARD_SERVICE) as? android.content.ClipboardManager)?.setPrimaryClip(clip)
                        result.success(true)
                    }
                    "info", "code", "confirmCode", "drop" -> worker.execute {
                        try {
                            val out: Any? = when (call.method) {
                                "info" -> Backup.info(ctx)
                                "code" -> Backup.code(ctx)
                                "confirmCode" -> {
                                    Backup.confirmCode(ctx)
                                    true
                                }
                                else -> {
                                    Backup.drop(ctx)
                                    true
                                }
                            }
                            runOnUiThread { result.success(out) }
                        } catch (_: Throwable) {
                            runOnUiThread { result.error("backup", "failed", null) }
                        }
                    }
                    else -> result.notImplemented()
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
                                call.argument<Boolean>("ink") ?: false,
                            )
                            // المرحلة ٧: الألعاب
                            "gameStart" -> Games.start(ctx, call.argument<String>("peer") ?: "")
                            "gamePlay" -> Games.play(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<String>("id") ?: "",
                                call.argument<Int>("cell") ?: -1,
                            )
                            // المرحلة ٧.٢ب: متخفّي (بالمجموعات)
                            "mtNew" -> Mutakhaffi.start(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<List<Any?>>("cats")?.filterIsInstance<String>() ?: emptyList(),
                                call.argument<Int>("laps") ?: 2,
                                call.argument<Boolean>("hint") ?: true,
                            )
                            "mtAct" -> Mutakhaffi.act(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<String>("id") ?: "",
                                call.argument<String>("act") ?: "",
                                call.argument<Int>("i") ?: -1,
                                call.argument<String>("text") ?: "",
                                call.argument<List<Any?>>("nums")?.mapNotNull { (it as? Number)?.toInt() } ?: emptyList(),
                                call.argument<String>("p") ?: "",
                                call.argument<Int>("k") ?: 0,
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
                                Chat.markSent(
                                    ctx,
                                    call.argument<String>("id") ?: "",
                                    (call.argument<Any>("seq") as? Number)?.toLong() ?: 0L,
                                )
                                true
                            }
                            // ───── الدفعة ٦: المجموعات ─────
                            "groupCreated" -> Groups.createLocal(
                                ctx,
                                call.argument<String>("g") ?: "",
                                call.argument<String>("name") ?: "",
                                call.argument<List<Any?>>("members")?.filterIsInstance<String>() ?: emptyList(),
                            )
                            "groupReceive" -> {
                                @Suppress("UNCHECKED_CAST")
                                val sys = call.argument<Map<String, Any?>>("sys")
                                Groups.receive(
                                    ctx,
                                    call.argument<String>("g") ?: "",
                                    (call.argument<Any>("seq") as? Number)?.toLong() ?: 0L,
                                    call.argument<String>("id") ?: "",
                                    call.argument<String>("from"),
                                    call.argument<String>("body"),
                                    sys,
                                    call.argument<String>("open"),
                                    call.argument<Boolean>("pulled") ?: false,
                                )
                            }
                            "groupInfo" -> Groups.info(ctx, call.argument<String>("g") ?: "")
                            "groupSetMembers" -> {
                                @Suppress("UNCHECKED_CAST")
                                val list = (call.argument<List<Any?>>("members") ?: emptyList())
                                    .filterIsInstance<Map<String, Any?>>()
                                Groups.setMembers(ctx, call.argument<String>("g") ?: "", list)
                            }
                            "groupMarkLeft" -> {
                                Groups.markLeft(ctx, call.argument<String>("g") ?: "")
                                true
                            }
                            "groupDelete" -> Groups.deleteLocal(ctx, call.argument<String>("g") ?: "")
                            "groupRename" -> Groups.rename(
                                ctx,
                                call.argument<String>("g") ?: "",
                                call.argument<String>("name") ?: "",
                            )
                            "groupLast" -> Groups.lastSeq(ctx, call.argument<String>("g") ?: "")
                            "groupResendName" -> Groups.resendName(ctx, call.argument<String>("g") ?: "")
                            "groupAdopt" -> {
                                val list = (call.argument<List<Any?>>("members") ?: emptyList())
                                    .filterIsInstance<Map<String, Any?>>()
                                Groups.adopt(
                                    ctx,
                                    call.argument<String>("g") ?: "",
                                    list,
                                    (call.argument<Any>("last") as? Number)?.toLong() ?: 0L,
                                )
                            }
                            "groupOrphans" -> Groups.orphans(ctx)
                            "groupRestoreLeft" -> {
                                Groups.restoreLeft(ctx, call.argument<String>("g") ?: "")
                                true
                            }
                            "groupNeedSessions" -> Groups.needSessions(ctx, call.argument<String>("g") ?: "")
                            "groupStartSessions" -> {
                                @Suppress("UNCHECKED_CAST")
                                val list = (call.argument<List<Any?>>("bundles") ?: emptyList())
                                    .filterIsInstance<Map<String, Any?>>()
                                Groups.startSessions(ctx, list)
                            }
                            "groupDropKeys" -> {
                                Groups.dropKeyRows(
                                    ctx,
                                    call.argument<String>("g") ?: "",
                                    call.argument<List<Any?>>("ids")?.filterIsInstance<String>() ?: emptyList(),
                                )
                                true
                            }
                            "groupSeal" -> Groups.seal(
                                ctx,
                                call.argument<String>("g") ?: "",
                                call.argument<String>("peer") ?: "",
                                call.argument<String>("json") ?: "",
                            )
                            "groupOpen" -> Groups.open(
                                ctx,
                                call.argument<String>("g") ?: "",
                                call.argument<String>("from") ?: "",
                                call.argument<String>("body") ?: "",
                            )
                            "groupWithoutSession" -> Groups.withoutSession(
                                ctx,
                                call.argument<List<Any?>>("ids")?.filterIsInstance<String>() ?: emptyList(),
                            )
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
                            "setMuted" -> Chat.setMuted(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<Boolean>("muted") ?: false,
                            )
                            "safetyNumber" -> Chat.safetyNumber(ctx, call.argument<String>("peer") ?: "")
                            "setSafety" -> Chat.setSafety(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<Boolean>("verified") ?: false,
                            )
                            "mediaCount" -> Chat.mediaCount(ctx, call.argument<String>("peer") ?: "")
                            "callHistory" -> Chat.callHistory(ctx, call.argument<Int>("limit") ?: 200)
                            "setTtl" -> Chat.setTtl(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                (call.argument<Any>("ttl") as? Number)?.toLong() ?: -1L,
                            )
                            "sweep" -> Chat.sweep(ctx)
                            "nextExpiry" -> Chat.nextExpiry(ctx)
                            "chats" -> Chat.chats(ctx, call.argument<Boolean>("hidden") ?: false)
                            "setHidden" -> Chat.setHidden(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<Boolean>("hidden") ?: false,
                            )
                            "messages" -> Chat.messages(
                                ctx,
                                call.argument<String>("peer") ?: "",
                                call.argument<Int>("limit") ?: 300,
                                // صفحات: before = pos أقدم رسالة محمّلة؛ ids = تحديث رسائل معيّنة
                                (call.argument<Any>("before") as? Number)?.toDouble(),
                                call.argument<List<Any?>>("ids")?.filterIsInstance<String>(),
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
        intent?.getStringExtra("call")?.let { action ->
            intent.removeExtra("call")
            pendingCallAction = action
            // المكالمة بتطلع فوق قفل الشاشة (وبعد المكالمة فلاتر بترجّعها)
            overLock(true)
        }
        val push = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/push")
        pushChannel = push
        push.setMethodCallHandler { call, result ->
            when (call.method) {
                "token" -> Push.token { t -> runOnUiThread { result.success(t) } }
                // أندرويد ١٤+: إذن «شاشة كاملة» للمكالمات (بيضوّي الشاشة ويفتح المكالمة)
                "fullScreenOk" -> {
                    val ok = if (Build.VERSION.SDK_INT >= 34) {
                        getSystemService(android.app.NotificationManager::class.java)?.canUseFullScreenIntent() ?: true
                    } else {
                        true
                    }
                    result.success(ok)
                }
                "fullScreenSettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= 34) {
                            startActivity(
                                Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName")),
                            )
                        }
                    } catch (_: Exception) {
                    }
                    result.success(true)
                }
                // الدفعة ٣: مكالمة واصلة بالخلفية (من إشعار المكالمة)
                "pendingCall" -> {
                    Push.cancelCall(applicationContext)
                    val action = pendingCallAction
                    pendingCallAction = null
                    val c = Push.takePendingCall()
                    result.success(if (c == null) null else mapOf("call" to c, "action" to (action ?: "open")))
                }
                // المرحلة ٧.٣: دعوة سبورة أو مشاهدة وصلت بالخلفية (مرة وحدة)
                "pendingLive" -> {
                    val p = Push.takePendingLive(applicationContext)
                    result.success(if (p == null) null else mapOf("live" to p.first, "age" to p.second))
                }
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
        Push.onCallSignal = { json ->
            runOnUiThread {
                try {
                    push.invokeMethod("callSignal", json)
                } catch (_: Exception) {
                }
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

        // الدفعة ٢: الوسائط (اختيار، تسجيل، تشفير، رفع/تنزيل، عرض)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/media")
            .setMethodCallHandler { call, result ->
                val ctx = applicationContext
                val id = call.argument<String>("id") ?: ""
                when (call.method) {
                    "pick" -> startPick(
                        call.argument<String>("kind") ?: "image",
                        call.argument<Boolean>("camera") ?: false,
                        result,
                    )
                    "recordStart" -> {
                        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 72)
                            result.success("permission")
                        } else {
                            try {
                                Media.recordStart(ctx)
                                result.success("ok")
                            } catch (e: Exception) {
                                result.success("failed")
                            }
                        }
                    }
                    "recordLevel" -> result.success(Media.recordLevel())
                    "recordStop" -> result.success(Media.recordStop(call.argument<Boolean>("cancel") ?: false))
                    "pause" -> { Media.pause(); result.success(true) }
                    "resume" -> { Media.resume(); result.success(true) }
                    "seek" -> { Media.seek(call.argument<Int>("ms") ?: 0); result.success(true) }
                    "stop" -> { Media.stop(); result.success(true) }
                    "walkieClear" -> { Media.walkieClear(call.argument<Boolean>("clear") ?: true); result.success(true) }
                    "playState" -> result.success(Media.playState())
                    "tempDir" -> result.success(File(cacheDir, "dl").apply { mkdirs() }.absolutePath)
                    // إعدادات الوسائط: جودة الإرسال والتنزيل التلقائي
                    "getPref" -> result.success(
                        getSharedPreferences("media", MODE_PRIVATE).getString(call.argument<String>("key") ?: "", null),
                    )
                    "setPref" -> {
                        val k = call.argument<String>("key") ?: ""
                        // saver = توفير البيانات، و*_prev = اختيار المستخدم قبل ما يشغّله
                        if (k in setOf("quality", "auto", "saver", "quality_prev", "auto_prev")) {
                            getSharedPreferences("media", MODE_PRIVATE).edit()
                                .putString(k, call.argument<String>("value") ?: "").apply()
                        }
                        result.success(true)
                    }
                    // على واي فاي (أو نت مش محسوب) هلأ؟
                    "unmetered" -> {
                        val cm = getSystemService(CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                        result.success(!cm.isActiveNetworkMetered)
                    }
                    // موبايلات (Xiaomi، realme/OPPO، vivo…) إلها إذن خاص «العرض على شاشة القفل».
                    // ما في تطبيق بيقدر يفعّله لحاله: منفتح صفحته مباشرة، ومنسأل مرة وحدة.
                    "lockPermNeeded" -> {
                        val m = Build.MANUFACTURER.lowercase()
                        val oem = listOf("xiaomi", "redmi", "poco", "oppo", "realme", "oneplus", "vivo", "iqoo", "huawei", "honor")
                            .any { m.contains(it) }
                        val asked = getSharedPreferences("media", MODE_PRIVATE).getBoolean("lock_asked", false)
                        result.success(oem && !asked)
                    }
                    "lockPermSettings" -> {
                        getSharedPreferences("media", MODE_PRIVATE).edit().putBoolean("lock_asked", true).apply()
                        openLockScreenPermission()
                        result.success(true)
                    }
                    "lockPermLater" -> {
                        getSharedPreferences("media", MODE_PRIVATE).edit().putBoolean("lock_asked", true).apply()
                        result.success(true)
                    }
                    // المكالمة: خدمة «مكالمة شغّالة» + نافذة صغيرة (PiP)
                    "callMode" -> {
                        val active = call.argument<Boolean>("active") ?: false
                        callVideo = call.argument<Boolean>("video") ?: false
                        callActive = active
                        if (active) {
                            CallKeepService.start(
                                ctx,
                                callVideo,
                                call.argument<Boolean>("sharing") ?: false,
                                call.argument<String>("title") ?: "رَسيل",
                            )
                        } else {
                            CallKeepService.stop(ctx)
                        }
                        result.success(true)
                    }
                    "pip" -> result.success(enterPip())
                    // المرحلة ٧.٣: صورة السبورة (PNG من فلاتر) ← نفس تجهيز أي صورة من المعرض
                    "prepPng" -> worker.execute {
                        val out = try {
                            Media.preparePng(ctx, call.argument<ByteArray>("png") ?: ByteArray(0))
                        } catch (e: Throwable) {
                            null
                        }
                        runOnUiThread { result.success(out) }
                    }
                    "sha256" -> {
                        val data = call.argument<ByteArray>("data") ?: ByteArray(0)
                        result.success(java.security.MessageDigest.getInstance("SHA-256").digest(data))
                    }
                    "appSettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    // الدفعة ٣: رنين والتطبيق مفتوح، وشاشة المكالمة فوق قفل الشاشة (وقت المكالمة بس)
                    "ring" -> {
                        Media.ring(ctx, call.argument<Boolean>("on") ?: false)
                        result.success(true)
                    }
                    "callScreen" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        overLock(on)
                        if (on) {
                            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(true)
                    }
                    "seal" -> worker.execute {
                        val out = try {
                            Chat.seal(ctx, call.argument<String>("peer") ?: "", call.argument<String>("json") ?: "")
                        } catch (e: Exception) {
                            null
                        }
                        runOnUiThread { result.success(out) }
                    }
                    "open" -> worker.execute {
                        val out = try {
                            Chat.openSealed(ctx, call.argument<String>("from") ?: "", call.argument<String>("body") ?: "")
                        } catch (e: Exception) {
                            null
                        }
                        runOnUiThread { result.success(out) }
                    }
                    "callLog" -> worker.execute {
                        try {
                            Chat.addCallLog(ctx, call.argument<String>("peer") ?: "", call.argument<String>("text") ?: "")
                        } catch (_: Exception) {
                        }
                        runOnUiThread { result.success(true) }
                    }
                    else -> worker.execute {
                        try {
                            val out: Any? = when (call.method) {
                                "addMedia" -> Chat.addMedia(
                                    ctx,
                                    call.argument<String>("peer") ?: "",
                                    call.argument<Map<String, Any?>>("p") ?: emptyMap(),
                                    call.argument<String>("caption") ?: "",
                                    call.argument<String>("replyTo"),
                                )
                                "uploadInfo" -> Chat.uploadInfo(ctx, id)
                                "pendingUploads" -> Chat.pendingUploads(ctx)
                                "mediaUploaded" -> Chat.mediaUploaded(ctx, id)
                                "mediaUploadFailed" -> {
                                    Chat.mediaUploadFailed(ctx, id)
                                    true
                                }
                                "downloadInfo" -> Chat.downloadInfo(ctx, id)
                                "mediaDownloaded" -> Chat.mediaDownloaded(ctx, id, call.argument<String>("path") ?: "")
                                "mediaGone" -> {
                                    Chat.mediaGone(ctx, id)
                                    true
                                }
                                "bytes" -> Chat.mediaBytes(ctx, id)
                                "saveToGallery" -> {
                                    val video = call.argument<Boolean>("video") ?: false
                                    if (Build.VERSION.SDK_INT < 29 &&
                                        checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
                                    ) {
                                        runOnUiThread { requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 75) }
                                        "permission"
                                    } else {
                                        val f = Chat.mediaPlainFile(ctx, id, if (video) "mp4" else "jpg")
                                        if (f != null && Media.saveToGallery(ctx, f, video)) "ok" else "failed"
                                    }
                                }
                                "playVoice" -> {
                                    val f = Chat.mediaPlainFile(ctx, id, "m4a")
                                    when {
                                        f == null -> false
                                        call.argument<Boolean>("walkie") == true ->
                                            Media.playWalkie(ctx, id, f, call.argument<Boolean>("clear") ?: true)
                                        else -> Media.play(ctx, id, f, call.argument<Int>("from") ?: 0)
                                    }
                                }
                                // الدفعة ٤: ملف/مستند ← نسخة مفكوكة باسمه ← أي تطبيق بيفتح هالنوع
                                "openFile" -> {
                                    val name = Chat.safeName(call.argument<String>("name")) ?: "ملف"
                                    val mime = (call.argument<String>("mime") ?: "").ifEmpty { "application/octet-stream" }
                                    val f = Chat.mediaPlainFile(ctx, id, "bin")
                                    if (f == null) {
                                        "failed"
                                    } else {
                                        val dest = Media.openCopy(ctx, f, name)
                                        val uri = FileProvider.getUriForFile(this, "app.rasil.files", dest)
                                        val view = Intent(Intent.ACTION_VIEW)
                                            .setDataAndType(uri, mime)
                                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        val ok = try {
                                            packageManager.queryIntentActivities(view, 0).isNotEmpty()
                                        } catch (_: Exception) {
                                            false
                                        }
                                        if (ok) {
                                            runOnUiThread {
                                                try {
                                                    startActivity(Intent.createChooser(view, name))
                                                } catch (_: Exception) {
                                                }
                                            }
                                            "ok"
                                        } else {
                                            dest.parentFile?.deleteRecursively()
                                            "no_app"
                                        }
                                    }
                                }
                                "saveFile" -> {
                                    if (Build.VERSION.SDK_INT < 29 &&
                                        checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
                                    ) {
                                        runOnUiThread { requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 75) }
                                        "permission"
                                    } else {
                                        val f = Chat.mediaPlainFile(ctx, id, "bin")
                                        val name = Chat.safeName(call.argument<String>("name")) ?: "Rasil_" + System.currentTimeMillis()
                                        if (f != null && Media.saveToDownloads(ctx, f, name, call.argument<String>("mime") ?: "")) "ok" else "failed"
                                    }
                                }
                                "openVideo" -> {
                                    val f = Chat.mediaPlainFile(ctx, id, "mp4")
                                    if (f != null) {
                                        runOnUiThread {
                                            startActivity(Intent(this, VideoActivity::class.java).putExtra("path", f.absolutePath))
                                        }
                                    }
                                    f != null
                                }
                                else -> {
                                    runOnUiThread { result.notImplemented() }
                                    return@execute
                                }
                            }
                            runOnUiThread { result.success(out) }
                        } catch (e: Throwable) {
                            val code = e.message?.takeIf { it.length < 40 } ?: ""
                            runOnUiThread { result.error("media", e.javaClass.simpleName, code) }
                        }
                    }
                }
            }

        // أدوات الجهاز: معرّف الجهاز (لحدود التسجيل)، فتح رابط، ومجلد ملفات التطبيق
        val device = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/device")
        deviceChannel = device
        watchNetwork()
        device.setMethodCallHandler { call, result ->
                when (call.method) {
                    // معرّف خاص برَسيل على هالموبايل (بيختلف من تطبيق لتطبيق).
                    // السيرفر بيخزّنه مشفّر (hash) بس، ولحدود المحاولات بس.
                    "deviceId" -> result.success(
                        Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: ""
                    )
                    "filesDir" -> result.success(filesDir.absolutePath)
                    "deviceAuth" -> deviceAuth(call.argument<String>("title") ?: "المحادثات المخفية", result)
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
                    // رقم نسخة التطبيق (versionCode) لمقارنته مع أقل/أحدث نسخة من السيرفر
                    "appBuild" -> result.success(
                        try {
                            val info = packageManager.getPackageInfo(packageName, 0)
                            androidx.core.content.pm.PackageInfoCompat.getLongVersionCode(info)
                        } catch (_: Exception) {
                            null
                        },
                    )
                    "appVersion" -> result.success(
                        try {
                            packageManager.getPackageInfo(packageName, 0).versionName
                        } catch (_: Exception) {
                            null
                        },
                    )
                    // رابط التحديث من السيرفر: https بس
                    "openUpdate" -> {
                        val url = call.argument<String>("url") ?: ""
                        val uri = Uri.parse(url)
                        if (uri.scheme != "https" || uri.host.isNullOrEmpty()) {
                            result.success(false)
                        } else {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                result.success(true)
                            } catch (e: ActivityNotFoundException) {
                                result.success(false)
                            }
                        }
                    }
                    // صفحة إشعارات رَسيل بإعدادات أندرويد
                    "notifSettings" -> {
                        try {
                            val i = if (Build.VERSION.SDK_INT >= 26) {
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            } else {
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                            }
                            startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    // «منع لقطات الشاشة»: بيتطبّق فوراً وبينحفظ (بيرجع بكل فتحة)
                    // مؤقت (الدور السري بمتخفّي): ما بيغيّر إعداد المستخدم
                    "secureWindow" -> {
                        applySecure(
                            call.argument<Boolean>("on") == true ||
                                getSharedPreferences("ui", MODE_PRIVATE).getBoolean("secure", false),
                        )
                        result.success(true)
                    }
                    "setSecure" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        getSharedPreferences("ui", MODE_PRIVATE).edit().putBoolean("secure", on).apply()
                        applySecure(on)
                        result.success(true)
                    }
                    "getSecure" -> result.success(
                        getSharedPreferences("ui", MODE_PRIVATE).getBoolean("secure", false)
                    )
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
        Push.onCallSignal = null
        CallKeepService.stop(applicationContext)
        watch?.close() // بيمسح النسخة المفكوكة كمان
        watch = null
        pushChannel = null
        netCallback?.let { cb ->
            try {
                (getSystemService(CONNECTIVITY_SERVICE) as? android.net.ConnectivityManager)?.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
            }
        }
        netCallback = null
        deviceChannel = null
        worker.shutdown()
        backupWorker.shutdown()
        super.onDestroy()
    }
}
