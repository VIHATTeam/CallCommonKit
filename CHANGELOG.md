# Changelog

## 1.0.8 — 2026-12-23

### Fixed
- **The SDK could not be built with Xcode 26 or any older version (regression in 1.0.2).** Building an app against
  1.0.2–1.0.7 on Xcode 26.3 failed with hundreds of `Expected '{' in enum` errors. The framework's Swift module
  interface spelled qualified type names in a form (`Swift::Int`) that no compiler before Swift 6.3 understands, so
  the moment a project rebuilt the module from that interface it hit a syntax error. Two compiler flags recorded in
  the same interface were rejected by older compilers as well. 1.0.8 fixes all three and now builds on **Xcode 14
  and later**. Anyone who pinned an old release to stay on an older Xcode can move to 1.0.8. Every release is now
  checked for this before it ships.

### Added
- **`Call.hangupCode` and `Call.hangupReason`:** when the telephony server explains why it ended a call, the
  explanation now reaches the app. Several endings share one SIP code — a call the user declined and a call the
  server refused both end with 603 — so `sipCode` alone could not tell them apart. Both properties are `nil`
  unless the server sent an explanation, which is the normal case; treat `nil` as "no extra information", never
  as an error. The values are defined by your server, not by the SDK, so handle an unfamiliar code as an opaque
  string. `hangupReason` is diagnostic text that may contain a phone number: it is meant for support tooling, not
  for showing to the person on the call. Not every ending carries an explanation — when the caller hangs up before
  the call is answered there is nothing to read, and both stay `nil`.

### Changed
- **An incoming call that could not be delivered because the server rejected the device's registration now ends
  as `.failed` instead of `.missed`.** The user missed nothing there: the device was not allowed to receive the
  call, so counting it as a missed call put account and credential problems into missed-call statistics. This
  applies only when the server actually answered and rejected the registration (401, 403, 404, 407). Everything
  else still ends the call as `.missed` — a slow or lost network, a server that did not answer at all, or a
  server-side error — because in all of those the call would have arrived had the conditions been better.

## 1.0.7 — 2026-12-22

### Fixed
- **A push call that never connected could stop the device receiving calls altogether (regression in 1.0.6).**
  When an incoming push was not followed by a call setup — the caller hung up first, or the network was still
  coming back — the SDK ended the call internally but, since 1.0.6, failed to remove it. The call stayed on the
  books as ringing, so every later push was auto-rejected as "another call is already ringing": the phone rang
  briefly, if at all, and real calls were lost until the app was restarted. The app also received no `callEnded`
  for the original call. **Anyone on 1.0.6 should upgrade.** 1.0.5 and earlier are not affected.
- **From the second incoming call of a session, an arriving call could be cut off after about two seconds.**
  The SDK waits a few seconds after registering for the call setup to arrive before deciding a push was empty,
  but that window was measured once per app launch instead of once per call. The first call of a session got the
  full wait; every later one was judged against the first call's clock and was almost always already "late", so a
  genuine call whose setup took a moment was ended while the caller was still waiting. Each call now gets its own
  full window.
- **Registering again while already registered always failed with a timeout after 20 seconds**, even though the
  server accepted the registration. Apps that let the user switch extension, or re-register when a push token
  arrives, hit this on every switch. The registration now completes as soon as its own answer arrives.
- **Registering with a wrong password, or for a different extension, could be reported as a success.** While an
  account was already registered, a new registration was answered immediately from the old state instead of from
  the answer to the request just sent. Switching to credentials the server rejects now reports the failure.
- **Registering with new credentials kept using the old ones unless the app unregistered first.** The SDK reuses
  one account per SIP user and only read the password, realm and proxy when that account was first created. Calling
  `register` again after a password change re-sent the old password and reported the resulting success; switching
  extension left the previous one registered, so an outgoing call could still go out as the old extension. The SDK
  now drops the previous account whenever the credentials differ. Apps that already unregistered first are
  unaffected.
- **A push or an outgoing call arriving during `register` could make it report a failure** even though the
  registration then succeeded. Both now share the outcome of the same request.
- **A registration refused for any reason other than bad credentials was reported as a timeout.** Only `401` and
  `403` were passed on; a `503` from a lost connection, a `5xx` or a `404` left the caller waiting the full 20
  seconds and lost the real reason. Every answer is now reported with its SIP status.
