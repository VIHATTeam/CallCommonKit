# CallCommonKit iOS — Event Flows (API v2)

> **Audience:** iOS app developers who have read the [integration guide](integration.md) and need to know *what happens when*
> so they can put their own code in the right place.
> **Version:** 1.0.8 · iOS 15.0+ · **Xcode 14+** · Swift 5 / Objective-C

This document describes the order of events. The API surface, setup, and the full error-code table live in `integration.md`;
error codes appear here only when they are the outcome of a specific step.

**Three rules that apply to every flow:**

1. Every delegate callback and every completion arrives on the **main queue**. Update your UI directly — no `DispatchQueue.main` needed.
2. `Call` is an **immutable snapshot**. Each change produces a new `Call` object; two snapshots of the same call are `==` by
   `id`. Always store `call.id`, never a `Call` object, when comparing state.
3. The events of a single call arrive **in order, never moving backwards**, and **nothing follows `callEnded`**.

---

## 1. App launch

### Why you must create the client in `didFinishLaunching`

When a call comes in, the operating system wakes your app with a VoIP push and **requires** the app to report the call to the
system call UI (CallKit) during that same wake-up. If PushKit is not ready when the system delivers the push, the push is missed;
after this happens a few times, the app loses its privilege to receive VoIP pushes.

So: create the `CallClient` inside `application(_:didFinishLaunchingWithOptions:)`, **before** anything else, and keep a
**strong reference** to it for the lifetime of the app. The client needs no token and no extension account to be created — it
only needs to exist.

### Sequence

```text
OS             App                         SDK
     │ didFinishLaunching                        │
     ├──────────────►│ CallClientConfiguration() │
     │               │ CallClient(config:)       │
     │               ├──────────────────────────►│ claims the core (one client / process)
     │               │                           │ builds the system call provider
     │               │                           │ .managed → registers PushKit right away
     │               │◄──────────────────────────┤ client (or throws CCKError.engineInUse)
     │               │ client.delegate = self    │
     │               │◄──────────────────────────┤ (.managed) receives the VoIP token, app does nothing
     │◄──────────────┤ return true               │
```

### Steps

| # | Who | What |
|---|---|---|
| 1 | OS | Calls `application(_:didFinishLaunchingWithOptions:)`. |
| 2 | App | Creates a `CallClientConfiguration`. The configuration is fixed at client-creation time, except `keepRegisteredInForeground` (changeable at runtime). |
| 3 | App | `try CallClient(configuration:)`. Throws `CCKError.engineInUse` if the process already holds another live client. |
| 4 | SDK | Builds the system call provider (CallKit). In `.managed` mode, it also registers PushKit immediately. |
| 5 | App | Assigns `client.delegate`. Assign it right after creation: the first event can arrive very early if the app was woken by a push. |
| 6 | SDK | Receives the VoIP token from the operating system (`.managed` mode) and remembers it. The token is sent to the backend only after the app calls `setAuthToken` and `register` — see flow 2. |

### `pushEnvironment`

This must match the VoIP push certificate the build is using:

- `.automatic` (recommended, since 1.0.1) — the SDK reads the signing profile and picks the matching gateway.
- `.production` (default) — TestFlight and App Store builds, and Ad-Hoc builds signed with a production profile.
- `.sandbox` — Debug builds run from Xcode.

With the wrong environment, pushes never arrive, while registration and outgoing calls keep working normally — the most common
cause of "I can call out but I never receive calls".

### `.managed` versus `.forwarded`

| | `.managed` (default) | `.forwarded` |
|---|---|---|
| Who owns `PKPushRegistry` | SDK | App |
| What the app must do with the token | Nothing | `client.setVoIPPushToken(creds.token)` |
| What the app must do with pushes | Nothing | `client.handleIncomingPush(payload.dictionaryPayload, completion:)` |
| Use when | Pure native app, the SDK is the only VoIP push handler | The app already has its own `PKPushRegistry`: a Flutter / React Native plugin, or an app that uses VoIP push for other purposes too |

A process should have exactly **one** `PKPushRegistry`: if the app creates its own registry while the SDK stays in `.managed`,
the two registries fight each other. Pick one mode and stick to it.

### Where it breaks

