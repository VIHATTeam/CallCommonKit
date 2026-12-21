# CallCommonKit for Android

**Version 1.0.0** · Android 7.0 (API 24)+ · Kotlin / Java · AAR on Maven Central

> **Known limitation in 1.0.0:** the PRODUCTION backend is not serving yet. Integrate with
> `ServerEnvironment.DEVELOPMENT` for now (see [docs/integration.md](docs/integration.md)); switching to production
> later is a one-line change.

## Documentation

| Document | Contents |
|---|---|
| [docs/integration.md](docs/integration.md) | Integration from scratch: install, configure, sign in, place and receive calls |
| [docs/api-reference.md](docs/api-reference.md) | Every class, method, property, enum and error code in detail |
| [docs/flows.md](docs/flows.md) | Event flows: launch, registration, outgoing and incoming calls, call end, missed calls and call back |
| [docs/operations.md](docs/operations.md) | Operations: logging, troubleshooting, upgrades, Google Play submission, FAQ |
| [CHANGELOG.md](CHANGELOG.md) | Release notes |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | Third-party software |

## Installation

The SDK is published to Maven Central as `one.omicx:callcommonkit`.

Kotlin DSL:

```kotlin
// settings.gradle.kts
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}

// app/build.gradle.kts
dependencies {
    implementation("one.omicx:callcommonkit:1.0.0")
}
```

Groovy:

```groovy
// settings.gradle
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}

// app/build.gradle
dependencies {
    implementation 'one.omicx:callcommonkit:1.0.0'
}
```

The AAR contains native libraries for `arm64-v8a`, `armeabi-v7a`, `x86` and `x86_64`. Your app needs no extra
libraries, no linker flags and no ProGuard/R8 rules: the AAR ships its own consumer rules.

## Required app setup

1. **Firebase Cloud Messaging.** Incoming calls reach a closed app through an FCM data message. Add Firebase to your
   app (`google-services.json` and the `com.google.gms.google-services` Gradle plugin) and add the
   `firebase-messaging` dependency. The SDK does not bring Firebase with it: you choose its version.
2. **Runtime permissions.** The SDK never shows a permission dialog; it reports `PERMISSION_DENIED` instead.
   Ask the user yourself, using the list the SDK gives you:

   ```kotlin
   val missing: List<String> = client.missingPermissions()          // add `true` for video calls
   if (missing.isNotEmpty()) permissionLauncher.launch(missing.toTypedArray())
   ```

   The list can contain `RECORD_AUDIO`, `POST_NOTIFICATIONS` (Android 13+), `BLUETOOTH_CONNECT` (Android 12+),
   `READ_PHONE_STATE` (Android 7.x only) and `WRITE_CALL_LOG` (while `includesCallsInRecents` is on).
   `RECORD_AUDIO` is required for every call.
3. **Google Play Console declarations.** An app that ships this SDK declares foreground service types
   (`phoneCall`, `microphone`), full-screen intent use and, if it keeps call-history writing, the call-log
   permission. See [docs/operations.md](docs/operations.md#4-submitting-to-google-play).

4. **Notification icon (recommended).** Call notifications (incoming, ongoing, missed) use a small icon that you
   provide by file name, with no code: add a drawable named **`ic_notification`** to your app — a white glyph on a
   transparent background, as Android requires for notification icons (a vector `res/drawable/ic_notification.xml`,
   or PNGs of 24/36/48/72/96 px in `drawable-mdpi` … `drawable-xxxhdpi`). Flutter and React Native apps put it in
   `android/app/src/main/res/`. Without it the SDK uses your Firebase default notification icon
   (`com.google.firebase.messaging.default_notification_icon`), then a neutral SDK icon. Your launcher icon is never
   used there, because Android would draw it as a white square.
5. **App icon and name in the system call history.** Nothing to do: the SDK registers your app's launcher icon and
   label with the system, so the call history and call details show your app. The accent colour follows
   `callScreen.avatarColor`.

## Five-minute start

```kotlin
import vn.vihat.callcommonkit.*

class MyApp : Application() {
    lateinit var client: CallClient

    override fun onCreate() {
        super.onCreate()
        // 1. Create the client once, here (main process only)
        val config = CallClientConfiguration().apply {
            pushMode = PushMode.FORWARDED                    // your FirebaseMessagingService forwards pushes
            environment = ServerEnvironment.DEVELOPMENT      // PRODUCTION is not serving yet
        }
        client = CallClient(this, config)
        client.listener = object : CallClientListener {
            override fun onIncomingCall(client: CallClient, call: Call) { /* show your UI */ }
        }
    }
}

// 2. Hand over your app's login token
client.setAuthToken(appToken)

// 2b. In your FirebaseMessagingService: client.handleIncomingPush(...) and client.setFCMToken(...)
//     (see docs/integration.md, section 5)

// 3. Register an extension (inside a coroutine)
val extensions = client.fetchExtensions()
client.register(extensions.first().credentials)

// 4. Place a call (after RECORD_AUDIO is granted)
val call = client.startCall("0901234567")
```

Step by step: [docs/integration.md](docs/integration.md).

## Verifying a release

Every artifact on Maven Central is signed with GPG: the AAR, the POM and the sources jar each have a matching `.asc`
file next to them. To check an AAR you downloaded:

```bash
gpg --keyserver keyserver.ubuntu.com --recv-keys EAD5BDF7131E625A0474699FB6D94D38308E4DE9
gpg --verify callcommonkit-1.0.0.aar.asc callcommonkit-1.0.0.aar
```

The output must say `Good signature` and show the key fingerprint `EAD5BDF7131E625A0474699FB6D94D38308E4DE9`. If it does not,
**do not use that file**: download it again from Maven Central.
