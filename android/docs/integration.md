# CallCommonKit for Android — Integration Guide

> **Audience:** Android developers integrating voice calling into an app.
> **Version:** 1.0.2 · Android 7.0 (API 24)+ · compileSdk 36 · JDK 17 · Kotlin / Java

The public API is a **single class, `CallClient`**, plus its supporting types (`Call`, `CallState`, ...), all in the
package `vn.vihat.callcommonkit`. Every listener method and every callback runs on the **main thread**. There is
**one** `CallClient` per process.

> **Known limitation in 1.0.2:** the PRODUCTION backend is not serving yet. Integrate with
> `ServerEnvironment.DEVELOPMENT` for now. The default is `PRODUCTION`, so set the value explicitly.

| What you need | Read |
|---|---|
| Every class, method and parameter in detail | [api-reference.md](api-reference.md) |
| Event order: what happens when | [flows.md](flows.md) |
| Logging, troubleshooting, upgrades, Google Play | [operations.md](operations.md) |

## 0. Requirements

| | |
|---|---|
| Android | 7.0 (API 24) or later. API 26+ uses the system Telecom framework; API 24-25 uses notifications only |
| Build | compileSdk 36, JDK 17 |
| Language | Kotlin or Java (callback forms for Java, `suspend` forms for Kotlin) |
| Firebase | Cloud Messaging in your app (incoming calls arrive as FCM data messages) |

## 1. Installation

1. Add `mavenCentral()` and the dependency (Groovy: `implementation 'one.omicx:callcommonkit:1.0.2'`):

   ```kotlin
   repositories { google(); mavenCentral() }
   dependencies { implementation("one.omicx:callcommonkit:1.0.2") }
   ```

2. Add Firebase Cloud Messaging to your app (`google-services.json`, the Google Services Gradle plugin and
   `firebase-messaging`). The SDK does not choose the Firebase version for you.
3. The SDK's manifest already declares what it needs (network, `RECORD_AUDIO`, notifications, foreground service
   types, Telecom). Your merged manifest will show them. Optional extras your app declares itself:
   `CAMERA` and `FOREGROUND_SERVICE_CAMERA` for video calls.
4. Request runtime permissions. The SDK never asks:

   ```kotlin
   val missing = client.missingPermissions()            // missingPermissions(true) when video is used
   if (missing.isNotEmpty()) requestPermissions.launch(missing.toTypedArray())
   ```

   `RECORD_AUDIO` is mandatory: without it `startCall` and `answer` fail with `PERMISSION_DENIED` (7).
   `POST_NOTIFICATIONS` (Android 13+) should be granted too, or call notifications are hidden.

## 2. Initialization — in `Application.onCreate()`

A push can start your process with no Activity at all, and the SDK must already exist to show the call. Create the
client in `Application.onCreate()` and keep it for the lifetime of the process.

```kotlin
class MyApp : Application() {
    lateinit var client: CallClient

    override fun onCreate() {
        super.onCreate()
        val config = CallClientConfiguration().apply {
            pushMode = PushMode.FORWARDED                    // see section 5
            environment = ServerEnvironment.DEVELOPMENT      // see below
        }
        client = CallClient(this, config)
        client.listener = MyListener()                       // set it right after creation
    }
}
```

- `CallClient(context, configuration)` throws `CCKException` with `ENGINE_IN_USE` (1) if another client is still open
  in the process, and with `INVALID_STATE` (11) if you call it from a secondary process of your app. Guard multi-process
  apps with your own main-process check (for example compare `Application.getProcessName()` with the package name).
- The configuration is copied when the client is created; later changes to the object have no effect.
  `client.keepRegisteredInForeground` is the one value you can change at runtime.
- Events that arrive while `listener` is `null` (for example a call that woke the process) are buffered and replayed,
  in order, when you set it.
- If a call push arrives before any client exists, the SDK cannot show the call: never create the client lazily
  after login.

### Choosing the server (production / development)

Both server endpoints ship inside the SDK; the app only picks which one to use:

```kotlin
config.environment = ServerEnvironment.PRODUCTION     // default: the live system (not serving yet in 1.0.2)
config.environment = ServerEnvironment.DEVELOPMENT    // the test system, for integration work
```

There is no URL to configure: one build serves both, so moving from testing to production is a one-line change and
not a different dependency. Use `DEVELOPMENT` for all integration work in 1.0.2.