| Symptom | Cause | What to do |
|---|---|---|
| `CallClient(configuration:)` throws `CCKError.engineInUse` | Another `CallClient` in the process has not been released | Keep a single instance (an app-level singleton). See flow 8. |
| The operating system terminates the app when a call comes in | The client was created too late (after the login screen, in `viewDidLoad`, …) | Move client creation into `didFinishLaunching`. |
| Calls never come in | Wrong `pushEnvironment`, or the *Push Notifications* / *Background Modes → Voice over IP* capability is missing | Check against `integration.md` section 1. |

---

## 2. Sign-in and extension registration

Three steps, in this order: `setAuthToken` → `fetchExtensions` → `register`.

```text
App                         SDK                      Backend / PBX
 │ (the app signs in on its own and holds its Bearer token)
 │ setAuthToken(token)       │                            │
 ├──────────────────────────►│ remembers the token (never written to disk)
 │ fetchExtensions { … }     │                            │
 ├──────────────────────────►├───────────────────────────►│ fetches the extension list
 │◄──────────────────────────┤◄───────────────────────────┤ [ExtensionInfo]
 │ register(ext.credentials) │                            │
 ├──────────────────────────►│ stores the SIP account (Keychain)
 │                           │                            │
 │        ┌──── default (push flow) ──────┐               │
 │◄───────┤ registrationChanged(.onDemand) + completion(nil)
 │        └───────────────────────────────┘               │
 │        ┌──── keepRegisteredInForeground = true ────┐   │
 │◄───────┤ registrationChanged(.registering)         ├──►│ registers with the PBX
 │◄───────┤ registrationChanged(.registered) + completion(nil)
 │        └───────────────────────────────────────────┘   │
 │                           ├───────────────────────────►│ registers this device as a push target
 │◄──────────────────────────┤ pushRegistrationChanged(true, nil)
```

### Steps

| # | Who | What | What the app must do |
|---|---|---|---|
| 1 | App | Sign in with the app's **own** account system and choose a workspace. The SDK does not own sign-in. | — |
| 2 | App → SDK | `client.setAuthToken(token)` | Call it **before** anything that needs the backend. The SDK does not persist the token to disk; call it again after every app launch. |
| 3 | App → SDK | `client.fetchExtensions { extensions, error in … }` | Optional, but the standard way to obtain `SIPCredentials`. An empty array means the user has no extension in this workspace. |
| 4 | App → SDK | `client.register(ext.credentials) { error in … }` | `credentials` already carries `username`, `password`, `realm`, `proxy`, and `extensionId`. |
| 5 | SDK → App | `registrationChanged(...)`, then the `register` completion | Update the extension-status UI. |
| 6 | SDK → Backend | Registers this device as the push target for the extension, as soon as the auth token, the VoIP token, and `extensionId` are all available | — |
| 7 | SDK → App | `pushRegistrationChanged(registered, error)` | `registered == true` is the prerequisite for receiving calls while the app is not running. |

`SIPCredentials.extensionId` is **required** if you want to receive incoming calls via push. Without it, SIP registration still
succeeds and outgoing calls still work, but this device is never chosen as a push target. When you use
`ExtensionInfo.credentials`, this field is already filled in.

Leaving `proxy` as `nil` is the normal case: the SDK uses the PBX server for the `realm`, which it obtained because
`setAuthToken` was called first.

### `RegistrationState`

| Value | Meaning | Can receive incoming calls? |
|---|---|---|
| `.none` | No extension account yet, or signed out | No |
| `.registering` | Registering with the PBX | Not yet |
| `.registered` | Registered; incoming calls reach the app directly while it is running | Yes |
| `.failed` | The PBX rejected the registration, or the request could not be sent; `error` says why | No |
| `.onDemand` | The account is stored; the SDK will register itself on a VoIP push or when the app places a call | Yes, via push |

`.onDemand` is **not an error** — it is the normal state of the default flow. Do not present it as "disconnected".

### The two registration modes

**Push flow (default, `keepRegisteredInForeground == false`)**

`register` only stores the account and returns immediately; the state becomes `.onDemand`. The SDK registers with the PBX
**on demand**: when a VoIP push announces an incoming call, or when the app places a call. After the call, the SDK unregisters.

This saves battery and data, but incoming calls depend entirely on push: if a push does not arrive (wrong `pushEnvironment`,
Low Power Mode, the backend has not recorded the device), the app has no idea anyone is calling.

**Stay registered in the foreground (`keepRegisteredInForeground == true`)**

`register` returns **after** the PBX has accepted: the completion carries `nil` on success, or the error
`CCKError.registrationFailed` / `.timeout` / `.tlsUntrusted`. The state goes `.registering` → `.registered`. Incoming calls
reach the app directly, without push.

