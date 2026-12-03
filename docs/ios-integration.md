# CallCommonKit iOS — hướng dẫn tích hợp (API v2)

> **Đối tượng:** lập trình viên app iOS tích hợp gọi thoại.
> **Phiên bản:** 1.0.0 · iOS 13.0+ · Swift 5 / Objective-C

API công khai là **một lớp duy nhất `CallClient`** và các kiểu đi kèm (`Call`, `CallState`, …). Mọi callback và
completion về **main queue**. Mỗi process chỉ có **một** `CallClient`.

## 1. Cài đặt

1. Thêm `CallCommonKit.xcframework` vào target app (Embed & Sign) — kéo thả, hoặc Swift Package Manager
   (`Package.swift` đi kèm bản phát hành), hoặc CocoaPods (`CallCommonKit.podspec` đi kèm). Framework động, đã tự liên
   kết các framework hệ thống: app không cần thêm thư viện hay cờ linker (`-ObjC`).
   Simulator: chỉ arm64 (Mac Apple Silicon). Build simulator "generic" (archive, CI) cần
   `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.
2. **Signing & Capabilities:**
   - *Push Notifications*.
   - *Background Modes*: **Voice over IP** và **Audio, AirPlay, and Picture in Picture**.
3. `Info.plist`: `NSMicrophoneUsageDescription` (và `NSCameraUsageDescription` nếu gọi video).

Objective-C: `#import <CallCommonKit/CallCommonKit-Swift.h>`.

## 2. Khởi tạo — trong `didFinishLaunching`

iOS đánh thức app khi có VoIP push và yêu cầu PushKit sẵn sàng ngay, nên tạo client lúc khởi động, giữ suốt vòng đời app.

```swift
func application(_ app: UIApplication, didFinishLaunchingWithOptions options: ...) -> Bool {
    let config = CallClientConfiguration()
    config.pushEnvironment = .production      // .sandbox cho bản Debug (chứng chỉ VoIP sandbox)
    config.pushKit = .managed                 // mặc định: SDK tự giữ PushKit + CallKit
    client = try? CallClient(configuration: config)
    client?.delegate = self
    return true
}
```

`CallClient(configuration:)` ném `CCKError.engineInUse` nếu đã có client khác trong process.

## 3. Đăng nhập máy nhánh

```swift
client.setAuthToken(accessToken)              // token đăng nhập của app (đã chọn workspace); nil khi đăng xuất
let sip = SIPCredentials(username: ext.extensionNumber, password: ext.password,
                         realm: ext.realmId, proxy: ext.outboundProxy)   // proxy nil → SDK chọn theo realm
try await client.register(sip)
```

- **Mặc định (luồng release):** `register` chỉ lưu tài khoản, `registrationState == .onDemand`. SDK tự đăng ký khi có
  VoIP push (cuộc gọi đến) hoặc khi gọi đi, rồi huỷ đăng ký sau cuộc gọi.
- `keepRegisteredInForeground = true`: giữ đăng ký khi app ở foreground — cuộc gọi đến tới thẳng app, không cần push.
  Vào background thì tự về luồng release. Đổi được lúc chạy: `client.keepRegisteredInForeground = …`.
- Đăng xuất: `await client.unregister()` rồi `client.setAuthToken(nil)`.

## 4. Cuộc gọi

```swift
let call = try await client.startCall(to: "0901234567")    // video: false mặc định
try await client.answer(call)                               // cuộc gọi đến đang đổ chuông
client.end(call)                                            // đang đổ chuông: từ chối; còn lại: cúp máy
try await client.setMuted(true, call: call)
try await client.setOnHold(true, call: call)
try await client.sendDTMF("1", call: call)
try await client.transfer(call, to: "102")                  // chuyển máy (blind)
try await client.startConsult(call, to: "102")              // chuyển máy có tham vấn: giữ khách, gọi máy nhánh
try await client.completeConsult()                          //   máy nhánh đã nghe → chuyển khách sang
try await client.cancelConsult()                            //   huỷ → bỏ giữ khách
client.audioOutput = .speaker                               // .receiver / .speaker / .bluetooth / .headphones / .carAudio
client.availableAudioOutputs                                // các đầu ra chọn được lúc này
```

SDK tự báo cuộc gọi lên CallKit (màn hình gọi hệ thống, khoá màn hình); lệnh của app và thao tác trên CallKit đi cùng
một đường.

### `Call` là ảnh chụp

`Call` không đổi sau khi tạo. Mỗi thay đổi đến bằng một `Call` mới qua delegate; hai ảnh chụp của cùng cuộc gọi bằng
nhau (`==`, theo `id`) — so sánh `state`, `isMuted`, `isOnHold` để biết cái gì đổi.

