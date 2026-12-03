# CallCommonKit for Flutter

**Status: in development** — not released yet. This folder will hold the Flutter plugin.

## What it will be

A Flutter plugin over the native CallCommonKit SDK, with a Dart API that mirrors the native `CallClient`:
the same calls, events, call states and error codes. Calls, the system call screen and incoming-call push stay in
the native SDK; the plugin passes commands and events between Dart and native.

| Platform | Native SDK | Plugin |
|---|---|---|
| iOS | CallCommonKit [1.0.0](../ios/) | In development (voice calls first) |
| Android | In development | After the Android SDK is released |

## Until then

- iOS native integration: [../ios/README.md](../ios/README.md)
- Event flows that the Flutter API will follow: [../ios/docs/flows.md](../ios/docs/flows.md)
- Release history: [../CHANGELOG.md](../CHANGELOG.md)

For early access, contact VIHAT technical support.
