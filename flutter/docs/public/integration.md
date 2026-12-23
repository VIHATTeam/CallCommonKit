# Integration guide

This guide takes a Flutter app from nothing to a first call. The plugin is a thin bridge over the native CallCommonKit
SDK, so event order, operations and troubleshooting are documented once, in the native docs, and linked from here:

| Topic | Native doc |
|---|---|
| Native integration | [integration.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/integration.md) |
| Event order for every scenario | [flows.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md) |
| Every native method and type | [api-reference.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/api-reference.md) |
| Logging, troubleshooting, upgrades, App Store review | [operations.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/operations.md) |

The Dart names map one to one to the native names; see the mapping table in [api-reference.md](api-reference.md).
Version 1.0.0 is audio only.

Sections 1 to 3 set up **iOS**; [section 10](#10-android) sets up **Android**. Sections 4 to 9 (Dart code, calls,
errors) are the same on both platforms. The Android native docs live beside the iOS ones:
[android/docs](https://github.com/VIHATTeam/CallCommonKit/tree/main/android/docs).

## 1. Project setup

1. Add the dependency (see the [README](https://pub.dev/packages/call_common_kit/install)).
2. In Xcode, target *Runner*, *Signing & Capabilities*:
   - *Push Notifications*.
   - *Background Modes*: **Voice over IP** and **Audio, AirPlay, and Picture in Picture**.
3. `ios/Runner/Info.plist`: add `NSMicrophoneUsageDescription` with the text shown in the microphone prompt.
4. Set the iOS deployment target to 15.0 or later (the minimum of CallCommonKit 1.0.8), and build with Xcode 15 or later (the Flutter minimum).

### Simulator builds with CocoaPods

The native simulator slice is arm64 only. Flutter overrides `EXCLUDED_ARCHS` after the Pods configuration, so a generic
simulator build also tries x86_64 and fails with an error such as `Unable to resolve module dependency:
'CallCommonKit'`. Set `EXCLUDED_ARCHS` on the app target in `ios/Podfile`:

```ruby
post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
  end

  # The native simulator slice is arm64 only; exclude x86_64 on the app target.
  installer.aggregate_targets.each do |aggregate|
    project = aggregate.user_project
    project.native_targets.each do |target|
      target.build_configurations.each do |config|
        config.build_settings['EXCLUDED_ARCHS[sdk=iphonesimulator*]'] = 'i386 x86_64'
      end
    end
    project.save
  end
end
```

Run `pod install` again after editing the Podfile. Device builds are not affected.

### Swift Package Manager

Flutter's Swift Package Manager integration is supported (the native package is pinned to the exact version the plugin
was built against). The native simulator slice is arm64 only, and Flutter overrides `EXCLUDED_ARCHS` for the app, so a
simulator build needs one host-app setting: exclude x86_64 for the simulator SDK in the three Flutter xcconfig files
(`ios/Flutter/Debug.xcconfig`, `Release.xcconfig` and `Profile.xcconfig`):

```text
EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64
```

Without it, `flutter build ios --simulator` fails with `unsupported Swift architecture`. This runs the simulator as
arm64 only (Apple silicon Macs); Intel-only simulators are not supported. Device builds are not affected.

## 2. `AppDelegate`: create the native client at launch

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

**Why it must be in `didFinishLaunching`.** iOS can launch your app in the background for a VoIP push and expects the
push to be handled, and reported to CallKit, immediately. Flutter may not be running yet, and your Dart code has not
started. The native client therefore has to exist before the Flutter engine, and it has to be created exactly once per
process. Dart only attaches to it later. See [flows.md section 1](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md).

**Implicit engine template.** With the implicit-engine template (`FlutterImplicitEngineDelegate`), plugin registration
happens in `didInitializeImplicitFlutterEngine`, which runs after `didFinishLaunching` begins. Call `setUp()` first,
as above. With a template that registers plugins inside `didFinishLaunching`, call `setUp()` before the
`GeneratedPluginRegistrant.register(...)` line.

What `setUp()` does:

- Creates the native client with `pushKit = .managed` and `pushEnvironment = .automatic` (the SDK reads the signing
  profile and picks sandbox or production itself).
- Reads the Firebase project id from `GoogleService-Info.plist` when the file is in the app bundle.
- Never throws. If the client cannot be created, every Dart command fails with the native error code (for example `1`
  `engineInUse` when your app already created a client itself). If `setUp()` was never called, commands fail with `100`
  `notConfigured`.
- Only the first call has effect. It must run on the main thread.

To change the configuration, pass a closure; it receives the pre-filled `CallClientConfiguration`:

```swift
import CallCommonKit   // needed only when you use the closure form

CallCommonKitPlugin.setUp { config in
  config.pushKit = .forwarded
}
```

`config.environment` selects the backend the SDK talks to: `.production` (default) or `.development`. Use
`.development` only when VIHAT asks you to test against the development backend, and never ship it in a store build:

```swift
CallCommonKitPlugin.setUp { config in
  config.environment = .development
}
```

The environment is fixed when the client is created, so it is set here, not from Dart.

## 3. Push: `.managed` and `.forwarded`

| | `.managed` (default) | `.forwarded` |
|---|---|---|
| Who owns `PKPushRegistry` | The native SDK | Your app |
| What you do with the VoIP token | Nothing | Call `setVoIPPushToken` |
| What you do with pushes | Nothing | Call `handleIncomingPush` for every push |
| Use when | The SDK is the only VoIP push handler in the app | Your app already has its own `PKPushRegistry` |

Do not add another PushKit or CallKit plugin (for example a "callkit incoming" plugin) next to `.managed`: the SDK
already reports calls to CallKit, and two registries or two call screens conflict. There is no VoIP push API in Dart.

### `.forwarded` sample

Your app owns the registry. Create it in `didFinishLaunching` too, on the main queue, and follow the native rules from
[flows.md section 4](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md) and [integration.md section 5](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/integration.md):
pass **every** push to the SDK, do not call `completion()` yourself, and do not report to CallKit yourself. The SDK
reports the call to CallKit inside `handleIncomingPush`, before it calls your completion.

```swift
import CallCommonKit
import PushKit
import call_common_kit

final class PushHandler: NSObject, PKPushRegistryDelegate {
  private let registry = PKPushRegistry(queue: .main)

  func start() {
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
  }

  func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials,
                    for type: PKPushType) {
    MainActor.assumeIsolated {
      CallCommonKitPlugin.client?.setVoIPPushToken(credentials.token)   // again on every change
    }
  }

  func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                    for type: PKPushType, completion: @escaping () -> Void) {
    MainActor.assumeIsolated {
      if let client = CallCommonKitPlugin.client {
        client.handleIncomingPush(payload.dictionaryPayload, completion: completion)
      } else {
        completion()   // setUp was not called; nothing can report the call
      }
    }
  }
}
```

Keep one `PushHandler` alive for the whole process, as a property of the app delegate, and start it from
`didFinishLaunching` after `setUp`:

```swift
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let pushHandler = PushHandler()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    CallCommonKitPlugin.setUp { $0.pushKit = .forwarded }
    pushHandler.start()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
  // didInitializeImplicitFlutterEngine as in section 2
}
```

**Warning.** The `client == nil` branch (the `completion()` call) means `setUp()` ran too late or failed. It must never
be reached in production: iOS requires every VoIP push to be reported to CallKit, and an app that fails to do so gets
its VoIP push privilege revoked. Fix the launch order instead of relying on that branch.

### Push environment and the Firebase project id

- `.automatic` (set by `setUp()`) follows the signing profile: Debug runs from Xcode use the sandbox gateway,
  TestFlight and App Store builds use production. A wrong environment is the most common reason for "I can call out but
  never receive calls".
- If your app uses Firebase, keep `GoogleService-Info.plist` in the Runner target; `setUp()` reads the project id from
  it. Pass the FCM token with `CallClient.setFcmToken` only if your app uses Firebase messaging.

## 4. Dart: attach, sign in, register

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await CallClient.instance.attach();
  runApp(const MyApp());
}
```

**`attach()` semantics**

- Call it once in `main()`, after `WidgetsFlutterBinding.ensureInitialized()`. Every other command and every state getter
  throws a `StateError` before it completes (a programming error, not a runtime failure). On platforms other than iOS
  the state getters return defaults (no calls, `RegistrationState.none`) so a cross-platform app does not crash; commands
  throw `unsupportedPlatform` (101).
- It binds Dart to the native client and loads a snapshot: `registrationState`, `activeCalls`, `audioOutput`,
  `networkType`, `keepRegisteredInForeground`.
- Events that happened before Dart was ready (for example a call that rang because a push woke the app) are replayed on
  the streams after the snapshot, so `onIncomingCall` still fires for them. For a call that is in the snapshot,
  `onIncomingCall` carries the call's **current** state (a call the user already answered in CallKit arrives as
  `active`, not `ringing`) and its older `onCallChanged` events are not replayed. Replayed events never move the cached
  state backwards.
- It is safe to call again (hot restart, a new engine): the cache is reloaded from a fresh snapshot.
- It throws `CallClientException` with `notConfigured` (100) when `setUp()` was not called, and with
  `unsupportedPlatform` (101) on platforms other than iOS.

**Sign in and register** ([flows.md section 2](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md)):

```dart
final client = CallClient.instance;
await client.setAuthToken(accessToken);                 // your app's login token; null on sign-out
final extensions = await client.fetchExtensions();      // an empty list means "no extension", not an error
await client.register(extensions.first.credentials);    // or build SipCredentials yourself
```

- By default `register` only stores the account and `registrationState` becomes `RegistrationState.onDemand`. The SDK
  registers when a push arrives or when you place a call. `onDemand` is normal, not an error.
- `await client.setKeepRegisteredInForeground(true)` keeps the client registered while the app is in the foreground, so
  incoming calls reach the app without a push.
- `onAuthTokenExpired` means the backend rejected the token: get a new one and call `setAuthToken` again.
- Sign-out: `await client.unregister()`, then `await client.setAuthToken(null)`.
- `RegistrationChange.error` is set only when the state is `failed`. `CallConnection.weak` and `reconnecting` are
  connection health, not failures.

## 5. Calls

```dart
final call = await client.startCall('0901234567');   // audio only
await client.answer(incomingCall);                    // an incoming call that is ringing
await client.end(call);                               // ringing: decline; otherwise hang up
await client.setMuted(true, call);
await client.setOnHold(true, call);
await client.sendDtmf('1', call);                     // '0'-'9', '*', '#'
await client.transfer(call, '102');                   // blind transfer
```

**State rule.** `setMuted`, `setOnHold`, `sendDtmf`, `transfer` and `startConsult` are valid only while
`call.state == CallState.active`; in any other state they throw `invalidState` (11). An empty DTMF string also throws
`invalidState`. Disable the controls until the call is active
([flows.md section 5](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md)).

- A `Call` is an immutable snapshot. Each change arrives as a new `Call` on `onCallChanged`. `==` compares every field,
  so `ValueNotifier`, `Stream.distinct` and state-management libraries see each change; compare `id` to know whether two
  snapshots are the same call. Nothing about a call arrives after its `onCallEnded`.
- Commands do not change state by themselves. After `setMuted(true, call)` wait for `onCallChanged` and read
  `isMuted`; the same applies to hold.
- `end` completes when the request is accepted. The result is `onCallEnded`, which carries `endReason`. Ending a call
  that has already ended is a harmless no-op, as in the native SDK.
- `transfer` completing means only that the request was sent; the call leaves through `onCallEnded`.
- `activeCalls` is a cache, oldest first, and never calls native.
- `onQualityChanged` fires about once per second during an active call. Listen only while you show quality.

### Attended transfer

```dart
await client.startConsult(call, '102');     // holds the customer and calls the extension
// onConsultChanged: dialing -> ringing -> answered (or ended)
await client.completeConsult();             // only after answered: hand the customer over
// or
await client.cancelConsult();               // take the customer off hold
```

`ConsultChange.sipCode` carries the SIP status (180/183, 200, a final code, or 0). Rules from
[flows.md section 6.2](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md):

- Start it only while the customer call is `active`. The consult call has no `Call` of its own and is not in
  `activeCalls`; track it only through `onConsultChanged`.
- Enable "Complete" only from `ConsultState.answered`.
- For the whole consult session, `setMuted` and `setOnHold` on the customer call throw `invalidState`. Disable those
  controls until `onConsultChanged` reports `ended`.
- If the extension declines or does not answer, `onConsultChanged(ended)` arrives without `answered`. The customer is
  still on hold, so the app **must** call `cancelConsult()`.
- `completeConsult()` is followed by `onConsultChanged(ended)` and `onCallEnded` for the customer call.
- `cancelConsult()` is followed by `onConsultChanged(ended)` and an `onCallChanged` with `isOnHold == false`.

### Audio output

```dart
final outputs = await client.availableAudioOutputs();   // one native read
await client.setAudioOutput(AudioOutput.speaker);        // the result arrives on onAudioOutputChanged
```

The output also changes without your app (headset plugged in, CarPlay, the CallKit screen), so always follow
`onAudioOutputChanged`. Requesting an output that is not available is ignored by the SDK. Passing `AudioOutput.unknown`
completes with an `ArgumentError`.

## 6. Incoming calls, including when the app is killed

With `.managed` (or `.forwarded` done as above) the native SDK reports the call to CallKit as soon as the push
arrives, so the system call screen rings even though no Dart code is running. When the user answers and the app opens:

1. `attach()` returns a snapshot with the call in `activeCalls`.
2. The buffered `incomingCall` event is replayed, so `onIncomingCall` fires for it, with the call's current state:
   `active` if the user already answered on the system screen. Check `call.state` before showing a ringing screen.
3. Subsequent changes arrive on `onCallChanged`; the end arrives on `onCallEnded`.

Make sure your UI reads `activeCalls` after `attach()` as well as listening to `onIncomingCall`. An incoming call can be
followed at once by `onCallEnded` (for example the caller cancelled). The flow is described in
[flows.md section 4](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md).

## 7. Errors

Failures throw `CallClientException` with `code` (a `CallErrorCode`), `nativeCode` (the raw number) and `message`.
Event payloads that carry an error use the same type. An unrecognised number maps to `CallErrorCode.unknown`
(0), and the raw number stays in `nativeCode`.

| Code | `CallErrorCode` | What to do |
|---|---|---|
| 0 | `unknown` | A code this plugin does not know; log `nativeCode` and treat as a generic failure |
| 1 | `engineInUse` | Another native client exists in the process; keep a single client and let `setUp()` create it |
| 2 | `invalidCredentials` | Username, password or realm is empty; check the credentials |
| 3 | `registrationFailed` | The PBX rejected the registration; check the extension and password |
| 4 | `timeout` | The PBX did not answer in time; retry |
| 5 | `callNotFound` | The call already ended or is not this client's; refresh from `activeCalls` |
| 6 | `invalidNumber` | The number is empty, malformed or your own; ask the user to correct it |
| 7 | `permissionDenied` | Microphone permission was not granted; send the user to Settings. Android: request `RECORD_AUDIO` before `startCall`/`answer` (the SDK never prompts) |
| 8 | `callInProgress` | Another call is being set up; wait for it |
| 9 | `noNetwork` | No network; show an offline state and retry later |
| 10 | `callFailed` | The call could not start or the command failed; retry once, then report |
| 11 | `invalidState` | The command does not fit the call state (for example hold while ringing); disable the control in that state |
| 12 | `consultFailed` | A consult could not start, complete or be cancelled; use `cancelConsult` and retry |
| 13 | `authTokenMissing` | `setAuthToken` was not called; call it first |
| 14 | `authTokenExpired` | The backend rejected the token; fetch a new one and call `setAuthToken` |
| 15 | `extensionNotFound` | The `extensionId` does not exist or is not this user's; fetch extensions again |
| 16 | `pushRegistrationFailed` | The backend would not accept this device for push; check token and capabilities, retry later. Android: also no FCM token yet in forwarded mode |
| 17 | `backendUnavailable` | The backend did not answer after retries; retry later |
| 18 | `tlsUntrusted` | The PBX certificate is not valid; nothing to fix in the app, report it to whoever runs the PBX, do not retry in a loop |
| 100 | `notConfigured` | Plugin: the host never called `CallCommonKitPlugin.setUp`; add it to `AppDelegate` (iOS) or `Application.onCreate()` (Android) |
| 101 | `unsupportedPlatform` | Plugin: this platform has no native client yet |

Codes 1 to 18 are the native `CCKError` codes; see [api-reference.md section 6](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/api-reference.md) of
the native docs. Codes never change between versions.

## 8. Threading

- Native callbacks and command results arrive on the main thread, and the plugin delivers events to Dart on the main
  isolate, in order, one at a time.
- State getters never call native and never block. There is no polling; use the streams.
- `CallCommonKitPlugin.setUp` and `CallCommonKitPlugin.client` are main-thread only (iOS). On Android `setUp` runs on the
  main thread (`Application.onCreate()`); the native commands behind `CallCommonKitPlugin.client` may be called from any
  thread, for example from a messaging service.

## 9. Report a problem

The SDK writes its own logs and masks phone numbers, passwords and tokens. To send recent logs to the backend for
support (requires `setAuthToken`):

```dart
await CallClient.instance.uploadLogs();
```

Add a "Send logs" action to your support screen. The SDK also uploads automatically when it sees a push with no
matching call. Retention and troubleshooting by symptom: [operations.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/operations.md).

Treat `Call.remoteNumber` as personal data and do not log it in full.

## 10. Android

Android uses the same Dart API. The native client is created in your `Application` (the Android counterpart of
`AppDelegate`), push stays native (FCM instead of VoIP push), and the system call UI is Android Telecom plus the SDK's
own call screen.

### Requirements

| | |
|---|---|
| `minSdk` | 24 or later |
| `compileSdk` | 36 |
| JDK | 17 |
| CallCommonKit Android | 1.0.1, from Maven Central (`one.omicx:callcommonkit`), pulled in by the plugin |

In `android/app/build.gradle.kts` set `minSdk = maxOf(flutter.minSdkVersion, 24)`.

### Create the native client in `Application.onCreate()`

An incoming-call push can start the process before any Flutter engine exists, so the client is created natively, once
per process. Add an `Application` class (or extend yours):

```kotlin
// android/app/src/main/kotlin/<your package>/MainApplication.kt
import android.app.Application
import vn.vihat.callcommonkit.PushMode
import vn.vihat.callcommonkit.flutter.CallCommonKitPlugin

class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        CallCommonKitPlugin.setUp(this) { config ->
            config.pushMode = PushMode.FORWARDED   // see "Push" below
        }
    }
}
```

and point the manifest at it: `<application android:name=".MainApplication" ...>`.

What `setUp` does:

- Creates the native client with the native defaults, plus `firebaseProjectId` read from `google-services.json`
  (the `project_id` resource of the Google Services Gradle plugin) when present.
- Never throws. If the client cannot be created (an app that also created a client itself gets `1` `engineInUse`; a
  secondary process gets `11` `invalidState`), every Dart command fails with that code. Without `setUp`, commands
  fail with `100` `notConfigured`.
- Only the first call has effect. The closure receives the native `CallClientConfiguration`: `pushMode`,
  `keepRegisteredInForeground`, `logLevel`, `environment`, `firebaseProjectId`, `includesCallsInRecents`,
  `showsMissedCallNotification` and `callScreen` (colours of the SDK call screen). See the
  [native integration guide](https://github.com/VIHATTeam/CallCommonKit/blob/main/android/docs/integration.md).

`config.environment` selects the backend (`ServerEnvironment.PRODUCTION`, the default, or `DEVELOPMENT`), as on iOS.
Use `DEVELOPMENT` only when VIHAT asks you to test against the development backend.

### Manifest: open the Flutter call screen from call notifications

Inside the running app your Flutter route is the call screen. Add this filter to `MainActivity` in
`android/app/src/main/AndroidManifest.xml` (keep `android:launchMode="singleTop"`, the Flutter default; copy
`${applicationId}` as is):

```xml
<intent-filter>
    <action android:name="${applicationId}.ACTION_INCOMING_CALL" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:scheme="callcommonsdk" android:host="incoming_call" />
