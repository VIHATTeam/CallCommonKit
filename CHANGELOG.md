# Changelog

## 1.0.1 — 2026-12-04

### Added
- `PushEnvironment.automatic`: the SDK reads `aps-environment` from the app's embedded provisioning profile and picks
  the matching APNs gateway. A build signed for development gets the sandbox gateway; an App Store build, which embeds
  no profile, gets production. Recommended over setting `.production` / `.sandbox` by hand — a token sent to the wrong
  gateway is accepted and then never delivered, with nothing in the logs to show for it.

### Notes
- `pushEnvironment` still defaults to `.production`, so existing apps are unaffected. Set `.automatic` to opt in.
- Version 1.0.0 is unchanged. If SwiftPM refuses to resolve it with *"does not match previously recorded value"*,
  move to 1.0.1; see [ios/docs/operations.md](ios/docs/operations.md).

## 1.0.0 — 2026-12-03

A completely new API: `CallClient` (Swift, usable from Objective-C). Guide: [ios/docs/integration.md](ios/docs/integration.md).

### Added
- `CallClient`: one client per process; `setAuthToken`, `register` / `unregister`, `registrationState`.
- Calls: `startCall`, `answer`, `end`, `setMuted`, `setOnHold`, `sendDTMF`, `transfer`, attended transfer
  (`startConsult` / `completeConsult` / `cancelConsult`), `audioOutput` / `availableAudioOutputs`. Every command has
  both an `async` and a completion-handler form.
- `Call`: an immutable snapshot of a call (state, direction, mute / hold, `endReason`, `connectedAt`).
- Delegate callbacks on the main queue: `registrationChanged`, `incomingCall`, `callChanged`, `callEnded`,
  `consultChanged`, `audioOutputChanged`; a call's events always arrive in order.
- Push: `.managed` (the SDK owns PushKit and CallKit, the default) or `.forwarded` (`handleIncomingPush`,
  `setVoIPPushToken`).
- `keepRegisteredInForeground`: receive calls directly while the app is open, fall back to the push flow in the
  background.
- `CCKError` with stable codes 1–18 (18 `tlsUntrusted`: the PBX's TLS certificate is not valid); `logHandler` for
  receiving log lines.
- `fetchExtensions()`: the user's extensions, each with the `credentials` needed for `register`.
- `uploadLogs()`: send recent logs (already masked) to support.

### Changes from SDK 1.x
- The entire 1.x API (static client, live call objects, state-change notifications, …) is no longer public; apps no
  longer need to create their own CallKit provider or `PKPushRegistry`.
- Sign-in uses the app's Bearer token; the extension's SIP password is never sent to the backend in a header.

### Security
- SIP signaling over TLS, with the PBX certificate verified (trust chain, validity period, host name); an invalid
  certificate means no connection and a `tlsUntrusted` error.
- Call encryption keys come from the system's secure random generator.
- SIP passwords are stored in the Keychain (on this device only); logs never contain passwords, tokens or full
  phone numbers.
- Ships with `PrivacyInfo.xcprivacy` and `THIRD_PARTY_NOTICES.md`.
