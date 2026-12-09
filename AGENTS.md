# AGENTS.md — bản đồ LuckyDrink cho agent

App party "Quay Là Dzô": vòng quay 8 ô theo lượt, 2–8 người. Đọc file này trước, đừng quét cả repo. Cách chạy app: `docs/RUNBOOK.md`. Protocol chi tiết: `README.md`.

## Bản đồ thư mục

| Đường dẫn | Là gì |
| --- | --- |
| `src/` | Server Rust (axum, in-memory): `room.rs` luật phòng/vòng quay, `protocol.rs` frame JSON, `server.rs` WebSocket + registry + heartbeat |
| `tests/` | Test server Rust: `room_flow.rs`, `protocol_flow.rs`, `heartbeat.rs` |
| `mobile/` | App Flutter (iOS + Android). Code ở `mobile/lib/`, test ở `mobile/test/`, e2e ở `mobile/integration_test/`, tool ở `mobile/tool/` |
| `docs/` | `RUNBOOK.md` (chạy app), `android-release.md` (build AAB), `superpowers/` (spec/plan cũ của server) |

## Mode của app và file chính

- **Chơi 1 máy** (offline, mặc định): `mobile/lib/local/` (`local_game.dart`, `local_wheel.dart`), UI `lib/ui/local_setup_screen.dart`, `local_game_screen.dart`.
- **Chơi chung Wi-Fi** (một máy làm host, khách quét QR): `mobile/lib/lan/`. `room_engine.dart` là bản Dart của `src/room.rs`; `host_server.dart` + `host_registry.dart` là server chạy trong app; `invite.dart` (QR), `lan_connector.dart` (khách nối), `wifi_session.dart` (vòng đời). UI: `lib/ui/wifi/`.
- **Online** (server Rust): đang ẨN, cờ `kOnlineModeEnabled` trong `mobile/lib/config/features.dart` (bật bằng `--dart-define=LUCKYDRINK_ONLINE=true`). Code ở `lib/net/` (`room_client.dart`, `protocol.dart`) và `lib/state/`.
- UI chung (Home, Lobby, Game, vòng quay, popup kết quả): `mobile/lib/ui/` (`wheel.dart`, `game_screen.dart`, `result_overlay.dart`, `result_text.dart`).

## Protocol và luật vòng quay

- Protocol Contract v1 (frame `create_room`/`join_room`/`reconnect`/`start_game`/`spin`/`dismiss_result` → `session`/`room_state`/`error`): định nghĩa ở `src/protocol.rs` (Rust) và `mobile/lib/net/protocol.dart` (Dart); mô tả đầy đủ trong `README.md`. KHÔNG đổi Contract v1 khi chưa được duyệt.
- Luật phòng (pha lobby → waiting_for_spin → result_open, thứ tự lượt, 2–8 người, 20 s grace): `src/room.rs` và bản Dart `mobile/lib/lan/room_engine.dart`. Hai bản phải giữ khớp nhau.
- Vòng quay 8 ô: `WHEEL` trong `src/room.rs`; bản copy phía client `mobile/lib/local/local_wheel.dart`; fixture `mobile/test/fixtures/server_frames.jsonl` (test ghim id/thứ tự/chữ). Đổi vòng quay = sửa cả 3 nơi + màu/icon trong `lib/ui/wheel.dart`.
- Chữ hiển thị dùng "thưởng", không dùng "uống" (bảng CKH-21); id segment (`drink_1`, ...) giữ nguyên.

## Lệnh build / test / lint

```bash
# Server (gốc repo)
cargo fmt --check && cargo test && cargo build
# App (trong mobile/)
cd mobile && flutter pub get
flutter analyze                  # phải "No issues found"
flutter test                     # ~25 s, không cần server; ~150 test
LUCKYDRINK_E2E_URL=ws://127.0.0.1:3000/ws flutter test test/e2e_server_test.dart   # cần server đang chạy
MODE=wifi tool/three_device_round.sh <host> <guest1> <guest2> <logdir>             # e2e UI 3 máy
```

Chỉ chạy test liên quan khi đang làm; chạy full một lần trước khi mở PR.

## Quy ước

- Nhánh do Multica tạo: `agent/<tên-agent>/<id>`; nhánh chính `main`. Không push thẳng `main`.
- PR: tiêu đề có mã issue, ví dụ `CKH-27: AGENTS.md + RUNBOOK`; commit dạng `feat(ui): ... (CKH-25)`. Member tự merge.
- App id: Android `vn.dzoquay.app` (tên "Quay Là Dzô"); iOS bundle id `com.cn.lucklydrink` (tên hiển thị "LuckyDrink"). Đừng đổi: ảnh hưởng ký/phát hành.
- Không commit `mobile/android/key.properties`, file `.jks`, mật khẩu keystore.
- iOS dùng Swift Package Manager (không có Podfile); thư mục `ios/Flutter/ephemeral/` và `build/` là file sinh ra, đừng sửa.
- Task có đổi code cần member duyệt kế hoạch trên đúng issue đó trước khi code.