## 3. Signing in an extension

```kotlin
client.setAuthToken(accessToken)           // your app's login token (workspace already selected); null on sign-out
val extensions = client.fetchExtensions()  // suspend; an empty list means the user has no extension
client.register(extensions.first().credentials)
```

Or build the credentials yourself:

```kotlin
val sip = SIPCredentials(
    username = ext.number, password = ext.password, realm = ext.realm,
    proxy = ext.outboundProxy,        // null: the SDK picks the server for the realm (needs setAuthToken first)
    extensionId = ext.id,             // required to receive incoming calls by push
)
client.register(sip)
```

- **Default (the shipping flow):** `register` only stores the account (encrypted on the device) and
  `registrationState == ON_DEMAND`. The SDK registers on demand, when a push announces an incoming call or when you
  place a call, and unregisters afterwards. `ON_DEMAND` is not an error.
- `keepRegisteredInForeground = true`: stay registered while the app is in the foreground, so incoming calls reach
  the app directly. In the background the push flow applies. Change it at runtime with
  `client.keepRegisteredInForeground = ...`.
- The SDK never stores the auth token. Call `setAuthToken` again after every process start (it is cheap, and
  recommended in `Application.onCreate()` when you have a stored login).
- Sign-out: `client.unregister()`, then `client.setAuthToken(null)`.

Java callers use the callback forms: `client.register(sip, error -> { ... })`.

## 4. Calls

```kotlin
val call = client.startCall("0901234567")                    // video = false by default; needs RECORD_AUDIO
client.answer(call)                                          // an incoming call that is ringing
client.end(call)                                             // while ringing: decline; otherwise: hang up
client.setMuted(true, call)
client.setOnHold(true, call)
client.sendDTMF("1", call)
client.transfer(call, "102")                                 // blind transfer
client.startConsult(call, "102")                             // attended transfer: hold the customer, call the extension
client.completeConsult()                                     //   the extension answered: hand the customer over
client.cancelConsult()                                       //   cancel: take the customer off hold
client.audioOutput = AudioOutput.SPEAKER                     // RECEIVER / SPEAKER / BLUETOOTH / HEADPHONES / CAR_AUDIO
client.availableAudioOutputs                                 // outputs selectable right now
```

All commands except `end` are `suspend` functions in Kotlin and take a `CompletionCallback` / `ResultCallback`
for Java. They may be called from any thread and return immediately; `end` has a single form and reports its result
through `onCallEnded`.

On Android 8.0+ the SDK reports calls to the system Telecom framework, and the SDK's own call screen is used whenever
the app is not in the foreground (lock screen, background, notification tap). While the app is visible you can show
your own screen, or call `client.showCallScreen()` to open the SDK's. Colours and texts of the SDK screen are
configurable (`CallClientConfiguration.callScreen`, see [api-reference.md](api-reference.md)).

### `Call` is a snapshot

A `Call` never changes after it is created. Each change arrives as a new `Call` through a listener callback; two
snapshots of the same call are equal (`==`, by `id`). Compare `state`, `isMuted` and `isOnHold` to see what changed.

| Property | Meaning |
|---|---|
| `id` | Stable `UUID` for the call |
| `direction` | `OUTGOING` / `INCOMING` |
| `remoteNumber`, `remoteName` | The other party's number and name (`remoteName` may be `null`) |
| `state` | `DIALING` -> `RINGING` -> `CONNECTING` -> `ACTIVE` -> `ENDED` |
| `isMuted`, `isOnHold`, `isVideo` | Call flags |
| `connectedAt` | Epoch milliseconds when conversation began, or `null` (duration: `System.currentTimeMillis() - connectedAt`) |
| `endReason` | When `ENDED`: `LOCAL_HANGUP`, `REMOTE_HANGUP`, `DECLINED`, `BUSY`, `NO_ANSWER`, `MISSED`, `CANCELLED`, `NOT_FOUND`, `FAILED`, `ANSWERED_ELSEWHERE` (`NOT_ENDED` before) |
| `connection` | `NORMAL`, `WEAK`, `RECONNECTING` |

### Listener (main thread)

`CallClientListener` is an interface whose methods all have empty default bodies: implement only what you need.

