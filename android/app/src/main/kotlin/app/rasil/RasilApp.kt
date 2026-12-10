package app.rasil

import android.app.Application

/** أول شي بيشتغل لما التطبيق يبلّش (حتى لو صحي من إشعار بالخلفية). */
class RasilApp : Application() {
    override fun onCreate() {
        super.onCreate()
        // عملية جديدة: النسخ المؤقتة غير المشفّرة (عرض/تحضير) ما إلها لزوم
        Media.purgeTempOnStart(this)
        Push.init(this)
    }
}