You can change this at any time: `client.keepRegisteredInForeground = true/false`; if an account is already stored, the SDK
applies it right away.

The operating system always closes the network connections of a suspended app, so **in the background it is always the push
flow**, whatever the flag says. The SDK switches automatically:

```text
App in the foreground, keepRegisteredInForeground = true, no call
     │
     │ the user sends the app to the background
     ▼
SDK unregisters → registrationChanged(.onDemand)      (from here on, incoming calls arrive by push)
     │
     │ the user reopens the app
     ▼
SDK re-registers → registrationChanged(.registering) → .registered
```

If a **call is in progress** when the app goes to the background, the SDK keeps the registration; it switches to the push flow
only after the last call has ended while the app is still in the background.

### Callbacks in this flow

| Callback | When | What the app should do |
|---|---|---|
| `registrationChanged(state:error:)` | Every time `RegistrationState` changes | Update the status indicator. Treat it as an error only when `state == .failed`. |
| `pushRegistrationChanged(registered:error:)` | The backend accepted / rejected this device as a push target | `error == nil && registered` → ready to receive calls while the app is closed. Otherwise: tell the user that incoming calls may not arrive. |
| `callClientAuthTokenExpired(_:)` | The backend rejected the Bearer token | Obtain a fresh token and call `setAuthToken` again. The SDK will retry the work in progress. |

### Where it breaks

| Error | Meaning | What to do |
|---|---|---|
| `CCKError.invalidCredentials` | `username`, `password`, or `realm` is missing | Check the `ExtensionInfo` you got from `fetchExtensions`. |
| `CCKError.authTokenMissing` | `setAuthToken` was never called | Call `setAuthToken` before `fetchExtensions` / `register`. |
| `CCKError.authTokenExpired` | The token expired or was revoked | Refresh the token on the app side and call `setAuthToken` again. |
| `CCKError.backendUnavailable` | The backend did not answer, after the SDK had already retried | Try again later, or give the user a retry button. |
| `CCKError.registrationFailed` | The PBX rejected the registration (wrong extension password, extension locked) | Fetch `ExtensionInfo` again; if it still fails, this is a configuration problem on the PBX side. |
| `CCKError.timeout` | The PBX did not answer in time | Check the network. Try `register` again. |
| `CCKError.tlsUntrusted` | The PBX certificate has expired / has the wrong domain name / comes from an untrusted issuer | **The app cannot fix this.** Tell the user and escalate to whoever operates the PBX. |
| `CCKError.extensionNotFound` | The `extensionId` does not exist or does not belong to this user | Fetch the list again with `fetchExtensions`. |
| `CCKError.pushRegistrationFailed` | The backend did not accept this device as a push target | Try `register` again once the backend token is valid. |

---

## 3. Outgoing calls

```text
App                 SDK                                    PBX
 │ startCall(to:)    │                                         │
 ├──────────────────►│ (push flow) registers if needed ───────►│
 │                   │ asks for mic permission, reports the outgoing call to the system UI
 │                   ├─────────────────────────────────────────►│ invites the call
 │◄──────────────────┤ completion(call, nil)   state = .dialing │
 │◄──────────────────┤ callChanged(.ringing)   ◄────────────────┤ the far end rings
 │◄──────────────────┤ callChanged(.connecting)◄────────────────┤ the far end answers
 │◄──────────────────┤ callChanged(.active)    (audio is up)    │
 │◄──────────────────┤ qualityChanged(...)     every ~1 second  │
 │ end(call)         │                                         │
 ├──────────────────►├─────────────────────────────────────────►│ hangs up
 │◄──────────────────┤ callEnded(call)  endReason = .localHangup│
```

### Steps

| # | Who | What |
|---|---|---|
| 1 | App | `client.startCall(to: "0901234567", video: false) { call, error in … }` (or the `async` form). |
| 2 | SDK | Push flow: registers with the PBX first. Asks for microphone permission if it does not have it, reports the outgoing call to the system call UI, and sends the invitation. |
| 3 | SDK → App | The completion returns a `Call` **as soon as the call exists**, usually at `state == .dialing`. Store `call.id`. |
| 4 | SDK → App | `callChanged(.ringing)` when the far end rings. This step **may not happen** if the far end answers immediately or the PBX sends no ringing signal. |
| 5 | SDK → App | `callChanged(.connecting)` when the far end answers and the audio path is being set up. |
| 6 | SDK → App | `callChanged(.active)`; `call.connectedAt` is filled in — use it to count duration. |
| 7 | SDK → App | `qualityChanged(quality:call:)` about once a second for as long as the call is `.active`. |
| 8 | App / far end | `client.end(call)`, or the far end hangs up. |
| 9 | SDK → App | `callEnded(call)` — the **final** event. Read `call.endReason`. |

