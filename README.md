# CallCommonKit

A voice and video calling SDK for business applications: SIP signaling over TLS, built-in system call UI, and
incoming calls delivered by push.

This repository holds the **packaged builds and documentation** for each platform.

## Platforms

| Platform | Version | Status | Documentation |
|---|---|---|---|
| [iOS](ios/) | **1.0.5** | Released | [ios/README.md](ios/README.md) |
| [Android](android/) | **1.0.0** | Released | [android/README.md](android/README.md) |
| Flutter | — | In development | — |
| React Native | — | In development | — |

## Quick install — iOS

**Swift Package Manager** (Xcode → *File › Add Package Dependencies…*):

```
https://github.com/VIHATTeam/CallCommonKit.git
```

Full instructions: [ios/README.md](ios/README.md).

> Swift Package Manager requires `Package.swift` at the repository root, so the file at the root points into `ios/`.
> As other platforms are added, each uses its own mechanism inside its own folder.

## Changes between versions

[CHANGELOG.md](CHANGELOG.md)

## Support

Contact VIHAT technical support with: the SDK version, the OS version, when the problem occurred, and the SDK logs
(see the logging section in your platform's documentation).

## License

Commercial software owned by VIHAT, licensed under contract. Reverse engineering, modification and redistribution
outside the terms of that contract are not permitted.
