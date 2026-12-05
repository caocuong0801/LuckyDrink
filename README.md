# LuckyDrink

MVP realtime party game: 2–8 players join a room and take turns spinning an authoritative server-owned wheel.

## Run the server locally

Requires a current stable Rust toolchain.

```bash
cargo run --bin luckydrink-server
```

The WebSocket endpoint is `ws://127.0.0.1:3000/ws`. The server keeps rooms in memory only: restarting it removes all rooms and reconnect credentials.

## Wire protocol

Frames are JSON text messages with a `type` field. A newly connected socket must first authenticate by creating a room, joining one, or reconnecting:

```json
{"type":"create_room","display_name":"An"}
```

```json
{"type":"join_room","room_code":"ABC123","display_name":"Bình"}
```

```json
{"type":"reconnect","room_code":"ABC123","player_id":"player-1","reconnect_token":"<persisted-token>"}
```

The server replies with `session` credentials, then `room_state`. Persist `room_code`, `player_id`, and `reconnect_token` locally. **Every successful `reconnect` rotates the token**: replace the stored token with the one in the new `session`, and the old token and any older socket for that player are revoked (the old socket is closed; its actions return `INVALID_RECONNECT`). On `INVALID_RECONNECT`, clear local credentials and return Home. Do not retry `spin`/`dismiss_result` after a socket error: reconnect and render the latest snapshot.

`room_state.state` is the complete source of truth:

```json
{"type":"room_state","state":{"code":"ABC123","host_id":"player-1","phase":"waiting_for_spin","players":[],"current_player_id":"player-1","result":null,"wheel":[],"grace":null}}
```

- `phase`: `lobby | waiting_for_spin | result_open`.
- `players` are in join order; `result` is `{spin_id, spinner_id, segment_id, challenge}` or `null`; `wheel` is the fixed 12 server-owned segments.
- `grace` is `null` or `{player_id, ends_at_unix_ms}` while the current player's 20-second reconnect window is running; it is cleared on reconnect or expiry.
- If every player was offline and the turn was skipped away, the next player to reconnect becomes the current player.

After session setup, send only:

```json
{"type":"start_game"}
{"type":"spin"}
{"type":"dismiss_result"}
```

Only the host can start a room with at least two players. Only the current player can spin, and only the spinner can dismiss an open result. The server selects the result and broadcasts the same `room_state` to each connected player. Invalid actions return `{"type":"error","code":"...","message":"..."}` and leave the room state unchanged. Codes: `ROOM_NOT_FOUND`, `ROOM_FULL`, `GAME_ALREADY_STARTED`, `NOT_HOST`, `NOT_ENOUGH_PLAYERS`, `NOT_YOUR_TURN`, `NOT_RESULT_OWNER`, `INVALID_PHASE`, `INVALID_RECONNECT`, `INVALID_MESSAGE`, `SESSION_REQUIRED`.

**Liveness (no contract change).** The server sends a WebSocket `Ping` every 5 s and treats a socket as disconnected when no frame of any kind (including `Pong`) arrives for 15 s, so a half-open peer (Wi-Fi lost, app suspended) enters the same 20 s grace path as a clean close. A new socket must send its first command frame within 10 s or it is closed. Clients need no code: standard WebSocket stacks (including `dart:io`) answer `Ping` with `Pong` automatically. Worst case a silent current player is skipped about 15 s + 20 s after their last frame.

When the current player disconnects while waiting to spin, the server holds their slot for 20 seconds before skipping it unless they reconnect. If a spinner disconnects with the result popup open, the server immediately closes the popup and advances to keep the room from blocking.

## Mobile app (Flutter, iOS + Android)

The client lives in `mobile/`. It renders the server's `room_state` snapshot and never decides game results itself. Tested with Flutter 3.50.2 (Dart 3.14), Xcode 16.3 and Android SDK 36.

```bash
cd mobile
flutter pub get
```

Layout: `lib/net/` is pure Dart (wire models, `RoomClient` with reconnect/token rotation, no Flutter imports), `lib/state/` bridges it to widgets, `lib/ui/` holds the Home, Lobby and Game screens, the wheel and the result popup. `tool/bot.dart` is a headless client built on the same `RoomClient`.

### Chơi 1 máy (offline, no server)