Hold (`isOnHold`) and mute (`isMuted`) are **not states** — they are flags on an `.active` call.

### `CallEndReason` — the pairs that are easy to confuse

| | |
|---|---|
| `.localHangup` versus `.cancelled` | The user hung up **after** the far end answered, versus hanging up **before** the far end answered |
| `.remoteHangup` versus `.declined` | The far end hung up a connected call, versus the far end rejecting it while it was ringing |
| `.noAnswer` versus `.missed` | An outgoing call nobody picked up, versus an incoming call the caller abandoned before the user could answer |
| `.notFound` versus `.failed` | The number does not exist, versus the call could not be set up for some other reason |

`call.sipCode` holds the call's final result code, which is useful in diagnostic logs.

### Where it breaks

The `startCall` completion returns an error and **no callback follows** — no `Call`, no `callEnded`:

| Error | Meaning |
|---|---|
| `CCKError.invalidNumber` | The number is empty, malformed, or is the user's own number |
| `CCKError.permissionDenied` | The user has not granted microphone permission |
| `CCKError.callInProgress` | Another call is already being set up |
| `CCKError.noNetwork` | No network |
| `CCKError.registrationFailed` | Could not register with the PBX in order to place the call |
| `CCKError.callFailed` | Could not start for another reason, or timed out |

Conversely, if `startCall` succeeds and the call fails afterwards (the far end is busy, the number does not exist), the app
learns about it through `callEnded` with the matching `endReason`, not through a `startCall` error.

---

## 4. Incoming calls

This is the most involved flow, because the operating system imposes hard constraints.

### Why every VoIP push must be reported to the system call UI

The operating system wakes your app for a VoIP push under an agreement: the app **must** report an incoming call to CallKit
during that wake-up. Fail to report — even when the push is malformed, a duplicate, or a cancellation push — and the operating
system terminates the app; repeat it, and the app loses its privilege to receive VoIP pushes.

The SDK always keeps that agreement: **every** push leads to one call being reported to the system. For a cancellation push, or a
push with no call behind it, the SDK reports the call and immediately ends it — the user may see a very brief "Unknown" missed
call in the device's call history. That is correct behavior, not a bug.

### Sequence (`.managed` mode)

```text
PBX              OS            SDK                    App
   ├──────────────►│ VoIP push    │                      │
   │               ├─────────────►│ (wakes the app if needed)
   │               │◄─────────────┤ reports the call to CallKit ◄── MANDATORY, immediately
   │               │  the system call screen appears, even on a locked device
   │◄──────────────┼──────────────┤ registers with the PBX
   ├──────────────────────────────►│ incoming call invitation
   │               │              ├─────────────────────►│ incomingCall(call)  state = .ringing
   │               │              │                      │
   │   the user taps Answer on the system screen,        │
   │   OR the app calls client.answer(call) ─────────────┤
   │◄──────────────────────────────┤ accepts             │
   │               │              ├─────────────────────►│ callChanged(.connecting)
   │               │              ├─────────────────────►│ callChanged(.active)
   │               │              ├─────────────────────►│ qualityChanged(...)
```

### Steps

| # | Who | What | What the app must do |
|---|---|---|---|
| 1 | PBX → OS | Sends a VoIP push to the device registered in flow 2 | — |
| 2 | OS | Wakes the app (or launches it) and delivers the push | — |
| 3 | SDK | Reports the incoming call to CallKit **immediately**. The system call screen appears even if the device is locked or the app was not running | — |
| 4 | SDK | Registers with the PBX (push flow) and waits for the call invitation | — |
| 5 | SDK → App | `incomingCall(call)` with `state == .ringing`, `direction == .incoming` | Store `call.id`. Show your own UI if you want to; you do **not** need to present a call screen — the system already shows one |
| 6 | User | Taps Answer / Decline on the system call screen, **or** the app calls `client.answer(call)` / `client.end(call)` | Both paths lead to the same place: wherever the user acts, the app still receives the right callbacks |
| 7 | SDK → App | Answered: `callChanged(.connecting)` → `callChanged(.active)`. Declined: `callEnded(call)` with `endReason == .declined` | — |

