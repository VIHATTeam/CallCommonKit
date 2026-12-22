# Operating CallCommonKit on Android

For teams running an app that already integrates the SDK: reading logs, diagnosing problems, upgrading versions,
publishing to Google Play, and answers to common questions.

First-time integration: see [integration.md](integration.md). Method lookup: [api-reference.md](api-reference.md).
Event order: [flows.md](flows.md).

---

## 1. Logging

### 1.1 Receiving logs in your app

The SDK always writes to Logcat with the tag `CallCommonKit`. To route logs into your own logging system, set
`logHandler`:

```kotlin
val config = CallClientConfiguration().apply {
    logLevel = LogLevel.INFO
    logHandler = LogHandler { level, text ->
        // Called on the thread that wrote the line: return fast, then hand off to your own executor.
        logExecutor.execute { MyLogger.write(level, text) }
    }
}
val client = CallClient(this, config)
```

> `logHandler` runs on the thread that wrote the line (it can be a media thread), not the main thread. Never block in it
> and do not touch views.

Log events carry stable `CCK-*` codes (for example `CCK-PUSH-NO-INVITE`) that make them easy to search and to quote to
support.

### 1.2 Log levels

| Level | Value | Use when |
|---|---|---|
| `ERROR` | 1 | Errors only. Use in production if you want minimal logging |
| `WARNING` | 2 | Errors and warnings |
| `INFO` | 4 | **Default.** Enough to reconstruct a call: registration, call start and end, audio route changes |
| `DEBUG` | 5 | Most detailed. Turn it on only while hunting a bug: very verbose, affects performance |

Set the level when you create the client (`config.logLevel`). Recommended: `INFO` in production, `DEBUG` for internal
test builds.

### 1.3 Sensitive data is masked

Every log line passes through a filter before it reaches any destination (Logcat, `logHandler`, support upload). Masked:

- passwords, login tokens, server credentials;
- phone numbers (shown only partially, or not at all);
- call encryption keys.

Technical identifiers (call IDs, session IDs) are **not** masked, because they are needed for lookups. The SDK writes no
signalling traces to its logs.

### 1.4 Sending logs to support

```kotlin
client.uploadLogs()      // suspend; Java: client.uploadLogs(error -> { ... })
```

The SDK uploads recent log lines (`INFO` and above, already masked) to the support system. `setAuthToken` must have been
called first, otherwise it reports `AUTH_TOKEN_MISSING`. Put this behind a "Report a problem" button in your app.
The SDK may also upload diagnostics by itself when it detects a call push that produced no call.

---

## 2. Troubleshooting

### 2.1 Registration fails

`onRegistrationChanged` reports `FAILED` with an error:

| Error | Cause | What to do |
|---|---|---|
| `INVALID_CREDENTIALS` (2) | Missing or wrong username / password / realm | Fetch the extension details again with `fetchExtensions()` |
| `REGISTRATION_FAILED` (3) | The PBX rejected the registration | Check the extension is still active and the password still valid |
| `TIMEOUT` (4) | The PBX did not answer in time | Check the network; retry later |
| `TLS_UNTRUSTED` (18) | The PBX's certificate is not valid: expired, wrong host, or untrusted issuer | **Not fixable from the app.** Report it to whoever operates the PBX. The SDK refuses the connection to prevent eavesdropping |
| `NO_NETWORK` (9) | The device has no network | Retry when connectivity returns |

> `TLS_UNTRUSTED` is a security failure, not an app misconfiguration. The SDK deliberately does not connect. Do not retry
> in a loop.

### 2.2 Incoming calls never arrive

Check in order:

1. **Is the client created in `Application.onCreate()`?** A push that finds no client cannot show a call.
2. **Push mode.** With `FORWARDED`, your `FirebaseMessagingService` must call `handleIncomingPush` for **every**
   message, and `setFCMToken` at start and in `onNewToken`. Without a token, `onPushRegistrationChanged` reports
   `PUSH_REGISTRATION_FAILED`. With `MANAGED`, your app must not declare another messaging service.
3. **Is the device registered as a push target?** `SIPCredentials.extensionId` must have a value, the auth token must
   be set, and `onPushRegistrationChanged(true, null)` must have arrived. Get `extensionId` from `fetchExtensions()`.
4. **Firebase set up correctly?** `google-services.json` of the right project and Google Play services on the device.
   `firebaseProjectId` is only needed when your app uses several Firebase projects.
5. **Force stop.** After *Settings > Apps > Force stop*, Android delivers no FCM message until the user opens the app
   again. A swiped-away or killed process does receive them.
