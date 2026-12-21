import Flutter
import UIKit
import CallCommonKit
import call_common_kit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Must run before plugin registration: a VoIP push may have launched the app before Flutter exists.
    CallCommonKitPlugin.setUp { config in
      // Example only: the production backend is not live yet, so the sample app talks to the
      // development backend. Your app keeps the default (.production) unless told otherwise.
      config.environment = .development
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
