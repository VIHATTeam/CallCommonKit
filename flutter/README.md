# CallCommonKit for Flutter

Flutter plugin for the **CallCommonKit** calling SDK. It lets a Flutter app register an extension, place and receive
audio calls, and react to call events, while the native SDK handles SIP, the system call UI (CallKit on iOS, Telecom on
Android) and push.

- Platforms: **iOS** and **Android**, one Dart API.
- Version 1.0.0 is **audio only** (no video API).
- The plugin is a thin bridge: commands go from Dart to the native SDK, events come back as Dart streams. There is no
  calling logic in Dart.

## Requirements

| | |
|---|---|
| iOS | 15.0 or later |
| Xcode | 27 or later (CallCommonKit 1.0.x is built with Swift 6.4; older Xcode cannot read its module interface) |
| Flutter | 3.47.1 or later (tested with 3.47.1) |
| CallCommonKit iOS | 1.0.7 (bundled with the plugin) |
| Xcode capabilities | *Push Notifications*; *Background Modes*: **Voice over IP** and **Audio, AirPlay, and Picture in Picture** |
| `Info.plist` | `NSMicrophoneUsageDescription` |
| Android | `minSdk` 24, `compileSdk` 36, JDK 17 |
| CallCommonKit Android | 1.0.1 (`one.omicx:callcommonkit` from Maven Central, pulled in by the plugin) |

## Installation

Add the plugin from [pub.dev](https://pub.dev/packages/call_common_kit):

```sh
flutter pub add call_common_kit
```

or in `pubspec.yaml`:

```yaml
dependencies:
  call_common_kit: ^1.0.0
```

Then run `flutter pub get` and, for iOS, `cd ios && pod install`.

## One line in `AppDelegate` (iOS) and `Application` (Android)

The native client must exist before Flutter starts, because the system can launch the app for an incoming-call push.
On iOS, add one call to `didFinishLaunching`, before `super.application(...)`:

```swift
import Flutter
import UIKit
import call_common_kit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    CallCommonKitPlugin.setUp()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
```

On Android, add an `Application` class, name it in the manifest (`<application android:name=".MainApplication">`), and
create the client in `onCreate()`:

```kotlin
import android.app.Application
import vn.vihat.callcommonkit.flutter.CallCommonKitPlugin

class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        CallCommonKitPlugin.setUp(this)
    }
}
```

Details (the Podfile snippet for simulator builds, push modes on both platforms, the Android manifest entries and
runtime permissions) are in [docs/public/integration.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/flutter/docs/public/integration.md).

## Quick start (about 5 minutes)

```dart
import 'package:call_common_kit/call_common_kit.dart';
import 'package:flutter/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final client = CallClient.instance;
  await client.attach(); // bind Dart to the native client; call once at startup

  // 1. Listen first, so no event (such as the first registration change) is missed.
  client.onRegistrationChanged.listen((c) => debugPrint('registration: ${c.state.name}'));
  client.onIncomingCall.listen((call) => debugPrint('incoming call'));
  client.onCallChanged.listen((call) => debugPrint('call: ${call.state.name}'));
  client.onCallEnded.listen((call) => debugPrint('ended: ${call.endReason.name}'));
  client.onAuthTokenExpired.listen((_) async {
    try {
      await client.setAuthToken(await refreshToken());
    } catch (e) {
      debugPrint('token refresh failed: $e'); // e.g. sign the user out
    }
  });

  // 2. Hand over your app's login token (the native SDK keeps it).
  await client.setAuthToken(accessToken);

  // 3. Pick an extension and register. Registration is on demand by default.
  final extensions = await client.fetchExtensions();
  if (extensions.isEmpty) return; // no extension is normal: show a message instead
  await client.register(extensions.first.credentials);

  // 4. Place a call. Mute, hold and the rest take the Call you received.
  final call = await client.startCall('0901234567');
  // Mute, hold and DTMF work only while call.state == CallState.active.
  await client.end(call);

  runApp(const MyApp());
}
```

`accessToken`, `refreshToken()` and `MyApp` belong to your app. Every command throws
`CallClientException` with a `CallErrorCode` on failure; see the error table in the integration guide.

## Documentation

- [Integration guide](https://github.com/VIHATTeam/CallCommonKit/blob/main/flutter/docs/public/integration.md): setup, push modes, sign-in, calls, incoming calls, errors.
- [API reference](https://github.com/VIHATTeam/CallCommonKit/blob/main/flutter/docs/public/api-reference.md): every Dart type, plus the Dart to Swift and Kotlin mapping.
- [Changelog](https://github.com/VIHATTeam/CallCommonKit/blob/main/flutter/CHANGELOG.md).
- Native SDK docs (event order, operations, troubleshooting), iOS: [integration](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/integration.md),
  [flows](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md), [api-reference](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/api-reference.md),
  [operations](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/operations.md);
  Android: [android/docs](https://github.com/VIHATTeam/CallCommonKit/tree/main/android/docs).

## License

Proprietary. Copyright (c) 2026 OMI JSC, a member of VIHAT Group. Use is governed by [LICENSE](https://github.com/VIHATTeam/CallCommonKit/blob/main/flutter/LICENSE)
and your agreement with VIHAT. Third-party components: [THIRD_PARTY_NOTICES.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/flutter/THIRD_PARTY_NOTICES.md).
