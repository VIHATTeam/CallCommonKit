# CallCommonKit for iOS — Integration Guide

> **Audience:** iOS developers integrating voice calling into an app.
> **Version:** 1.0.8 · iOS 15.0+ · **Xcode 14+** · Swift 5 / Objective-C

The public API is a **single class, `CallClient`**, plus its supporting types (`Call`, `CallState`, …). Every callback
and completion handler runs on the **main queue**. There is **one** `CallClient` per process.

This guide takes you from nothing to your first call. When you need more depth:

| What you need | Read |
|---|---|
| Every class, method and parameter in detail | [api-reference.md](api-reference.md) |
| Event order — what happens when | [flows.md](flows.md) |
| Logging, troubleshooting, version upgrades | [operations.md](operations.md) |

## 0. Requirements

| | |
|---|---|
| iOS | 15.0 or later |
| Xcode | **14 or later** |
| Language | Swift 5 or Objective-C |

**1.0.2 through 1.0.7 required Xcode 27 and failed to build on anything older**, with hundreds of
`Expected '{' in enum` errors. Those versions shipped a Swift module interface written by a new compiler in a form
older ones cannot read. **1.0.8 fixes this.** If you are stuck on an older Xcode, upgrade to 1.0.8 rather than
pinning an old release.

Xcode 14 is the floor because the interface uses `any` for existential types (Swift 5.6) and records
`-enable-bare-slash-regex` (Swift 5.7); your compiler replays those when it rebuilds the module, and an older one
stops with an error. Nothing in 1.0.8 needs a newer compiler than that, and the released package is checked
against this on every build.

Apps that must support iOS 13 or 14 should pin **1.0.1**, the last release targeting iOS 13.0.

## 1. Installation

1. Add the SDK to your app target with **Swift Package Manager** (Xcode → *File › Add Package Dependencies…*), or drag
   `CallCommonKit.xcframework` into the target and choose **Embed & Sign**. It is a dynamic framework and already
   links the system frameworks it needs: your app requires no extra libraries and no linker flags (`-ObjC`).
   Simulator: arm64 only (Apple Silicon Macs). A "generic" simulator build (archive, CI) needs
   `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.
2. **Signing & Capabilities:**
   - *Push Notifications*.
   - *Background Modes*: **Voice over IP** and **Audio, AirPlay, and Picture in Picture**.
3. `Info.plist`: `NSMicrophoneUsageDescription` (and `NSCameraUsageDescription` for video calls).

Objective-C: `#import <CallCommonKit/CallCommonKit-Swift.h>`.

## 2. Initialization — in `didFinishLaunching`

iOS wakes your app for a VoIP push and expects PushKit to be ready immediately, so create the client at launch and
keep it for the lifetime of the app.

```swift
func application(_ app: UIApplication, didFinishLaunchingWithOptions options: ...) -> Bool {
    let config = CallClientConfiguration()
    config.pushEnvironment = .automatic       // follow the signing profile (recommended)
    config.pushKit = .managed                 // default: the SDK owns PushKit and CallKit
    client = try? CallClient(configuration: config)
    client?.delegate = self
    return true
}
```

`CallClient(configuration:)` throws `CCKError.engineInUse` if another client already exists in the process.

### Choosing the server (production / development)

Both server endpoints ship inside the SDK; the app only picks which one to use:

```swift
config.environment = .production    // default — the live system
config.environment = .development   // the test system, for integration work
```

There is no URL to configure: one build of the SDK serves both, so moving an app from testing to
production is a one-line change and not a different dependency.

## 3. Signing in an extension

```swift
client.setAuthToken(accessToken)              // your app's login token (workspace already selected); nil on sign-out
let sip = SIPCredentials(username: ext.extensionNumber, password: ext.password,
                         realm: ext.realmId, proxy: ext.outboundProxy)   // proxy nil → the SDK picks one per realm
try await client.register(sip)
```

- **Default (the shipping flow):** `register` only stores the account; `registrationState == .onDemand`. The SDK
  registers on demand — when a VoIP push arrives (incoming call) or when you place a call — and unregisters afterwards.
- `keepRegisteredInForeground = true`: stay registered while the app is in the foreground, so incoming calls reach the
  app directly without a push. Going to the background returns to the default flow. You can change it at runtime:
  `client.keepRegisteredInForeground = …`.
- Sign-out: `await client.unregister()`, then `client.setAuthToken(nil)`.

## 4. Calls

```swift
let call = try await client.startCall(to: "0901234567")    // video: false by default
try await client.answer(call)                               // an incoming call that is ringing
client.end(call)                                            // while ringing: decline; otherwise: hang up
try await client.setMuted(true, call: call)
try await client.setOnHold(true, call: call)
try await client.sendDTMF("1", call: call)
try await client.transfer(call, to: "102")                  // blind transfer
try await client.startConsult(call, to: "102")              // attended transfer: hold the customer, call the extension
try await client.completeConsult()                          //   the extension answered → hand the customer over
try await client.cancelConsult()                            //   cancel → take the customer off hold
client.audioOutput = .speaker                               // .receiver / .speaker / .bluetooth / .headphones / .carAudio
client.availableAudioOutputs                                // outputs selectable right now
```

