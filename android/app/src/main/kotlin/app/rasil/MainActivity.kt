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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.rasil/crypto")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "selfTest" -> worker.execute {
                        val out = CryptoCheck.run()
                        runOnUiThread { result.success(out) }
                    }
                    else -> result.notImplemented()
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

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}
