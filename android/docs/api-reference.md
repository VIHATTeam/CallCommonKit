# CallCommonKit for Android — API Reference

> **Version:** 1.0.3 · Package `vn.vihat.callcommonkit` (the only public package)

Conventions used throughout:

- **Two forms.** Every command that completes later has a **callback form** (for Java and Kotlin) and a **`suspend` form**
  (Kotlin only, hidden from Java). They behave identically. In the callback forms the callback parameter is a required
  argument; where the callback is optional it is nullable, so pass `null`. The `suspend` form resumes in the caller's
  coroutine context; cancelling the coroutine does not cancel the command, only the result is discarded.
- **Threads.** Commands and property reads may be used from any thread and return at once. Every
  `CallClientListener` method and every callback runs on the **main thread**, in order. `LogHandler` runs on the thread
  that wrote the line.
- **Enums** carry their number as `rawValue` and have a companion `fromRawValue(Int)` that returns `null` for an unknown
  number. The numbers never change.

Contents: [1. Callback types](#1-callback-types) · [2. CallClient](#2-callclient) ·
[3. CallClientConfiguration](#3-callclientconfiguration) · [4. CallClientListener](#4-callclientlistener) ·
[5. Data types](#5-data-types) · [6. Enums](#6-enums) · [7. Errors](#7-errors) · [8. CallScreenOptions](#8-callscreenoptions)

---

## 1. Callback types

```kotlin
fun interface CompletionCallback { fun onComplete(error: CCKException?) }            // error == null: success
fun interface ResultCallback<T : Any> { fun onResult(result: T?, error: CCKException?) }  // exactly one is non-null
fun interface LogHandler { fun onLog(level: LogLevel, text: String) }                // logging thread: be fast, never block
```

`CompletionCallback` and `ResultCallback` run on the main thread. `Runnable` is used for `unregister` and `close`
(no error is reported).

---

## 2. `CallClient`

```kotlin
class CallClient @Throws(CCKException::class) constructor(context: Context, configuration: CallClientConfiguration)
```

One instance per process. Create it in `Application.onCreate()` of the main process and keep it in an `Application`
field. Only `context.applicationContext` is kept.

Throws `CCKException`: `ENGINE_IN_USE` when another client is still open in the process, `INVALID_STATE` outside the
app's main process. A client that is merely unreachable is **not** reclaimed by the garbage collector: close it with
`close()` first.

### 2.1 Properties

| Property | Type | Access | Notes |
|---|---|---|---|
| `listener` | `CallClientListener?` | read/write | A single listener, held strongly. While it is `null`, events are buffered and replayed in order when you set it (non-call events are coalesced to the latest of each kind; the buffer is capped at 50 events) |
| `configuration` | `CallClientConfiguration` | read | The copy taken at creation |
| `registrationState` | `RegistrationState` | read | `NONE` at start |
| `keepRegisteredInForeground` | `Boolean` | read/write | Takes effect at once when registered. "Foreground" = at least one started Activity of your app, or a live call. In the background the push flow always applies |
| `activeCalls` | `List<Call>` | read | Calls not ended, oldest first, immutable |
| `networkType` | `NetworkType` | read | |
| `audioOutput` | `AudioOutput` | read/write | Assigning a value that is not in `availableAudioOutputs` keeps the current one. Success is reported by `onAudioOutputChanged` |
| `availableAudioOutputs` | `List<AudioOutput>` | read | Outputs selectable right now |

Property reads return the value last published to the main thread; they are consistent with the event stream when read
on the main thread.

### 2.2 Token and push

```kotlin
fun setAuthToken(token: String?)
fun setFCMToken(token: String?)
fun handleIncomingPush(data: Map<String, String>): Boolean
fun handleIncomingPush(data: Map<String, String>, priority: Int): Boolean
fun handleIncomingPush(data: Map<String, String>, priority: Int, sentTime: Long): Boolean   // Kotlin: priority and sentTime default
companion object { const val PRIORITY_UNKNOWN = 0; const val PRIORITY_HIGH = 1; const val PRIORITY_NORMAL = 2 }
```

| Member | Description |
|---|---|
| `setAuthToken` | The signed-in user's Bearer token, with a workspace selected. `null` on sign-out. **Never stored by the SDK**: call it again after every process start. Any thread |
| `setFCMToken` | The app's FCM token. **Required in `FORWARDED` mode** (at start and in `onNewToken`). In `MANAGED` mode the SDK reads the token itself; a non-null value here overrides it. Any thread |
| `handleIncomingPush` | `FORWARDED` mode: pass every FCM message from your messaging service. `priority` is `RemoteMessage.priority`, `sentTime` is `RemoteMessage.sentTime` in epoch milliseconds (`0` = unknown). Returns `true` when the SDK recognised a call or a cancellation (including an expired one it discarded), `false` when the message is not for the SDK and you should handle it. Returns at once; any thread. The `data` map is passed unmodified |

A delivery whose priority is not `PRIORITY_HIGH` is shown through the call notification only (Android does not allow
starting a foreground service from such a message). A call push older than its time-to-live is ignored. Duplicate
deliveries of one message produce one incoming call.

### 2.3 Account

```kotlin
fun register(credentials: SIPCredentials, callback: CompletionCallback)
suspend fun register(credentials: SIPCredentials)
fun unregister(callback: Runnable?)
suspend fun unregister()
fun fetchExtensions(callback: ResultCallback<List<ExtensionInfo>>)
suspend fun fetchExtensions(): List<ExtensionInfo>
fun uploadLogs(callback: CompletionCallback?)
suspend fun uploadLogs()
```

| Command | Possible `CCKError` |
|---|---|
| `register` | `INVALID_CREDENTIALS`, `REGISTRATION_FAILED`, `TIMEOUT`, `NO_NETWORK`, `AUTH_TOKEN_MISSING` (when `proxy` is `null`, there is no token and no cached server), `TLS_UNTRUSTED` |
| `fetchExtensions` | `AUTH_TOKEN_MISSING`, `AUTH_TOKEN_EXPIRED`, `BACKEND_UNAVAILABLE`, `NO_NETWORK`, `EXTENSION_NOT_FOUND` |
| `uploadLogs` | `AUTH_TOKEN_MISSING`, `AUTH_TOKEN_EXPIRED`, `BACKEND_UNAVAILABLE`, `NO_NETWORK` |
| `unregister` | none |

- `register` with `keepRegisteredInForeground == false` (default): stores the account (encrypted on the device) and
  completes at once with `registrationState == ON_DEMAND`. With `true`: completes when the PBX has accepted the
  registration (`REGISTERED`).
- `unregister`: ends live calls (one `onCallEnded` each), removes this device's push registration, clears the stored
  account and stops the call engine. Then `registrationState == NONE`, and the client stays usable. Order:
  `onCallEnded` for every live call, then `onRegistrationChanged(NONE, null)`, then the callback. For a full sign-out
  call `unregister()` and then `setAuthToken(null)`.
- `fetchExtensions`: an empty list is not an error.
- `uploadLogs`: uploads recent INFO-and-above lines, masked, no signalling traces. Needs `setAuthToken`.

### 2.4 Calls

```kotlin
fun startCall(to: String, video: Boolean, callback: ResultCallback<Call>)
suspend fun startCall(to: String, video: Boolean = false): Call
fun answer(call: Call, callback: CompletionCallback?)
suspend fun answer(call: Call)
fun end(call: Call)
fun setMuted(muted: Boolean, call: Call, callback: CompletionCallback?)
suspend fun setMuted(muted: Boolean, call: Call)
fun setOnHold(onHold: Boolean, call: Call, callback: CompletionCallback?)
suspend fun setOnHold(onHold: Boolean, call: Call)
fun sendDTMF(digits: String, call: Call, callback: CompletionCallback?)
suspend fun sendDTMF(digits: String, call: Call)
fun transfer(call: Call, to: String, callback: CompletionCallback?)
suspend fun transfer(call: Call, to: String)
fun startConsult(call: Call, to: String, callback: CompletionCallback?)
suspend fun startConsult(call: Call, to: String)
fun completeConsult(callback: CompletionCallback?)
suspend fun completeConsult()
fun cancelConsult(callback: CompletionCallback?)
suspend fun cancelConsult()
```

| Command | Possible `CCKError` |
|---|---|
| `startCall` | `INVALID_NUMBER`, `PERMISSION_DENIED`, `CALL_IN_PROGRESS`, `NO_NETWORK`, `CALL_FAILED`, `REGISTRATION_FAILED`, `TIMEOUT`, `TLS_UNTRUSTED` |
| `answer` | `CALL_NOT_FOUND`, `INVALID_STATE` (not a ringing incoming call), `PERMISSION_DENIED`, `CALL_FAILED` |
| `end` | none (harmless on an ended call) |
| `setMuted`, `setOnHold`, `sendDTMF` | `CALL_NOT_FOUND`, `INVALID_STATE` (only on an `ACTIVE` call), `CALL_FAILED` |
| `transfer` | `CALL_NOT_FOUND`, `INVALID_NUMBER`, `INVALID_STATE`, `CALL_FAILED` |
| `startConsult` | `CONSULT_FAILED`, `CALL_NOT_FOUND`, `INVALID_NUMBER`, `INVALID_STATE` |
| `completeConsult`, `cancelConsult` | `CONSULT_FAILED`, `INVALID_STATE` |

- `startCall` completes **as soon as the call exists** (not yet connected; usually `DIALING`). When the account is on
  demand, it registers first. It needs `RECORD_AUDIO` (and `CAMERA` for video); the SDK never prompts, it fails with
  `PERMISSION_DENIED`.
- `answer`'s completion means "request sent"; the call turns `ACTIVE` through `onCallChanged`.
- `end` declines a ringing incoming call and hangs up any other. It never blocks and reports no error; the result is
  `onCallEnded`.
- Mute and hold are flags of an `ACTIVE` call. Muting during a consultation reports `INVALID_STATE`.
  `setOnHold` completes when the matching hold event arrives, or after 3 seconds if the command was accepted and the
  event is slow.
- `sendDTMF` accepts `0`-`9`, `*`, `#`.
- `transfer` is a blind transfer: the call ends when the other side accepts.
- A consultation (`startConsult`) holds the customer and calls the extension; progress arrives through
  `onConsultChanged`. Only one consultation exists at a time.
- `answer` and `end` also work when the user acts on the system call UI or the notification; they take the same path
  as your commands.

### 2.5 Android-only members

```kotlin
fun missingPermissions(): List<String>
fun missingPermissions(withVideo: Boolean): List<String>
fun showCallScreen(): Boolean
fun close(completion: Runnable?)
suspend fun closeAndAwait()
```

| Member | Description |
|---|---|
| `missingPermissions(withVideo)` | Manifest names of the runtime permissions your app still has to request: `RECORD_AUDIO`, `POST_NOTIFICATIONS` (API 33+), `BLUETOOTH_CONNECT` (API 31+), `CAMERA` (only when `withVideo` is `true`), `READ_PHONE_STATE` (API 24-25, optional), `WRITE_CALL_LOG` (while `includesCallsInRecents` is on). It requests nothing and is safe on any thread |
| `showCallScreen()` | Opens the SDK call screen for the current call, for example when the user returns to the call from your app. Returns `false` when there is no call or `CallScreenOptions.isEnabled` is `false`; `true` means the screen was requested (Android may ignore a request made while the app is in the background). Any thread |
| `close(completion)` / `closeAndAwait()` | Releases the client explicitly: refuses new commands, hangs up all calls (`onCallEnded` for each), silences the listener, unregisters, stops the call engine and releases the process-wide slot. Every pending callback completes with `INVALID_STATE`. `completion` runs on the main thread when the slot is released; only then can a new client be created. The shutdown has an 8-second deadline after which the slot is released anyway. Idempotent. **Not a sign-out**: the stored account is kept (use `unregister` for that). Most apps never call it |

---

## 3. `CallClientConfiguration`

```kotlin
class CallClientConfiguration()     // mutable until passed to CallClient
```

| Property | Type | Default | Notes |
|---|---|---|---|
| `pushMode` | `PushMode` | `MANAGED` | Who receives FCM messages (see integration guide, section 5) |
| `keepRegisteredInForeground` | `Boolean` | `false` | Initial value; changeable later on the client |
| `logLevel` | `LogLevel` | `INFO` | |
| `logHandler` | `LogHandler?` | `null` | Receives every log line, on the logging thread |
| `environment` | `ServerEnvironment` | `PRODUCTION` | Picks one of the two backends built into the SDK. No URL is ever configured. **In 1.0.3 the production backend is not serving yet: use `DEVELOPMENT`** |
| `firebaseProjectId` | `String?` | `null` | Sent with the push registration when your app uses several Firebase projects |
| `includesCallsInRecents` | `Boolean` | `true` | Writes incoming, outgoing and missed calls to the device call history. Needs the `WRITE_CALL_LOG` runtime permission (nothing is written without it) |
| `showsMissedCallNotification` | `Boolean` | `true` | Posts a "Missed call" notification with a *Call back* action when an incoming call ends as `MISSED`. Turn it off if your app posts its own |
| `callScreen` | `CallScreenOptions` | defaults | The SDK call screen (section 8) |

The configuration is read **once**, when the client is created; the client keeps a copy. Logs also go to Logcat with the
tag `CallCommonKit`.

If the selected environment is not available, backend calls fail with `BACKEND_UNAVAILABLE` (never
`AUTH_TOKEN_MISSING`), and push registration reports the same code.

---

## 4. `CallClientListener`

```kotlin
interface CallClientListener {
    fun onRegistrationChanged(client: CallClient, state: RegistrationState, error: CCKException?)
    fun onIncomingCall(client: CallClient, call: Call)
    fun onCallChanged(client: CallClient, call: Call)
    fun onCallEnded(client: CallClient, call: Call)
    fun onConsultChanged(client: CallClient, state: ConsultState, sipCode: Int)
    fun onAudioOutputChanged(client: CallClient, output: AudioOutput)
    fun onNetworkChanged(client: CallClient, network: NetworkType)
    fun onQualityChanged(client: CallClient, quality: CallQuality, call: Call)
    fun onPushRegistrationChanged(client: CallClient, registered: Boolean, error: CCKException?)
    fun onAuthTokenExpired(client: CallClient)
}
```

Every method has an empty default body (real interface default methods, also for Java): implement only what you need.
All methods run on the main thread. An exception thrown by a method is caught and logged and does not affect the SDK.

| Method | When | Notes |
|---|---|---|
| `onRegistrationChanged` | Every `RegistrationState` change | `error` is non-null only when `state == FAILED` (default `REGISTRATION_FAILED`). `ON_DEMAND` is not an error |
| `onIncomingCall` | A call is ringing | Also arrives for a call that already ended before your listener was attached, immediately followed by `onCallEnded` |
| `onCallChanged` | State, mute, hold or connection changed | A new `Call` snapshot |
| `onCallEnded` | The call's **final** event | Read `call.endReason` |
| `onConsultChanged` | Progress of an attended transfer | `sipCode`: 180 or 183 ringing, 200 answered, the final code when ended, 0 when no response |
| `onAudioOutputChanged` | The active route changed | |
| `onNetworkChanged` | The network type changed | Informational: the SDK moves registration and live calls itself; a live call shows `RECONNECTING` then `NORMAL` |
| `onQualityChanged` | About once a second, for the active call only | |
| `onPushRegistrationChanged` | The backend accepted or rejected this device as a push target | `registered == true && error == null`: ready to receive calls while the app is closed |
| `onAuthTokenExpired` | The backend rejected the token | Get a fresh token and call `setAuthToken` again; the SDK retries the pending work |

Order guarantees: events of one call arrive in order and never move backwards; nothing follows `onCallEnded` for that
call; exactly one `onIncomingCall` and one `onCallEnded` per call your app has seen (also on sign-out). A call the system
refuses to admit (for example while a cellular call is active) is declined automatically: you receive `onIncomingCall`
then `onCallEnded` with `DECLINED`.

---

## 5. Data types

All are immutable and thread-safe. The SDK creates `Call`, `CallQuality` and `ExtensionInfo`; your app cannot.

### 5.1 `SIPCredentials`

```kotlin
class SIPCredentials(
    username: String, password: String, realm: String,
    proxy: String? = null,          // "host" or "host:port"; null: the SDK picks the server for the realm (needs setAuthToken first)
    extensionId: String? = null,    // required to receive incoming calls by push
)
```

Properties: `username`, `password`, `realm`, `proxy`, `extensionId`. Java has overloads with 3, 4 and 5 arguments.
`toString()` prints `SIPCredentials(username@realm)` and never the password.

### 5.2 `ExtensionInfo`

Properties: `id`, `number`, `password`, `realm`, `outboundProxy` (`String?`) and `credentials` (a ready-made
`SIPCredentials`; its `extensionId` is `null` when `id` is empty). Do not log or store `password`.

### 5.3 `Call`

| Property | Type | Meaning |
|---|---|---|
| `id` | `java.util.UUID` | Stable for the whole call |
| `direction` | `CallDirection` | |
| `remoteNumber` | `String` | |
| `remoteName` | `String?` | |
| `state` | `CallState` | |
| `isVideo`, `isMuted`, `isOnHold` | `Boolean` | |
| `endReason` | `CallEndReason` | `NOT_ENDED` until `state == ENDED` |
| `sipCode` | `Int` | Last SIP status code of the call, `0` when none (for diagnostics) |
| `connectedAt` | `Long?` | Epoch milliseconds when the call became `ACTIVE`; `null` before |
| `connection` | `CallConnection` | |

A `Call` is a snapshot: each change arrives as a new instance. `equals`/`hashCode` use `id` only, so `==` means "same
call", not "same state". `toString()` is compact and redacted (never a full number).

### 5.4 `CallQuality`

| Property | Type | Meaning |
|---|---|---|
| `level` | `CallQuality.Level` | `GOOD`, `MEDIUM`, `BAD` |
| `mos` | `Double` | 1 (bad) to 5 (excellent) |
| `jitter` | `Double` | milliseconds; current jitter of the worse direction (1.0.3) |
| `packetLoss` | `Double` | percent; worse direction, incoming over the last ~10 s (1.0.3) |
| `latency` | `Double` | round trip, milliseconds; from the latest measurement (1.0.3) |

---

## 6. Enums

| Enum | Entries (number) |
|---|---|
| `CallState` | `DIALING` 0, `RINGING` 1, `CONNECTING` 2, `ACTIVE` 3, `ENDED` 4 |
| `CallDirection` | `OUTGOING` 0, `INCOMING` 1 |
| `CallEndReason` | `NOT_ENDED` 0, `LOCAL_HANGUP` 1, `REMOTE_HANGUP` 2, `DECLINED` 3, `BUSY` 4, `NO_ANSWER` 5, `MISSED` 6, `CANCELLED` 7, `NOT_FOUND` 8, `FAILED` 9, `ANSWERED_ELSEWHERE` 10 |
| `AudioOutput` | `RECEIVER` 0, `SPEAKER` 1, `BLUETOOTH` 2, `HEADPHONES` 3, `CAR_AUDIO` 4 |
| `NetworkType` | `NONE` 0, `WIFI` 1, `CELLULAR` 2, `OTHER` 3 |
| `CallConnection` | `NORMAL` 0, `WEAK` 1, `RECONNECTING` 2 |
| `CallQuality.Level` | `GOOD` 0, `MEDIUM` 1, `BAD` 2 |
| `ConsultState` | `DIALING` 0, `RINGING` 1, `ANSWERED` 2, `ENDED` 3 |
| `RegistrationState` | `NONE` 0, `REGISTERING` 1, `REGISTERED` 2, `FAILED` 3, `ON_DEMAND` 4 |
| `PushMode` | `MANAGED` 0, `FORWARDED` 1 |
| `LogLevel` | `ERROR` 1, `WARNING` 2, `INFO` 4, `DEBUG` 5 (there is no 3) |
| `ServerEnvironment` | `PRODUCTION` 0, `DEVELOPMENT` 1 |
| `CCKError` | codes 1-18, see section 7 |

Each enum has `rawValue` and `fromRawValue(Int)` (`CCKError` has `code` and `fromCode(Int)`).

Notes:

- `RegistrationState.ON_DEMAND` is **not an error**: it is the normal state of the default flow (the account is stored and
  the SDK registers when a push arrives or a call is placed).
- `CallEndReason` mapping: a connected call ends as `LOCAL_HANGUP` or `REMOTE_HANGUP`. An incoming call that never
  connected ends as `DECLINED` (you or the system declined it), `ANSWERED_ELSEWHERE` (another device answered), or `MISSED`.
  An outgoing call that never connected ends as `CANCELLED` (you hung up first), `BUSY`, `DECLINED` (the far end
  rejected), `NO_ANSWER`, `NOT_FOUND`, or otherwise `FAILED`. `Call.sipCode` has the final result code for logs.
- `NetworkType.OTHER` also covers VPN-only and similar links; `NONE` means no validated internet network.
- `AudioOutput.CAR_AUDIO` is reported when the active communication device is a car accessory; on Android 11 and older it
  may be reported as `BLUETOOTH`.

---

## 7. Errors

```kotlin
enum class CCKError(val code: Int)
class CCKException(error: CCKError, message: String? = null, cause: Throwable? = null) : Exception
// CCKException.error: CCKError, CCKException.code: Int
```

Every error the SDK reports is a `CCKException`. Its message is a fixed English sentence per code and never contains
passwords, tokens or full phone numbers. Branch on `error` or `code`, not on the message.

| Code | Name | Cause |
|---|---|---|
| 1 | `ENGINE_IN_USE` | Another `CallClient` is open in this process |
| 2 | `INVALID_CREDENTIALS` | `username`, `password` or `realm` empty |
| 3 | `REGISTRATION_FAILED` | The PBX rejected the registration, or it could not be sent |
| 4 | `TIMEOUT` | The PBX did not answer in time |
| 5 | `CALL_NOT_FOUND` | The call ended, or does not belong to this client |
| 6 | `INVALID_NUMBER` | Empty, malformed, or your own number |
| 7 | `PERMISSION_DENIED` | `RECORD_AUDIO` not granted (and `CAMERA` for a video call) |
| 8 | `CALL_IN_PROGRESS` | Another call is being set up or is running |
| 9 | `NO_NETWORK` | No network |
| 10 | `CALL_FAILED` | The call could not start, or a command failed; also the fallback for any unmapped failure |
| 11 | `INVALID_STATE` | The command does not fit the call state; any command after `close()`; creating the client outside the main process |
| 12 | `CONSULT_FAILED` | A consultation could not start, complete or be cancelled |
| 13 | `AUTH_TOKEN_MISSING` | `setAuthToken` was not called and the feature needs the backend |
| 14 | `AUTH_TOKEN_EXPIRED` | The backend rejected the token |
| 15 | `EXTENSION_NOT_FOUND` | `extensionId` unknown or not the user's |
| 16 | `PUSH_REGISTRATION_FAILED` | The backend would not accept this device as a push target; or `FORWARDED` mode without `setFCMToken` |
| 17 | `BACKEND_UNAVAILABLE` | The backend is unreachable after retries |
| 18 | `TLS_UNTRUSTED` | The PBX's TLS certificate is refused. Nothing the app can fix; do not retry in a loop |

Token rules: a token that is about to expire (less than 60 seconds left) fails with `AUTH_TOKEN_EXPIRED` before it is
sent; a rejected token raises one `onAuthTokenExpired` per token. A rejection that only means "no workspace selected"
is not reported as expiry.

---

## 8. `CallScreenOptions`

The SDK ships a call screen, because on Android a self-managed call gets no system in-call screen. Configure it with
`CallClientConfiguration.callScreen`.

```kotlin
class CallScreenOptions()                    // colours are ARGB ints (@ColorInt)
```

| Property | Type | Default | Notes |
|---|---|---|---|
| `isEnabled` | `Boolean` | `true` | `false` turns the SDK screen off everywhere; your own call activity (if you declare one) is used instead |
| `backgroundColor` | `Int` | `0xFF121318` | |
| `textColor` | `Int` | `0xFFE3E2E9` | Caller name and timer; a button that is on is filled with this colour |
| `secondaryTextColor` | `Int` | `0xFFC5C6D3` | Number under the name, call state, quality labels and the icons of the round buttons |
| `controlColor` | `Int` | `0xFF3F4759` | Buttons and keypad |
| `answerColor` | `Int` | `0xFF32B366` | |
| `rejectColor` | `Int` | `0xFFBA1A1A` | |
| `avatarColor` | `Int` | `0xFF1E5EFF` | Avatar circle |
| `avatarTextColor` | `Int` | `0xFFFFFFFF` | The caller's initial, or `NA` when the caller has no name. Since 1.0.1 |
| `avatarRingColor` | `Int` | `0x00000000` | Ring around the avatar; transparent draws none. Since 1.0.1 |
| `showsQuality` | `Boolean` | `true` | Row with latency, jitter and packet loss, coloured by level |

Behaviour:

- When the app is **not** in the foreground (lock screen, background, notification tap, Answer from the notification,
  ongoing call), the SDK screen is always the one shown.
- When the app is in the foreground: if your app declares its own call activity (action
  `<applicationId>.ACTION_INCOMING_CALL`, or `android.intent.action.CALL`, with data `callcommonsdk://incoming_call`)
  that activity is used and the SDK opens nothing itself. Otherwise the SDK screen opens for an outgoing call once
  `startCall` succeeds and for an incoming call. `showCallScreen()` opens it on demand.
- Ringing: swipe right to answer, left to reject (TalkBack actions "Answer" / "Reject"). Connected: Mute, Keypad,
  Speaker, Hold, End. At the end it shows a reason text (no protocol codes) and closes after 1.5 seconds.
- Swiping the screen away from recents ends the call (an unanswered incoming call is declined). `close()` closes it.
- A second incoming call during a call shows only its notification.
- Texts are string resources named `cck_call_*` (call screen) and `cck_notification_*` (notifications and channels).
  English is the default; Vietnamese ships in `values-vi`. Override any key, or add a language, by declaring the same
  name in your own `res/values*/strings.xml`: your app's resources win.
