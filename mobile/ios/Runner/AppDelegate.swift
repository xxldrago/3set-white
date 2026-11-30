import Flutter
import UIKit
import UserNotifications

// FlutterAppDelegate already conforms to UNUserNotificationCenterDelegate in the
// current Flutter/iOS SDK, so re-declaring it is a redundant-conformance build
// error. The delegate assignment below still compiles through the superclass.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // REQ-NOTIF-01: local notifications only. No remote-push registration
    // or credential file is introduced here (D-08).
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