```kotlin
override fun onRegistrationChanged(client: CallClient, state: RegistrationState, error: CCKException?)
override fun onIncomingCall(client: CallClient, call: Call)          // an incoming call is ringing
override fun onCallChanged(client: CallClient, call: Call)           // state / mute / hold changed
override fun onCallEnded(client: CallClient, call: Call)             // the call's final event
override fun onConsultChanged(client: CallClient, state: ConsultState, sipCode: Int)
override fun onAudioOutputChanged(client: CallClient, output: AudioOutput)
override fun onNetworkChanged(client: CallClient, network: NetworkType)
override fun onQualityChanged(client: CallClient, quality: CallQuality, call: Call)
override fun onPushRegistrationChanged(client: CallClient, registered: Boolean, error: CCKException?)
override fun onAuthTokenExpired(client: CallClient)
```

A call's events arrive in order, never move backwards, and nothing follows `onCallEnded`. An exception thrown by your
listener is caught and logged; it does not affect the SDK.

## 5. Push: `MANAGED` or `FORWARDED`

Incoming calls arrive as high-priority FCM data messages. `CallClientConfiguration.pushMode` says who receives them.

| | `FORWARDED` (recommended) | `MANAGED` (default value) |
|---|---|---|
| Who receives FCM messages | Your `FirebaseMessagingService` | The SDK |
| What your app does | Forward every message and every new token to the SDK | Nothing with messages |
| Use when | The app already uses Firebase (analytics, chat, Flutter / React Native plugins, other push) | Pure native app with no other FCM use. Only one messaging service per app can handle the event: do not use this mode if your app declares its own |

`FORWARDED` code:

```kotlin
class MyMessagingService : FirebaseMessagingService() {
    private val client get() = (application as MyApp).client

    override fun onMessageReceived(message: RemoteMessage) {
        val handled = client.handleIncomingPush(message.data, message.priority, message.sentTime)
        if (!handled) handleMyOwnPush(message)               // not a call push: it is yours
    }

    override fun onNewToken(token: String) {
        client.setFCMToken(token)
    }
}
```

```xml
<service android:name=".MyMessagingService" android:exported="false">
    <intent-filter>
        <action android:name="com.google.firebase.MESSAGING_EVENT" />
    </intent-filter>
</service>
```

- Call `handleIncomingPush` for **every** message. It returns `true` when the message was a call or a call
  cancellation (including a stale one the SDK discarded) and `false` when it is not for the SDK. It returns at once and
  can be called from any thread.
- Also call `client.setFCMToken(token)` once at start with the current token (from
  `FirebaseMessaging.getInstance().token`) and again in `onNewToken`. Without a token this device cannot become a push target: `onPushRegistrationChanged(false, PUSH_REGISTRATION_FAILED)` is
  reported, while outgoing calls still work.
- Pass `message.priority` and `message.sentTime` (they have the constants `CallClient.PRIORITY_HIGH`, `PRIORITY_NORMAL`,
  `PRIORITY_UNKNOWN`). A message that FCM delivered with a lower priority makes the SDK show the notification only,
  because Android does not allow starting its foreground service then.
- `MANAGED` needs no code: add Firebase to the app (`google-services.json` and the `com.google.firebase:firebase-messaging`
  dependency) and create the client in `Application.onCreate()`. The SDK then switches on its own messaging service,
  reads the FCM token itself and handles every call push. With `FORWARDED` it keeps that service switched off, so it
  never competes with yours. Without Firebase Messaging in the app, `MANAGED` cannot receive calls (log
  `CCK-PUSH-NO-FIREBASE`).

A call push is only delivered to an app that was not force-stopped: after *Settings > Force stop* no FCM message reaches
the app until the user opens it again.

The push registers the device with the backend once the auth token, the `extensionId` and the FCM token are all
known (and again when the FCM token changes). The result is `onPushRegistrationChanged`.

## 5A. Call state you can read at any time

```kotlin
client.registrationState        // NONE / REGISTERING / REGISTERED / FAILED / ON_DEMAND
client.activeCalls              // List<Call>: calls that have not ended (0 or 1 in 1.0)
client.networkType              // NONE / WIFI / CELLULAR / OTHER (changes arrive in onNetworkChanged)
client.audioOutput              // current output; assign to change it
client.availableAudioOutputs    // outputs selectable right now (changes arrive in onAudioOutputChanged)
```

## 5B. Call quality

While a call is connected the SDK measures it about once a second and reports it through `onQualityChanged`:

