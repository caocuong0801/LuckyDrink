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

The server replies with `session` credentials; persist `room_code`, `player_id`, and `reconnect_token` locally for the 20-second reconnect grace period. It then sends `room_state`, a complete snapshot with ordered players, host, phase, current player, active result, and the fixed 12 wheel segments.

After session setup, send only:

```json
{"type":"start_game"}
{"type":"spin"}
{"type":"dismiss_result"}
```

Only the host can start a room with at least two players. Only the current player can spin, and only the spinner can dismiss an open result. The server selects the result and broadcasts the same `room_state` to each connected player. Invalid actions return an `error` frame and leave the room state unchanged.

When the current player disconnects while waiting to spin, the server holds their slot for 20 seconds before skipping it unless they reconnect. If a spinner disconnects with the result popup open, the server immediately closes the popup and advances to keep the room from blocking.

## Verify

```bash
cargo fmt --check
cargo test
cargo build
```
