package app.rasil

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
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}