```kotlin
override fun onQualityChanged(client: CallClient, quality: CallQuality, call: Call) {
    // quality.level: GOOD / MEDIUM / BAD (use it for a signal icon)
    // quality.mos: 1 (bad) to 5 (excellent)
    // quality.jitter and quality.latency (round trip): milliseconds
    // quality.packetLoss: percent
    signalIcon.setLevel(quality.level.rawValue)
}
```

The SDK call screen already shows latency, jitter and packet loss, coloured by level, when `callScreen.showsQuality`
is `true`.

## 5C. Call screen, notifications and texts

The SDK draws the call screen and every call notification. Adjust them in the configuration:

```kotlin
val config = CallClientConfiguration().apply {
    callScreen.backgroundColor = 0xFF121318.toInt()   // ARGB
    callScreen.textColor = 0xFFE3E2E9.toInt()
    callScreen.controlColor = 0xFF3F4759.toInt()
    callScreen.answerColor = 0xFF32B366.toInt()
    callScreen.rejectColor = 0xFFBA1A1A.toInt()
    callScreen.secondaryTextColor = 0xFFC5C6D3.toInt() // also the icons of the round buttons
    callScreen.avatarColor = 0xFF1E5EFF.toInt()
    callScreen.avatarTextColor = 0xFFFFFFFF.toInt()   // initial, or "NA" without a name (1.0.1)
    callScreen.avatarRingColor = 0x00000000           // ring around the avatar, none by default (1.0.1)
    callScreen.showsQuality = true                     // latency / jitter / packet loss row
    // callScreen.isEnabled = false                    // only if you always show your own call screen
}
```

- **When it is used:** always when your app is not in the foreground (lock screen, background, notification tap,
  Answer from the notification). While your app is visible, your own call activity is used if you declare one,
  otherwise the SDK screen. Open it yourself with `client.showCallScreen()`, for example from an "in call" banner.
- **Texts:** every text is a string resource. English is the default and Vietnamese is included. To change a text or
  add a language, declare the same name in your app's `res/values*/strings.xml`; your resources win:

  ```xml
  <!-- res/values/strings.xml of your app -->
  <string name="cck_call_answer">Pick up</string>
  <string name="cck_notification_missed_title">You missed a call</string>
  ```

  | Group | Keys |
  |---|---|
  | Call states | `cck_call_incoming`, `cck_call_calling`, `cck_call_ringing`, `cck_call_connecting`, `cck_call_answering`, `cck_call_ending`, `cck_call_on_hold`, `cck_call_unknown_caller`, `cck_call_avatar_unknown` |
  | Buttons | `cck_call_answer`, `cck_call_reject`, `cck_call_end`, `cck_call_mute`, `cck_call_keypad`, `cck_call_speaker`, `cck_call_hold`, `cck_call_hide_keypad`, `cck_call_swipe_hint`, `cck_call_state_on`, `cck_call_state_off`, `cck_call_answer_failed` |
  | End reasons | `cck_call_ended`, `cck_call_ended_declined`, `cck_call_ended_busy`, `cck_call_ended_no_answer`, `cck_call_ended_missed`, `cck_call_ended_caller_hung_up`, `cck_call_ended_not_found`, `cck_call_ended_failed`, `cck_call_ended_elsewhere` |
  | Quality row | `cck_call_quality_latency`, `cck_call_quality_jitter`, `cck_call_quality_loss`; `cck_call_quality_good`, `cck_call_quality_medium`, `cck_call_quality_bad` (read by TalkBack) |
  | Notifications | `cck_notification_call`, `cck_notification_in_call`, `cck_notification_incoming`, `cck_notification_connecting`, `cck_notification_service`, `cck_notification_service_ready`, `cck_notification_service_connecting` |
  | Notification channels | `cck_notification_channel_calls`, `cck_notification_channel_calls_description`, `cck_notification_channel_incoming_description`, `cck_notification_channel_missed`, `cck_notification_channel_missed_description` |
  | Missed calls | `cck_notification_missed_title`, `cck_notification_missed_call_back` |

  `cck_call_ended_caller_hung_up` is shown when an incoming call ends before it is answered and the user did not
  decline it (the caller hung up, or the call never reached the phone). An outgoing call the far end rejects shows
  `cck_call_ended_declined`.