6. **Battery managers.** Some device makers' battery optimisers block background starts. Ask the user to allow the app to
   run unrestricted, and test on the devices you support.
7. **Message priority.** A call push must be delivered at high priority; a message FCM deprioritised only gets the
   notification path.
8. **Is the device registered right now?** With `keepRegisteredInForeground = false` (default) the device registers only
   on a push or when placing a call. That is correct and saves battery.
9. **Server.** `environment` must point to a backend that is serving: in 1.0.1 use `DEVELOPMENT`.

### 2.3 The call connects but there is no audio

| Symptom | Common cause |
|---|---|
| Neither side hears anything | The media path is blocked, usually a corporate firewall blocking UDP |
| Only one side hears | A routing problem on the PBX or carrier side |
| You are not heard | `RECORD_AUDIO` revoked, or another app holds the microphone; check `missingPermissions()` |
| Choppy audio | Poor network. Watch `onQualityChanged` to confirm |
| No audio and the call drops after a few seconds | The PBX is not receiving media: the PBX side needs to investigate |

When reporting, include: the time of the call, the extension number, and logs from around that moment.

### 2.4 Poor call quality

Watch `onQualityChanged`:

```kotlin
override fun onQualityChanged(client: CallClient, quality: CallQuality, call: Call) {
    when (quality.level) {
        CallQuality.Level.GOOD -> hideWarning()
        CallQuality.Level.MEDIUM -> showWarning("Unstable network")
        CallQuality.Level.BAD -> showWarning("Very weak network")
    }
}
```

Show the user a warning at `MEDIUM` or worse. The built-in call screen already has a quality panel
(`CallScreenOptions.showsQuality`).

### 2.5 The call breaks when the network changes

When the device moves between Wi-Fi and cellular, `onCallChanged` reports `connection == RECONNECTING`. The SDK recovers on
its own; your app only needs to show a "Reconnecting..." state. If recovery fails, the call ends through `onCallEnded`.

### 2.6 `PERMISSION_DENIED` on `startCall` or `answer`

The SDK never shows a permission dialog. Request `RECORD_AUDIO` yourself (use `client.missingPermissions()` for the full
list) before the first call. Hybrid apps (Flutter, React Native) request it with their own permission plugin.

### 2.7 No call screen on the lock screen

On Android 14+ the full-screen call UI needs the user to allow full-screen notifications for your app (*Settings > Apps >
your app > Notifications > Full-screen notifications*). Without it the SDK falls back to a heads-up notification. Also check
that call notifications are not disabled for the app (`POST_NOTIFICATIONS` on Android 13+) and that the user did not turn
off the SDK's notification channels.

---

## 3. Upgrading

### 3.1 Version numbering

The SDK follows SemVer `X.Y.Z`:

| Change | Meaning |
|---|---|
| `Z` (1.0.0 -> 1.0.1) | Bug fixes. Safe to adopt immediately, no code changes |
| `Y` (1.0.0 -> 1.1.0) | New features, backward compatible. Existing code keeps working |
| `X` (1.0.0 -> 2.0.0) | Breaking changes. Read the CHANGELOG before upgrading |

### 3.2 How to upgrade

Change the version in your dependency and sync:

```kotlin
implementation("one.omicx:callcommonkit:1.0.1")
```

After upgrading, read the [CHANGELOG](../CHANGELOG.md) and test one outgoing and one incoming call (with the app in the
background). The public API is the package `vn.vihat.callcommonkit`; everything else in the AAR is private and may change
in any release.

### 3.3 Verifying the build you are using

Each artifact on Maven Central has a GPG signature. To check a downloaded AAR:

```bash
gpg --keyserver keyserver.ubuntu.com --recv-keys <published with the release>
gpg --verify callcommonkit-1.0.1.aar.asc callcommonkit-1.0.1.aar
```

The output must say `Good signature` with the key fingerprint `<published with the release>`. If it does not, **do not
use that file**: download it again from Maven Central.

---

## 4. Submitting to Google Play

Points Google Play and reviewers commonly raise for apps with calling features:

