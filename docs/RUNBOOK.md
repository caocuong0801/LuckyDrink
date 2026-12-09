# RUNBOOK — chạy LuckyDrink

Mặc định app có 2 mode không cần server: **Chơi 1 máy** và **Chơi chung Wi-Fi**. Server Rust chỉ cần cho mode online (đang ẩn). Mọi lệnh `flutter` chạy trong `mobile/`.

Yêu cầu (đã thử với): Flutter 3.50.2 (Dart 3.14), Xcode 16+, Android SDK 36, Rust stable. Kiểm tra: `flutter doctor`.

## 1. Chuẩn bị

```bash
cd mobile
flutter pub get
flutter analyze          # No issues found
flutter test             # ~25 s, không cần server
```

Lần mở app đầu tiên (hoặc sau khi xoá app) hiện màn **Lưu ý 18+**, bấm "Tôi đủ 18+ · Tiếp tục" mới vào Home.

## 2. Chạy server local (chỉ cho mode online / e2e)

```bash
cargo run --bin luckydrink-server        # từ gốc repo; ws://127.0.0.1:3000/ws, dữ liệu chỉ nằm trong RAM
LUCKYDRINK_E2E_URL=ws://127.0.0.1:3000/ws flutter test test/e2e_server_test.dart    # trong mobile/, terminal khác
```

Dừng server bằng Ctrl+C. Port 3000 bận thì tắt tiến trình cũ (`lsof -i :3000`).

## 3. Chạy app trên simulator / emulator

Danh sách máy: `flutter devices`; emulator: `flutter emulators`.

```bash
# iOS Simulator
open -a Simulator
flutter run -d <UDID-simulator>                 # lấy từ flutter devices
# Android emulator
flutter emulators --launch Pixel_9
flutter run -d emulator-5554
```

Lần build đầu mất 1–2 phút. Màn hình trắng vài giây khi mở app lần đầu trên simulator là bình thường. Trong `flutter run`: `r` hot reload, `R` hot restart, `q` thoát.

Thử mode online: thêm `--dart-define=LUCKYDRINK_ONLINE=true` và bật server (mục 2). Endpoint mặc định: Android emulator `ws://10.0.2.2:3000/ws`, iOS Simulator `ws://127.0.0.1:3000/ws`; đổi trong Home > **Máy chủ** hoặc `--dart-define=WS_URL=ws://<IP-Mac>:3000/ws`.

## 4. Chạy trên máy thật

**iPhone** (cần Mac + Xcode + Apple ID):

1. Cắm cáp, mở khoá máy, bấm "Tin cậy". iPhone bật Developer Mode (Cài đặt > Quyền riêng tư & Bảo mật > Chế độ nhà phát triển), máy sẽ khởi động lại.
2. `open ios/Runner.xcworkspace`, chọn target **Runner** > Signing & Capabilities > tick "Automatically manage signing" > chọn Team của bạn. Bundle id là `com.cn.lucklydrink`; nếu báo trùng/không đăng ký được thì tạm đổi sang id riêng ở máy bạn và KHÔNG commit thay đổi này.
3. `flutter run -d <id-iPhone>` (hoặc bấm Run trong Xcode). Lần đầu: Cài đặt > Cài đặt chung > VPN & Quản lý thiết bị > tin cậy chứng chỉ của bạn.
4. Dự án dùng Swift Package Manager nên hiện KHÔNG có Podfile và không cần `pod install`. Nếu sau này thêm plugin bắt buộc CocoaPods và có `ios/Podfile`, chạy `cd ios && pod install` rồi luôn mở `Runner.xcworkspace` (không mở `.xcodeproj`).
5. Mode Wi-Fi: lần đầu iOS hỏi "Local Network" và Camera, chọn Cho phép.

**Android**: bật Tuỳ chọn nhà phát triển + Gỡ lỗi USB, cắm cáp, chấp nhận RSA, rồi `adb devices` > `flutter run -d <serial>`.

## 5. Test chơi chung Wi-Fi (host Android + khách iPhone quét QR)

1. Android và iPhone cùng một Wi-Fi (hoặc iPhone bật Điểm truy cập cá nhân và Android vào đó, hoặc ngược lại).
2. Android: Home > **Chơi chung Wi-Fi** > **Tạo phòng (làm chủ phòng)**, màn hình hiện mã QR và mã phòng.
3. iPhone: Home > **Chơi chung Wi-Fi** > **Vào phòng bằng mã QR** > quét QR (hoặc **Nhập tay**: mã phòng + địa chỉ `192.168.x.x:47391`). Cho phép Camera và Local Network.
4. Khi đủ 2+ người, host bấm **Bắt đầu**; từng người đến lượt bấm QUAY, người quay đóng popup.
5. Không có máy thật: chạy host giả trên Mac rồi vào bằng simulator/emulator:

```bash
dart run tool/wifi_host.dart --min 2     # in ROOM_CODE=... và ADDR=<IP>:47391, tự chơi vai "Mac"
# Android emulator nhập tay: 10.0.2.2:47391   | iOS simulator / máy thật: IP LAN của Mac (dòng ADDR)
```

Cả 3 máy qua UI: `MODE=wifi tool/three_device_round.sh <host> <guest1> <guest2> <logdir>`.

## 6. Build AAB release (Android)

Cần keystore upload và `mobile/android/key.properties` (không commit). Làm theo `docs/android-release.md`: `flutter build appbundle --release` → `build/app/outputs/bundle/release/app-release.aab`. Nhớ tăng `version:` (`name+code`) trong `mobile/pubspec.yaml` mỗi lần upload.

## 7. Lỗi hay gặp

| Triệu chứng | Cách xử lý |
| --- | --- |
| `flutter devices` báo "Developer Mode" / "Browsing on the local area network" | iPhone chưa bật Developer Mode hoặc chưa mở khoá/cắm cáp. Không ảnh hưởng simulator/Android. |
| Xcode: "Signing for Runner requires a development team" | Chọn Team trong Signing & Capabilities (mục 4). |
| Khách không vào được phòng Wi-Fi ("Không kết nối được tới chủ phòng…") | Wi-Fi quán/công ty cô lập thiết bị: dùng hotspot của host. Kiểm tra cùng mạng; iOS chưa cho Local Network thì bật trong Cài đặt > LuckyDrink. |
| iOS hiện "Chưa cho phép tìm thiết bị trong mạng nội bộ…" | Cài đặt > LuckyDrink > Mạng cục bộ: bật. |
| Emulator không nối được máy Mac | Dùng `10.0.2.2` (không phải `127.0.0.1`). Simulator iOS thì dùng `127.0.0.1` hoặc IP LAN. |
| `address already in use` port 3000/47391 | Tắt tiến trình cũ (`lsof -i :3000`); host Wi-Fi tự thử `47392–47399`. |
| Release build thiếu key | `key.properties` chưa có hoặc sai đường dẫn `storeFile` (xem `docs/android-release.md`). |
| Lỗi lạ sau khi đổi plugin/SDK | `flutter clean && flutter pub get`, rồi build lại. |
| Android máy thật không thấy trong `adb devices` | Đổi cáp/cổng, bật lại Gỡ lỗi USB, `adb kill-server && adb start-server`. |