- **Notification icon:** every call notification (incoming, ongoing, missed) uses the same small icon. The SDK takes
  your drawable `ic_notification` if your app has one, otherwise your Firebase default notification icon
  (`com.google.firebase.messaging.default_notification_icon` meta-data), otherwise a neutral SDK icon. Android draws
  small icons as a single colour: use a white glyph on a transparent background, not your launcher icon.
- **App icon in the system call history:** the SDK registers your launcher icon and app name with the system, so call
  details and account pickers show your app (Samsung One UI still lists the entries by number only).

### Using your own call screen

While your app is in the foreground you can show your own call screen instead of the SDK's. Add this filter to your
call activity:

```xml
<activity android:name=".MyCallActivity" android:launchMode="singleTop" android:exported="false">
    <intent-filter>
        <action android:name="${applicationId}.ACTION_INCOMING_CALL" />
        <category android:name="android.intent.category.DEFAULT" />
        <data android:scheme="callcommonsdk" android:host="incoming_call" />
    </intent-filter>
</activity>
```

- **App in the foreground:** the SDK opens nothing itself. Open your screen after `startCall` succeeds (outgoing) and in
  `onIncomingCall` (incoming). A tap on a call notification or its Answer button opens this activity (it is reused
  through `onNewIntent`).
- **App in the background, on the lock screen, woken by a push, call-back from the call history:** the SDK screen is
  shown. An app's own screen lives inside its running UI and cannot be brought up quickly enough from there; colour and
  texts of the SDK screen (above) keep it on brand.
- When the user returns to your app during a call, read `client.activeCalls` and show your screen, or call
  `client.showCallScreen()` to use the SDK's.
- `callScreen.isEnabled = false` turns the SDK screen off everywhere; then your activity is also launched from the lock
  screen (full-screen notification). Only do this in a native app whose call activity can draw itself from a cold start.

### Flutter and React Native

In a Flutter or React Native app the whole UI runs in one activity (`MainActivity`, a `FlutterActivity` /
`ReactActivity`) and the call screen is a route inside it. The same rules apply:

1. Add the intent filter above to `MainActivity` in `android/app/src/main/AndroidManifest.xml` (keep
   `android:launchMode="singleTop"`, the default of the Flutter and React Native templates).
2. Forward the listener events to Dart / JavaScript and navigate to your call route on `onIncomingCall` and after
   `startCall`.
3. In `MainActivity.onNewIntent`, when the intent has the action `<applicationId>.ACTION_INCOMING_CALL`, tell Dart /
   JavaScript to show the call route (the user tapped a call notification or Answer).
4. Leave `callScreen.isEnabled` at `true`. When the app is in the background or the process was started by a push, the
   Flutter / JavaScript engine is not ready in time to show a call, so the SDK screen is used; set its colours and
   override the `cck_*` strings in `android/app/src/main/res/values*/strings.xml` to match your app.
5. Create the `CallClient` in the native `Application.onCreate()` (not from Dart / JavaScript after start-up), so a push
   that starts the process finds the client.

This mirrors iOS, where the system call UI (CallKit) is used outside the app and your own screen inside it.

## 5D. Missed calls and the device call history

```kotlin
val config = CallClientConfiguration().apply {
    showsMissedCallNotification = true   // default: "Missed call" notification with a Call back action
    includesCallsInRecents = true        // default: calls are written to the device call history
}
```

- With `includesCallsInRecents`, add `WRITE_CALL_LOG` to the permissions you request (`missingPermissions()` lists
  it). Google Play asks you to declare this permission in the Play Console (see [operations.md](operations.md)).
- *Call back* from the device history or from the missed-call notification places the call through the SDK and
  opens the SDK call screen. If the call cannot start (no client, not signed in, another call in progress, microphone
  not granted), your launch activity is opened instead with action
  `vn.vihat.callcommonkit.ACTION_MAKE_CALL_FROM_LOG` and the string extra `phone_number`; call `startCall` there
  after the user signs in or grants the permission. A `tel:` link or another app never makes the SDK call directly:
  it only opens your app the same way.

```kotlin
// In your launch activity (onCreate and onNewIntent)
if (intent.action == "vn.vihat.callcommonkit.ACTION_MAKE_CALL_FROM_LOG") {
    intent.getStringExtra("phone_number")?.let { number -> viewModel.callWhenReady(number) }
}
```

