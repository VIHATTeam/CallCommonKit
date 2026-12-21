package vn.vihat.callcommonkit.flutter.example

import android.app.Application
import vn.vihat.callcommonkit.PushMode
import vn.vihat.callcommonkit.ServerEnvironment
import vn.vihat.callcommonkit.flutter.CallCommonKitPlugin

class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Must run here, not from Dart: an incoming-call push can start the process before Flutter exists.
        CallCommonKitPlugin.setUp(this) { config ->
            // Example only: the production backend is not live yet, so the sample app talks to the
            // development backend. Your app keeps the default (PRODUCTION) unless told otherwise.
            config.environment = ServerEnvironment.DEVELOPMENT
            // Flutter apps usually own Firebase Messaging (firebase_messaging); forward call pushes from it with
            // CallCommonKitPlugin.client?.handleIncomingPush(...). This sample has no Firebase project, so push
            // registration reports pushRegistrationFailed; outgoing calls and "keep registered" still work.
            config.pushMode = PushMode.FORWARDED
        }
    }
}
