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
- `players` are in join order; `result` is `{spin_id, spinner_id, segment_id, challenge}` or `null`; `wheel` is the fixed 8 server-owned drink segments (`drink_1`, `drink_half`, `drink_2`, `left_drinks`, `right_drinks`, `choose_drinker`, `all_drink`, `skip_turn`), picked uniformly.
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

Home has a **Chơi 1 máy** button that works with no server and no network: the whole table shares one phone. Enter 2–8 names (two rows are there by default), then spin and pass the phone around. Turns follow entry order and wrap, and the screen always shows whose turn it is. The wheel and popup use exactly the same 8 segments and text as online; the result is picked locally with Dart's `Random`, and nothing is saved when you leave. It uses its own code (`lib/local/`, `lib/ui/local_*.dart`) and never touches `RoomClient` or Contract v1.

The offline wheel is a client copy of the server's. `test/local_wheel_test.dart` pins ids, order and text to the wheel in `test/fixtures/server_frames.jsonl`. If you change the server's `WHEEL`, update `lib/local/local_wheel.dart` and refresh the fixture.

### Chơi chung Wi-Fi (one phone hosts, the others scan a QR code)

Home has two buttons: **Chơi chung Wi-Fi** and **Chơi 1 máy**. In Wi-Fi mode one phone is the **host**: it runs the room server inside the app and plays as player 1. The others tap **Vào phòng bằng mã QR** and scan the code on the host's screen. Everybody on the same Wi-Fi (or on the host's hotspot) can play; no Internet, no computer, no server. iPhone and Android can share a room. Rules are the same as online (2–8 players, join order, only the current player spins, the popup shows everywhere and only the spinner closes it).

How it works (`mobile/lib/lan/`):

| File | What |
| --- | --- |
| `room_engine.dart` | 1:1 Dart port of `src/room.rs` (same phases, errors, turn order, 12-segment wheel). Only difference: `transferHost` is `false`, so `host_id` never moves. |
| `host_registry.dart` | Port of `Registry` in `src/server.rs`: rotating reconnect tokens, one live socket per player, 20 s grace. Wi-Fi-only: host-away handling and `room_closed`. |
| `host_server.dart` | `dart:io` `HttpServer` on `0.0.0.0:47391` (then `47392–47399`, then any port) upgrading `/ws`. Pings every 5 s; a silent peer is dropped in 5–10 s and enters the normal grace path. `create_room` is accepted from this phone only. |
| `invite.dart` | QR text `luckydrink://join?v=1&room=K7Q2XM&addr=192.168.1.23:47391&addr=172.20.10.1:47391` and the manual-entry form share one parser. Only private IPv4 (RFC 1918) is accepted, so a typed `ws://` can never leave the LAN. |
| `lan_address.dart` | Host addresses: private IPv4 of every non-cellular, non-VPN interface; iOS also always offers the Personal Hotspot address `172.20.10.1`. All of them go in the QR code and the list refreshes every 2 s. |
| `lan_connector.dart` | Guest tries every address in parallel for 5 s, retrying every second (iOS answers "refused" while the Local Network dialog is up). |
| `wifi_session.dart` | Host/guest session: lifecycle, keep-screen-on (`wakelock_plus`), error texts. |

Contract v1 is unchanged: the host sends the same `session`, `room_state` and `error` frames, so `RoomClient` and the Lobby/Game screens are reused. One Wi-Fi-only extension: `{"type":"room_closed","reason":"host_ended"|"host_lost"}`. The Rust server never sends it and the old client ignores unknown types, so online mode is unaffected.

