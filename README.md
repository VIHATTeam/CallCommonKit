# CallCommonKit for iOS

SDK gọi thoại (và video) cho iOS: SIP qua TLS, CallKit, PushKit. Phiên bản **1.0.0** · iOS 13.0+ · Swift 5 / Objective-C.

Repo này chỉ chứa bản đóng gói (`CallCommonKit.xcframework`) và tài liệu tích hợp.

## Cài đặt

### Swift Package Manager
Xcode → *File › Add Package Dependencies…* → `https://github.com/VIHATTeam/CallCommonKit.git`, chọn phiên bản `1.0.0`. Hoặc trong `Package.swift`:

```swift
.package(url: "https://github.com/VIHATTeam/CallCommonKit.git", exact: "1.0.0")
```

### CocoaPods
```ruby
pod 'CallCommonKit', :git => 'https://github.com/VIHATTeam/CallCommonKit.git', :tag => '1.0.0'
```

### Thêm thủ công
Kéo `CallCommonKit.xcframework` vào target app, chọn **Embed & Sign**.

Framework động, đã tự liên kết các framework hệ thống: app không cần thêm thư viện hay cờ linker.
Simulator: chỉ arm64 (Mac Apple Silicon); build simulator "generic" (archive, CI) cần
`EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.

## Cấu hình app
- *Signing & Capabilities*: **Push Notifications**; **Background Modes** → *Voice over IP* và *Audio, AirPlay, and Picture in Picture*.
- `Info.plist`: `NSMicrophoneUsageDescription` (và `NSCameraUsageDescription` nếu gọi video).

## Bắt đầu nhanh
```swift
import CallCommonKit

let config = CallClientConfiguration()
let client = try CallClient(configuration: config)   // tạo một lần lúc app khởi động
client.delegate = self
client.setAuthToken(token)                             // token đăng nhập của app
try await client.register(credentials)                 // SIPCredentials của máy nhánh
let call = try await client.startCall(to: "0901234567")
```

Hướng dẫn đầy đủ: [docs/ios-integration.md](docs/ios-integration.md) · Thay đổi: [CHANGELOG.md](CHANGELOG.md) ·
Phần mềm bên thứ ba: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Giấy phép
Phần mềm thương mại của VIHAT, sử dụng theo hợp đồng cấp phép. Không được dịch ngược, sửa đổi hay phân phối lại ngoài
phạm vi hợp đồng.