| Item | What to prepare |
|---|---|
| Foreground service types | The SDK's call service declares the types `phoneCall` and `microphone` (and `camera` in its manifest entry, used only if your app adds video). In Play Console > *App content* > *Foreground service permissions*, declare `phoneCall` (VoIP calls) and `microphone` (talking in a call), and give a short video or description of the user-visible call and its ongoing notification |
| Full-screen intent (Android 14+) | The SDK uses a full-screen notification to show an incoming call on the lock screen. On Android 14+ Google Play limits `USE_FULL_SCREEN_INTENT` to calling and alarm apps: in Play Console > *App content* > *Full screen intent*, declare "incoming calls" as the core use. Users can also revoke it in system settings; the SDK then falls back to a heads-up notification |
| Call log permission | `WRITE_CALL_LOG` is in Google Play's restricted *Call log* group. It is only used when `includesCallsInRecents` is on (default). If you keep it, file the **Permissions Declaration Form** (core functionality: VoIP calls recorded in the device call history). If you do not need it, set `includesCallsInRecents = false` **and** remove it from your merged manifest: `<uses-permission android:name="android.permission.WRITE_CALL_LOG" tools:node="remove" />` |
| Microphone permission | `RECORD_AUDIO` is runtime: show a rationale in your own words, not a generic sentence |
| Notifications | `POST_NOTIFICATIONS` (Android 13+) is runtime: ask when the user signs in to calls, with a reason |
| Camera permission | Only if your app adds video calls: declare `CAMERA` and `FOREGROUND_SERVICE_CAMERA` yourself |
| Bluetooth | `BLUETOOTH_CONNECT` (Android 12+) is runtime, requested only to route a call to a Bluetooth headset |
| Phone state | `READ_PHONE_STATE` is used only on Android 7.x to detect a cellular call; the SDK works without it |
| Data safety form | The SDK sends call quality figures, diagnostic logs on request, the device identifier and the FCM token to the VIHAT backend. Declare them as "Device or other IDs" and "App info and performance" in the Data safety form, as they apply to your app |
| Third-party software | Keep [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) in your internal records |

Review your **merged manifest** (Android Studio > *AndroidManifest.xml* > *Merged Manifest*) before submitting: it lists
every permission and service the SDK contributes.

---

## 5. Frequently asked questions

**Can I create more than one `CallClient`?**
No. One per process. Creating a second one while the first is open throws `ENGINE_IN_USE` (1). Create it once in
`Application.onCreate()` and keep it for the lifetime of the process. An unreachable client is not reclaimed by the garbage
collector: call `close()` first if you really must replace it.

**Does my app work with multiple processes?**
The client supports the main process only. Creating it in another process of your app throws `INVALID_STATE` (11):
guard with your own main-process check. Forwarded pushes (`handleIncomingPush`) must run in the main process too.

**Do I have to build my own call screen?**
No. The SDK ships one (swipe to answer or reject, mute, keypad, speaker, hold, end, quality panel) with configurable colours
and English and Vietnamese texts, and it is always the screen used from the lock screen, background and notifications. You can
show your own while the app is visible by declaring a call activity (see [flows.md](flows.md#your-own-call-activity-optional)).

**Can the app receive calls while backgrounded or closed?**
Yes, through FCM push. The SDK shows the call to the system at once, then connects. A force-stopped app receives nothing
until the user opens it again.

**Why does the SDK not stay registered all the time by default?**
Battery and data. The push flow is the recommended approach on mobile. If your app is always open (an agent workstation,
say), turn on `keepRegisteredInForeground`.

**What happens on Android 7.x?**
Android 7.0 and 7.1 (API 24-25) have no self-managed Telecom framework. Calls use a notification with Answer and Decline and
a full-screen call activity; events, order and error codes are the same as on newer versions.

**Why does the SDK not ask for permissions?**
It only has an application `Context`, not an `Activity`, so it cannot show dialogs. It reports `PERMISSION_DENIED` and
`missingPermissions()` tells you what to request.

**Is call audio encrypted?**
Signalling travels over an encrypted TLS channel and the SDK verifies the server certificate. Media encryption is
mandatory in 1.0.0 (see the CHANGELOG). Ask whoever operates your PBX about its configuration.

**Does it run in the emulator?**
It runs, but emulators have no real telephony or reliable push, so test real calls on physical devices, on the Android
versions you support (including 14 and later) and on the device makers' battery managers you care about.

**How much does the SDK add to my app?**
The AAR carries native libraries for four ABIs. Play delivers only the ABI of each device (App Bundle), so the increase on
a user's phone is much smaller than the AAR itself.

**Is the production backend available?**
Not yet in 1.0.1. Integrate with `ServerEnvironment.DEVELOPMENT` and switch to `PRODUCTION` when it is announced: it is a
one-line change.

---

## 6. Getting support

Send VIHAT technical support:

1. The SDK version, the Android version and the device model.
2. When the problem happened (as precisely as possible, with time zone).
3. The extension number in use.
4. Logs from around that moment: ideally call `uploadLogs()` right after the failure and tell us the time.
5. What you observed and what you expected, and whether the app was in the foreground, background or closed.