Host leaves or disappears (Game Designer's rules):

- Host leaves on purpose → every guest sees "Chủ phòng đã kết thúc phòng".
- Host app goes to the background (Android and iOS alike, `paused` only; Control Center and calls are `inactive` and ignored) → guests see "Chủ phòng đang mất kết nối, N giây" and QUAY is locked. Back within 20 s: the same game continues (the listening socket is re-opened on the same port if iOS took it). Otherwise "Phòng đã kết thúc vì mất chủ phòng".
- Server dead (crash, host lost Wi-Fi): guests count 20 s themselves, then show the same message. There is no host hand-over and no room recovery.
- A guest dropping keeps the slot for 20 s exactly as online. As in the Rust server, a player who is offline when their turn arrives is skipped immediately (the difference from the brief is tracked as CKH-17).

Release builds: `dart:io` sockets are not blocked by ATS or Android's cleartext policy (the engine never passes `--disallow-insecure-connections`), so plain `ws://` works in release. What release builds needed was iOS permission text: `NSLocalNetworkUsageDescription`, `NSCameraUsageDescription` and `NSAppTransportSecurity > NSAllowsLocalNetworking` (never `NSAllowsArbitraryLoads`) in `ios/Runner/Info.plist`. Android adds `res/xml/network_security_config.xml` with cleartext **not** opened for any domain (a network security config cannot express "local network only"; the invite parser enforces it). The `INTERNET` and `CAMERA` permissions are merged from the manifest/plugins. If `targetSdk` is ever raised to 37, add `ACCESS_LOCAL_NETWORK`.

iOS Local Network permission has no API, so `ios/Runner/LocalNetworkChannel.swift` (channel `luckydrink/local_network`) does two things: `prompt` connects a UDP socket to a LAN address when the Wi-Fi screen opens (shows the dialog early, sends no packet), and `probe` opens an `NWConnection` after a failed join and reports `localNetworkDenied` so the guest sees "Chưa cho phép tìm thiết bị trong mạng nội bộ…" instead of the generic network message. Only iOS *guests* are asked; hosts that only accept connections are not.

Try it without phones:

```bash
cd mobile
flutter pub get
# headless host on this Mac: prints ROOM_CODE and ADDR lines, plays as "Mac"
dart run tool/wifi_host.dart --min 2
# join from an emulator/simulator through the manual-entry form (Vào phòng bằng mã QR > Nhập tay):
#   Android emulator -> 10.0.2.2:47391      iOS simulator / real phone -> the Mac's LAN IP:47391
# or play a whole 3-device round through the UI (host + 2 guests):
MODE=wifi tool/three_device_round.sh <host-device> <guest-1> <guest-2> <logdir>
```

Hotspot: the host turns the hotspot on and the guests join it (a host on iOS lists `172.20.10.1`). If a café Wi-Fi isolates devices from each other, the join fails with the "Không kết nối được tới chủ phòng…" message; use the host's hotspot instead.

The online mode (Rust server) is hidden, not removed: `lib/config/features.dart` has `kOnlineModeEnabled` (default `false`). Build or run with `--dart-define=LUCKYDRINK_ONLINE=true` (or flip the default) to bring back "Tạo phòng / Vào phòng" and the **Máy chủ** setting. `AppController.start()` only resumes a saved online session when the flag is on.

### Run against a local server (online mode)

Online mode is hidden by default; add `--dart-define=LUCKYDRINK_ONLINE=true` to every command below.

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
flutter run -d <device> --dart-define=LUCKYDRINK_ONLINE=true --dart-define=WS_URL=ws://192.168.1.20:3000/ws
```

On iOS, accept the "Local Network" prompt the first time. If the connection times out, check the macOS firewall allows `luckydrink-server` on port 3000. Run the app on two or three devices/simulators at once to play: one creates a room and shares the 6-character code, the others join, the host presses **Bắt đầu**.

### Cleartext `ws://`

Online mode talks plain `ws://` to the Rust server and Wi-Fi mode talks plain `ws://` inside the LAN. `dart:io` sockets are not subject to ATS or Android's cleartext policy, so release builds can do both (verified on an Android emulator: a release APK joined a Wi-Fi host over `ws://`; a real-LAN check with release builds on real phones is still open). The settings below only affect system HTTP stacks and the permission prompts; see the Wi-Fi section for what release builds actually need. What the manifests/plists look like:

- Android: `usesCleartextTraffic="true"` is only in `mobile/android/app/src/debug/` and `src/profile/` manifests. `src/main/` only has `INTERNET`.
- Android: `src/main/res/xml/network_security_config.xml` keeps cleartext closed for every domain.
- iOS: only the Runner **Debug** build configuration uses `ios/Runner/Info-Debug.plist` (also `NSAllowsArbitraryLoads`, for a dev server on any host). Release/Profile use `Info.plist`, which only has `NSAllowsLocalNetworking`.

Check on build artifacts: `flutter build apk --release` then `aapt dump xmltree build/app/outputs/flutter-apk/app-release.apk AndroidManifest.xml | grep -i cleartext` prints nothing, and `flutter build ios --release --no-codesign` then `plutil -p build/ios/iphoneos/Runner.app/Info.plist | grep -i NSAllows` prints only `NSAllowsLocalNetworking`. Putting the online mode on the public Internet needs `wss://` first (TLS and public deployment are out of MVP scope).

### Test the client

```bash
cd mobile
flutter analyze
flutter test                            # unit + widget tests (offline and Wi-Fi mode), no server needed
                                        # includes 3 real RoomClients against the in-app Dart host (~25 s)

# The same 3-client suite also against the Rust server (~25 s more):
LUCKYDRINK_E2E_URL=ws://127.0.0.1:3000/ws flutter test test/e2e_server_test.dart

# Headless 3-player round with the bot (one terminal per player):
dart run tool/bot.dart --name An --start-when 3 --rounds 2          # prints the room code
dart run tool/bot.dart --name Binh --join <CODE> --rounds 2
dart run tool/bot.dart --name Chi --join <CODE> --rounds 2

# UI-driven round on three real devices/simulators (drives the app with
# integration_test and screenshots each popup into <logdir>):
tool/three_device_round.sh <host-device> <guest-device-1> <guest-device-2> <logdir>              # online (needs the Rust server)
MODE=wifi tool/three_device_round.sh <host-device> <guest-device-1> <guest-device-2> <logdir>    # Wi-Fi mode, no server
```

`test/fixtures/server_frames.jsonl` holds frames captured from the real server. `test/protocol_test.dart` parses them and `test/lan/frames_test.dart` checks that the Dart host emits frames with the same keys and the same wheel. `test/lan/` ports `room_flow.rs`, `protocol_flow.rs` and `heartbeat.rs` (grace and host-absence timing runs on `fake_async`).

## Verify

```bash
cargo fmt --check
cargo test
cargo build
```

## The wheel (8 drink segments)

All three modes (Chơi 1 máy, Chơi chung Wi-Fi, online) share one wheel: Nhận thưởng, Thưởng một nửa, Thưởng gấp đôi, Bên trái nhận thưởng, Bên phải nhận thưởng, Chỉ định người nhận, Cả bàn cùng thưởng, Qua lượt. "Thưởng" is whatever the table agrees on (a glass of water or tea, or a fun challenge); the internal segment ids (`drink_1`, `left_drinks`, ...) are unchanged. Each segment has its own colour and icon (`lib/ui/wheel.dart`, icons in `mobile/assets/wheel/icons/`, hand-drawn, see `mobile/assets/wheel/CREDITS.md`).

- The server only sends the segment (`segment_id`); the popup text is built on every device by `lib/ui/result_text.dart` from the segment and the player list. "Bên trái" is the player who joined right before the spinner, "bên phải" the one right after (wrapping, offline players included; with 2 players both are the same person). "Qua lượt" names the player who really plays next (offline players are skipped, like the server's turn advance).
- The Lobby reminds everyone to sit in the list order, and Home shows "18+ · Đã uống đồ có cồn thì không lái xe".
- Keep `src/room.rs` `WHEEL`, `lib/local/local_wheel.dart` and `test/fixtures/server_frames.jsonl` identical; `test/local_wheel_test.dart` fails if they drift.