`incomingCall` fires exactly **once** per call. Everything that changes afterwards arrives through `callChanged`.

There is one exception to handle: if the call has already ended before the app gets to see it, the app still receives
`incomingCall` followed **immediately** by `callEnded`. Your incoming-call UI must therefore survive being dismissed right after
it is presented.

### `.forwarded` mode: the app must hand pushes to the SDK

In this mode the app owns its `PKPushRegistry`, so the **app** is the one bound by the agreement with the operating system. The
app must call `handleIncomingPush` for **every** payload, **on the main queue**, passing PushKit's `completion` straight through:

```swift
func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                  for type: PKPushType, completion: @escaping () -> Void) {
    client.handleIncomingPush(payload.dictionaryPayload, completion: completion)
}
```

Rules:

- Call it for **every** push: no filtering, no inspecting the payload first. The SDK recognizes malformed and cancellation
  pushes itself, and still reports to CallKit exactly as the operating system requires.
- **Do not** call `completion()` yourself first — the SDK calls it once it has finished reporting.
- **Do not** report these calls to CallKit yourself: you would end up with two calls on the same screen.
- Token: `client.setVoIPPushToken(creds.token)` in `pushRegistry(_:didUpdate:for:)`, called again every time the token changes.

### Where it breaks

| Symptom | Cause | What to do |
|---|---|---|
| The system call screen appears and disappears after a few seconds, with no `incomingCall` | The push arrived but the call invitation did not (very poor network on the device, a PBX incident) | Not fixable from the app. In this case the SDK uploads a diagnostic log to the backend by itself (at most once per 10 minutes). |
| A very brief "Unknown" missed call in the device's call history | A cancellation push (the caller hung up before the device could ring) | Correct operating-system behavior. |
| `answer(call)` returns `CCKError.invalidState` | The call is no longer ringing, or it is an outgoing call | Only call `answer` when `direction == .incoming && state == .ringing`. |
| `answer(call)` returns `CCKError.callNotFound` | The call ended before the command reached it | Dismiss the incoming-call UI; `callEnded` has arrived or will arrive. |
| `callEnded` with `endReason == .answeredElsewhere` | The user answered this call on another device | Dismiss the UI, do not report an error. |
| `callEnded` with `endReason == .missed` | The caller hung up before the user answered | Record it in the app's missed-call history. |

---

## 5. During a call

Every command in this section is valid only while `call.state == .active`. Calling one in any other state returns
`CCKError.invalidState`.

```text
App                       SDK                    OS / PBX
 │  setMuted(true, call:)  ├─────────────────────────────►│
 │◄────────────────────────┤ completion(nil) + callChanged(call) isMuted=true
 │  setOnHold(true, call:) ├─────────────────────────────►│
 │◄────────────────────────┤ completion(nil) + callChanged(call) isOnHold=true
 │  audioOutput = .speaker ├─────────────────────────────►│
 │◄────────────────────────┤ audioOutputChanged(.speaker) │
 │  sendDTMF("1", call:)   ├─────────────────────────────►│ (no callChanged)
 │◄────────────────────────┤ completion(nil)              │
 │◄────────────────────────┤ qualityChanged(quality, call) every ~1 second
```

### Mute / unmute

```swift
try await client.setMuted(true, call: call)
```

The result arrives as `callChanged(call)` with `isMuted == true`. **Take the state from the callback; do not toggle the flag in
your UI yourself** — the user can also mute from the system call screen, and the app learns about that only through
`callChanged`. Calling `setMuted` with the value it already has returns `nil` from the completion and produces **no**
`callChanged`.

### Hold

```swift
try await client.setOnHold(true, call: call)
```

Result: `callChanged(call)` with `isOnHold == true`; `state` remains `.active` — hold is a flag, not a state. While a call is on
hold, its audio device is closed, so audio-route changes made at that moment are not reported.

### Changing the audio device

```swift
client.availableAudioOutputs      // the options available right now
client.audioOutput = .speaker     // change it
client.audioOutput                // which one is in use
```

`audioOutputChanged(output)` fires whenever the audio route changes, **no matter who changed it**: the app setting
`audioOutput`, the user picking an option on the system call screen, headphones being plugged in, a Bluetooth headset
connecting, or the user getting into a car.