</intent-filter>
```

With it, a tap on a call notification or its Answer action brings your app to the front, and your Dart code shows
the call from `activeCalls` and the call streams. Without it, the SDK opens its own call screen. When the app is in
the background, on the lock screen, or started by a push, the SDK's call screen is always used (the Flutter engine is
not ready in time); set its colours in `config.callScreen` (including `avatarTextColor` and `avatarRingColor`, ARGB) and override its texts with the `cck_*` string resources
in `android/app/src/main/res/values*/strings.xml`.

Every call notification (incoming, ongoing, missed) uses one small icon: your drawable `ic_notification` if the app
has one, otherwise the Firebase default notification icon (`com.google.firebase.messaging.default_notification_icon`
meta-data), otherwise a neutral SDK icon. Use a white glyph on a transparent background, for example
`android/app/src/main/res/drawable/ic_notification.xml`.

### Permissions

The SDK declares its manifest permissions itself but **never asks the user**. Before the first `startCall` or
`answer`, request at least `RECORD_AUDIO` (for example with a permission plugin), plus `POST_NOTIFICATIONS` on
Android 13+ and `BLUETOOTH_CONNECT` on Android 12+ for headsets. Without the microphone, `startCall` and `answer` fail
with `permissionDenied` (7). The full table, including the optional `USE_FULL_SCREEN_INTENT` and `WRITE_CALL_LOG`, is
in the native [integration guide](https://github.com/VIHATTeam/CallCommonKit/blob/main/android/docs/integration.md).

### Push (FCM)

Incoming calls arrive as FCM data messages. There are two modes, as on iOS:

| | `PushMode.MANAGED` (native default) | `PushMode.FORWARDED` (recommended for Flutter) |
|---|---|---|
| Who receives FCM messages | The SDK's messaging service | Your messaging service |
| What you do | Add Firebase to the app (`google-services.json` + `firebase-messaging`); no code | Forward each message and token to the SDK |
| Use when | The app uses no other Firebase Messaging (no `firebase_messaging` plugin) | The app uses `firebase_messaging` or other push |

Only one messaging service of an app receives FCM messages. A Flutter app that uses `firebase_messaging` keeps that
plugin and forwards call pushes from a subclass of its service:

```kotlin
// android/app/src/main/kotlin/<your package>/AppMessagingService.kt
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService
import vn.vihat.callcommonkit.flutter.CallCommonKitPlugin

