package app.rasil

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * خدمة «مكالمة شغّالة» (الدفعة ٣).
 *
 * أندرويد ما بيسمح للتطبيق يستعمل الميكروفون أو الكاميرا أو يصوّر الشاشة وهو بالخلفية
 * (أو بنافذة صغيرة) إلا إذا في إشعار «مكالمة شغّالة» ثابت. هاي الخدمة هي هالإشعار.
 * بتشتغل مع بداية المكالمة، وبتوقف مع نهايتها.
 */
class CallKeepService : Service() {

    companion object {
        private const val CHANNEL = "ongoing_call"
        private const val ID = 7_000_002

        fun start(ctx: Context, video: Boolean, sharing: Boolean, title: String) {
            val i = Intent(ctx, CallKeepService::class.java)
                .putExtra("video", video)
                .putExtra("sharing", sharing)
                .putExtra("title", title)
            try {
                if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
            } catch (_: Exception) {
            }
        }

        fun stop(ctx: Context) {
            try {
                ctx.stopService(Intent(ctx, CallKeepService::class.java))
            } catch (_: Exception) {
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val video = intent?.getBooleanExtra("video", false) ?: false
        val sharing = intent?.getBooleanExtra("sharing", false) ?: false
        val title = intent?.getStringExtra("title") ?: "رَسيل"
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm?.getNotificationChannel(CHANNEL) == null) {
                nm?.createNotificationChannel(
                    NotificationChannel(CHANNEL, "مكالمة جارية", NotificationManager.IMPORTANCE_LOW),
                )
            }
        }
        val open = PendingIntent.getActivity(
            this,
            76,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        val n = b.setSmallIcon(R.drawable.ic_stat_rasil)
            .setContentTitle(title)
            .setContentText(
                when {
                    sharing -> "تشارك شاشتك الآن"
                    video -> "مكالمة فيديو جارية"
                    else -> "مكالمة صوتية جارية"
                },
            )
            .setOngoing(true)
            .setContentIntent(open)
            .setCategory(Notification.CATEGORY_CALL)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                var types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                if (video) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                if (sharing) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                startForeground(ID, n, types)
            } else {
                startForeground(ID, n)
            }
        } catch (_: Exception) {
            // ما قدرنا (مثلاً إذن ناقص): المكالمة بتكمّل والتطبيق قدّام المستخدم
            stopSelf()
        }
        return START_NOT_STICKY
    }
}