Only set `audioOutput` to a value present in `availableAudioOutputs`; setting a value that is not available does nothing. Read
both properties on the main thread. `audioOutput` is meaningful only while the call's audio device is open — outside a call, the
operating system reports the device's default route.

### DTMF keypad

```swift
try await client.sendDTMF("1", call: call)
```

Accepts `0`-`9`, `*`, and `#`; several characters can be sent at once. There is **no callback** for DTMF — a `nil` completion
means it was sent, and the app displays what the user pressed itself. An empty string returns `CCKError.invalidState`.

### Quality indicator

`qualityChanged(quality:call:)` fires **about once a second** for an `.active` call: `level` (`.good`/`.medium`/`.bad`, for a
signal-bars indicator), `mos` (1 bad … 5 excellent), `jitter` and `latency` (milliseconds), `packetLoss` (percent).

This callback fires often: update the indicator only — do not rebuild the whole screen and do not log every sample.

Unlike `quality`, `call.connection` describes the **transport** rather than a score: `.normal`, `.weak` (still audible but
choppy / breaking up), `.reconnecting` (no audio, the SDK is recovering). See flow 7.

### Where it breaks

| Error | Meaning |
|---|---|
| `CCKError.callNotFound` | `call.id` no longer belongs to this client (the call has ended) |
| `CCKError.invalidState` | The call is not `.active` yet, or a consult session is in progress (see flow 6), or the DTMF string is empty |
| `CCKError.callFailed` | The command was sent but the PBX / core rejected it |

---

## 6. Transfer

Two kinds; choose according to your business logic.

### 6.1 Blind transfer

Push the call to another number and let go of it. You do not learn whether the receiving party answered.

```text
App                      SDK                      PBX
 │ transfer(call, to:"102")│                         │
 ├────────────────────────►├────────────────────────►│ transfers the call
 │◄────────────────────────┤ completion(nil)         │
 │◄────────────────────────┤ callEnded(call)         │ the call leaves this device
```

```swift
try await client.transfer(call, to: "102")
```

Only callable while `call.state == .active`. A `nil` completion means the **request was sent**, not that the transfer completed;
the call actually leaves this device when `callEnded(call)` arrives.

Errors: `CCKError.invalidState` (not `.active` yet), `.invalidNumber` (empty number), `.callNotFound`, `.callFailed`.

### 6.2 Attended transfer (consult)

Put the customer on hold, call the destination extension, talk first, and only then connect the two parties.

```text
App                          SDK                       PBX
 │ startConsult(call, to:"102")│ holds the customer call ─►│
 ├────────────────────────────►├─────────────────────────►│ calls extension 102
 │◄────────────────────────────┤ completion(nil)          │
 │◄────────────────────────────┤ consultChanged(.dialing, 0)
 │◄────────────────────────────┤ consultChanged(.ringing, 180)
 │◄────────────────────────────┤ consultChanged(.answered, 200)  (talking to 102)
 │                             │                          │
 │  ┌── completeConsult() ─────┼─────────────────────────►│ connects the customer with 102
 │  │◄────────────────────────┤ consultChanged(.ended, …) + callEnded(customer call)
 │  └──────────────────────────┼──────────────────────────┤
 │  ┌── OR cancelConsult() ────┼─────────────────────────►│ hangs up on 102
 │  │◄────────────────────────┤ consultChanged(.ended, …) + callChanged(call) isOnHold=false
 │  └──────────────────────────┴──────────────────────────┘
```

| # | Who | What | What the app must do |
|---|---|---|---|
| 1 | App | `startConsult(call, to: "102")` with `call.state == .active` | Switch the UI into consult mode |
| 2 | SDK | Puts the customer call on hold and calls the destination extension | — |
| 3 | SDK → App | `consultChanged(.dialing, 0)` | Show "calling 102" |
| 4 | SDK → App | `consultChanged(.ringing, 180)` or `(.ringing, 183)` | Show "102 is ringing" |
| 5 | SDK → App | `consultChanged(.answered, 200)` | **Only from this point** should the "Transfer" button be enabled |
| 6a | App | `completeConsult()` → connects the customer with the extension | Dismiss the call UI |
| 6b | App | `cancelConsult()` → hangs up on the extension, takes the customer off hold | Return to the normal call UI |
| 7 | SDK → App | `consultChanged(.ended, <final code>)` | Leave consult mode |