Home has a **Chơi 1 máy** button that works with no server and no network: enter 1–8 names (one name = play alone, several = pass the phone around), then spin. Turns follow entry order and wrap; with one player the 7 segments that need a group are reworded for a single person (no player strip, "Thử thách của bạn" in the popup). The result is picked locally with Dart's `Random`, and nothing is saved when you leave. It uses its own code (`lib/local/`, `lib/ui/local_*.dart`) and never touches `RoomClient` or Contract v1.

The offline wheel is a client copy of the server's. `test/local_wheel_test.dart` pins ids, order and the 2–8 player text to the wheel in `test/fixtures/server_frames.jsonl`; the single-player text is client-only and is checked only for ids and segment count. If you change the server's `WHEEL`, update `lib/local/local_wheel.dart` and refresh the fixture.

### Run against a local server

Start the server first (`cargo run --bin luckydrink-server`, listens on `0.0.0.0:3000`). The app picks a default endpoint per platform and you can change it on the Home screen under **Máy chủ** (saved on the device):

| Where the app runs | Default `ws://` endpoint | Why |
|---|---|---|
| Android emulator | `ws://10.0.2.2:3000/ws` | `10.0.2.2` is the emulator's alias for the host machine |
| iOS Simulator | `ws://127.0.0.1:3000/ws` | the Simulator shares the Mac's network |
| Physical phone on the LAN | `ws://<LAN-IP>:3000/ws` | set it in the app or with `--dart-define` |

**Android emulator**

```bash
flutter emulators --launch Pixel_9      # or any AVD; `flutter devices` lists running ones
flutter run -d emulator-5554
```

**iOS Simulator**

```bash
open -a Simulator                       # or: xcrun simctl boot <UDID>
flutter run -d <simulator-UDID>         # UDID from `flutter devices`
```

**Physical device over the LAN** (phone and Mac on the same Wi-Fi)

```bash
ipconfig getifaddr en0                  # e.g. 192.168.1.20
flutter run -d <device> --dart-define=WS_URL=ws://192.168.1.20:3000/ws
```

On iOS, accept the "Local Network" prompt the first time. If the connection times out, check the macOS firewall allows `luckydrink-server` on port 3000. Run the app on two or three devices/simulators at once to play: one creates a room and shares the 6-character code, the others join, the host presses **Bắt đầu**.

### Cleartext `ws://` is debug-only

The server speaks plain `ws://` for now, so debug builds allow it and release builds do not:

- Android: `usesCleartextTraffic="true"` is only in `mobile/android/app/src/debug/` and `src/profile/` manifests. `src/main/` only has `INTERNET`.
- iOS: only the Runner **Debug** build configuration uses `ios/Runner/Info-Debug.plist` (ATS exception plus `NSLocalNetworkUsageDescription`). Release/Profile use `Info.plist`, which has no exception.

Verified on build artifacts: `flutter build apk --release` then `aapt dump xmltree build/app/outputs/flutter-apk/app-release.apk AndroidManifest.xml | grep -i cleartext` prints nothing, and `flutter build ios --release --no-codesign` then `plutil -p build/ios/iphoneos/Runner.app/Info.plist | grep -i NSAllows` prints nothing. Shipping needs `wss://` first (TLS and public deployment are out of MVP scope).

### Test the client

```bash
cd mobile
flutter analyze
flutter test                            # unit + widget tests (incl. offline mode), no server needed

# Same suite plus 3 real clients against a running server (~30 s):
LUCKYDRINK_E2E_URL=ws://127.0.0.1:3000/ws flutter test test/e2e_server_test.dart

# Headless 3-player round with the bot (one terminal per player):
dart run tool/bot.dart --name An --start-when 3 --rounds 2          # prints the room code
dart run tool/bot.dart --name Binh --join <CODE> --rounds 2
dart run tool/bot.dart --name Chi --join <CODE> --rounds 2

# UI-driven round on three real devices/simulators (drives the app with
# integration_test and screenshots each popup into <logdir>):
tool/three_device_round.sh <host-device> <guest-device-1> <guest-device-2> <logdir>
```

`test/fixtures/server_frames.jsonl` holds frames captured from the real server and is parsed by `test/protocol_test.dart`.

## Verify

```bash
cargo fmt --check
cargo test
cargo build
```
