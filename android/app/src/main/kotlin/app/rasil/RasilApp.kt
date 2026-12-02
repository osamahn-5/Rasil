package app.rasil

import android.app.Application

/** أول شي بيشتغل لما التطبيق يبلّش (حتى لو صحي من إشعار بالخلفية). */
class RasilApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Push.init(this)
    }
}
