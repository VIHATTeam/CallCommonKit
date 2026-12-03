# CallCommonKit for iOS

**Version 1.0.0** · iOS 13.0+ · Swift 5 / Objective-C · Dynamic framework (xcframework)

## Documentation

| Document | Contents |
|---|---|
| [docs/integration.md](docs/integration.md) | Integration from scratch: install, configure, sign in, place and receive calls |
| [docs/api-reference.md](docs/api-reference.md) | Every class, method and property in detail |
| [docs/flows.md](docs/flows.md) | Event flows: launch, registration, outgoing and incoming calls, transfer, network changes |
| [docs/operations.md](docs/operations.md) | Operations: logging, troubleshooting, upgrades, FAQ |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | Third-party software |

## Installation

### Swift Package Manager

Xcode → *File › Add Package Dependencies…* → enter `https://github.com/VIHATTeam/CallCommonKit.git` → choose version `1.0.0`.

Or in your own `Package.swift`:

```swift
.package(url: "https://github.com/VIHATTeam/CallCommonKit.git", exact: "1.0.0")
```

### Manual

Drag `CallCommonKit.xcframework` into your app target and choose **Embed & Sign**.

It is a dynamic framework and already links the system frameworks it needs: your app does **not** need extra
libraries or linker flags (`-ObjC`, `libc++`, …).

> **The simulator slice is arm64 only** (Apple Silicon Macs). For a "generic" simulator build (archive, CI), set
> `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.

## Required app configuration

1. **Signing & Capabilities:**
   - *Push Notifications*
   - *Background Modes* → *Voice over IP* and *Audio, AirPlay, and Picture in Picture*
2. **Info.plist:**
   - `NSMicrophoneUsageDescription` — why the app uses the microphone
   - `NSCameraUsageDescription` — for video calls

## Five-minute start

```swift
import CallCommonKit

// 1. Create the client once, at app launch
let config = CallClientConfiguration()
let client = try CallClient(configuration: config)
client.delegate = self

// 2. Hand over your app's login token
client.setAuthToken(appToken)

// 3. Register an extension
let extensions = try await client.fetchExtensions()
try await client.register(extensions[0].credentials)

// 4. Place a call
let call = try await client.startCall(to: "0901234567")
```

Step by step: [docs/integration.md](docs/integration.md).

## Verifying a release

The framework is code-signed. Check it with:

```bash
codesign -dv --verbose=2 CallCommonKit.xcframework
```

The output must include `Authority=Apple Distribution: Thai Ha Dinh (ZD8A96Y6GA)` and `TeamIdentifier=ZD8A96Y6GA`.