The SDK reports calls to CallKit (the system call screen, the lock screen); your app's commands and the user's actions
on the CallKit UI take the same path.

### `Call` is a snapshot

A `Call` never changes after it is created. Each change arrives as a new `Call` through a delegate callback; two
snapshots of the same call compare equal (`==`, by `id`) — compare `state`, `isMuted` and `isOnHold` to see what changed.

| Property | Meaning |
|---|---|
| `id` | Stable identifier for the call |
| `direction` | `.outgoing` / `.incoming` |
| `remoteNumber`, `remoteName` | The other party's number and name |
| `state` | `.dialing` → `.ringing` → `.connecting` → `.active` → `.ended` |
| `isMuted`, `isOnHold`, `isVideo` | Call flags |
| `connectedAt` | When conversation began (use it for duration) |
| `endReason` | When `.ended`: `localHangup`, `remoteHangup`, `declined`, `busy`, `noAnswer`, `missed`, `cancelled`, `notFound`, `failed`, `answeredElsewhere` |

### Delegate (main queue)

```swift
func callClient(_ c: CallClient, registrationChanged state: RegistrationState, error: Error?)
func callClient(_ c: CallClient, incomingCall call: Call)        // an incoming call is ringing
func callClient(_ c: CallClient, callChanged call: Call)         // state / mute / hold changed
func callClient(_ c: CallClient, callEnded call: Call)           // the call's final event
func callClient(_ c: CallClient, consultChanged state: ConsultState, sipCode: Int)
func callClient(_ c: CallClient, audioOutputChanged output: AudioOutput)
```

A call's events arrive in order, never move backwards, and nothing follows `callEnded`.

## 5. Self-managed push (`.forwarded`)

When your app already owns a `PKPushRegistry` (a Flutter or React Native plugin, …):

```swift
config.pushKit = .forwarded
// Your app's PKPushRegistryDelegate:
func pushRegistry(_ r: PKPushRegistry, didUpdate creds: PKPushCredentials, for type: PKPushType) {
    client.setVoIPPushToken(creds.token)
}
func pushRegistry(_ r: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                  for type: PKPushType, completion: @escaping () -> Void) {
    client.handleIncomingPush(payload.dictionaryPayload, completion: completion)   // on the main queue
}
```

The SDK reports the call to CallKit inside `handleIncomingPush` — iOS requires this for every VoIP push — including
pushes that turn out to be invalid.

## 6. Errors — `CCKError` (stable codes)

| Code | Name | When |
|---|---|---|
| 1 | `engineInUse` | Another `CallClient` already exists |
| 2 | `invalidCredentials` | Missing username / password / realm |
| 3 | `registrationFailed` | The PBX rejected the registration |
| 4 | `timeout` | The PBX did not answer in time |
| 5 | `callNotFound` | The call already ended, or does not belong to this client |
| 6 | `invalidNumber` | Empty, malformed, or your own number |
| 7 | `permissionDenied` | Microphone permission not granted |
| 8 | `callInProgress` | Another call is already being set up |
| 9 | `noNetwork` | No network connection |
| 10 | `callFailed` | Could not start, or the command failed |
| 11 | `invalidState` | The command does not apply in this state (hold while ringing, mute during a consultation, …) |
| 12 | `consultFailed` | A consultation could not start, complete or be cancelled |
| 13 | `authTokenMissing` | `setAuthToken` was never called (a backend-dependent feature, such as push registration, is waiting for a token) |
| 14 | `authTokenExpired` | The backend rejected the token: call `setAuthToken` again with a fresh one |
| 15 | `extensionNotFound` | The extension in `SIPCredentials.extensionId` does not exist, or does not belong to this user |
| 16 | `pushRegistrationFailed` | The backend would not accept this device as a push destination |
| 17 | `backendUnavailable` | The backend did not respond (network, busy server) after retries |
| 18 | `tlsUntrusted` | The PBX's TLS certificate is not valid (expired, wrong host, untrusted issuer), so the SDK refuses to connect. Nothing for your app to fix: report it to whoever operates the PBX |

## 7. Logging

`config.logHandler = { level, text in … }` receives every SDK log line **on the logging thread** (handle it quickly and
hop to your own queue). Log lines never contain passwords or tokens.

Send logs to support (requires `setAuthToken`): `try await client.uploadLogs()`. The SDK uploads recent log lines
(INFO and above, with phone numbers, passwords and tokens masked; no SIP messages) to the backend, retained for 7 days.
The SDK also uploads automatically when it detects a push with no matching call (at most once per 10 minutes).

For log levels, troubleshooting by symptom, and the upgrade procedure, see [operations.md](operations.md).

## 8. Next steps

- Full reference for every method and type: [api-reference.md](api-reference.md).
- Event order for each scenario (outgoing, incoming, transfer, network loss): [flows.md](flows.md).
- Before you submit to the App Store, see the review checklist in [operations.md](operations.md).