- **Switching extension back and forth could report the wrong result.** A late answer for the extension the user
  had already switched away from could complete the current attempt. Each answer is now matched to the request it
  belongs to, and a request replaced by a newer one fails with "superseded" instead of hanging.
- **A call the SDK ended itself was reported to the app as `declined`.** When the SDK gave up on a push with no
  call setup, or the caller cancelled before the call arrived, the app was told the user had declined — a call the
  user never saw a decision on. These are now reported as `missed`, which is what they are. A call the user
  actually declines is unchanged.
- **An end request refused by the call engine, or by CallKit, is no longer silent.** Both now log the reason and
  end the call anyway, so a single failure on the end path can never leave a call ringing forever.
- **A call stuck ringing no longer blocks new calls indefinitely.** A push call that has waited far longer than
  its setup budget is dropped instead of being allowed to reject the next one.
- **Ringing leaked a background-execution assertion.** Each ringtone with vibration claimed one and never released
  it, which slowly ate the app's background budget.

### Notes
- No API changes. Upgrading from 1.0.5 or 1.0.6 needs no code change.
- Apps that distinguish end reasons will now see `missed` where 1.0.6 and earlier reported `declined` for calls the
  user never answered or rejected. This is a behaviour fix, not an API change.
- Registering now reports the outcome of the request it sends rather than the state the account was already in.
  An app that relied on an immediate success while registered will now wait for the server's answer. Placing
  outgoing calls is unaffected and no slower.
- Known limits, tracked separately: an incoming call whose setup never arrives while the app is suspended can keep
  the call screen ringing (the SDK holds no background assertion across that window), and a push that arrives
  after its own call setup is still treated as a second call.
- `.production` still points at a deployment that is not live yet; use `.development` for integration work.

## 1.0.6 — 2026-12-22

### Fixed
- **`keepRegisteredInForeground` stopped working after the first call.** The option asks the SDK to stay registered
  between calls while the app is in the foreground, but ending a call dropped the registration anyway:
  `registrationChanged` reported `none` with no error, nothing registered again until the app next came to the
  foreground, and incoming calls stopped arriving in the meantime. Apps on the default flow (register on a push or
  an outgoing call) are unaffected — their behaviour is unchanged.
- **An incoming call that ended before it connected was never reported as ended.** When a call was declined on the
  CallKit screen, cancelled by the caller, or simply never completed its setup, the app received `incomingCall` and
  then nothing: the call stayed in `activeCalls` as ringing until sign-out, and because the SDK still believed a call
  was live it kept the engine awake in the background. Every such call now reports exactly one `callEnded`.

### Notes
- No API changes. Upgrading from 1.0.5 needs no code change.
- Both fixes come from reports against 1.0.5; the second also restores the guarantee that every `incomingCall` is
  followed by exactly one `callEnded`.
- `.production` still points at a deployment that is not live yet; use `.development` for integration work.

## 1.0.5 — 2026-12-17

### Fixed
- **Only the first incoming call of a session rang.** The SDK unregisters after each call to save battery, and was
  meant to register again when the next push arrives — but the REGISTER was never sent. From the second incoming
  call on, the PBX had no binding to route the INVITE to: CallKit showed the call, no INVITE arrived, and answering
  failed. Outgoing calls were unaffected, which is why this looked like a PBX problem. Each incoming push now
  registers and waits for the `200 OK` before reporting the device ready.
- **A call arriving after a quiet period took about 3 seconds to ring.** Restarting the media engine waited a fixed
  3 s for its network resources to be released, however long that actually took. The SDK now waits for the release
  itself — measured at 110–130 ms on device — and keeps the 3 s only as a safety limit. Calls that follow a pause
  long enough to tear the engine down now ring as fast as back-to-back calls: measured 0.05–0.37 s from push to
  INVITE, against roughly 3.4 s before.
- **A UI freeze while a call was being cleaned up.** Ending a call that never played a ringback tone built one just
  to stop it, which ran engine work on the main thread.

### Notes
- No API changes. Upgrading from 1.0.4 needs no code change.
- `.production` still points at a deployment that is not live yet; use `.development` for integration work.

## 1.0.4 — 2026-12-16

### Added
- **Pick the server with one line.** `CallClientConfiguration.environment` selects between the two backends the SDK
  ships with: `.production` (default, the live system) and `.development` (the test system, for integration work).
  Both endpoints are baked into every build, so a single xcframework serves both and moving an app from testing to
  production is a one-line change rather than a different dependency. Apps never configure a URL.

  ```swift
  let config = CallClientConfiguration()
  config.environment = .development   // default is .production
  let client = try CallClient(configuration: config)
  ```

