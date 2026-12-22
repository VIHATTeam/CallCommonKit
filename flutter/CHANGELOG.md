# Changelog

## 1.0.1 — 2026-12-22

| Native SDK | Version | Flutter tested |
|---|---|---|
| CallCommonKit iOS | 1.0.7 | 3.47.1, 3.50.1 (builds) |
| CallCommonKit Android | 1.0.1 | 3.47.1, 3.50.1 (builds) |

No Dart API change: upgrade by changing the version only.

### Changed

- An incoming push call that the SDK ends itself (the call never arrived after the push, or the caller hung up before
  it did) now ends with `CallEndReason.missed` instead of `declined`, on both platforms. A call the user declines still
  ends with `declined`. Update your code if it treats `declined` as "the user said no".
- Android: the SDK call screen (lock screen, background, notifications) follows the layout of a typical active-call
  screen: round 72 dp buttons without labels, a latency / jitter / packet-loss row instead of the quality chart, and the
  End button alone at the bottom. `config.callScreen` gains `avatarTextColor` and `avatarRingColor`. String resources
  `cck_call_avatar_unknown`, `cck_call_direction_incoming`, `cck_call_direction_outgoing` and
  `cck_call_ended_caller_hung_up` were added; `cck_call_quality*` were removed (an override of a removed key is ignored).

### Fixed

- iOS: with `keepRegisteredInForeground` on, the registration is kept after a call ends while the app is in the
  foreground. Before, it dropped to `none` after every call.
- iOS: an incoming push call that ends before it connects reports exactly one `onCallEnded` and leaves `activeCalls`.
  Before, it could stay in `activeCalls` as ringing.
- iOS: from the second incoming call of a session, a call could be cut off about two seconds after it started ringing.
  Each call now gets its own full wait for the call to arrive.
- iOS: `register` while already registered (switching extension, or registering again after a new push token) no longer
  fails with a timeout after 20 seconds.
- iOS: `register` with new credentials no longer keeps the old ones: a wrong password is reported as a failure, and the
  previous extension is unregistered when you switch.
- iOS: a registration refused by the server for a reason other than bad credentials is reported with its SIP status
  instead of a timeout. A registration replaced by a newer one fails at once instead of hanging.
- iOS: a push or an outgoing call arriving during `register` no longer makes it report a failure.
- Android: the speaker button works on devices where it had no effect.

### Known limitations

- iOS: if the app is suspended while an incoming push call waits for the call to arrive, the system call screen can keep
  ringing after the caller hung up.
- iOS: when the call arrives before its push (app in the foreground), the push is treated as a second call: a second
  system call entry appears and ends at once.

## 1.0.0 — 2026-12-21

| Native SDK | Version | Flutter tested |
|---|---|---|
| CallCommonKit iOS | 1.0.5 | 3.47.1, 3.50.1 (builds) |
| CallCommonKit Android | 1.0.0 | 3.47.1, 3.50.1 (builds) |

### Features

- `CallClient` singleton mirroring the native client: `attach`, `setAuthToken`, `setFcmToken`, `fetchExtensions`,
  `register`, `unregister`, `keepRegisteredInForeground`, `uploadLogs`.
- Audio calls: `startCall`, `answer`, `end`, `setMuted`, `setOnHold`, `sendDtmf`, blind `transfer`, attended transfer
  (`startConsult`, `completeConsult`, `cancelConsult`).
- Audio routing and network: `audioOutput`, `setAudioOutput`, `availableAudioOutputs`, `networkType`.
- Ten broadcast streams, one per native delegate callback (registration, incoming, changed, ended, consult, audio
  output, network, quality, push registration, auth token expired).
- State getters (`registrationState`, `activeCalls`, `audioOutput`, `networkType`) read a cache and never call native.
- Incoming calls that wake the app are replayed after `attach()`, so a call that rang before Dart started is not lost.
- `CallClientException` with `CallErrorCode`: native codes 1-18, plugin codes 100 and 101, and `unknown` (0).
- Host Swift API: `CallCommonKitPlugin.setUp()` (push environment `.automatic`, Firebase project id read from
  `GoogleService-Info.plist` when present), `CallCommonKitPlugin.setUp { config in ... }`, and
  `CallCommonKitPlugin.client` for the self-managed push mode.
- Backend selection through the native `config.environment` (`.production` by default, `.development` for testing),
  set in the `setUp` closure.
- Install from pub.dev (`call_common_kit`); iOS integration through CocoaPods or Swift Package Manager.
- Android: the same Dart API over CallCommonKit Android 1.0.0. Host Kotlin API `CallCommonKitPlugin.setUp(context)`
  in `Application.onCreate()` and `CallCommonKitPlugin.client` for forwarded FCM pushes; minSdk 24.

### Known limitations

- Audio only. `Call.isVideo` is always `false`; there is no video API.
- iOS and Android only. On other platforms every command throws `unsupportedPlatform` (101) and the state getters return
  defaults.
- Android: the app requests the runtime permissions (`RECORD_AUDIO` at least) itself; the SDK never prompts.
- Simulator builds are arm64 only (the native simulator slice has no x86_64). With Swift Package Manager, exclude x86_64 for
  the simulator SDK in the app's `ios/Flutter/*.xcconfig` files; see `docs/public/integration.md`. Device (arm64) builds are not affected.
- Requires iOS 15.0 or later and Xcode 27 or later (CallCommonKit 1.0.2+ raised its minimum from iOS 13.0 and is built with
  Swift 6.4, whose module interface older Xcode versions cannot read).
- Calling itself (outgoing and incoming calls, answering, waking the app by push) runs in the native SDKs, which are
  device-tested on iOS and Android; through this plugin, sign-in, registration and outgoing calls were device-tested.
  Push delivery depends on your app's own setup (VoIP push on iOS, FCM on Android): test an incoming call by push in
  your app, including from a killed state, before going live.
