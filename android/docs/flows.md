# CallCommonKit for Android — Event Flows

> **Audience:** Android developers who have read the [integration guide](integration.md) and need to know *what happens
> when*, so they can put their own code in the right place.
> **Version:** 1.0.2 · Android 7.0 (API 24)+

This document describes the order of events. Setup and the full error-code table live in `integration.md`; error codes
appear here only when they are the outcome of a specific step.

**Three rules that apply to every flow:**

1. Every listener callback and every completion arrives on the **main thread**. Update your UI directly.
2. `Call` is an **immutable snapshot**. Each change produces a new `Call`; two snapshots of the same call are `==` by
   `id`. Store `call.id`, not a `Call` object, when comparing state.
3. The events of one call arrive **in order, never moving backwards**, and **nothing follows `onCallEnded`**.

---

## 1. App launch

### Why you create the client in `Application.onCreate()`

A call push can start your process with no Activity and no UI. The SDK must already exist at that moment to show the
call to the system. So create the `CallClient` in `Application.onCreate()` of the main process, **before** anything else,
and keep a **strong reference** to it for the lifetime of the process. It needs no token and no extension account to be
created.

```text
Android        App                          SDK
   │ Application.onCreate                        │
   ├──────────────►│ CallClientConfiguration()   │
   │               │ CallClient(context, config) │
   │               ├────────────────────────────►│ claims the process-wide slot (one client / process)
   │               │                             │ creates notification channels, system call account (API 26+)
   │               │◄────────────────────────────┤ client (or throws CCKException(ENGINE_IN_USE))
   │               │ client.listener = ...       │
   │               │ client.setAuthToken(...)    │ (if the app has a stored login: cheap, recommended)
```

### Steps

| # | Who | What |
|---|---|---|
| 1 | Android | Calls `Application.onCreate()` (in every process of your app: create the client in the main process only). |
| 2 | App | Creates a `CallClientConfiguration`. It is read once, at creation, except `keepRegisteredInForeground` (changeable at runtime). |
| 3 | App | `CallClient(context, config)`. Throws `CCKException` with `ENGINE_IN_USE` if the process already holds a live client, `INVALID_STATE` outside the main process. |
| 4 | App | Assigns `client.listener` right away. Until a listener exists, events are buffered and replayed in order. |
| 5 | App | Calls `setAuthToken` if it has a stored login. The SDK never stores the token: a process that restarts has none until you pass it again. |

### `MANAGED` versus `FORWARDED`

| | `MANAGED` | `FORWARDED` (recommended) |
|---|---|---|
| Who receives FCM messages | The SDK | Your `FirebaseMessagingService` |
| What the app does with the token | Nothing | `client.setFCMToken(token)` at start and in `onNewToken` |
| What the app does with messages | Nothing | `client.handleIncomingPush(data, priority, sentTime)` for every message |
| Use when | Pure native app, no other FCM use | The app already uses Firebase (other push, chat, Flutter / React Native plugins) |

Only one messaging service per app handles the Firebase messaging event. Pick one mode and stay with it.

### Where it breaks