### Fixed
- **A missing server endpoint was reported as a missing auth token.** Calls that need the backend
  (`fetchExtensions`, push registration, log upload) failed with `.authTokenMissing`, which sent integrators to
  inspect their login flow while the SDK simply had no endpoint to call. They now fail with `.backendUnavailable`
  and log `CCK-BACKEND-NO-BASE-URL`.
- The per-realm PBX host lookup (`/pbx-endpoints`) read the packaged URL directly instead of the one in use, so it
  could talk to a different deployment than the rest of the SDK. It now follows `environment` like every other call.

### Known limitations
- **`.production` is not serving yet.** The production backend is still being rolled out: every `voip-svc` path on
  the production host currently answers 404. Integrate against `.development` for now and switch the single line
  once the backend goes live — no SDK update is needed for that.
- Incoming calls over VoIP push are still not delivered by the PBX (unchanged from 1.0.3); outgoing calls, audio,
  and post-call quality metrics work. Video is not released.

## 1.0.3 — 2026-12-15

### Fixed
- **Swift Package Manager could not resolve 1.0.2.** Its `Package.swift` declared `platforms: [.iOS(.v15)]` under
  `swift-tools-version:5.3`, but `.v15` only exists from PackageDescription 5.5 — every app resolving the package got
  `error: 'v15' is unavailable` and `Invalid manifest`. The manifest now declares `swift-tools-version:5.5`. CocoaPods
  was unaffected. **Anyone on 1.0.2 should move to 1.0.3**; 1.0.2 cannot be installed through SwiftPM.

### Documentation
- Requirements now state **Xcode 27 or later**. The shipped Swift module interface is written by the Swift 6.4
  compiler, which uses the module-selector form for qualified names (`Swift::Int`); Xcode 26 and earlier cannot parse
  it when they rebuild the module from the interface. Apps that must stay on Xcode 26, or support iOS 13/14, should
  pin 1.0.1.

### Notes
- No functional change from 1.0.2: same framework behaviour, same API. Only the package manifest and the documentation
  differ.
- The release scripts now compile the generated manifest (`swift package dump-package`) before writing the artifacts
  and again before tagging the public repo, so a manifest that an integrator cannot resolve stops the release.

## 1.0.2 — 2026-12-15

### Fixed
- **Incoming calls kept their registration.** When the Contact was rewritten to the public address, the SDK used to put
  the new Contact and the old one (`expires=0`) in a single REGISTER; a PBX registrar drops both, leaving the extension
  with no binding for this phone. The old Contact is now unregistered in its own REGISTER before the new one is
  registered, in every flow.
- **`logLevel` now applies to the SDK's own log lines.** It only ever set the engine's verbosity, so debug lines —
  including SIP traces — were written in release builds whatever the integrator asked for. Lines below the level are
  dropped before being formatted.
- **DNS prewarm works on IPv6-only networks.** The lookup asked for IPv4 addresses only, so on an IPv6-only network it
  always failed and warned once per host. It now accepts either family and lets DNS64 return the synthesised address.
- A call ended by the spam check now gets its grace period measured from the moment the account registers, not from the
  push. A phone that registered quickly used to be cut off sooner than a slow one.

### Changed
- **Xcode 27 is now required.** The shipped Swift module interface is written by the Swift 6.4 compiler, which uses the
  module-selector form for qualified names (`Swift::Int`). Xcode 26 and earlier cannot parse it and fail when they
  rebuild the module from the interface. Apps that must stay on Xcode 26 should pin 1.0.1.
- **Minimum iOS is now 15.0** (was 13.0). Xcode 27, which this release is built with, no longer supports a deployment
  target below 15.0. Apps that still target iOS 13 or 14 must stay on 1.0.1.
- The SIP port is taken from the PBX's SRV records (`_sips._tcp` / `_sip._tls` of the proxy host) instead of a fixed
  value, so a PBX that moves its port keeps working without an SDK release. Set `CCK_SIP_PORT` only for a PBX that
  publishes no SRV records.
- The push payload's callee field is read from `toExtension`, falling back to the older `toUser`.

### Known limitations
- **Incoming calls do not complete.** The push arrives and CallKit rings, but the PBX sends no INVITE, so the call ends
  after the grace period. Under investigation with the PBX team; outgoing calls are unaffected.
- Video is not covered by this release.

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