`consultChanged(state:sipCode:)` is a **separate** callback, not `callChanged`. The consult call has no `Call` of its own and
does not appear in `activeCalls` — the app tracks it entirely through this callback. `sipCode`: `180`/`183` while ringing, `200`
once the extension has answered, the final result code at `.ended`, and `0` when there was no response at all.

Two things that are easy to get wrong:

- **For the whole duration of a consult session**, `setMuted` and `setOnHold` on the customer call return
  `CCKError.invalidState` — the SDK owns the customer's hold state. Dim those buttons until `consultChanged(.ended, …)`.
- If the extension does not answer or declines, the app receives `consultChanged(.ended, <code>)` **without** passing through
  `.answered`. The customer is still on hold: the app **must** call `cancelConsult()`, otherwise the customer keeps listening to
  hold music.

The error `CCKError.consultFailed`: the consult session could not be started, completed, or cancelled.

---

## 7. Network changes / loss of network

```text
OS                     SDK                        App
     │ Wi-Fi → 4G       │                          │
     ├─────────────────►├─────────────────────────►│ networkChanged(.cellular)
     │                  │ ┌─ if a call is active ──┐
     │                  │ ├───────────────────────►│ callChanged(call) connection = .reconnecting
     │                  │ │ moves the call onto the new network
     │                  │ ├───────────────────────►│ callChanged(call) connection = .normal
     │                  │ └────────────────────────┘
     │                  │ ┌─ if registered: re-register immediately
     │                  │ ├───────────────────────►│ registrationChanged(.registering → .registered)
     │                  │ └────────────────────────┘
```

### Steps

| # | Who | What |
|---|---|---|
| 1 | OS | The device changes network (Wi-Fi ↔ cellular), loses the network, or regains it |
| 2 | SDK → App | `networkChanged(network)` — `.wifi`, `.cellular`, `.other`, `.none` |
| 3 | SDK | If a call is in progress or the registration is being held: moves onto the new network at once, without waiting for the registration to expire or for the audio to die completely |
| 4 | SDK → App | For a call in progress: `callChanged` with `connection == .reconnecting`, then `.normal` once audio is back |
| 5 | SDK → App | In stay-registered mode: `registrationChanged(.registering)` → `.registered` |

### What recovers on its own

| Situation | The SDK handles it | What the app must do |
|---|---|---|
| Wi-Fi ↔ cellular switch during a call | Yes — the call moves onto the new network, `connection` returns to `.normal` | Show a "reconnecting" indicator while `connection == .reconnecting` |
| Network change while registered | Yes — re-registers immediately | Nothing |
| Flaky network during a call | Yes — `connection` oscillates `.normal` ↔ `.weak` ↔ `.reconnecting` | Update the indicator. **Do not** hang up on your own when you see `.reconnecting` |
| Complete loss of network during a call | Not recoverable | The call ends with `callEnded` and `endReason == .failed` |
| Loss of network with no call, push flow | Not the SDK's concern | Incoming calls will not arrive until the network is back |

`connection` is meaningful only for an `.active` call: `.normal` (fine), `.weak` (choppy, breaking up, robotic voice — show a
weak-signal indicator), `.reconnecting` (silence — show "Reconnecting…").

`.reconnecting` does **not** mean the call has ended. Only `callEnded` ends a call. If the app hangs up on its own when it sees
`.reconnecting`, it will kill calls that would have recovered.

---

## 8. Sign-out and end of lifecycle

```text
App                        SDK                     Backend / PBX
 │ unregister { … }         ├──────────────────────────►│ removes this device as a push target
 │                          ├──────────────────────────►│ unregisters the extension
 │                          │ deletes the SIP password from the Keychain
 │◄─────────────────────────┤ callEnded(...) for every live call
 │◄─────────────────────────┤ registrationChanged(.none, nil)  + completion()
 │ setAuthToken(nil)        │                           │
 ├─────────────────────────►│ forgets the Bearer token  │
```

### Steps

| # | Who | What | Notes |
|---|---|---|---|
| 1 | App | `await client.unregister()` | Call it **before** `setAuthToken(nil)`: the SDK needs a valid token to remove this device from the push-target list |
| 2 | SDK | Removes the push registration on the backend, unregisters the extension with the PBX, deletes the SIP password from the Keychain | — |
| 3 | SDK → App | `callEnded(call)` for **every** live call | The app always receives exactly one `callEnded` per call it has seen, even when signing out mid-call |
| 4 | SDK → App | `registrationChanged(.none, nil)` | — |
| 5 | SDK → App | The `unregister` completion | — |
| 6 | App | `client.setAuthToken(nil)` | The SDK forgets the Bearer token |

