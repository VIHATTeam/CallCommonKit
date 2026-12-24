# Changelog — CallCommonKit for Android

All notable changes to the Android SDK. Maven coordinates: `one.omicx:callcommonkit`.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [Semantic Versioning](https://semver.org/).

## [1.0.3] — 2026-12-24

### Fixed
- **Calls refused after the app was reopened right after being closed (regression in 1.0.2).** In the case 1.0.2
  fixed, the extension registered but every outgoing call failed with `registrationFailed` until the app was closed
  and reopened. The old service instance no longer resets the running state of the new one.
- **One-way audio about 25 seconds into some calls.** The SDK took a peer that sends voice-quality reports only
  rarely for a lost connection, renegotiated the call's media on a healthy network, and incoming audio did not come
  back. It now treats missing reports as a problem only for a peer that had been sending them regularly.
- **Call quality numbers (`CallQuality`, call screen quality row) now describe the call as it is now.**
  - `jitter`: the current jitter of the worse direction; a spike of a second or two is ignored (median of the last
    5 seconds). Before, it was the average of the whole call for both directions added together, so one bad sample
    could show several seconds of jitter for minutes on a good call.
  - `latency`: still the round trip, now from the latest round-trip measurement and the corrected jitter.
  - `packetLoss`: the worse direction (incoming loss over the last ~10 seconds). Before, it was the average of both
    directions since the call started, which halved one-way loss and hid a fresh loss burst in a long call.
  - `mos`: follows from the corrected inputs; how it is calculated has not changed.

## [1.0.2] — 2026-12-24

### Fixed
- **Crash (native) when the app was reopened right after being closed.** If the SDK stopped and restarted its call
  engine within a second or two (for example a force-stop followed by an immediate relaunch with
  `keepRegisteredInForeground`), Android could run two instances of the SDK's service at once. The new instance
  removed the engine while the old one was still shutting it down, and the app crashed. The new instance now waits
  for the old one to finish, then starts the engine itself. No API change.

## [1.0.1] — 2026-12-22

### Changed
- **Call screen layout.** Round 72 dp buttons without labels: keypad, hold and mute on the top row, speaker below,
  and the end button alone at the bottom. The voice-quality panel is now one row with latency, jitter and packet
  loss, each coloured by level (latency and jitter also show signal bars). The avatar shows the caller's initial, or
  `NA` when the caller has no name. Button icons use `secondaryTextColor`; the timer uses `textColor`.
- **An incoming call the SDK ends by itself is now `MISSED`, not `DECLINED`** — for example when the server never
  sends the call after the push, or startup takes too long. The user did not decline it. Same behaviour as iOS 1.0.7.
- The call screen shows **"Caller hung up"** (`cck_call_ended_caller_hung_up`) when an incoming call ends before it
  is answered and the user did not decline it.

### Fixed
- **Speaker button had no effect on some outgoing calls** (seen on Android 17): the route request did not reach the
  system call service, which kept the earpiece. The SDK now routes through its own live call.

### Added
- Call direction ("Incoming call" / "Outgoing call") at the top of the call screen, with an icon coloured by call
  state; strings `cck_call_direction_incoming` and `cck_call_direction_outgoing`.
- `CallScreenOptions.avatarTextColor` and `CallScreenOptions.avatarRingColor` (rings that swell out of the avatar
  while the call is live, not muted and not on hold).
- String resources `cck_call_avatar_unknown` and `cck_call_ended_caller_hung_up`.

### Removed
- String resources `cck_call_quality`, `cck_call_quality_mos`, `cck_call_quality_waiting` and
  `cck_call_quality_window`, no longer used by the call screen. An app that overrides them can delete them.

## [1.0.0] — 2026-12-21

First public release. Voice calls only; the public API matches CallCommonKit for iOS 1.0.x, so cross-platform
bridges (Flutter, React Native) can use the same calls on both platforms.

### Added
- **`CallClient`** — one client per app process: set the user's auth token, list their extensions, register an
  extension, place, answer and end calls, mute, hold, DTMF, transfer and consult, choose the audio output
  (`audioOutput`, `availableAudioOutputs`) and upload logs for support.
- **`Call`** with state, direction, end reason and live **call quality** (MOS, jitter, packet loss, round-trip time).
- **Error codes 1–18** in `CCKError`, numbered as on iOS.
- **Incoming calls by FCM push**, either received by the SDK or forwarded from the app's own messaging service.
  On Android 8.0+ calls go through the system Telecom framework (self-managed); on Android 7.x through notifications.
- **Call notifications** in the system call style (answer and decline from the notification, full screen on the lock
  screen), an ongoing-call notification, and a **missed-call notification** with a *Call back* action
  (`CallClientConfiguration.showsMissedCallNotification`, on by default).
- **Built-in call screen** used whenever the app is not in the foreground (lock screen, background, notification
  tap), with English and Vietnamese texts. Colours and texts can be changed through `CallScreenOptions` and by
  overriding the `cck_*` string resources.
- **Device call history**: calls are written to the system call log (`includesCallsInRecents`, on by default), and
  *call back* from the history places the call through the SDK. Other apps and `tel:` links cannot make the SDK
  place a call: they only open your app with the number.
- **Pick the server with one line.** `CallClientConfiguration.environment` selects one of the two backends packaged
  in the SDK: `ServerEnvironment.PRODUCTION` (default) or `ServerEnvironment.DEVELOPMENT` (the shared test system).
  Apps never configure a URL.

  ```kotlin
  val config = CallClientConfiguration().apply {
      environment = ServerEnvironment.DEVELOPMENT   // default is PRODUCTION
  }
  ```
- Calls over TLS with mandatory encrypted media.
- `missingPermissions()` lists the runtime permissions the app still has to request.

### Requirements
- Android 7.0 (API 24) or newer; compile SDK 36; Java 17 bytecode (Android Gradle Plugin 8 or newer).
- ABIs: `arm64-v8a`, `armeabi-v7a`, `x86`, `x86_64`; native code aligned for 16 KB memory pages.

### Known limitations
- **`PRODUCTION` is not serving yet.** The production backend is still being rolled out, so backend calls on the default
  environment fail with `BACKEND_UNAVAILABLE` for now. Integrate against `ServerEnvironment.DEVELOPMENT` and switch the
  single line once the backend goes live; no SDK update is needed for that.
- Video calls are not part of 1.0.
- On Samsung One UI the system call history shows the number only, without the app name; this is a platform limit for
  third-party calling apps.
- Apps on Google Play must declare the call-log permission in the Play Console permissions declaration form.
