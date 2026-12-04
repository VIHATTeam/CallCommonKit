# Operating CallCommonKit on iOS

For teams running an app that already integrates the SDK: reading logs, diagnosing problems, upgrading versions,
and answers to common questions.

First-time integration: see [integration.md](integration.md). Method lookup: [api-reference.md](api-reference.md).
Event order: [flows.md](flows.md).

---

## 1. Logging

### 1.1 Receiving logs in your app

The SDK always writes to the system's *unified log* (viewable in Console.app). To route logs into your own logging
system, set `logHandler`:

```swift
let config = CallClientConfiguration()
config.logLevel = .info
config.logHandler = { level, text in
    // Called on the logging thread: return fast, then hand off to your own queue.
    myLogQueue.async { MyLogger.write(level: level, message: text) }
}
let client = try CallClient(configuration: config)
```

> `logHandler` runs on the logging thread, not the main queue. Do not call UIKit and do not do heavy work inside it.

### 1.2 Log levels

| Level | Value | Use when |
|---|---|---|
| `.error` | 1 | Errors only. Use in production if you want minimal logging |
| `.warning` | 2 | Errors and warnings |
| `.info` | 4 | **Default.** Enough to reconstruct a call: registration, call start and end, audio route changes |
| `.debug` | 5 | Most detailed. Turn on only while hunting a bug — very verbose, affects performance |

Set the level when you create the client (`config.logLevel`). Recommended: `.info` in production, `.debug` for
internal test builds.

### 1.3 Sensitive data is masked

Every log line passes through a filter before it reaches any destination (console, `logHandler`, file, support
upload). Masked:

- passwords, login tokens, server credentials;
- phone numbers (for example `0901234567` becomes `090****567`);
- call encryption keys.

Technical identifiers (call IDs, session IDs) are **not** masked, because they are needed for lookups.

### 1.4 Sending logs to support

```swift
try await client.uploadLogs()
```

The SDK uploads recent log lines (`.info` and above, already masked) to the support system, retained for 7 days.
`setAuthToken` must have been called first. Put this behind a "Report a problem" button in your app.

---

## 2. Troubleshooting

### 2.1 Registration fails

`registrationChanged` reports `.failed` with an error:

| Error | Cause | What to do |
|---|---|---|
| `invalidCredentials` (2) | Missing or wrong username / password / realm | Fetch the extension details again with `fetchExtensions()` |
| `registrationFailed` (3) | The PBX rejected the registration | Check that the extension is still active and the password still valid |
| `timeout` (4) | The PBX did not answer in time | Check the network; retry later |
| `tlsUntrusted` (18) | The PBX's certificate is not valid: expired, wrong host, or untrusted issuer | **Not fixable from the app.** Report it to whoever operates the PBX. The SDK refuses the connection to prevent eavesdropping |
| `noNetwork` (9) | The device has no network | Retry when connectivity returns |

> `tlsUntrusted` is a security failure, not an app misconfiguration. The SDK deliberately does not connect.

### 2.2 Incoming calls never arrive

Check in order:

1. **App capabilities** — are *Push Notifications* and *Background Modes → Voice over IP* enabled?
2. **Push certificate** — `config.pushEnvironment` must match the certificate in use. A mismatch is by far the most
   common cause, and it is silent: the token is accepted and the push is simply never delivered. Since 1.0.1, set
   `.automatic` and the SDK reads the signing profile itself. Setting it by hand means `.sandbox` for builds run from
   Xcode and `.production` for TestFlight and App Store builds.
3. **Is the device registered?** — `SIPCredentials.extensionId` must have a value, or the PBX does not know which
   device to push to. Get it from `fetchExtensions()`.
4. **Push mode** — with `.forwarded`, your app must forward *every* VoIP push into `handleIncomingPush`. Miss one and
   iOS will stop delivering pushes to the app.
5. **Is the device registered right now?** — with `keepRegisteredInForeground = false` (the default), the device
   registers only on a push or when placing a call. That is correct behavior and saves battery.

### 2.3 The call connects but there is no audio

| Symptom | Common cause |
|---|---|
| Neither side hears anything | The media path is blocked. Usually a corporate firewall blocking UDP |
| Only one side hears | A routing problem on the PBX or carrier side |
| Choppy audio | Poor network. Watch `qualityChanged` to confirm |
| No audio and the call drops after a few seconds | The PBX is not receiving media. The PBX side needs to investigate |

When reporting, include: the time of the call, the extension number, and logs from around that moment.

### 2.4 Poor call quality

Watch `qualityChanged`:

```swift
func callClient(_ client: CallClient, qualityChanged quality: CallQuality, call: Call) {
    switch quality.level {
    case .good:   hideWarning()
    case .medium: showWarning("Unstable network")
    case .bad:    showWarning("Very weak network")
    @unknown default: break
    }
}
```

