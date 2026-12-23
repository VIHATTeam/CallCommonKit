# Dart API reference

Import everything from one library:

```dart
import 'package:call_common_kit/call_common_kit.dart';
```

Version 1.0.0 is audio only. Every command throws `CallClientException` on failure (see
[integration.md](integration.md#7-errors)). A command or state getter used before `attach()` completes throws
`StateError`; on platforms other than iOS the getters return defaults instead. "Cache" means the getter reads state kept up to date from native events and never calls native.

## `CallClient`

`CallClient.instance` is the process-wide singleton.

### Setup and registration

| Member | Type | Notes |
|---|---|---|
| `attach()` | `Future<void>` | Binds Dart to the native client and loads the snapshot. Call once in `main()`. Idempotent. Throws `notConfigured` (100) or `unsupportedPlatform` (101) |
| `setAuthToken(String? token)` | `Future<void>` | Backend token; `null` clears it |
| `setFcmToken(String? token)` | `Future<void>` | Only for apps that use Firebase messaging |
| `fetchExtensions()` | `Future<List<ExtensionInfo>>` | Empty list means no extension, not an error |
| `register(SipCredentials credentials)` | `Future<void>` | Progress on `onRegistrationChanged` |
| `unregister()` | `Future<void>` | Never fails natively |
| `registrationState` | `RegistrationState` | Cache |
| `keepRegisteredInForeground` | `bool` | Cache |
| `setKeepRegisteredInForeground(bool value)` | `Future<void>` | |
| `uploadLogs()` | `Future<void>` | Sends diagnostic logs to the backend; requires `setAuthToken` |

### Calls

| Member | Type | Notes |
|---|---|---|
| `activeCalls` | `List<Call>` | Cache, unmodifiable, oldest first |
| `startCall(String number)` | `Future<Call>` | Audio only |
| `answer(Call call)` | `Future<void>` | |
| `end(Call call)` | `Future<void>` | Completes when the request is accepted; the result is `onCallEnded`. A no-op if the call already ended |
| `setMuted(bool muted, Call call)` | `Future<void>` | Only while `active`, else `invalidState`; also `invalidState` during a consult. New state arrives on `onCallChanged` |
| `setOnHold(bool onHold, Call call)` | `Future<void>` | Only while `active`, else `invalidState`; also `invalidState` during a consult. New state arrives on `onCallChanged` |
| `sendDtmf(String digits, Call call)` | `Future<void>` | Only while `active`, else `invalidState`; empty string is `invalidState`. `'0'`-`'9'`, `'*'`, `'#'` |
| `transfer(Call call, String to)` | `Future<void>` | Only while `active`, else `invalidState`. Success means the request was sent; the call leaves via `onCallEnded` |
| `startConsult(Call call, String to)` | `Future<void>` | Attended transfer, step 1. Only while `active`, else `invalidState` |
| `completeConsult()` | `Future<void>` | Attended transfer, step 2. Enable only after `ConsultState.answered`; followed by `onConsultChanged(ended)` and `onCallEnded` for the customer call |
| `cancelConsult()` | `Future<void>` | Required when the consult ends without `answered` |

### Audio and network

| Member | Type | Notes |
|---|---|---|
| `audioOutput` | `AudioOutput` | Cache |
| `setAudioOutput(AudioOutput output)` | `Future<void>` | Result arrives on `onAudioOutputChanged`; an unavailable output is ignored; `AudioOutput.unknown` completes with `ArgumentError` |
| `availableAudioOutputs()` | `Future<List<AudioOutput>>` | One native read, not cached |
| `networkType` | `NetworkType` | Cache |

### Streams

Broadcast streams, created once, one per native delegate callback. Events are delivered in order on the main isolate.

| Stream | Payload | Notes |
|---|---|---|
| `onRegistrationChanged` | `RegistrationChange` | `error` only when the state is `failed` |
| `onIncomingCall` | `Call` | May be followed at once by `onCallEnded` |
| `onCallChanged` | `Call` | New snapshot after a state, mute, hold or connection change |
| `onCallEnded` | `Call` | Final snapshot with `endReason`; nothing follows for that call |
| `onConsultChanged` | `ConsultChange` | |
| `onAudioOutputChanged` | `AudioOutput` | App, system, headset or Bluetooth changes |
| `onNetworkChanged` | `NetworkType` | |
| `onQualityChanged` | `QualityUpdate` | About once per second during an active call |
| `onPushRegistrationChanged` | `PushRegistrationChange` | |
| `onAuthTokenExpired` | `void` | Get a new token and call `setAuthToken` |

## Models

All fields are `final`; the classes are immutable.

| Class | Fields | Notes |
|---|---|---|
| `Call` | `String id`, `CallDirection direction`, `String remoteNumber`, `String? remoteName`, `CallState state`, `bool isVideo`, `bool isMuted`, `bool isOnHold`, `CallEndReason endReason`, `int sipCode`, `DateTime? connectedAt` (UTC), `CallConnection connection`, `String? hangupCode`, `String? hangupReason` (1.0.2) | `==` and `hashCode` compare every field (compare `id` for "same call"). `isVideo` is always `false` in 1.0.0. `toString` contains no phone number and no `hangupReason`. `hangupCode`/`hangupReason`: the server's own explanation of why it ended the call, read from the message that ended it; `null` is normal (most servers send none, and a call this device ended has none); treat unknown codes as opaque text; `hangupReason` may contain a phone number and is for support tooling, not for display. Android: always `null` for now |
| `SipCredentials` | `String username`, `String password`, `String realm`, `String? proxy`, `String? extensionId` | `toString` hides the password |
| `ExtensionInfo` | `String id`, `String number`, `String password`, `String realm`, `String? outboundProxy`, `SipCredentials credentials` | `credentials` is ready for `register`. `toString` is `number@realm` |
| `CallQuality` | `CallQualityLevel level`, `double mos` (1-5), `double jitter` (ms), `double packetLoss` (%), `double latency` (ms) | |
| `RegistrationChange` | `RegistrationState state`, `CallClientException? error` | |
| `ConsultChange` | `ConsultState state`, `int sipCode` | |
| `QualityUpdate` | `CallQuality quality`, `Call call` | |
| `PushRegistrationChange` | `bool registered`, `CallClientException? error` | |
| `CallClientException` | `CallErrorCode code`, `int nativeCode`, `String message` | Implements `Exception`; `message` never contains credentials |

## Enums

Each enum has `int value` (the native number) and `fromValue(int)`. Every enum also has a Dart-only member `unknown`
(value `-1`) for a value this plugin version does not know. It is never sent to native.

| Enum | Values |
|---|---|
| `CallState` | `dialing` 0, `ringing` 1, `connecting` 2, `active` 3, `ended` 4 |
| `CallDirection` | `outgoing` 0, `incoming` 1 |
| `CallEndReason` | `notEnded` 0, `localHangup` 1, `remoteHangup` 2, `declined` 3, `busy` 4, `noAnswer` 5, `missed` 6, `cancelled` 7, `notFound` 8, `failed` 9, `answeredElsewhere` 10 |
| `CallConnection` | `normal` 0, `weak` 1, `reconnecting` 2 (not errors) |
| `CallQualityLevel` | `good` 0, `medium` 1, `bad` 2 |
| `ConsultState` | `dialing` 0, `ringing` 1, `answered` 2, `ended` 3 |
| `RegistrationState` | `none` 0, `registering` 1, `registered` 2, `failed` 3, `onDemand` 4 (normal, not an error) |
| `AudioOutput` | `receiver` 0, `speaker` 1, `bluetooth` 2, `headphones` 3, `carAudio` 4 |
| `NetworkType` | `none` 0, `wifi` 1, `cellular` 2, `other` 3 |
| `CallErrorCode` | `unknown` 0, `engineInUse` 1, `invalidCredentials` 2, `registrationFailed` 3, `timeout` 4, `callNotFound` 5, `invalidNumber` 6, `permissionDenied` 7, `callInProgress` 8, `noNetwork` 9, `callFailed` 10, `invalidState` 11, `consultFailed` 12, `authTokenMissing` 13, `authTokenExpired` 14, `extensionNotFound` 15, `pushRegistrationFailed` 16, `backendUnavailable` 17, `tlsUntrusted` 18, `notConfigured` 100, `unsupportedPlatform` 101 |

For `CallErrorCode`, 1-18 are the native codes, 100 and 101 belong to the plugin, and `unknown` (0) is Dart-only; here
`unknown` has value `0` rather than `-1`.

## Dart to Swift mapping

Use this table to read the native docs ([flows.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/flows.md),
[operations.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/operations.md), [api-reference.md](https://github.com/VIHATTeam/CallCommonKit/blob/main/ios/docs/api-reference.md)) while writing
Dart.

### Methods and properties

| Dart | Swift (`CallClient`) |
|---|---|
| `CallCommonKitPlugin.setUp()` in `AppDelegate` | `CallClient(configuration:)` |
| `attach()` | no native counterpart; binds Dart and loads a snapshot |
| `setAuthToken` | `setAuthToken(_:)` |
| `setFcmToken` | `setFCMToken(_:)` |
| `fetchExtensions` | `fetchExtensions(completion:)` |
| `register` | `register(_:completion:)` |
| `unregister` | `unregister(completion:)` |
| `registrationState` | `registrationState` |
| `keepRegisteredInForeground`, `setKeepRegisteredInForeground` | `keepRegisteredInForeground` (get and set) |
| `activeCalls` | `activeCalls` |
| `startCall(number)` | `startCall(to:video:completion:)` with `video: false` |
| `answer` | `answer(_:completion:)` |
| `end` | `end(_:)` |
| `setMuted(muted, call)` | `setMuted(_:call:completion:)` |
| `setOnHold(onHold, call)` | `setOnHold(_:call:completion:)` |
| `sendDtmf` | `sendDTMF(_:call:completion:)` |
| `transfer` | `transfer(_:to:completion:)` |
| `startConsult` | `startConsult(_:to:completion:)` |
| `completeConsult` | `completeConsult(completion:)` |
| `cancelConsult` | `cancelConsult(completion:)` |
| `audioOutput`, `setAudioOutput` | `audioOutput` (get and set) |
| `availableAudioOutputs` | `availableAudioOutputs` |
| `networkType` | `networkType` |
| `uploadLogs` | `uploadLogs(completion:)` |

### Streams and delegate callbacks

| Dart stream | Swift `CallClientDelegate` |
|---|---|
| `onRegistrationChanged` | `callClient(_:registrationChanged:error:)` |
| `onIncomingCall` | `callClient(_:incomingCall:)` |
| `onCallChanged` | `callClient(_:callChanged:)` |
| `onCallEnded` | `callClient(_:callEnded:)` |
| `onConsultChanged` | `callClient(_:consultChanged:sipCode:)` |
| `onAudioOutputChanged` | `callClient(_:audioOutputChanged:)` |
| `onNetworkChanged` | `callClient(_:networkChanged:)` |
| `onQualityChanged` | `callClient(_:qualityChanged:call:)` |
| `onPushRegistrationChanged` | `callClient(_:pushRegistrationChanged:error:)` |
| `onAuthTokenExpired` | `callClientAuthTokenExpired(_:)` |

### Types

| Dart | Swift |
|---|---|
| `Call` | `Call` |
| `SipCredentials` | `SIPCredentials` |
| `ExtensionInfo` | `ExtensionInfo` |
| `CallQuality`, `CallQualityLevel` | `CallQuality`, `CallQuality.Level` |
| `CallState`, `CallDirection`, `CallEndReason`, `CallConnection`, `ConsultState`, `RegistrationState`, `AudioOutput`, `NetworkType` | same names |
| `CallClientException`, `CallErrorCode` | `CCKError` (codes 1-18) |

### Native features without a Dart counterpart

| Native | Where to use it |
|---|---|
| `CallClientConfiguration` (`pushEnvironment`, `pushKit`, `logLevel`, `environment`, `firebaseProjectId`) | `CallCommonKitPlugin.setUp { config in ... }` in `AppDelegate` |
| Android `CallClientConfiguration` (`pushMode`, `logLevel`, `environment`, `firebaseProjectId`, `callScreen`, `includesCallsInRecents`, `showsMissedCallNotification`) | `CallCommonKitPlugin.setUp(this) { config -> ... }` in `Application.onCreate()` |
| Android `setFCMToken`, `handleIncomingPush(data, priority, sentTime)` | Kotlin, through `CallCommonKitPlugin.client`, from your messaging service (`PushMode.FORWARDED`) |
| Android `missingPermissions()`, `showCallScreen()`, `close()` | Kotlin only, through `CallCommonKitPlugin.client` |
| `setVoIPPushToken(_:)`, `handleIncomingPush(_:completion:)` | Swift only, through `CallCommonKitPlugin.client`, when you use `.forwarded` |
| `logHandler` | Not available; the SDK logs by itself. Use `uploadLogs()` |
| Video (`startCall(to:video:)` with `true`, `isVideo`) | Not available in 1.0.0 |

## Host Swift API (`import call_common_kit`)

| Symbol | Notes |
|---|---|
| `CallCommonKitPlugin.setUp(_ customize: ((CallClientConfiguration) -> Void)? = nil) -> Bool` | Main thread. Call from `didFinishLaunching`. Only the first call has effect. Returns whether a client exists |
| `CallCommonKitPlugin.client: CallClient?` | Main thread. `nil` before `setUp`. For `.forwarded` hosts |

## Host Kotlin API (Android, `vn.vihat.callcommonkit.flutter`)

| Symbol | Notes |
|---|---|
| `CallCommonKitPlugin.setUp(context: Context, customize: ((CallClientConfiguration) -> Unit)? = null): Boolean` | Main thread. Call from `Application.onCreate()`. Only the first call has effect. Returns whether a client exists |
| `CallCommonKitPlugin.client: CallClient?` | `null` before `setUp`. For `PushMode.FORWARDED` messaging services and Android-only native calls |

On Android the Dart names map to the Kotlin `CallClient` the same way as to Swift (for example `setFcmToken` to
`setFCMToken`, `sendDtmf` to `sendDTMF`); enum numbers and error codes are identical on both platforms.

