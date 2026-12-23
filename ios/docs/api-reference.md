# CallCommonKit iOS — API Reference (1.0.0)

> **Audience:** developers integrating a voice calling SDK into an iOS app.
> **Version:** 1.0.8 · iOS 15.0+ · **Xcode 14+** · Swift 5 / Objective-C · dynamic framework (xcframework).
> Step-by-step integration guide: [integration.md](integration.md). This document lists **every** public API.

Three rules run through everything below:

1. **One `CallClient` per process.** Create it at app launch and keep it for the lifetime of the app.
2. **Every delegate callback and every completion handler runs on the main queue.** Your app updates the UI directly,
   with no `DispatchQueue.main.async`.
3. **`Call` is an immutable snapshot.** Each change arrives as a new `Call` object; never hold on to an old `Call` and
   read state from it.

Import:

```swift
import CallCommonKit
```

```objc
#import <CallCommonKit/CallCommonKit-Swift.h>
```

---

## 1. Overview

The public API consists of the types below. The name in the second column is the Objective-C name.

| Type (Swift) | ObjC name | Kind | Purpose |
|---|---|---|---|
| `CallClient` | `CCKCallClient` | class | The SDK's single entry point: SIP registration, placing calls, answering, hold, transfer, audio |
| `CallClientConfiguration` | `CCKCallClientConfiguration` | class | Configuration fixed at client creation (push, logging, registration mode) |
| `CallClientDelegate` | `CCKCallClientDelegate` | protocol | Receives every client event on the main queue |
| `Call` | `CCKCall` | class | An immutable snapshot of a call at one moment |
| `SIPCredentials` | `CCKSIPCredentials` | class | An extension's SIP account, passed to `register` |
| `ExtensionInfo` | `CCKExtensionInfo` | class | One extension fetched from the backend through `fetchExtensions` |
| `CallQuality` | `CCKCallQuality` | class | Voice quality metrics for the active call |
| `CallQuality.Level` | `CCKCallQualityLevel` | enum | Summary quality level: good / medium / bad |
| `CallState` | `CCKCallState` | enum | The call's current stage |
| `CallDirection` | `CCKCallDirection` | enum | Outgoing or incoming |
| `CallEndReason` | `CCKCallEndReason` | enum | Why the call ended |
| `CallConnection` | `CCKCallConnection` | enum | Audio path condition of the active call |
| `ConsultState` | `CCKConsultState` | enum | State of the consultation call during an attended transfer |
| `RegistrationState` | `CCKRegistrationState` | enum | SIP registration state |
| `AudioOutput` | `CCKAudioOutput` | enum | Audio output (speaker, headphones, Bluetooth…) |
| `NetworkType` | `CCKNetworkType` | enum | The network the device is currently using |
| `PushEnvironment` | `CCKPushEnvironment` | enum | VoIP push certificate environment (production / sandbox / automatic) |
| `PushKitMode` | `CCKPushKitMode` | enum | Whether the SDK owns PushKit, or the app owns it and forwards |
| `LogLevel` | `CCKLogLevel` | enum | Log verbosity |
| `CCKError` | `CCKError` | enum (Error) | SDK error codes, 1–18 |

Beyond these types, the SDK exposes no other classes, functions, or constants.

---

## 2. `CallClient`

```swift
@objc(CCKCallClient) public final class CallClient: NSObject
```

### 2.1 Creating the client

```swift
@objc public init(configuration: CallClientConfiguration) throws
```

```objc
- (nullable instancetype)initWithConfiguration:(CCKCallClientConfiguration *)configuration
                                         error:(NSError **)error;
```

| Parameter | Type | Meaning |
|---|---|---|
| `configuration` | `CallClientConfiguration` | The configuration; the client retains it and reads it inside the initializer |

**Throws:** `CCKError.engineInUse` (code 1) when another `CallClient` is still alive in this process.

**Note:** most configuration is applied **once**, at creation time. Changing a property on the
`CallClientConfiguration` object after the client exists has no effect — the one exception is
`keepRegisteredInForeground`, which you can change at runtime through the property of the same name on `CallClient`.

```swift
let config = CallClientConfiguration()
config.pushEnvironment = .production
config.pushKit = .managed
config.logLevel = .info

do {
    client = try CallClient(configuration: config)
    client.delegate = self
} catch {
    // CCKError.engineInUse: another client already exists in this process
}
```

### 2.2 Lifecycle

- Create the client in `application(_:didFinishLaunchingWithOptions:)`. With `PushKitMode.managed`, iOS wakes the app
  on a VoIP push and requires PushKit to be ready at that moment.
- Keep a strong reference (an `AppDelegate` property, for example) for the lifetime of the app.
- When the client is deallocated (deinit), it returns the right to use the engine to the process; only then can you
  create a new client.
- To sign a user out: call `unregister()`, then `setAuthToken(nil)`. There is no need to destroy the client.

### 2.3 Properties

| Property | Type | Access | Meaning |
|---|---|---|---|
| `delegate` | `CallClientDelegate?` (weak) | read/write | Where every event is delivered. All callbacks on the main queue |
| `configuration` | `CallClientConfiguration` | read-only | The configuration passed to the initializer |
| `registrationState` | `RegistrationState` | read-only | Current SIP registration state |
| `keepRegisteredInForeground` | `Bool` | read/write | Stay registered while the app is in the foreground; changeable at runtime |
| `activeCalls` | `[Call]` | read-only | Calls that have not ended, oldest first. Read on the main thread |
| `networkType` | `NetworkType` | read-only | The network the device is using. Read on the main thread |
| `audioOutput` | `AudioOutput` | read/write | The current audio output; assign to switch to another. Main thread |
| `availableAudioOutputs` | `[AudioOutput]` | read-only | Outputs the user can choose right now (Swift only) |
| `objcAvailableAudioOutputs` | `[NSNumber]` | read-only | The Objective-C counterpart, named `availableAudioOutputs` in ObjC |

