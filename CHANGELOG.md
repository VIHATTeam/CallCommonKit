# Changelog

## 1.0.0 — 2026-12-03

API mới hoàn toàn: `CallClient` (Swift, dùng được từ Objective-C). Hướng dẫn: [docs/public/ios-integration.md](docs/public/ios-integration.md).

### Thêm
- `CallClient`: một client mỗi process; `setAuthToken`, `register` / `unregister`, `registrationState`.
- Cuộc gọi: `startCall`, `answer`, `end`, `setMuted`, `setOnHold`, `sendDTMF`, `transfer`, chuyển máy có tham vấn
  (`startConsult` / `completeConsult` / `cancelConsult`), `audioOutput` / `availableAudioOutputs`. Mỗi lệnh có bản
  `async` và bản completion.
- `Call`: ảnh chụp bất biến của cuộc gọi (trạng thái, chiều, mute / giữ máy, `endReason`, `connectedAt`).
- Delegate trên main queue: `registrationChanged`, `incomingCall`, `callChanged`, `callEnded`, `consultChanged`,
  `audioOutputChanged`; sự kiện của một cuộc gọi luôn đúng thứ tự.
- Push: `.managed` (SDK tự giữ PushKit + CallKit, mặc định) hoặc `.forwarded` (`handleIncomingPush`,
  `setVoIPPushToken`).
- `keepRegisteredInForeground`: nhận cuộc gọi trực tiếp khi app đang mở, luồng push khi ở background.
- `CCKError` với mã cố định 1–18 (18 `tlsUntrusted`: chứng chỉ TLS của tổng đài không hợp lệ); `logHandler` để nhận log.
- `fetchExtensions()`: danh sách máy nhánh của người dùng, kèm `credentials` để `register`.
- `uploadLogs()`: gửi log gần đây (đã che dữ liệu nhạy cảm) cho bộ phận hỗ trợ.

### Thay đổi so với SDK 1.x
- Toàn bộ API 1.x (client tĩnh, đối tượng cuộc gọi sống, các notification đổi trạng thái, …) không còn public; app
  không cần tự tạo provider CallKit hay `PKPushRegistry`.
- Đăng nhập bằng token Bearer của app, không gửi mật khẩu máy nhánh lên backend trong header.

### Bảo mật
- Tín hiệu SIP qua TLS, chứng chỉ tổng đài được kiểm tra (chuỗi tin cậy, hạn dùng, tên miền); chứng chỉ không hợp lệ thì
  không kết nối và báo `tlsUntrusted`.
- Khoá mã hoá cuộc gọi sinh bằng bộ sinh số ngẫu nhiên an toàn của hệ thống.
- Mật khẩu SIP lưu trong Keychain (chỉ trên máy này); log không chứa mật khẩu, token hay số điện thoại đầy đủ.
- Kèm `PrivacyInfo.xcprivacy` và `THIRD_PARTY_NOTICES.md`.
