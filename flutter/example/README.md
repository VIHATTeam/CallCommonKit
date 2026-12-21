# CallCommonKit example

A small Material 3 app that exercises the whole `call_common_kit` public API. It uses only
`package:call_common_kit/call_common_kit.dart`, plain Flutter widgets and one `ChangeNotifier`.

The sign-in code in `lib/auth/` is a **debug-only sample, not part of the SDK**. A real app brings its own authentication
and passes the resulting token to `CallClient.setAuthToken`.

**The SDK needs no configuration file.** It calls no API from Dart; the native SDK talks to the backend itself.
`.env.json` exists only so this example can sign in and obtain a token. Your app does not need it.

## Run

1. Copy `.env.example.json` to `.env.json` (gitignored) and fill in your test endpoints and account.
2. Run on an iOS device or simulator, or an Android device (API 24+):

```bash
cd example
fvm flutter run --dart-define-from-file=.env.json
```

| Key | Meaning |
|---|---|
| `AUTH_BASE_URL` | Sign-in service base URL |
| `USERNAME`, `PASSWORD` | Test account |
| `TENANT_ID` | Optional workspace id; if empty and the account has several workspaces, the app asks |

**Never ship a build made with `--dart-define-from-file=.env.json`:** the defines are compiled into the binary as plain
strings. The sample sign-in refuses to run in release builds and only accepts `https` URLs.

Without these keys the sign-in screen shows `Missing <KEY> in .env.json` and stays disabled.

## Screens

- **Sign in**: sign in with the configured account (TOTP code and workspace choice when required), then
  `setAuthToken`, `fetchExtensions`, pick an extension, `register`.
- **Dial**: registration state (`On demand` is normal, not an error), network, push status, dial pad, "Send logs"
  (`uploadLogs`) and "Sign out" (`unregister` + `setAuthToken(null)`).
- **Call**: state, mute, hold, DTMF, audio output picker, blind transfer, consult (start, complete, cancel), end.
  `weak` and `reconnecting` connections are shown as information. Incoming calls show Answer / Decline; the system call
  screen is handled by the SDK.
- If the backend rejects the token (`onAuthTokenExpired`), the app signs in again and sets the new token.

## iOS setup in this app

- `AppDelegate.swift` calls `CallCommonKitPlugin.setUp()` in `didFinishLaunching`.
- `Info.plist`: `NSMicrophoneUsageDescription`, Background Modes `voip` and `audio`.
- `Runner.entitlements`: Push Notifications (`aps-environment`). `aps-environment=development` is for development only; use production signing for any distributed build. Set your own team and bundle id before running on a device.

## Android setup in this app

- `MainApplication.kt` calls `CallCommonKitPlugin.setUp(this)` in `onCreate()`, with the development backend and
  `PushMode.FORWARDED` (this sample has no Firebase project, so push registration reports `pushRegistrationFailed`;
  outgoing calls and "Keep registered in foreground" work).
- `MainActivity.kt` asks for the microphone, notification and Bluetooth permissions at start (sample code: the SDK
  never prompts).
- `AndroidManifest.xml`: the `ACTION_INCOMING_CALL` intent filter on `MainActivity`, so call notifications open the
  Flutter call screen while the app runs.

## Needs a real device and a test account

Not verifiable in the simulator or by building: audio, incoming calls via push (including with the app killed),
CallKit system UI, Bluetooth routing, `onDemand` registration behaviour, `uploadLogs`, and the whole sign-in flow.