About `keepRegisteredInForeground`: changing the value takes effect immediately once registered. In the background the
SDK always falls back to the release flow (iOS closes a suspended app's connections), whatever this value is.

About `audioOutput`: if you assign a value that is not in `availableAudioOutputs`, the SDK keeps the current output.
After a successful change, the delegate receives `callClient(_:audioOutputChanged:)`.

```swift
client.audioOutput = .speaker
if client.availableAudioOutputs.contains(.bluetooth) {
    client.audioOutput = .bluetooth
}
```

### 2.4 Async form and completion form

Every command comes in **two** forms:

- The **completion** form: marked `@objc`, usable from Objective-C, completion runs on the main queue.
- The **async** form: Swift only, `async throws`, wrapping exactly the completion form above. The error thrown is a
  `CCKError`.

The two forms behave identically — which one you use is a matter of app style.

Exceptions:

- `end(_:)` has a single form (no completion, no async): the command never blocks, and the result arrives through
  `callEnded`.
- The async form of `unregister()` is `async` but **not** `throws` (this command reports no errors).
- `handleIncomingPush`, `setFCMToken`, `setVoIPPushToken`, and `setAuthToken` are synchronous and have no async form.

### 2.5 Authentication and tokens

#### `setAuthToken(_:)`

```swift
@objc public func setAuthToken(_ token: String?)
```

```objc
- (void)setAuthToken:(NSString * _Nullable)token;
```

| Parameter | Type | Meaning |
|---|---|---|
| `token` | `String?` | Bearer token of the signed-in user who has selected a workspace. `nil` on sign-out |

Returns: nothing. Does not throw.

The SDK **does not own** your app's sign-in and **does not store** this token. Your app obtains the token from its own
authentication system and passes it here. Call it again every time the token changes.

Features that need the backend (push registration for an extension, `fetchExtensions`, `uploadLogs`, locating the PBX
server for a realm) wait for this token; without it they return `CCKError.authTokenMissing` (code 13).

```swift
client.setAuthToken(accessToken)   // after the app finishes signing in
// ...
client.setAuthToken(nil)           // on sign-out
```

#### `setFCMToken(_:)`

```swift
@objc(setFCMToken:) public func setFCMToken(_ token: String?)
```

```objc
- (void)setFCMToken:(NSString * _Nullable)token;
```

| Parameter | Type | Meaning |
|---|---|---|
| `token` | `String?` | The app's FCM registration token, when the app uses Firebase. Call again when the token changes |

Returns: nothing. Does not throw.

**Optional.** On iOS, incoming calls arrive over VoIP push, not through FCM. Call this method only if your app uses
Firebase and the backend needs to know that token.

#### `setVoIPPushToken(_:)`

```swift
@objc public func setVoIPPushToken(_ token: Data)
```

```objc
- (void)setVoIPPushToken:(NSData * _Nonnull)token;
```

| Parameter | Type | Meaning |
|---|---|---|
| `token` | `Data` | The app's `PKPushCredentials.token` |

Returns: nothing. Does not throw.

Used only in `PushKitMode.forwarded`. In `.managed` mode the SDK owns the `PKPushRegistry` and takes the token it
obtains, so the app does not call this method.

#### `handleIncomingPush(_:completion:)`

```swift
@objc(handleIncomingPush:completion:)
public func handleIncomingPush(_ payload: [AnyHashable: Any], completion: @escaping () -> Void)
```

```objc
- (void)handleIncomingPush:(NSDictionary * _Nonnull)payload
                 completion:(void (^ _Nonnull)(void))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `payload` | `[AnyHashable: Any]` | The `PKPushPayload.dictionaryPayload` you received |
| `completion` | `() -> Void` | Called when the SDK has finished; the app forwards it to PushKit's own completion |

Returns: nothing. Does not throw.

Used only in `.forwarded` mode. **Call it on the main queue, and call it before you call PushKit's completion.**
The SDK reports the call to CallKit immediately (iOS requires this for every VoIP push, even an invalid one), and only
then registers over SIP and waits for the call to arrive.

```swift
func pushRegistry(_ registry: PKPushRegistry,
                  didReceiveIncomingPushWith payload: PKPushPayload,
                  for type: PKPushType,
                  completion: @escaping () -> Void) {
    client.handleIncomingPush(payload.dictionaryPayload, completion: completion)
}

func pushRegistry(_ registry: PKPushRegistry,
                  didUpdate credentials: PKPushCredentials,
                  for type: PKPushType) {
    client.setVoIPPushToken(credentials.token)
}
```

### 2.6 Registering an extension

#### `register(_:completion:)` / `register(_:)`

```swift
@objc(registerWithCredentials:completion:)
public func register(_ credentials: SIPCredentials, completion: @escaping (Error?) -> Void)

public func register(_ credentials: SIPCredentials) async throws
```

```objc
- (void)registerWithCredentials:(CCKSIPCredentials * _Nonnull)credentials
                      completion:(void (^ _Nonnull)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `credentials` | `SIPCredentials` | The extension's SIP account |
| `completion` | `(Error?) -> Void` | Main queue. `nil` means success |

Possible errors: `invalidCredentials` (2), `registrationFailed` (3), `timeout` (4), `noNetwork` (9),
`authTokenMissing` (13) when `credentials.proxy == nil` and no auth token has been set, `tlsUntrusted` (18).

**Two behaviors, depending on `keepRegisteredInForeground`:**

| `keepRegisteredInForeground` | What `register` does | `registrationState` afterwards |
|---|---|---|
| `false` (default) | Stores the account and returns immediately. The SDK registers by itself on a VoIP push or when placing a call, then unregisters after the call | `.onDemand` |
| `true` | Returns once the PBX has accepted the registration | `.registered` |

```swift
let sip = SIPCredentials(username: "100",
                         password: "<the extension's SIP password>",
                         realm: "example-realm",
                         proxy: nil,              // nil → the SDK picks the server for the realm
                         extensionId: "ext-123")
try await client.register(sip)
```

#### `unregister(completion:)` / `unregister()`

```swift
@objc(unregisterWithCompletion:)
public func unregister(completion: (() -> Void)?)

public func unregister() async
```

```objc
- (void)unregisterWithCompletion:(void (^ _Nullable)(void))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `completion` | `(() -> Void)?` | Main queue, called when finished. May be `nil` |

Returns: nothing. **Reports no errors** — there is no `Error` parameter, and the async form does not `throw`.

Unregisters, clears the stored SIP account, and stops the engine. When it finishes, `registrationState` returns to
`.none`. For a full sign-out: `await client.unregister()`, then `client.setAuthToken(nil)`.

### 2.7 Fetching the list of extensions

#### `fetchExtensions(completion:)` / `fetchExtensions()`

```swift
@objc(fetchExtensionsWithCompletion:)
public func fetchExtensions(completion: @escaping ([ExtensionInfo]?, Error?) -> Void)

public func fetchExtensions() async throws -> [ExtensionInfo]
```

```objc
- (void)fetchExtensionsWithCompletion:(void (^ _Nonnull)(NSArray<CCKExtensionInfo *> * _Nullable,
                                                          NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `completion` | `([ExtensionInfo]?, Error?) -> Void` | Main queue. Success: an array (possibly empty) + `nil`. Failure: `nil` + an error |

Returns (async form): `[ExtensionInfo]`. An empty array means the user has no extension in this workspace —
**not an error**.

Possible errors: `authTokenMissing` (13), `authTokenExpired` (14), `backendUnavailable` (17), `noNetwork` (9).

Requires `setAuthToken` first. Use `ExtensionInfo.credentials` to get `SIPCredentials` for `register` directly.

```swift
let extensions = try await client.fetchExtensions()
guard let first = extensions.first else { return }   // no extension
try await client.register(first.credentials)
```

### 2.8 Sending support logs

#### `uploadLogs(completion:)` / `uploadLogs()`

```swift
@objc(uploadLogsWithCompletion:)
public func uploadLogs(completion: ((Error?) -> Void)?)

public func uploadLogs() async throws
```

```objc
- (void)uploadLogsWithCompletion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `completion` | `((Error?) -> Void)?` | Main queue. `nil` means success. May be `nil` |

Possible errors: `authTokenMissing` (13), `authTokenExpired` (14), `backendUnavailable` (17), `noNetwork` (9).

Sends the SDK's recent log lines to the backend for the support team. Requires `setAuthToken` first. The log lines are
already redacted: they contain no passwords, tokens, or full phone numbers, and no SIP signaling messages.

Call this when the user taps a "Report a problem" button in your app, together with a call ID or a description the
support team can look up.

### 2.9 Calls

#### `startCall(to:video:completion:)` / `startCall(to:video:)`

```swift
@objc(startCallTo:video:completion:)
public func startCall(to number: String, video: Bool, completion: @escaping (Call?, Error?) -> Void)

@discardableResult
public func startCall(to number: String, video: Bool = false) async throws -> Call
```

```objc
- (void)startCallTo:(NSString * _Nonnull)number
               video:(BOOL)video
          completion:(void (^ _Nonnull)(CCKCall * _Nullable, NSError * _Nullable))completion;
```

| Parameter | Type | Default | Meaning |
|---|---|---|---|
| `number` | `String` | — | The number or extension to call |
| `video` | `Bool` | `false` (async form only) | Video call or voice only |
| `completion` | `(Call?, Error?) -> Void` | — | Main queue. Success: a `Call` + `nil` |

Returns (async form): the `Call` in its first state. It is `@discardableResult`, so ignoring the result is fine.
In Objective-C, `video` is required and has no default.

Possible errors: `invalidNumber` (6), `permissionDenied` (7), `callInProgress` (8), `noNetwork` (9),
`callFailed` (10), `registrationFailed` (3), `timeout` (4), `tlsUntrusted` (18).

In the release flow, the SDK registers before dialing if it needs to. The completion returns a `Call` as soon as the
call exists — **not yet connected**. What happens next arrives through `callClient(_:callChanged:)`, and ends with
`callClient(_:callEnded:)`. The SDK reports the call to CallKit itself (the system call screen, the lock screen).

```swift
let call = try await client.startCall(to: "0901234567")
// call.state is usually .dialing at this point; follow the rest through the delegate
```

#### `answer(_:completion:)` / `answer(_:)`

```swift
@objc(answerCall:completion:)
public func answer(_ call: Call, completion: ((Error?) -> Void)?)

public func answer(_ call: Call) async throws
```

```objc
- (void)answerCall:(CCKCall * _Nonnull)call
         completion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `call` | `Call` | The ringing incoming call (received from `incomingCall`) |
| `completion` | `((Error?) -> Void)?` | Main queue. `nil` means the request was sent. May be `nil` |

Possible errors: `callNotFound` (5), `invalidState` (11) when the call is not ringing (trying to answer an outgoing
call, for example), `permissionDenied` (7), `callFailed` (10).

Answering goes through CallKit, so the system call screen always stays in sync with your app. The completion only tells
you that **the request was sent**; the call actually moves to `.active` through `callChanged`.

#### `end(_:)`

```swift
@objc(endCall:)
public func end(_ call: Call)
```

```objc
- (void)endCall:(CCKCall * _Nonnull)call;
```

| Parameter | Type | Meaning |
|---|---|---|
| `call` | `Call` | The call to decline or hang up |

Returns: nothing. No completion, no async form, **never blocks**, reports no errors.

A ringing incoming call is declined. In every other case the call is hung up. The result arrives through
`callClient(_:callEnded:)` with the matching `endReason`. Calling `end` on a call that has already ended is harmless.

#### `setMuted(_:call:completion:)` / `setMuted(_:call:)`

```swift
@objc(setMuted:call:completion:)
public func setMuted(_ muted: Bool, call: Call, completion: ((Error?) -> Void)?)

public func setMuted(_ muted: Bool, call: Call) async throws
```

```objc
- (void)setMuted:(BOOL)muted
             call:(CCKCall * _Nonnull)call
       completion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `muted` | `Bool` | `true` turns the microphone off, `false` turns it back on |
| `call` | `Call` | The active call |
| `completion` | `((Error?) -> Void)?` | Main queue. May be `nil` |

Possible errors: `callNotFound` (5), `invalidState` (11), `callFailed` (10).

Mute is a **flag** on an `.active` call, not a `CallState`. The new value arrives through `callChanged` as
`call.isMuted`. Muting from the CallKit screen produces the same `callChanged`.

#### `setOnHold(_:call:completion:)` / `setOnHold(_:call:)`

```swift
@objc(setOnHold:call:completion:)
public func setOnHold(_ onHold: Bool, call: Call, completion: ((Error?) -> Void)?)

public func setOnHold(_ onHold: Bool, call: Call) async throws
```

```objc
- (void)setOnHold:(BOOL)onHold
               call:(CCKCall * _Nonnull)call
         completion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `onHold` | `Bool` | `true` puts the call on hold, `false` resumes it |
| `call` | `Call` | The active call |
| `completion` | `((Error?) -> Void)?` | Main queue. May be `nil` |

Possible errors: `callNotFound` (5), `invalidState` (11) when the call is not yet `.active` (still ringing, for
example), `callFailed` (10).

Hold is a flag on an `.active` call; the new value arrives through `callChanged` as `call.isOnHold`.

#### `sendDTMF(_:call:completion:)` / `sendDTMF(_:call:)`

```swift
@objc(sendDTMF:call:completion:)
public func sendDTMF(_ digits: String, call: Call, completion: ((Error?) -> Void)?)

public func sendDTMF(_ digits: String, call: Call) async throws
```

```objc
- (void)sendDTMF:(NSString * _Nonnull)digits
             call:(CCKCall * _Nonnull)call
       completion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `digits` | `String` | DTMF characters: `0`–`9`, `*`, `#`. You can send several characters in one call |
| `call` | `Call` | The active call |
| `completion` | `((Error?) -> Void)?` | Main queue. May be `nil` |

Possible errors: `callNotFound` (5), `invalidState` (11), `callFailed` (10).

Use it when the user taps the in-call keypad (choosing an IVR option, entering a code, and so on).

```swift
try await client.sendDTMF("1", call: call)
try await client.sendDTMF("123#", call: call)
```

### 2.10 Transfer

#### `transfer(_:to:completion:)` / `transfer(_:to:)` — blind transfer

```swift
@objc(transferCall:to:completion:)
public func transfer(_ call: Call, to number: String, completion: ((Error?) -> Void)?)

public func transfer(_ call: Call, to number: String) async throws
```

```objc
- (void)transferCall:(CCKCall * _Nonnull)call
                   to:(NSString * _Nonnull)number
           completion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `call` | `Call` | The active call to transfer away |
| `number` | `String` | The number or extension that receives the call |
| `completion` | `((Error?) -> Void)?` | Main queue. May be `nil` |

Possible errors: `callNotFound` (5), `invalidNumber` (6), `invalidState` (11), `callFailed` (10).

Hands the call to `number` without asking first. Your own call ends as soon as the other side accepts the transfer —
`callEnded` follows.

#### `startConsult(_:to:completion:)` / `startConsult(_:to:)` — attended transfer, step 1

```swift
@objc(startConsultForCall:to:completion:)
public func startConsult(_ call: Call, to extension: String, completion: ((Error?) -> Void)?)

public func startConsult(_ call: Call, to extension: String) async throws
```

```objc
- (void)startConsultForCall:(CCKCall * _Nonnull)call
                          to:(NSString * _Nonnull)extension
                  completion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `call` | `Call` | The active call — it will be put on hold |
| `extension` | `String` | The extension to consult before transferring |
| `completion` | `((Error?) -> Void)?` | Main queue. May be `nil` |

Possible errors: `consultFailed` (12), `callNotFound` (5), `invalidNumber` (6), `invalidState` (11).

Puts `call` on hold and dials `extension`. Follow the consultation call through
`callClient(_:consultChanged:sipCode:)`. In Swift, `extension` is a keyword and must be written in backticks when used
as an external label — but at the call site the external label is `to`, so no backticks are needed.

#### `completeConsult(completion:)` / `completeConsult()` — attended transfer, step 2

```swift
@objc(completeConsultWithCompletion:)
public func completeConsult(completion: ((Error?) -> Void)?)

public func completeConsult() async throws
```

```objc
- (void)completeConsultWithCompletion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `completion` | `((Error?) -> Void)?` | Main queue. May be `nil` |

Possible errors: `consultFailed` (12), `invalidState` (11).

Call it after `consultChanged` reports `.answered`: it ends the consultation call and transfers the held call to that
extension. The method takes no call parameter — there is only ever one consultation session at a time.

#### `cancelConsult(completion:)` / `cancelConsult()`

```swift
@objc(cancelConsultWithCompletion:)
public func cancelConsult(completion: ((Error?) -> Void)?)

public func cancelConsult() async throws
```

```objc
- (void)cancelConsultWithCompletion:(void (^ _Nullable)(NSError * _Nullable))completion;
```

| Parameter | Type | Meaning |
|---|---|---|
| `completion` | `((Error?) -> Void)?` | Main queue. May be `nil` |

Possible errors: `consultFailed` (12), `invalidState` (11).

Cancels the consultation session: ends the consultation call and takes the original call off hold, returning you to the
customer.

**The full consultation flow:**

```swift
try await client.startConsult(activeCall, to: "102")
// delegate: consultChanged(.dialing) → consultChanged(.ringing) → consultChanged(.answered)

// extension 102 answered and agreed to take the call:
try await client.completeConsult()

// or 102 declined / did not answer:
try await client.cancelConsult()
```

---

## 3. `CallClientConfiguration`

```swift
@objc(CCKCallClientConfiguration) public final class CallClientConfiguration: NSObject
```

Create it with `init()` (`[[CCKCallClientConfiguration alloc] init]`), then set its properties before passing it to
`CallClient(configuration:)`. The values are read **once**, when the client is created.

| Property | Type | Default | Meaning | When to change it |
|---|---|---|---|---|
| `pushEnvironment` | `PushEnvironment` | `.production` | Which environment the app's VoIP push certificate belongs to | `.automatic` in almost every app: the SDK follows the signing profile, so Debug builds get the sandbox gateway and App Store builds get production. Set `.production` or `.sandbox` by hand only when the build is signed one way and pushed the other |
| `pushKit` | `PushKitMode` | `.managed` | Whether the SDK owns PushKit, or the app owns it and forwards | `.forwarded` when the app already has its own `PKPushRegistry` (a Flutter or React Native plugin, or another push SDK) |
| `keepRegisteredInForeground` | `Bool` | `false` | Stay registered over SIP while the app is in the foreground | `true` when the app is an always-open softphone and you want incoming calls to reach the app directly, without waiting for a push |
| `logLevel` | `LogLevel` | `.info` | Verbosity of the SDK's logs | `.debug` while debugging; `.error` or `.warning` for release builds if you want fewer logs |
| `firebaseProjectId` | `String?` | `nil` | The app's Firebase project, sent along with push registration | When the backend requires it, or the app uses several Firebase projects |
| `logHandler` | `((LogLevel, String) -> Void)?` | `nil` | Receives every log line the SDK writes | When the app wants to route SDK logs into its own logging system or write them to a file |

**About `logHandler`:** the closure is called **on the thread that wrote the log line, not on the main queue** — this is
the only exception to the "everything on the main queue" rule. Do the minimum here and hop to your own queue; do not
block. Log text never contains passwords or tokens. Leave it `nil` and the SDK writes only to the system's unified log.

```swift
let config = CallClientConfiguration()
config.pushEnvironment = .production
config.pushKit = .managed
config.keepRegisteredInForeground = false
config.logLevel = .info
config.logHandler = { level, text in
    myLogQueue.async { MyLogger.write(level: level.rawValue, message: text) }
}
```

---

## 4. `CallClientDelegate`

```swift
@objc(CCKCallClientDelegate) public protocol CallClientDelegate: AnyObject
```

**Every method is optional** (`@objc optional`) — implement only the ones your app needs.
**Every method is called on the main queue.**
`CallClient.delegate` is `weak`: the app must retain the delegate object itself.

| Method | When it is called |
|---|---|
| `callClient(_:registrationChanged:error:)` | The SIP registration state changed |
| `callClient(_:incomingCall:)` | A call is ringing on this device |
| `callClient(_:callChanged:)` | A call changed state, mute, hold, or remote-party information |
| `callClient(_:callEnded:)` | A call ended — the **last** event for that call |
| `callClient(_:consultChanged:sipCode:)` | The consultation call of an attended transfer changed state |
| `callClient(_:audioOutputChanged:)` | The audio output changed |
| `callClient(_:networkChanged:)` | The device switched networks |
| `callClient(_:qualityChanged:call:)` | New voice quality metrics, roughly once a second |
| `callClient(_:pushRegistrationChanged:error:)` | This device became (or stopped being) the push destination for the extension |
| `callClientAuthTokenExpired(_:)` | The backend rejected the auth token |

### 4.1 `callClient(_:registrationChanged:error:)`

```swift
@objc optional func callClient(_ client: CallClient,
                               registrationChanged state: RegistrationState,
                               error: Error?)
```

| Parameter | Type | Meaning |
|---|---|---|
| `state` | `RegistrationState` | The new state; also readable from `client.registrationState` |
| `error` | `Error?` | Non-`nil` only when `state == .failed`. When the specific cause is unknown, it is `CCKError.registrationFailed` |

### 4.2 `callClient(_:incomingCall:)`

```swift
@objc optional func callClient(_ client: CallClient, incomingCall call: Call)
```

| Parameter | Type | Meaning |
|---|---|---|
| `call` | `Call` | The incoming call, usually with `state == .ringing` |

Answer it with `answer(_:)`, decline it with `end(_:)`. The SDK has already reported the call to CallKit, so the user
can answer or decline right from the system screen without any UI from your app.

**Edge case:** if the call has already ended before the app can handle it (the caller hung up immediately), the app
still receives `incomingCall` followed immediately by `callEnded`. Always handle `callEnded` to clean up the UI.

### 4.3 `callClient(_:callChanged:)`

```swift
@objc optional func callClient(_ client: CallClient, callChanged call: Call)
```

| Parameter | Type | Meaning |
|---|---|---|
| `call` | `Call` | A new snapshot of the call |

Each change produces **one** snapshot, delivered in the order the changes happened. Compare it with the snapshot your
app is holding to see what changed (`state`, `isMuted`, `isOnHold`, `connection`, `remoteName`, and so on).

### 4.4 `callClient(_:callEnded:)`

```swift
@objc optional func callClient(_ client: CallClient, callEnded call: Call)
```

| Parameter | Type | Meaning |
|---|---|---|
| `call` | `Call` | The final snapshot: `state == .ended`, with `endReason` giving the reason |

The last event of a call — nothing follows it for that `call.id`.

### 4.5 `callClient(_:consultChanged:sipCode:)`

```swift
@objc optional func callClient(_ client: CallClient,
                               consultChanged state: ConsultState,
                               sipCode: Int)
```

| Parameter | Type | Meaning |
|---|---|---|
| `state` | `ConsultState` | `.dialing`, `.ringing`, `.answered`, `.ended` |
| `sipCode` | `Int` | `180` or `183` while ringing, `200` once answered, the final end code when `.ended`, `0` when there was no response at all |

### 4.6 `callClient(_:audioOutputChanged:)`

```swift
@objc optional func callClient(_ client: CallClient, audioOutputChanged output: AudioOutput)
```

| Parameter | Type | Meaning |
|---|---|---|
| `output` | `AudioOutput` | The new output in use |

Called both when the app assigns `client.audioOutput` and when the user changes it on the CallKit screen, plugs in
headphones, or connects a Bluetooth device.

### 4.7 `callClient(_:networkChanged:)`

```swift
@objc optional func callClient(_ client: CallClient, networkChanged network: NetworkType)
```

| Parameter | Type | Meaning |
|---|---|---|
| `network` | `NetworkType` | The new network: `.none`, `.wifi`, `.cellular`, `.other` |

The SIP registration and any calls in progress move to the new network on their own; the app does not have to do
anything. During the switch, a call in progress reports `connection == .reconnecting` through `callChanged`, then
returns to `.normal` when it is done.

### 4.8 `callClient(_:qualityChanged:call:)`

```swift
@objc optional func callClient(_ client: CallClient,
                               qualityChanged quality: CallQuality,
                               call: Call)
```

| Parameter | Type | Meaning |
|---|---|---|
| `quality` | `CallQuality` | The measured metrics: `level`, `mos`, `jitter`, `packetLoss`, `latency` |
| `call` | `Call` | The matching call snapshot |

Emitted only for the active call, roughly once a second. Use it to show a "weak signal" indicator.

### 4.9 `callClient(_:pushRegistrationChanged:error:)`

```swift
@objc optional func callClient(_ client: CallClient,
                               pushRegistrationChanged registered: Bool,
                               error: Error?)
```

| Parameter | Type | Meaning |
|---|---|---|
| `registered` | `Bool` | `true`: this device receives the extension's incoming calls over push |
| `error` | `Error?` | Why the backend refused: `CCKError.extensionNotFound` (15), `.pushRegistrationFailed` (16), and so on |

If `registered == false` comes with an error, incoming calls **cannot** wake the app while it is not running. The usual
cause is a missing `SIPCredentials.extensionId`, or an `extensionId` that does not belong to the signed-in user.

### 4.10 `callClientAuthTokenExpired(_:)`

```swift
@objc optional func callClientAuthTokenExpired(_ client: CallClient)
```

The backend has rejected the auth token. The app obtains a new token (by refreshing it or asking the user to sign in
again) and calls `setAuthToken(_:)`; the SDK then retries the pending work itself.

### 4.11 Event order

- A call's events arrive in order, **never move backwards**, and **nothing follows `callEnded`**.
- Incoming call: `incomingCall` → (`callChanged` …) → `callEnded`.
- Outgoing call: the `startCall` completion → `callChanged` … → `callEnded`.
- `registrationChanged`, `networkChanged`, `audioOutputChanged`, `qualityChanged`, and `consultChanged` are independent
  of any particular call's lifecycle.

---

## 5. `Call` and the data types

### 5.1 `Call`

```swift
@objc(CCKCall) public final class Call: NSObject
```

A call at **one moment in time**. Immutable: no setters, nothing changes after it is created. Your app cannot create
one (`init` is unavailable) — a `Call` only ever comes from the SDK.

| Property | Type | Meaning |
|---|---|---|
| `id` | `UUID` | A stable identifier for the call across its whole lifetime |
| `direction` | `CallDirection` | `.outgoing` or `.incoming` |
| `remoteNumber` | `String` | The other party's number: the caller's number (incoming) or the number dialed (outgoing) |
| `remoteName` | `String?` | The other party's name when the network supplies one; `nil` when it does not |
| `state` | `CallState` | The current stage |
| `isVideo` | `Bool` | Whether the call has video |
| `isMuted` | `Bool` | Whether the microphone is off |
| `isOnHold` | `Bool` | Whether the call is on hold |
| `endReason` | `CallEndReason` | `.notEnded` until `state == .ended` |
| `sipCode` | `Int` | The call's last SIP status code, `0` when there is none yet. Useful for diagnostics |
| `hangupCode` | `String?` | The server's own code for why the call ended, when it sent one; `nil` otherwise. See 5.4.1 |
| `hangupReason` | `String?` | The server's explanation in words, when it sent one; `nil` otherwise. See 5.4.1 |
| `connectedAt` | `Date?` | When the call became `.active`; `nil` before that. Use it to compute duration |
| `connection` | `CallConnection` | Audio path condition of the active call |

**Equality:** two snapshots of the same call are **equal** (`==` in Swift, `isEqual:` in ObjC) because they are
compared by `id`. `hash` follows `id` too. That means a `Call` works as a dictionary key or a `Set` element for
looking things up per call, but `==` does **not** tell you whether the state changed — compare the properties
individually for that.

```swift
func callClient(_ client: CallClient, callChanged call: Call) {
    guard call == currentCall else { return }    // same call
    if call.isMuted != currentCall.isMuted { updateMuteButton(call.isMuted) }
    currentCall = call                            // always replace with the newest snapshot
    if let start = call.connectedAt {
        durationLabel.text = format(Date().timeIntervalSince(start))
    }
}
```

`description` returns a compact string for debugging (the first 8 characters of `id`, direction, state, muted, hold,
connection, endReason); it never contains a full phone number.

### 5.2 `CallState`

The stage of a call. **Hold and mute are flags, not states.**

| Swift value | Number | Meaning |
|---|---|---|
| `.dialing` | 0 | Outgoing call: dialing, the other side is not ringing yet |
| `.ringing` | 1 | Outgoing call: the other side is ringing. Incoming call: waiting for the user to answer |
| `.connecting` | 2 | Answered, setting up the audio path |
| `.active` | 3 | Talking |
| `.ended` | 4 | Finished; see `endReason` |

A typical outgoing flow: `.dialing` → `.ringing` → `.connecting` → `.active` → `.ended`.
Incoming: `.ringing` → `.connecting` → `.active` → `.ended`.

### 5.3 `CallDirection`

| Swift value | Number | Meaning |
|---|---|---|
| `.outgoing` | 0 | The user placed the call |
| `.incoming` | 1 | The call came in to the user's device |

### 5.4 `CallEndReason`

The numbers are stable: a new reason gets a new number, and nothing is renumbered.

| Swift value | Number | Meaning |
|---|---|---|
| `.notEnded` | 0 | The call has not ended |
| `.localHangup` | 1 | The user hung up while talking |
| `.remoteHangup` | 2 | The other party hung up while talking |
| `.declined` | 3 | The user declined an incoming call, or the callee declined an outgoing one |
| `.busy` | 4 | The other party is busy |
| `.noAnswer` | 5 | An outgoing call went unanswered within the allowed time |
| `.missed` | 6 | An incoming call was cancelled by the caller before the user could answer (a missed call) |
| `.cancelled` | 7 | An outgoing call was cancelled by the user before the other side answered |
| `.notFound` | 8 | The number does not exist |
| `.failed` | 9 | Failed for some other reason |
| `.answeredElsewhere` | 10 | The incoming call was answered on another device of the same extension |

Suggestion: show "missed call" for `.missed` and `.noAnswer`; do **not** show it for `.answeredElsewhere` (the user did
answer, just on another device).

`.missed` also covers an incoming call the SDK ended on the user's behalf — the call arrived but no call setup
followed, so the phone could not ring. The user made no decision there, which is why it is not `.declined`. The
same applies when the device was still registering and did not finish in time: the call would have arrived had
the network been quicker, so it counts as missed.

`.failed` is used when the server **rejected** the device's registration — it answered, and the answer was "not
you" (401, 403, 404, 407). The device was not allowed to receive the call, so nothing was missed: treat this as
an account or credential problem to investigate, not as a call to return. A network that was merely slow or
unreachable, or a server that did not answer, still gives `.missed`.

#### 5.4.1 `hangupCode` and `hangupReason`

Several endings share one SIP code. A call the user declined and a call the server refused both end with 603, so
`sipCode` alone cannot tell them apart. When the server chooses to explain itself, these two properties carry what
it said.

| Property | Example |
|---|---|
| `hangupCode` | `"sip_number_not_owned"` |
| `hangupReason` | `"sip_number 84xxxxxxxxx is not an enabled number of domain 13039851"` |

**Both are `nil` unless the server sent an explanation, and that is the normal case.** Treat `nil` as "no extra
information", never as an error, and never require either value for your call handling to work.

The values come from your telephony server, not from the SDK. The SDK neither defines the set of codes nor
validates them, so handle a code you do not recognise as an opaque string rather than assuming it cannot occur.
Ask whoever operates your server which codes it sends before you branch on specific values.

`hangupReason` is written for a human reading a diagnostic, and it may contain a phone number. It is meant for
support tooling and logs you control — not for showing to the person on the call. Phone numbers inside it are
masked in the SDK's own diagnostic logs, but the text still appears there as part of the recorded signalling, so
treat those logs as containing customer data when you collect them.

Not every ending can carry an explanation. When the caller hangs up before the call is answered, the ending is
driven by a message the device *sends*, so there is nothing to read and both properties stay `nil` even if the
server would otherwise have explained itself.

```swift
func callClient(_ client: CallClient, callEnded call: Call) {
    if let code = call.hangupCode {
        // The server explained the ending; 603 alone would not have told us this.
        analytics.record(endedWith: code)
    }
    // Always have a path that works without it.
    showEnded(reason: call.endReason)
}
```

### 5.5 `CallConnection`

Audio path condition of the active call.

| Swift value | Number | Meaning |
|---|---|---|
| `.normal` | 0 | Normal |
| `.weak` | 1 | Audio still flows but is poor (unstable network): it may break up or sound distorted |
| `.reconnecting` | 2 | Audio is temporarily lost: switching networks, or one side lost connectivity. The SDK is recovering the call |

It is worth showing a warning in the UI for `.weak` or `.reconnecting`. The app needs to do nothing else — the SDK
recovers on its own.

### 5.6 `CallQuality` and `CallQuality.Level`

```swift
@objc(CCKCallQuality) public final class CallQuality: NSObject
```

Voice quality metrics, measured roughly once a second and delivered through `callClient(_:qualityChanged:call:)`.
Your app cannot create one.

| Property | Type | Meaning |
|---|---|---|
| `level` | `CallQuality.Level` | The summary level |
| `mos` | `Double` | Mean Opinion Score, from 1 (bad) to 5 (excellent) |
| `jitter` | `Double` | Packet jitter, in milliseconds |
| `packetLoss` | `Double` | Packet loss, as a percentage |
| `latency` | `Double` | Round-trip latency, in milliseconds |

`CallQuality.Level` (ObjC: `CCKCallQualityLevel`):

| Swift value | Number | Meaning |
|---|---|---|
| `.good` | 0 | Good quality |
| `.medium` | 1 | Average quality |
| `.bad` | 2 | Poor quality |

```swift
func callClient(_ c: CallClient, qualityChanged quality: CallQuality, call: Call) {
    signalIcon.isHidden = (quality.level == .good)
}
```

### 5.7 `ConsultState`

The state of the consultation call during an attended transfer.

| Swift value | Number | Meaning |
|---|---|---|
| `.dialing` | 0 | Dialing the extension being consulted |
| `.ringing` | 1 | The extension is ringing |
| `.answered` | 2 | The extension answered — you can call `completeConsult()` |
| `.ended` | 3 | The consultation call has ended |

### 5.8 `RegistrationState`

| Swift value | Number | Meaning |
|---|---|---|
| `.none` | 0 | No extension signed in |
| `.registering` | 1 | Registering with the PBX |
| `.registered` | 2 | Registered: incoming calls reach the app directly while it is running |
| `.failed` | 3 | Registration failed; the `error` in `registrationChanged` says why |
| `.onDemand` | 4 | The account is stored; the SDK will register on a VoIP push or when placing a call — this is the **default release flow** |

`.onDemand` is **not an error**: it is the normal, intended state when `keepRegisteredInForeground == false`.
Do not show "disconnected" when you see `.onDemand`.

### 5.9 `AudioOutput`

| Swift value | Number | Meaning |
|---|---|---|
| `.receiver` | 0 | The earpiece (built-in receiver) |
| `.speaker` | 1 | The loudspeaker |
| `.bluetooth` | 2 | A Bluetooth device |
| `.headphones` | 3 | Wired or USB headphones |
| `.carAudio` | 4 | A car audio system |

### 5.10 `NetworkType`

| Swift value | Number | Meaning |
|---|---|---|
| `.none` | 0 | No network |
| `.wifi` | 1 | Wi-Fi |
| `.cellular` | 2 | Cellular |
| `.other` | 3 | Wired, VPN-only, or another interface |

### 5.11 `PushEnvironment`

| Swift value | Number | Meaning |
|---|---|---|
| `.production` | 0 | A production-environment VoIP push certificate (TestFlight, App Store) — **the default** |
| `.sandbox` | 1 | A sandbox certificate (Debug builds run straight from Xcode) |
| `.automatic` | 2 | Read `aps-environment` from the app's embedded provisioning profile: `development` means sandbox, anything else — including an App Store build, which embeds no profile — means production (since 1.0.1) |

Picking the wrong environment is the most common reason incoming calls fail to wake the app: a token sent to the wrong
gateway is accepted and then silently never delivered. `.automatic` removes the guesswork and is recommended.

### 5.12 `PushKitMode`

| Swift value | Number | Meaning |
|---|---|---|
| `.managed` | 0 | **The default.** The SDK registers for and handles VoIP push itself. You must create the client in `application(_:didFinishLaunchingWithOptions:)`, because iOS wakes the app on a push and requires it to be ready right away |
| `.forwarded` | 1 | The app keeps its own `PKPushRegistry` and forwards: `setVoIPPushToken(_:)` when a token arrives, `handleIncomingPush(_:completion:)` when a push arrives |

### 5.13 `LogLevel`

Note: **the numeric values are not contiguous** (there is no 3).

| Swift value | Number | Meaning |
|---|---|---|
| `.error` | 1 | Errors only |
| `.warning` | 2 | Errors and warnings |
| `.info` | 4 | Plus operational information — **the default** |
| `.debug` | 5 | The most detailed; use it only while debugging |

### 5.14 `SIPCredentials`

```swift
@objc(CCKSIPCredentials) public final class SIPCredentials: NSObject
```

The SIP account of one extension, passed to `register`. All properties are read-only.

| Property | Type | Meaning |
|---|---|---|
| `username` | `String` | SIP username = the extension number |
| `password` | `String` | The extension's SIP password |
| `realm` | `String` | The PBX realm |
| `proxy` | `String?` | Outbound proxy as `host` or `host:port`; when `nil`, the SDK uses the realm's PBX server (requires `setAuthToken` first) |
| `extensionId` | `String?` | The extension's backend identifier. **Required to receive incoming calls over push** |

**Full initializer (Swift):**

```swift
@objc public init(username: String, password: String, realm: String,
                  proxy: String? = nil, extensionId: String? = nil)
```

**Short initializer (without `extensionId`):**

```swift
@objc public convenience init(username: String, password: String, realm: String, proxy: String?)
```

```objc
- (instancetype)initWithUsername:(NSString *)username password:(NSString *)password
                            realm:(NSString *)realm proxy:(NSString * _Nullable)proxy
                      extensionId:(NSString * _Nullable)extensionId;
- (instancetype)initWithUsername:(NSString *)username password:(NSString *)password
                            realm:(NSString *)realm proxy:(NSString * _Nullable)proxy;
```

In Objective-C, the two initializers differ by whether they take `extensionId:`; there are no default parameters.

```swift
let credentials = SIPCredentials(username: "100",
                                 password: "<the SIP password>",
                                 realm: "example-realm",
                                 proxy: nil,
                                 extensionId: "ext-123")
```

### 5.15 `ExtensionInfo`

```swift
@objc(CCKExtensionInfo) public final class ExtensionInfo: NSObject
```

One extension belonging to the signed-in user, fetched from the backend through `fetchExtensions`. Your app cannot
create one.

| Property | Type | Meaning |
|---|---|---|
| `id` | `String` | The extension's backend identifier (use it as `extensionId` when registering for push) |
| `number` | `String` | The extension number = the SIP username |
| `password` | `String` | The SIP password. **Do not log it, do not store it** |
| `realm` | `String` | The PBX realm |
| `outboundProxy` | `String?` | The outbound proxy configured for the extension; when `nil`, the SDK uses the realm's PBX server |
| `credentials` | `SIPCredentials` | Ready to pass to `register` — the recommended way |

`description` prints only `number@realm`, never the password.

```swift
let extensions = try await client.fetchExtensions()
if let ext = extensions.first {
    try await client.register(ext.credentials)   // no need to build SIPCredentials yourself
}
```

---

## 6. `CCKError`

```swift
@objc(CCKError) public enum CCKError: Int, Error
```

Every error the SDK returns is a `CCKError`. **The numbers are stable**: a new error gets a new number and nothing is
ever renumbered — your app can rely on the number.

In Objective-C, errors arrive as an `NSError` with the domain `CCKErrorDomain`
(string value: `@"CallCommonKit.CCKError"`) and a `code` from the table below; the enum constants are named
`CCKErrorEngineInUse`, `CCKErrorInvalidCredentials`, … (the prefix `CCKError` plus the case name capitalized).

| Code | Name | Cause | What to do |
|---|---|---|---|
| 1 | `engineInUse` | Another `CallClient` is still alive in this process | Reuse the existing client. This is a programming error: create the client **once** at app launch and keep a strong reference. If you deliberately discarded the old client, make sure it has been deallocated (no references left) before creating a new one |
| 2 | `invalidCredentials` | `username`, `password`, or `realm` is empty | Validate the data before calling `register`. Take it from `ExtensionInfo.credentials` to avoid mistakes |
| 3 | `registrationFailed` | The PBX rejected the registration, or the registration request could not be sent | Check that the SIP password and realm are correct and that the extension is not locked. Re-fetch the list with `fetchExtensions` and register again. If it keeps happening, call `uploadLogs()` and contact support |
| 4 | `timeout` | The PBX did not answer within the allowed time | Usually a poor network. Retry after a few seconds; if it repeats, check `networkType` and suggest the user switch networks |
| 5 | `callNotFound` | The call has ended, or does not belong to this client | Clean up the call UI. A common cause is holding an old `Call` after `callEnded` arrived. Always keep the newest snapshot |
| 6 | `invalidNumber` | The number is empty, malformed, or your own number | Validate and normalize the number before dialing; ask the user to enter it again |
| 7 | `permissionDenied` | The user has not granted microphone permission | Show an explanatory screen, then open the app's Settings. Remember to declare `NSMicrophoneUsageDescription` in `Info.plist` |
| 8 | `callInProgress` | Another call is already being set up or is running | End or hold the current call first. Check `activeCalls` before calling `startCall` and disable the call button while busy |
| 9 | `noNetwork` | The device has no network | Show an offline state. Watch `callClient(_:networkChanged:)` and re-enable actions when the network returns |
| 10 | `callFailed` | The call could not be started, or a command failed for no specific reason | Show a generic message and allow a retry. If it repeats often, call `uploadLogs()` and contact support |
| 11 | `invalidState` | The command does not match the call's state (answering an outgoing call, holding while ringing, muting during a consultation…) | A UI logic error: enable a button only when `call.state` allows it. Answer only a `.ringing` incoming call; hold, mute, and DTMF only on `.active` |
| 12 | `consultFailed` | The consultation session could not be started, completed, or cancelled | Call `cancelConsult()` to return to the original call. If `cancelConsult()` also fails, use `end(_:)` on the original call and rebuild the UI from `activeCalls` |
| 13 | `authTokenMissing` | `setAuthToken` has not been called — features that need the backend are waiting for the token | Call `setAuthToken(token)` with the signed-in user's token (with a workspace selected), then retry the operation |
| 14 | `authTokenExpired` | The backend rejected the auth token | Refresh the token (or ask the user to sign in again), then call `setAuthToken(_:)` with the new one. The SDK retries the pending work itself. Best handled in one place, in `callClientAuthTokenExpired(_:)` |
| 15 | `extensionNotFound` | The extension in `SIPCredentials.extensionId` does not exist or does not belong to the signed-in user | Call `fetchExtensions()` for the current list, then register again using `ExtensionInfo.credentials` |
| 16 | `pushRegistrationFailed` | The backend did not accept this device as a push destination | Incoming calls will not wake the app. Check: is `SIPCredentials.extensionId` being passed, does `pushEnvironment` match the build's certificate, and are the *Push Notifications* capability and *Background Modes → Voice over IP* enabled? Then call `register` again |
| 17 | `backendUnavailable` | The backend did not respond (network, busy server) after the SDK had already retried | Retry later, with backoff. Calling itself does not depend on this error once the extension is registered |
| 18 | `tlsUntrusted` | The PBX's TLS certificate was rejected (expired, issued for a different domain, or from an untrusted issuer), so the SDK did not connect | **There is nothing the app can fix.** Show a clear message and notify whoever operates the PBX. Do not retry in a loop |

**Catching errors in Swift:**

```swift
do {
    try await client.startCall(to: "0901234567")
} catch CCKError.permissionDenied {
    showMicrophoneSettingsPrompt()
} catch CCKError.callInProgress {
    showAlert("Another call is in progress")
} catch let error as CCKError {
    showAlert("Call failed (code \(error.rawValue))")
} catch {
    showAlert("Call failed")
}
```

**When Swift hands you an `NSError`** — from a completion handler or a delegate method — cast it rather than compare
strings. `CCKErrorDomain` is an Objective-C constant and is not visible in Swift; the domain's *value* is the string
`"CallCommonKit.CCKError"`:

```swift
client.startCall(to: "0901234567") { call, error in
    guard let error = error else { return }
    if let cckError = error as? CCKError {          // preferred: no string involved
        switch cckError {
        case .permissionDenied: self.showMicrophoneSettingsPrompt()
        case .callInProgress:   self.showAlert("Another call is in progress")
        default:                self.showAlert("Call failed (code \(cckError.rawValue))")
        }
    } else if (error as NSError).domain == "CallCommonKit.CCKError" {
        // Only if you must work with the raw NSError: the domain is the string, not the constant's name.
        self.showAlert("Call failed (code \((error as NSError).code))")
    }
}
```

**Catching errors in Objective-C:**

```objc
[client startCallTo:@"0901234567" video:NO completion:^(CCKCall *call, NSError *error) {
    if (error) {
        if ([error.domain isEqualToString:CCKErrorDomain]) {
            switch ((CCKError)error.code) {
                case CCKErrorPermissionDenied: [self showMicrophoneSettingsPrompt]; break;
                case CCKErrorCallInProgress:   [self showAlert:@"Another call is in progress"]; break;
                default:                       [self showAlert:@"Call failed"]; break;
            }
        }
        return;
    }
    self.currentCall = call;
}];
```

---

## 7. Using the SDK from Objective-C

The entire public API (apart from the `async` forms) is usable from Objective-C.

### 7.1 Swift → Objective-C name map

**Types:**

| Swift | Objective-C |
|---|---|
| `CallClient` | `CCKCallClient` |
| `CallClientConfiguration` | `CCKCallClientConfiguration` |
| `CallClientDelegate` | `CCKCallClientDelegate` |
| `Call` | `CCKCall` |
| `SIPCredentials` | `CCKSIPCredentials` |
| `ExtensionInfo` | `CCKExtensionInfo` |
| `CallQuality` | `CCKCallQuality` |
| `CallQuality.Level` | `CCKCallQualityLevel` |
| `CallState` | `CCKCallState` |
| `CallDirection` | `CCKCallDirection` |
| `CallEndReason` | `CCKCallEndReason` |
| `CallConnection` | `CCKCallConnection` |
| `ConsultState` | `CCKConsultState` |
| `RegistrationState` | `CCKRegistrationState` |
| `AudioOutput` | `CCKAudioOutput` |
| `NetworkType` | `CCKNetworkType` |
| `PushEnvironment` | `CCKPushEnvironment` |
| `PushKitMode` | `CCKPushKitMode` |
| `LogLevel` | `CCKLogLevel` |
| `CCKError` | `CCKError` (plus the `CCKErrorDomain` constant) |

Enum values in Objective-C are the type name plus the case name capitalized: `CCKCallStateActive`,
`CCKCallEndReasonRemoteHangup`, `CCKAudioOutputSpeaker`, `CCKRegistrationStateOnDemand`,
`CCKCallQualityLevelGood`, `CCKErrorTlsUntrusted`, and so on.

**`CallClient` methods:**

| Swift | Objective-C |
|---|---|
| `init(configuration:)` | `-initWithConfiguration:error:` |
| `handleIncomingPush(_:completion:)` | `-handleIncomingPush:completion:` |
| `setFCMToken(_:)` | `-setFCMToken:` |
| `setVoIPPushToken(_:)` | `-setVoIPPushToken:` |
| `setAuthToken(_:)` | `-setAuthToken:` |
| `register(_:completion:)` | `-registerWithCredentials:completion:` |
| `fetchExtensions(completion:)` | `-fetchExtensionsWithCompletion:` |
| `uploadLogs(completion:)` | `-uploadLogsWithCompletion:` |
| `unregister(completion:)` | `-unregisterWithCompletion:` |
| `startCall(to:video:completion:)` | `-startCallTo:video:completion:` |
| `answer(_:completion:)` | `-answerCall:completion:` |
| `end(_:)` | `-endCall:` |
| `setMuted(_:call:completion:)` | `-setMuted:call:completion:` |
| `setOnHold(_:call:completion:)` | `-setOnHold:call:completion:` |
| `sendDTMF(_:call:completion:)` | `-sendDTMF:call:completion:` |
| `transfer(_:to:completion:)` | `-transferCall:to:completion:` |
| `startConsult(_:to:completion:)` | `-startConsultForCall:to:completion:` |
| `completeConsult(completion:)` | `-completeConsultWithCompletion:` |
| `cancelConsult(completion:)` | `-cancelConsultWithCompletion:` |
| `availableAudioOutputs` (`[AudioOutput]`) | — (Swift only) |
| `objcAvailableAudioOutputs` (`[NSNumber]`) | `availableAudioOutputs` |

**Delegate:**

| Swift | Objective-C |
|---|---|
| `callClient(_:registrationChanged:error:)` | `-callClient:registrationChanged:error:` |
| `callClient(_:incomingCall:)` | `-callClient:incomingCall:` |
| `callClient(_:callChanged:)` | `-callClient:callChanged:` |
| `callClient(_:callEnded:)` | `-callClient:callEnded:` |
| `callClient(_:consultChanged:sipCode:)` | `-callClient:consultChanged:sipCode:` |
| `callClient(_:audioOutputChanged:)` | `-callClient:audioOutputChanged:` |
| `callClient(_:networkChanged:)` | `-callClient:networkChanged:` |
| `callClient(_:qualityChanged:call:)` | `-callClient:qualityChanged:call:` |
| `callClient(_:pushRegistrationChanged:error:)` | `-callClient:pushRegistrationChanged:error:` |
| `callClientAuthTokenExpired(_:)` | `-callClientAuthTokenExpired:` |

Differences worth remembering:

- `init(configuration:)` throws in Swift; in Objective-C it is `-initWithConfiguration:error:` and returns `nil` on
  failure.
- The `async` forms are **not** available in Objective-C — use the completion forms.
- `SIPCredentials` and `startCall` have no default parameters in Objective-C: pass every argument.
- Swift's `[AudioOutput]` properties become `NSArray<NSNumber *> *` in Objective-C.

### 7.2 A complete Objective-C example

```objc
#import <CallCommonKit/CallCommonKit-Swift.h>
#import <PushKit/PushKit.h>

@interface AppDelegate () <CCKCallClientDelegate>
@property (nonatomic, strong) CCKCallClient *client;
@property (nonatomic, strong) CCKCall *currentCall;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application
        didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {

    CCKCallClientConfiguration *config = [[CCKCallClientConfiguration alloc] init];
    config.pushEnvironment = CCKPushEnvironmentProduction;
    config.pushKit = CCKPushKitModeManaged;
    config.logLevel = CCKLogLevelInfo;

    NSError *error = nil;
    self.client = [[CCKCallClient alloc] initWithConfiguration:config error:&error];
    if (self.client == nil) {
        NSLog(@"Could not create the client, code %ld", (long)error.code);  // CCKErrorEngineInUse = 1
        return YES;
    }
    self.client.delegate = self;
    return YES;
}

// Sign in to an extension
- (void)signInWithAuthToken:(NSString *)authToken {
    [self.client setAuthToken:authToken];

    [self.client fetchExtensionsWithCompletion:^(NSArray<CCKExtensionInfo *> *extensions,
                                                  NSError *error) {
        if (error != nil || extensions.count == 0) { return; }

        [self.client registerWithCredentials:extensions.firstObject.credentials
                                   completion:^(NSError *error) {
            if (error != nil) {
                NSLog(@"Registration failed, code %ld", (long)error.code);
            }
        }];
    }];
}

// Place a call
- (void)dialNumber:(NSString *)number {
    [self.client startCallTo:number video:NO completion:^(CCKCall *call, NSError *error) {
        if (error != nil) { return; }
        self.currentCall = call;
    }];
}

#pragma mark - CCKCallClientDelegate (always on the main queue)

- (void)callClient:(CCKCallClient *)client
 registrationChanged:(enum CCKRegistrationState)state
               error:(NSError *)error {
    if (state == CCKRegistrationStateFailed) {
        NSLog(@"Registration error: %@", error);
    }
}

- (void)callClient:(CCKCallClient *)client incomingCall:(CCKCall *)call {
    self.currentCall = call;
    [self.client answerCall:call completion:^(NSError *error) {
        if (error != nil) { NSLog(@"Answer failed, code %ld", (long)error.code); }
    }];
}

- (void)callClient:(CCKCallClient *)client callChanged:(CCKCall *)call {
    if (![call isEqual:self.currentCall]) { return; }
    self.currentCall = call;
    if (call.state == CCKCallStateActive) {
        [self showInCallUIMuted:call.isMuted onHold:call.isOnHold];
    }
    if (call.connection == CCKCallConnectionReconnecting) {
        [self showReconnectingBanner];
    }
}

- (void)callClient:(CCKCallClient *)client callEnded:(CCKCall *)call {
    if (call.endReason == CCKCallEndReasonMissed) {
        [self addMissedCallWithNumber:call.remoteNumber];
    }
    self.currentCall = nil;
    [self dismissInCallUI];
}

- (void)callClient:(CCKCallClient *)client
 audioOutputChanged:(enum CCKAudioOutput)output {
    [self updateSpeakerButton:(output == CCKAudioOutputSpeaker)];
}

- (void)callClientAuthTokenExpired:(CCKCallClient *)client {
    [self refreshAuthTokenThen:^(NSString *freshToken) {
        [client setAuthToken:freshToken];
    }];
}

// Mute / hold / keypad
- (void)toggleMute {
    CCKCall *call = self.currentCall;
    if (call == nil) { return; }
    [self.client setMuted:!call.isMuted call:call completion:nil];
}

- (void)toggleHold {
    CCKCall *call = self.currentCall;
    if (call == nil) { return; }
    [self.client setOnHold:!call.isOnHold call:call completion:nil];
}

- (void)pressDigit:(NSString *)digit {
    if (self.currentCall == nil) { return; }
    [self.client sendDTMF:digit call:self.currentCall completion:nil];
}

- (void)hangUp {
    if (self.currentCall == nil) { return; }
    [self.client endCall:self.currentCall];   // does not block, result arrives via callEnded
}

// Attended transfer
- (void)consultTransferTo:(NSString *)extensionNumber {
    [self.client startConsultForCall:self.currentCall
                                  to:extensionNumber
                          completion:^(NSError *error) {
        if (error != nil) { NSLog(@"Consultation failed, code %ld", (long)error.code); }
    }];
}

- (void)callClient:(CCKCallClient *)client
    consultChanged:(enum CCKConsultState)state
           sipCode:(NSInteger)sipCode {
    if (state == CCKConsultStateAnswered) {
        [self.client completeConsultWithCompletion:nil];   // hand the customer over
    } else if (state == CCKConsultStateEnded) {
        [self.client cancelConsultWithCompletion:nil];     // go back to the customer
    }
}

// Audio
- (void)enableSpeaker {
    self.client.audioOutput = CCKAudioOutputSpeaker;
}

- (NSArray<NSNumber *> *)outputsAvailableNow {
    return self.client.availableAudioOutputs;   // each element is a CCKAudioOutput
}

// Sign out
- (void)signOut {
    [self.client unregisterWithCompletion:^{
        [self.client setAuthToken:nil];
    }];
}

@end
```