| Symptom | Cause | What to do |
|---|---|---|
| `CallClient(...)` throws `ENGINE_IN_USE` | Another client in the process is still open | Keep a single instance (an `Application` field). If you must replace it, `close()` it first and create the new one in the `close` completion |
| `CallClient(...)` throws `INVALID_STATE` | Created in a secondary process | Create it only in the main process |
| A call push arrives and nothing rings | The client did not exist yet (created lazily after login or in an Activity) | Create it in `Application.onCreate()` |
| Calls never come in | Missing FCM token (in `FORWARDED`), or the app was force-stopped | See [operations.md](operations.md#22-incoming-calls-never-arrive) |

---

## 2. Sign-in and extension registration

Three steps, in this order: `setAuthToken` -> `fetchExtensions` -> `register`.

```text
App                         SDK                      Backend / PBX
 │ (the app signs in on its own and holds its Bearer token)
 │ setAuthToken(token)       │                            │
 ├──────────────────────────►│ remembers the token (never written to disk)
 │ fetchExtensions()         │                            │
 ├──────────────────────────►├───────────────────────────►│ fetches the extension list
 │◄──────────────────────────┤◄───────────────────────────┤ List<ExtensionInfo>
 │ register(ext.credentials) │                            │
 ├──────────────────────────►│ stores the SIP account (encrypted on the device)
 │        ┌──── default (push flow) ──────┐               │
 │◄───────┤ onRegistrationChanged(ON_DEMAND) + completion(null)
 │        └───────────────────────────────┘               │
 │        ┌──── keepRegisteredInForeground = true ────┐   │
 │◄───────┤ onRegistrationChanged(REGISTERING)        ├──►│ registers with the PBX
 │◄───────┤ onRegistrationChanged(REGISTERED) + completion(null)
 │        └───────────────────────────────────────────┘   │
 │                           ├───────────────────────────►│ registers this device as a push target
 │◄──────────────────────────┤ onPushRegistrationChanged(true, null)
```

### Steps

| # | Who | What | What the app must do |
|---|---|---|---|
| 1 | App | Sign in with the app's **own** account system and choose a workspace. The SDK does not own sign-in. | |
| 2 | App -> SDK | `client.setAuthToken(token)` | Call it **before** anything that needs the backend, and again after every process start. |
| 3 | App -> SDK | `client.fetchExtensions()` | Optional, but the standard way to obtain `SIPCredentials`. An empty list means the user has no extension in this workspace. |
| 4 | App -> SDK | `client.register(ext.credentials)` | `credentials` carries `username`, `password`, `realm`, `proxy` and `extensionId`. |
| 5 | SDK -> App | `onRegistrationChanged(...)`, then the `register` completion | Update the extension-status UI. |
| 6 | SDK -> Backend | Registers this device as the push target for the extension, as soon as the auth token, the `extensionId` and the FCM token are all known (and again when the FCM token changes). | |
| 7 | SDK -> App | `onPushRegistrationChanged(registered, error)` | `registered == true` is the prerequisite for receiving calls while the app is not running. |

`SIPCredentials.extensionId` is **required** to receive incoming calls by push. Without it, registration still succeeds
and outgoing calls still work, but this device is never chosen as a push target. `ExtensionInfo.credentials` fills it in.

Leaving `proxy` as `null` is the normal case: the SDK uses the PBX server for the `realm`, which it obtained because
`setAuthToken` was called first.

### `RegistrationState`

| Value | Meaning | Can receive incoming calls? |
|---|---|---|
| `NONE` | No extension account yet, or signed out | No |
| `REGISTERING` | Registering with the PBX | Not yet |
| `REGISTERED` | Registered; incoming calls reach the app directly while it is running | Yes |
| `FAILED` | The PBX rejected the registration, or the request could not be sent; `error` says why | No |
| `ON_DEMAND` | The account is stored; the SDK registers itself on a push or when the app places a call | Yes, via push |

`ON_DEMAND` is **not an error**: it is the normal state of the default flow. Do not present it as "disconnected".

### The two registration modes

**Push flow (default, `keepRegisteredInForeground == false`).** `register` only stores the account and completes at
once; the state becomes `ON_DEMAND`. The SDK registers with the PBX **on demand**: when a push announces an incoming call
or when the app places a call, and unregisters afterwards. This saves battery and data, but incoming calls depend on
push: if a push does not arrive, the app has no idea anyone is calling.

**Stay registered in the foreground (`keepRegisteredInForeground == true`).** `register` completes **after** the PBX has
accepted: `null` on success, or `REGISTRATION_FAILED` / `TIMEOUT` / `TLS_UNTRUSTED`. The state goes `REGISTERING` ->
`REGISTERED`. Incoming calls reach the app directly, without push. You can change the flag any time; if an account is
stored, the SDK applies it at once.

"Foreground" means at least one started Activity of your app, or a live call. **In the background it is always the push
flow**, whatever the flag says; the SDK switches automatically:

```text
App in the foreground, keepRegisteredInForeground = true, no call
     │ the user sends the app to the background
     ▼
SDK unregisters -> onRegistrationChanged(ON_DEMAND)     (incoming calls now arrive by push)
     │ the user reopens the app
     ▼
SDK re-registers -> REGISTERING -> REGISTERED
```

If a **call is in progress** when the app goes to the background, the SDK keeps the registration and switches to the push
flow only after the last call has ended.

### Callbacks in this flow

| Callback | When | What the app should do |
|---|---|---|
| `onRegistrationChanged(client, state, error)` | Every state change | Update the status indicator. Treat it as an error only when `state == FAILED`. |
| `onPushRegistrationChanged(client, registered, error)` | The backend accepted / rejected this device as a push target | `registered && error == null`: ready to receive calls while the app is closed. Otherwise tell the user incoming calls may not arrive. |
| `onAuthTokenExpired(client)` | The backend rejected the Bearer token | Obtain a fresh token and call `setAuthToken` again. The SDK retries the work in progress. |

### Where it breaks

| Error | Meaning | What to do |
|---|---|---|
| `INVALID_CREDENTIALS` | `username`, `password` or `realm` is missing | Check the `ExtensionInfo` from `fetchExtensions`. |
| `AUTH_TOKEN_MISSING` | `setAuthToken` was never called | Call it before `fetchExtensions` / `register`. |
| `AUTH_TOKEN_EXPIRED` | The token expired or was revoked | Refresh the token in your app and call `setAuthToken` again. |
| `BACKEND_UNAVAILABLE` | The backend did not answer after the SDK retried | Try later, or give the user a retry button. |
| `REGISTRATION_FAILED` | The PBX rejected the registration (wrong password, extension locked) | Fetch `ExtensionInfo` again; if it still fails it is a PBX configuration problem. |
| `TIMEOUT` | The PBX did not answer in time | Check the network; call `register` again. |
| `TLS_UNTRUSTED` | The PBX certificate is expired / has the wrong host name / comes from an untrusted issuer | **The app cannot fix this.** Escalate to whoever operates the PBX. |
| `EXTENSION_NOT_FOUND` | The `extensionId` does not exist or is not this user's | Fetch the list again. |
| `PUSH_REGISTRATION_FAILED` | The backend did not accept this device as a push target (or no FCM token in `FORWARDED`) | Check the FCM token is set; call `register` again once the token is valid. |

---

## 3. Outgoing calls

```text
App                 SDK                                    PBX
 │ startCall("…")    │                                         │
 ├──────────────────►│ (push flow) registers if needed ───────►│
 │                   │ reports the outgoing call to the system (Telecom, API 26+)
 │                   ├─────────────────────────────────────────►│ invites the call
 │◄──────────────────┤ completion(call, null)  state = DIALING │
 │◄──────────────────┤ onCallChanged(RINGING)  ◄───────────────┤ the far end rings
 │◄──────────────────┤ onCallChanged(CONNECTING)◄──────────────┤ the far end answers
 │◄──────────────────┤ onCallChanged(ACTIVE)   (audio is up)   │
 │◄──────────────────┤ onQualityChanged(...)   every ~1 second │
 │ end(call)         │                                         │
 ├──────────────────►├─────────────────────────────────────────►│ hangs up
 │◄──────────────────┤ onCallEnded(call)  endReason = LOCAL_HANGUP
```

### Steps

| # | Who | What |
|---|---|---|
| 1 | App | Checks `client.missingPermissions()` and requests what is missing, then `client.startCall("0901234567", video = false)`. |
| 2 | SDK | Push flow: registers with the PBX first. Reports the outgoing call to the system and sends the invitation. |
| 3 | SDK -> App | The completion returns a `Call` **as soon as the call exists**, usually `DIALING`. Store `call.id`. |
| 4 | SDK -> App | `onCallChanged(RINGING)` when the far end rings. This step **may not happen** if the far end answers at once or sends no ringing signal. |
| 5 | SDK -> App | `onCallChanged(CONNECTING)` when the far end answers and the audio path is being set up. |
| 6 | SDK -> App | `onCallChanged(ACTIVE)`; `call.connectedAt` is filled in: use it to count duration. |
| 7 | SDK -> App | `onQualityChanged(client, quality, call)` about once a second while the call is `ACTIVE`. |
| 8 | App / far end | `client.end(call)`, or the far end hangs up. |
| 9 | SDK -> App | `onCallEnded(call)`: the **final** event. Read `call.endReason`. |

Hold (`isOnHold`) and mute (`isMuted`) are **not states**: they are flags on an `ACTIVE` call.

The SDK call screen opens by itself for an outgoing call once `startCall` succeeds, unless your app declares its own call
activity (see section 4) or `CallScreenOptions.isEnabled` is `false`.

### `CallEndReason`: the pairs that are easy to confuse

| | |
|---|---|
| `LOCAL_HANGUP` versus `CANCELLED` | The user hung up **after** the far end answered, versus **before** it answered |
| `REMOTE_HANGUP` versus `DECLINED` | The far end hung up a connected call, versus rejecting it while it was ringing |
| `NO_ANSWER` versus `MISSED` | An outgoing call nobody picked up, versus an incoming call the caller abandoned before the user answered |
| `NOT_FOUND` versus `FAILED` | The number does not exist, versus the call could not be set up for another reason |

`call.sipCode` holds the final result code of the call, useful in diagnostic logs.

### Where it breaks

The `startCall` completion returns an error and **no callback follows** (no `Call`, no `onCallEnded`):

| Error | Meaning |
|---|---|
| `INVALID_NUMBER` | The number is empty, malformed, or the user's own |
| `PERMISSION_DENIED` | `RECORD_AUDIO` is not granted (the SDK never prompts: request it, then retry) |
| `CALL_IN_PROGRESS` | Another call is already being set up |
| `NO_NETWORK` | No network |
| `REGISTRATION_FAILED`, `TIMEOUT`, `TLS_UNTRUSTED` | The PBX registration needed for the call failed (see section 2) |
| `CALL_FAILED` | Could not start for another reason |

Once the call exists, failures arrive as `onCallEnded` with `endReason` `BUSY`, `DECLINED`, `NO_ANSWER`, `NOT_FOUND` or
`FAILED`.

---

## 4. Incoming calls

Incoming calls arrive as a high-priority FCM data message. The SDK shows the call to the system **immediately**, before
the call engine or the backend are ready, and only then does the network part, with a deadline.

### Sequence

```text
FCM         App process              SDK                                  System / PBX
 │ data message │                      │                                         │
 ├─────────────►│ (FORWARDED) onMessageReceived
 │              │ handleIncomingPush(data, priority, sentTime)
 │              ├─────────────────────►│ returns true at once
 │              │                      │ API 26+: asks Telecom to admit the call │
 │              │                      │ API 24-25: posts the call notification  │
 │              │                      │ registers with the PBX (deadline) ─────►│
 │              │                      │◄──────────────────── invitation ────────┤
 │◄─────────────┼──────────────────────┤ onIncomingCall(call)   state = RINGING  │
 │              │ user answers (notification, call screen, app UI, headset)       │
 │              ├─────────────────────►│ answer(call)                            │
 │◄─────────────┼──────────────────────┤ onCallChanged(CONNECTING) -> ACTIVE     │
 │              │                      │ onCallEnded(call)                       │
```

### What is shown to the user

| Situation | Android 8.0+ (API 26+) | Android 7.x (API 24-25) |
|---|---|---|
| System integration | The call is admitted by the system Telecom framework (self-managed). Answer / end from a headset key, Bluetooth or the system UI take the same path as your commands | A call notification with Answer and Decline actions; the SDK handles audio focus and routing itself |
| App not visible (background, lock screen) | The SDK call screen (full-screen on the lock screen, where the user allows it) plus the call notification | The same |
| App visible | Your own call activity if you declare one, otherwise the SDK call screen | The same |
| Another call (for example cellular) is active | The system refuses to admit the call: the SDK declines it silently; you receive `onIncomingCall` then `onCallEnded(DECLINED)` | If you hold `READ_PHONE_STATE`, the SDK declines the same way while a cellular call is active; without the permission it rings anyway |
| Notifications blocked by the user | The call still reaches the system call UI | The call notification is not shown: make sure `POST_NOTIFICATIONS` is granted |

On Android 14+ the full-screen call UI needs the user's permission; without it the SDK falls back to a heads-up
notification. See [operations.md](operations.md#4-submitting-to-google-play).

### Steps

| # | Who | What |
|---|---|---|
| 1 | FCM -> App | `FORWARDED`: your service gets the message and calls `handleIncomingPush(message.data, message.priority, message.sentTime)`. `MANAGED`: nothing for the app to do. |
| 2 | SDK | Shows the call to the system at once. Duplicate deliveries of the same message and push/invitation races produce **one** incoming call; a cancellation push that arrives first ends the call without ringing; a push older than its time-to-live (30 seconds from FCM's sent time) is ignored. |
| 3 | SDK | Starts a foreground service (microphone use is added when the call is answered). A message FCM delivered with lower than high priority only gets the notification path. |
| 4 | SDK -> App | `onIncomingCall(client, call)` when the invitation arrives (`state == RINGING`). Show your UI, or let the SDK screen show. |
| 5 | App / user | `client.answer(call)`, or `client.end(call)` to decline. Needs `RECORD_AUDIO` (see "Where it breaks"). |
| 6 | SDK -> App | `onCallChanged(CONNECTING)` -> `onCallChanged(ACTIVE)`, then quality events. |
| 7 | SDK -> App | `onCallEnded(call)`: the final event. |

If the app has no listener yet (it was started by the push), the events wait and are replayed, in order, when you set
`client.listener`. A call that already ended is replayed as `onIncomingCall` then `onCallEnded`.

**Timing.** The SDK allows 16 seconds for startup and registration, then gives the PBX 5 seconds from a successful
registration to send the invitation. When the SDK itself gives up (no invitation after a successful registration, or
startup not finished within 16 seconds) the call ends as `MISSED`, the same as the caller cancelling before you answer:
the user did not decline it. A registration the server refused ends the call as `FAILED`.

### Your own call activity (optional)

By default the SDK call screen is used. To show your own screen while the app is visible, declare an activity with this
filter (copy it as written; `${applicationId}` is replaced by Gradle):

```xml
<intent-filter>
    <action android:name="${applicationId}.ACTION_INCOMING_CALL" />
    <category android:name="android.intent.category.DEFAULT" />
    <data android:scheme="callcommonsdk" android:host="incoming_call" />
</intent-filter>
```

An activity that declares `android.intent.action.CALL` with the same data is accepted too. The SDK launches it with
`SINGLE_TOP | CLEAR_TOP`, so an open call screen is reused: read the extras in `onNewIntent`. In the background, on the
lock screen and from notifications the SDK screen is always used, because your own screen lives inside the running app.

### Where it breaks

| Symptom | Cause | What to do |
|---|---|---|
| Nothing rings after a push | No client in the process yet; the message was not forwarded; the device is not a registered push target | Create the client in `Application.onCreate()`; forward every message; check `onPushRegistrationChanged` |
| The call is dropped after a few seconds | The invitation did not arrive in time (network, PBX) | Check the logs for the time of the call |
| `answer` returns `PERMISSION_DENIED` | `RECORD_AUDIO` not granted | Request it, then answer. Request it before the first call whenever you can |
| `answer` returns `CALL_NOT_FOUND` | The call already ended (caller hung up, answered elsewhere) | Ignore; `onCallEnded` has come or is coming |
| The app was force-stopped | Android delivers no FCM message to a force-stopped app | The user must open the app once |

---

## 5. During a call

### Mute / unmute

`client.setMuted(true, call)`. The change is confirmed in the next snapshot (`isMuted`). Allowed on an `ACTIVE` call;
muting during a consultation reports `INVALID_STATE`.

### Hold

`client.setOnHold(true, call)`. `isOnHold` is a flag of an `ACTIVE` call: the `state` stays `ACTIVE` and only the flag
changes.

### Changing the audio device

```kotlin
val outputs = client.availableAudioOutputs        // for example [RECEIVER, SPEAKER, BLUETOOTH]
client.audioOutput = AudioOutput.SPEAKER
// onAudioOutputChanged(client, output) confirms the route that is really active
```

Assigning an output that is not available keeps the current one. A headset connected or removed during the call
produces `onAudioOutputChanged` too: always show the route the callback reports, not the one you asked for.
Routing to a Bluetooth headset on Android 12+ needs the `BLUETOOTH_CONNECT` runtime permission.

### DTMF keypad

`client.sendDTMF("1", call)`: digits `0`-`9`, `*`, `#`. Only on an `ACTIVE` call.

### Quality indicator

`onQualityChanged(client, quality, call)` arrives about once a second for the active call:

```kotlin
override fun onQualityChanged(client: CallClient, quality: CallQuality, call: Call) {
    when (quality.level) {
        CallQuality.Level.GOOD -> hideWarning()
        CallQuality.Level.MEDIUM -> showWarning("Unstable network")
        CallQuality.Level.BAD -> showWarning("Very weak network")
    }
}
```

`quality.mos`, `jitter` (ms), `packetLoss` (percent) and `latency` (ms) are there for your own display. The SDK call
screen already shows a quality panel (`CallScreenOptions.showsQuality`).

### Foreground service and notification

While a call exists the SDK runs a foreground service with an ongoing-call notification. You do not start or stop it.
Tapping the notification opens the call screen. If the system refuses to start the service, the SDK does not crash:
it falls back to the notification.

### Where it breaks

| Error | Meaning |
|---|---|
| `CALL_NOT_FOUND` | The call has ended, or is not this client's |
| `INVALID_STATE` | Mute / hold / DTMF on a call that is not `ACTIVE`; mute during a consultation |
| `CALL_FAILED` | The command could not be carried out |

---

## 6. Transfer

### 6.1 Blind transfer

```kotlin
client.transfer(call, "102")
```

The customer is sent to extension `102` immediately. The completion means "request accepted"; the call ends (`onCallEnded`)
when the other side accepts the transfer. Errors: `CALL_NOT_FOUND`, `INVALID_NUMBER`, `INVALID_STATE`, `CALL_FAILED`.

### 6.2 Attended transfer (consult)

```text
App                      SDK                          PBX
 │ startConsult(call,"102") │                             │
 ├─────────────────────────►│ holds the customer, calls 102►│
 │◄─────────────────────────┤ onConsultChanged(DIALING)   │
 │◄─────────────────────────┤ onConsultChanged(RINGING, 180/183)
 │◄─────────────────────────┤ onConsultChanged(ANSWERED, 200)
 │ completeConsult()        │                             │
 ├─────────────────────────►│ hands the customer over ────►│
 │◄─────────────────────────┤ onCallEnded(original call)  │
```

| Step | What |
|---|---|
| `startConsult(call, to)` | Puts the customer on hold and calls the extension. Errors: `CONSULT_FAILED`, `CALL_NOT_FOUND`, `INVALID_NUMBER`, `INVALID_STATE` |
| `onConsultChanged(state, sipCode)` | `DIALING`, `RINGING` (`sipCode` 180 or 183), `ANSWERED` (200), `ENDED` (the final code; `0` when there was no response) |
| `completeConsult()` | After `ANSWERED`: hands the customer over |
| `cancelConsult()` | Any time: drops the extension and takes the customer off hold |

There is only ever one consultation. If the extension does not answer or rejects, you receive `onConsultChanged(ENDED, code)`
and decide whether to `cancelConsult()` (take the customer back) or try another extension. Mute is not available during a
consultation.

---

## 7. Network changes / loss of network

```text
call is ACTIVE on Wi-Fi
     │ the device moves to cellular (or the network drops)
     ▼
onNetworkChanged(CELLULAR)        (informational)
onCallChanged(connection = RECONNECTING)
     │ the SDK moves registration and the media path itself
     ▼
onCallChanged(connection = NORMAL)         (recovered)
   or onCallEnded(...)                     (recovery failed)
```

### What recovers on its own

| Thing | Recovery |
|---|---|
| A live call | The SDK re-establishes it; `connection` shows `RECONNECTING`, then `NORMAL`. Show a "Reconnecting..." state |
| Registration (`REGISTERED`) | Re-registered automatically on the new network |

`onNetworkChanged` is informational: you do not need to react to it for the call to survive. `NetworkType.NONE` means no
validated internet network. A call that cannot recover ends through `onCallEnded`; new commands without network report
`NO_NETWORK`.

---

## 8. Missed calls and call back

### 8.1 Device call history

With `includesCallsInRecents = true` (default) the SDK writes incoming, outgoing and missed calls to the device call
history. This needs the `WRITE_CALL_LOG` runtime permission (it appears in `client.missingPermissions()`); nothing is
written without it. Some device makers' history lists show only the number or contact for these entries, not your app name.
To turn the feature off for good, set `includesCallsInRecents = false` and remove the permission from your merged manifest:

```xml
<uses-permission android:name="android.permission.WRITE_CALL_LOG" tools:node="remove" />
```

The permission belongs to a group Google Play restricts: see [operations.md](operations.md#4-submitting-to-google-play).

### 8.2 Missed-call notification

With `showsMissedCallNotification = true` (default), when an incoming call ends as `MISSED` the SDK posts a "Missed call"
notification with the caller, a **Call back** action and, on tap, your app's launch activity. Texts are string resources
(`cck_notification_missed_*`) you can override. If your app posts its own, set the option to `false`.

### 8.3 Call back

A call-back request comes from the device call history (the system dialer sends `ACTION_CALL` with a `tel:` number) or
from the missed-call notification. The SDK **places the call itself and opens its call screen**, like the system dialer,
only for a **trusted** request:

| Source | Result |
|---|---|
| Device call history (`ACTION_CALL`, protected by the `CALL_PHONE` permission on the caller) | The SDK places the call |
| The SDK's own missed-call notification | The SDK places the call |
| `ACTION_DIAL` or `ACTION_VIEW` with a `tel:` number (any app, a web page) | **Never places a call**: it only opens your app |
| An explicit intent from another app | Never places a call: it only opens your app |

When the SDK cannot place the call (no client in the process, not signed in, a call already up, microphone not granted),
or the request is not trusted, it opens your app's launch activity with the action
`vn.vihat.callcommonkit.ACTION_MAKE_CALL_FROM_LOG` and the string extra `phone_number`. Read them in your launch
activity and decide what to do (for example, show the number in your dialer):

```kotlin
override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    if (intent.action == "vn.vihat.callcommonkit.ACTION_MAKE_CALL_FROM_LOG") {
        val number = intent.getStringExtra("phone_number") ?: return
        // pre-fill your dialer; require the user's confirmation if you place the call yourself
    }
}
```

The "only trusted requests place a call" rule protects your account against other apps and web pages dialing through it.

---

## 9. Sign-out and end of lifecycle

### Steps

```kotlin
client.unregister()          // suspend; callback form takes a Runnable
client.setAuthToken(null)
```

| # | Who | What |
|---|---|---|
| 1 | App | `client.unregister()` |
| 2 | SDK -> App | `onCallEnded` **exactly once** for every live call |
| 3 | SDK | Removes this device's push registration (kept and sent later if offline), clears the stored account, stops the call engine |
| 4 | SDK -> App | `onRegistrationChanged(NONE, null)` |
| 5 | SDK -> App | The `unregister` completion (it reports no error) |
| 6 | App | `client.setAuthToken(null)` |

After this the client stays usable: you can `setAuthToken` and `register` another account.

### Should you close the client?

Normally no: keep the client for the whole life of the process. `client.close(completion)` / `closeAndAwait()` is for tests
and restart or migration code. It hangs up all calls (`onCallEnded` for each), unregisters, stops the call engine and
releases the process-wide slot; pending callbacks complete with `INVALID_STATE`. It is **not** a sign-out (the stored
account is kept) and only after its completion can you create a new client.

### Process death

A call in progress when the process is killed is lost: there is no `onCallEnded` (the process is gone) and no state is
restored. The SDK keeps (encrypted, in app-private storage) the registered account, the `extensionId`, the realm-to-server
cache and the last FCM token; **never the auth token**. Cold start from a call push before the app signed in again: the SDK
shows the call at once and connects with the stored account; work that needs a token (quality report, log upload) waits
until `setAuthToken` is called. No `onAuthTokenExpired` is raised for a missing token.

### Before signing out

Make sure no call is live (or accept that it will be ended), and call `unregister()` **before** `setAuthToken(null)`: the
device's push registration is removed with the token.

---

## 10. Reference: every listener callback

| Callback | Called when | Related commands |
|---|---|---|
| `onRegistrationChanged` | Registration state changes | `register`, `unregister`, `keepRegisteredInForeground` |
| `onIncomingCall` | A call is ringing | push, `answer`, `end` |
| `onCallChanged` | State, mute, hold or connection changed | `answer`, `setMuted`, `setOnHold` |
| `onCallEnded` | The call's final event | `end`, far end hangs up, `unregister`, `close` |
| `onConsultChanged` | Attended transfer progress | `startConsult`, `completeConsult`, `cancelConsult` |
| `onAudioOutputChanged` | Active audio route changed | `audioOutput` |
| `onNetworkChanged` | Network type changed | (none) |
| `onQualityChanged` | About once a second during an `ACTIVE` call | (none) |
| `onPushRegistrationChanged` | The backend accepted / rejected this device | `register`, `setFCMToken`, `setAuthToken` |
| `onAuthTokenExpired` | The backend rejected the token | `setAuthToken` |

### Typical orderings

```text
Outgoing, answered, local hangup:
  startCall completion(DIALING) -> onCallChanged(RINGING) -> onCallChanged(CONNECTING) -> onCallChanged(ACTIVE)
  -> onQualityChanged ... -> end(call) -> onCallEnded(LOCAL_HANGUP)

Outgoing, far end busy:
  startCall completion(DIALING) -> onCallChanged(RINGING) -> onCallEnded(BUSY)

Incoming, answered, far end hangs up:
  onIncomingCall(RINGING) -> answer -> onCallChanged(CONNECTING) -> onCallChanged(ACTIVE) -> onCallEnded(REMOTE_HANGUP)

Incoming, not answered:
  onIncomingCall(RINGING) -> onCallEnded(MISSED)            (then the missed-call notification)

Incoming, declined by the user:
  onIncomingCall(RINGING) -> end(call) -> onCallEnded(DECLINED)

Network switch during a call:
  onNetworkChanged -> onCallChanged(RECONNECTING) -> onCallChanged(NORMAL)

Sign-out with a live call:
  unregister -> onCallEnded -> onRegistrationChanged(NONE, null) -> completion
```

### Invariants

- One `onIncomingCall` and one `onCallEnded` per call your app has seen; nothing follows `onCallEnded`.
- A call's `state` never moves backwards: `DIALING` / `RINGING` (incoming) < `RINGING` < `CONNECTING` < `ACTIVE` < `ENDED`.
  Mute and hold are flags.
- A completion callback arrives after the state change it reports is visible through the properties, and never overtakes an
  earlier event of the same call.
- Registration, network, audio-output, quality and consultation events are independent of any single call.