## 5E. Shutting down

You normally keep the client for the whole process. To release it (for example before creating one with another
configuration):

```kotlin
client.closeAndAwait()          // suspend; Java: client.close(() -> { ... })
```

`close()` ends every call (one `onCallEnded` each), stops the registration and frees the SDK's resources. The stored
account is kept: `close()` is **not** sign-out. For sign-out call `unregister()` and `setAuthToken(null)` first.
After `close()` every command fails with `INVALID_STATE`; create a new `CallClient` to continue.

## 5F. Java

Every command has a callback form for Java (`CompletionCallback`, `ResultCallback<T>`); callbacks run on the main
thread.

```java
CallClientConfiguration config = new CallClientConfiguration();
config.setPushMode(PushMode.FORWARDED);
config.setEnvironment(ServerEnvironment.DEVELOPMENT);
config.setFirebaseProjectId("my-firebase-project");   // optional: sent with the push registration
CallClient client = new CallClient(context, config);

client.setAuthToken(token);
client.fetchExtensions((extensions, error) -> {
    if (error != null || extensions == null || extensions.isEmpty()) return;
    client.register(extensions.get(0).getCredentials(), registerError -> { /* null = stored */ });
});
client.startCall("0901234567", false, (call, error) -> { /* call == null when error != null */ });
client.setMuted(true, call, error -> { });
client.end(call);
```

## 6. Errors — `CCKError` (stable codes)

Every error is a `CCKException`; read `exception.error` (a `CCKError`) or `exception.code`.

| Code | Name | When |
|---|---|---|
| 1 | `ENGINE_IN_USE` | Another `CallClient` is still open in this process |
| 2 | `INVALID_CREDENTIALS` | Missing username / password / realm |
| 3 | `REGISTRATION_FAILED` | The PBX rejected the registration |
| 4 | `TIMEOUT` | The PBX did not answer in time |
| 5 | `CALL_NOT_FOUND` | The call already ended, or does not belong to this client |
| 6 | `INVALID_NUMBER` | Empty, malformed, or your own number |
| 7 | `PERMISSION_DENIED` | Microphone permission not granted (camera for a video call) |
| 8 | `CALL_IN_PROGRESS` | Another call is already being set up |
| 9 | `NO_NETWORK` | No network connection |
| 10 | `CALL_FAILED` | Could not start, or the command failed |
| 11 | `INVALID_STATE` | The command does not apply in this state (hold while ringing, any command after `close()`, ...) |
| 12 | `CONSULT_FAILED` | A consultation could not start, complete or be cancelled |
| 13 | `AUTH_TOKEN_MISSING` | `setAuthToken` was never called and a backend-dependent feature is waiting for a token |
| 14 | `AUTH_TOKEN_EXPIRED` | The backend rejected the token: call `setAuthToken` again with a fresh one |
| 15 | `EXTENSION_NOT_FOUND` | The extension in `SIPCredentials.extensionId` does not exist, or does not belong to this user |
| 16 | `PUSH_REGISTRATION_FAILED` | The backend would not accept this device as a push destination, or no FCM token in `FORWARDED` mode |
| 17 | `BACKEND_UNAVAILABLE` | The backend did not respond after retries |
| 18 | `TLS_UNTRUSTED` | The PBX's TLS certificate is not valid, so the SDK refuses to connect. Nothing for your app to fix: report it to whoever operates the PBX |

## 7. Logging

`config.logHandler = LogHandler { level, text -> ... }` receives every SDK log line **on the thread that wrote it**
(handle it quickly and hop to your own executor). The SDK also writes to Logcat with the tag `CallCommonKit`.
Log lines never contain passwords or tokens.

Send logs to support (requires `setAuthToken`): `client.uploadLogs()`. The SDK uploads recent log lines (INFO and above,
with phone numbers, passwords and tokens masked; no signalling traces) to the backend.

For log levels, troubleshooting by symptom, and the upgrade procedure, see [operations.md](operations.md).

## 8. Next steps

- Full reference for every method and type: [api-reference.md](api-reference.md).
- Logging, troubleshooting, upgrades and the Google Play checklist: [operations.md](operations.md).
- Event order for each scenario (outgoing, incoming, missed calls, network loss): [flows.md](flows.md).
- Before you submit to Google Play, see the checklist in [operations.md](operations.md#4-submitting-to-google-play).