| Thuộc tính | Ý nghĩa |
|---|---|
| `id` | Định danh cố định của cuộc gọi |
| `direction` | `.outgoing` / `.incoming` |
| `remoteNumber`, `remoteName` | Số và tên bên kia |
| `state` | `.dialing` → `.ringing` → `.connecting` → `.active` → `.ended` |
| `isMuted`, `isOnHold`, `isVideo` | Cờ của cuộc gọi |
| `connectedAt` | Lúc bắt đầu nói chuyện (tính thời lượng) |
| `endReason` | Khi `.ended`: `localHangup`, `remoteHangup`, `declined`, `busy`, `noAnswer`, `missed`, `cancelled`, `notFound`, `failed`, `answeredElsewhere` |

### Delegate (main queue)

```swift
func callClient(_ c: CallClient, registrationChanged state: RegistrationState, error: Error?)
func callClient(_ c: CallClient, incomingCall call: Call)        // cuộc gọi đến đang đổ chuông
func callClient(_ c: CallClient, callChanged call: Call)         // đổi trạng thái / mute / giữ máy
func callClient(_ c: CallClient, callEnded call: Call)           // sự kiện cuối của cuộc gọi
func callClient(_ c: CallClient, consultChanged state: ConsultState, sipCode: Int)
func callClient(_ c: CallClient, audioOutputChanged output: AudioOutput)
```

Sự kiện của một cuộc gọi đến đúng thứ tự, không lùi trạng thái, không có gì sau `callEnded`.

## 5. Push tự quản (`.forwarded`)

Khi app đã có `PKPushRegistry` riêng (plugin Flutter / React Native, …):

```swift
config.pushKit = .forwarded
// PKPushRegistryDelegate của app:
func pushRegistry(_ r: PKPushRegistry, didUpdate creds: PKPushCredentials, for type: PKPushType) {
    client.setVoIPPushToken(creds.token)
}
func pushRegistry(_ r: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                  for type: PKPushType, completion: @escaping () -> Void) {
    client.handleIncomingPush(payload.dictionaryPayload, completion: completion)   // trên main
}
```

SDK báo CallKit ngay trong `handleIncomingPush` (iOS bắt buộc với mọi VoIP push), kể cả push không hợp lệ.

## 6. Lỗi — `CCKError` (mã cố định)

| Mã | Tên | Khi nào |
|---|---|---|
| 1 | `engineInUse` | Đã có `CallClient` khác |
| 2 | `invalidCredentials` | Thiếu username / password / realm |
| 3 | `registrationFailed` | Tổng đài từ chối đăng ký |
| 4 | `timeout` | Tổng đài không trả lời kịp |
| 5 | `callNotFound` | Cuộc gọi đã kết thúc / không thuộc client |
| 6 | `invalidNumber` | Số rỗng, sai, hoặc là số của chính mình |
| 7 | `permissionDenied` | Chưa cấp quyền micro |
| 8 | `callInProgress` | Đang có cuộc gọi khác được thiết lập |
| 9 | `noNetwork` | Không có mạng |
| 10 | `callFailed` | Không bắt đầu được / lệnh thất bại |
| 11 | `invalidState` | Lệnh không hợp trạng thái (giữ máy khi đang đổ chuông, mute khi đang tham vấn, …) |
| 12 | `consultFailed` | Tham vấn không bắt đầu / hoàn tất / huỷ được |
| 13 | `authTokenMissing` | Chưa gọi `setAuthToken` (tính năng cần backend, ví dụ đăng ký push, chờ token) |
| 14 | `authTokenExpired` | Backend từ chối token: gọi lại `setAuthToken` với token mới |
| 15 | `extensionNotFound` | Máy nhánh trong `SIPCredentials.extensionId` không tồn tại hoặc không thuộc người dùng |
| 16 | `pushRegistrationFailed` | Backend không nhận máy này làm đích push |
| 17 | `backendUnavailable` | Backend không trả lời (mạng, server bận) sau khi đã thử lại |
| 18 | `tlsUntrusted` | Chứng chỉ TLS của tổng đài không hợp lệ (hết hạn, sai tên miền, nơi cấp không tin cậy) nên SDK không kết nối. App không cần sửa gì: báo đơn vị vận hành tổng đài |

## 7. Log

`config.logHandler = { level, text in … }` nhận mọi dòng log của SDK trên luồng ghi log (xử lý nhanh, tự chuyển queue).
Log không chứa mật khẩu hay token.

Gửi log cho bộ phận hỗ trợ (cần `setAuthToken`): `try await client.uploadLogs()`. SDK gửi các dòng log gần đây (mức
INFO trở lên, đã che số điện thoại, mật khẩu, token; không gồm bản tin SIP) lên backend, lưu 7 ngày. SDK cũng tự gửi khi
phát hiện push không có cuộc gọi đi kèm (tối đa 1 lần / 10 phút).