Show the user a warning at `.medium` or below, the way widely used calling apps do.

### 2.5 The call breaks when the network changes

When the device moves between Wi‑Fi and cellular, `callChanged` reports `connection == .reconnecting`. The SDK
recovers on its own. Your app only needs to show a "Reconnecting…" state. If recovery fails, the call ends through
`callEnded`.

---

## 3. Upgrading

### 3.1 Version numbering

The SDK follows SemVer `X.Y.Z`:

| Change | Meaning |
|---|---|
| `Z` (1.0.0 → 1.0.1) | Bug fixes. Safe to adopt immediately, no code changes |
| `Y` (1.0.0 → 1.1.0) | New features, backward compatible. Existing code keeps working |
| `X` (1.0.0 → 2.0.0) | Breaking changes. Read the CHANGELOG before upgrading |

### 3.2 How to upgrade

**Swift Package Manager:** Xcode → *File › Packages › Update to Latest Package Versions*, or change the version in
your dependency and update.

**Manual:** replace the `CallCommonKit.xcframework` directory with the new one.

After upgrading, read the [CHANGELOG](../../CHANGELOG.md) and test one outgoing and one incoming call.

**If SwiftPM refuses to resolve 1.0.0** with *"Revision … does not match previously recorded value"*: the 1.0.0 tag was
republished shortly after release on 2026-12-03, and SwiftPM pins the commit a tag resolved to the first time it saw
it. Move to **1.0.1** — a fresh version resolves cleanly and needs nothing else. If you must stay on 1.0.0, delete the
recorded fingerprint and resolve again:

```bash
rm -f ~/Library/org.swift.swiftpm/security/fingerprints/callcommonkit-*.json
```

No release after 1.0.0 moves a published tag; the publishing script now refuses to.

### 3.3 Verifying the build you are using

```bash
codesign -dv --verbose=2 CallCommonKit.xcframework
```

The output must include:

```
Authority=Apple Distribution: Thai Ha Dinh (ZD8A96Y6GA)
TeamIdentifier=ZD8A96Y6GA
```

If there is no `Authority` line, or the name differs, **do not use that build** — download it again from the
official repository.

---

## 4. Submitting to the App Store

Points Apple commonly raises for apps with calling features:

| Item | What to prepare |
|---|---|
| Microphone permission | `NSMicrophoneUsageDescription` must explain the reason in plain user-facing language, not a generic sentence |
| Camera permission | `NSCameraUsageDescription`, if you support video calls |
| Background Modes | Declare only *Voice over IP* and *Audio*, because the app genuinely uses them. Over-declaring invites rejection |
| Push certificate | App Store builds must use `pushEnvironment = .production` |
| Privacy | The SDK ships its own *privacy manifest*. In App Store Connect, declare that the app collects "Device ID" and "Performance Data" for call quality |
| Third-party software | Keep [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) in your internal records |

---

## 5. Frequently asked questions

**Can I create more than one `CallClient`?**
No. One per process. Creating a second one throws `engineInUse` (1). Create it once at app launch and keep it for the
lifetime of the app.

**Do I have to build my own system call UI?**
No, not in the default `.managed` mode. The SDK handles the entire system call interface and push handling. Use
`.forwarded` only when your app already has push handling you cannot give up.

**Can the app receive calls while backgrounded?**
Yes, through VoIP push. This is how iOS requires it to work: the system wakes the app when a call arrives.

**Why doesn't the SDK stay registered all the time by default?**
Battery. iOS cuts network access for suspended background apps, so a permanent registration is both expensive and
unreliable. The push flow is the correct approach on iOS. If your app is always open (an agent workstation, say),
you can turn on `keepRegisteredInForeground`.

**Does it run in the simulator?**
It builds and runs, but the simulator has no real microphone and receives no pushes, so you cannot test real calls.
Always test on a physical device.

**Is call audio encrypted?**
Signaling (registration, dialing) always travels over an encrypted TLS channel, and the SDK verifies the server
certificate. Audio is encrypted when the PBX supports it; if it does not, the SDK still connects so that calls work.
Ask whoever operates your PBX about enabling media encryption.

**How much does the SDK add to my app's size?**
The increase on the App Store is much smaller than the download size here, because the App Store compresses the app
and ships only the slice each device needs.

---

## 6. Getting support

Send VIHAT technical support:

1. The SDK version and the iOS version.
2. When the problem happened (as precisely as possible, with time zone).
3. The extension number in use.
4. Logs from around that moment — ideally call `uploadLogs()` right after the failure and tell us the time.
5. What you observed and what you expected.
