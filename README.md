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

## Verify

```bash
cargo fmt --check
cargo test
cargo build
```