class AppMessagingService : FlutterFirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val client = CallCommonKitPlugin.client
        if (client != null && client.handleIncomingPush(message.data, message.priority, message.sentTime)) return
        super.onMessageReceived(message)   // not a call push: firebase_messaging handles it
    }

    override fun onNewToken(token: String) {
        CallCommonKitPlugin.client?.setFCMToken(token)
        super.onNewToken(token)
    }
}
```

```xml
<!-- inside <application>; replace the plugin's own service with yours -->
<service
    android:name="io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService"
    tools:node="remove" />
<service android:name=".AppMessagingService" android:exported="false">
    <intent-filter>
        <action android:name="com.google.firebase.MESSAGING_EVENT" />
    </intent-filter>
</service>
```

(add `xmlns:tools="http://schemas.android.com/tools"` to the `<manifest>` element). Also pass the current token from
Dart once at start, for example `CallClient.instance.setFcmToken(await FirebaseMessaging.instance.getToken())`:
`onNewToken` only fires when the token changes.

`handleIncomingPush` returns at once and shows the call to the system before any Dart code runs; `false` means "not a
call push".

With `PushMode.MANAGED` there is no messaging code: the SDK switches on its own messaging service at start, reads the
FCM token itself and handles every call push (with `FORWARDED` it keeps that service off, so it never competes with
yours). It needs Firebase in the app (`google-services.json` and the `com.google.firebase:firebase-messaging`
dependency); without it, incoming calls cannot arrive. Do not combine `MANAGED` with `firebase_messaging` or another
messaging service, and do not call `handleIncomingPush`.

### Incoming calls

Section 6 applies: after `attach()`, read `activeCalls` and listen to `onIncomingCall`. Android shows the call through
Telecom (Android 8.0+) or a call notification (Android 7.x), and the SDK's call screen when the app is not in front.
A call the system refuses (for example during a cellular call) arrives as `onIncomingCall` followed at once by
`onCallEnded` with `declined`.

### Android-only native features

`missingPermissions()`, `showCallScreen()` and `close()` have no Dart counterpart; call them on
`CallCommonKitPlugin.client` from Kotlin if you need them. `includesCallsInRecents` and `showsMissedCallNotification`
are configuration fields (both on by default).