After step 6 the client is still alive and reusable: to sign in with another account, just call `setAuthToken` →
`fetchExtensions` → `register` again. There is **no need** to create a new `CallClient`.

### Should you release the client?

**Usually not.** The correct usage is to keep a single `CallClient` for the lifetime of the app. If the app drops the last
reference, the client releases the core, every pending completion (`register`, `startCall`) is invoked with an error instead of
hanging forever, and a client created afterwards works. But if you release and recreate while a call is in progress, the call
state does not carry over to the new client.

`CCKError.engineInUse` when creating a new client means the old client has **not been released** — usually because a delegate
closure or a view controller is still holding it.

### Before signing out

End any calls in progress (or accept that the SDK will end them), leave the consult session if you are in one, and upload
support logs (`uploadLogs`) **before** `setAuthToken(nil)` if you need them.

---

## 9. Reference — every delegate callback

All are `@objc optional`, and all arrive on the **main queue**.

| Callback | Fires when | Key data | What the app should do |
|---|---|---|---|
| `registrationChanged(_:state:error:)` | `RegistrationState` changes | `state`, `error` (only when `.failed`) | Update the extension-status indicator. `.onDemand` is normal, not an error |
| `incomingCall(_:call:)` | A call is ringing on this device. Once per call | `call.id`, `remoteNumber`, `remoteName` | Store `call.id`. Show your own UI if you want — the system call screen is already up. Survive a `callEnded` arriving immediately afterwards |
| `callChanged(_:call:)` | `state`, `isMuted`, `isOnHold`, `connection`, or the far-end information changed | Compare `state`, `isMuted`, `isOnHold`, `connection` with the previous snapshot | Update the call UI. **Always take the state from here**, never toggle flags yourself |
| `callEnded(_:call:)` | The call ended. The **final** event; nothing follows it | `endReason`, `sipCode`, `connectedAt` | Dismiss the call UI. Write the history entry. Clean up everything tied to `call.id` |
| `consultChanged(_:state:sipCode:)` | The consult call changed state | `ConsultState`, `sipCode` | `.dialing`/`.ringing` → show progress. `.answered` → enable the "Transfer" button. `.ended` → leave consult mode |
| `audioOutputChanged(_:output:)` | The audio route changed, no matter who changed it | `AudioOutput` | Update the audio-device picker |
| `networkChanged(_:network:)` | The device changed network, lost it, or regained it | `NetworkType` | Show it to the user if useful. The SDK moves the registration and the call itself |
| `qualityChanged(_:quality:call:)` | About once a second, for an `.active` call | `level`, `mos`, `jitter`, `packetLoss`, `latency` | Update the quality indicator. It fires often: do not rebuild the screen, do not log every sample |
| `pushRegistrationChanged(_:registered:error:)` | The backend accepted / rejected this device as a push target | `registered`, `error` | `registered == true` → ready to receive calls while the app is closed. An `error` → warn the user |
| `callClientAuthTokenExpired(_:)` | The backend rejected the Bearer token | — | Obtain a fresh token and call `setAuthToken`. The SDK retries the work in progress itself |

### Typical orderings

**Successful outgoing call**

```text
completion(call, nil)   →  callChanged(.ringing)  →  callChanged(.connecting)
                        →  callChanged(.active)   →  qualityChanged × N  →  callEnded
```

**Incoming call that is answered**

```text
incomingCall(.ringing)  →  callChanged(.connecting)  →  callChanged(.active)
                        →  qualityChanged × N        →  callEnded
```

**Missed incoming call**

```text
incomingCall(.ringing)  →  callEnded(endReason: .missed)
```

**Network change mid-call**

```text
networkChanged(.cellular)  →  callChanged(connection: .reconnecting)
                           →  callChanged(connection: .normal)
```

**Attended transfer, completed**

```text
consultChanged(.dialing, 0)  →  consultChanged(.ringing, 180)  →  consultChanged(.answered, 200)
                             →  consultChanged(.ended, …)      →  callEnded(customer call)
```

### Invariants

- Every call the app has seen receives **exactly one** `callEnded`, even if the app signs out in the middle.
- After `callEnded`, that `call.id` never appears in any callback again.
- Call state never moves backwards: there is no `.active` → `.ringing`.
- `incomingCall` fires exactly once per incoming call.
- `activeCalls` (read on the main thread) always matches what the app has received through callbacks.
