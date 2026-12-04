package app.rasil

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * بيستقبل «التنبيه الفاضي» من FCM (١.٧)، حتى لو التطبيق مسكّر.
 * أندرويد بيعطينا حوالي ٢٠ ثانية: منسحب الرسائل ومنفكّها ومنعرض الإشعار.
 */
class PushService : FirebaseMessagingService() {

    override fun onMessageReceived(message: RemoteMessage) {
        // هون أصلاً بخيط بالخلفية (مو خيط الواجهة)
        if (message.data["t"] == "c") {
            // الدفعة ٣: حدا عم يرن
            Push.incomingCall(applicationContext)
        } else {
            Push.fetchAndNotify(applicationContext)
        }
    }

    override fun onNewToken(token: String) {
        // ما منعمل شي هون: التطبيق بيبعت الرمز الجديد للسيرفر أول ما يتصل
    }
}
