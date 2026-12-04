package app.rasil

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** زر «رفض» بإشعار المكالمة: بيرفض بالخلفية بدون ما يفتح التطبيق. */
class CallDeclineReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val from = intent.getStringExtra("from") ?: return
        val cid = intent.getStringExtra("cid") ?: ""
        val ctx = context.applicationContext
        val pending = goAsync()
        Thread {
            try {
                Push.declineFromNotification(ctx, from, cid)
            } finally {
                pending.finish()
            }
        }.start()
    }
}
