# Authoritative Room Server Design

## Intent

Deliver the realtime MVP loop for 2–8 mobile players: create/join a room, start in join order, spin an authoritative result, synchronize its popup, and safely recover from disconnects.

## Goals

- Rust WebSocket server owns membership, host, turn, wheel result and popup state.
- JSON protocol works with the technical lead's selected iOS/Android client stack.
- Reconnect restores a player to the original turn slot for 20 seconds.
- Domain behavior is unit-tested without a network client.

## Non-goals

- Accounts, persistence, deployment, custom wheel contents, scoring, or enforcement of real-world challenges.

## Approaches considered

1. A client-owned state machine with server relays is quick but allows conflicting results and cheating; rejected.
2. An actor per room avoids shared mutable state but adds lifecycle complexity for one MVP process; deferred.
3. A mutex-protected in-memory room registry plus a pure room state machine is selected. It is compact, deterministic in tests, and keeps authority centralized. Axum owns HTTP/WebSocket transport; Tokio channels broadcast typed events.

## Protocol

WebSocket text frames are JSON envelopes tagged by `type`. Client messages are `create_room`, `join_room`, `reconnect`, `start_game`, `spin`, and `dismiss_result`. Server messages are `session`, `room_state`, and `error`.

`session` returns the generated `player_id`, a reconnect token, and room code; the client persists these until it leaves. `room_state` is a complete authoritative snapshot after each accepted mutation (and connects/reconnects). It includes phase, ordered players, host, current player, current result, and the 12 fixed wheel segments. Clients animate from `result.spin_id` and never choose a segment. Invalid commands receive an `error` only and do not mutate room state.

On current-player disconnect during `waiting_for_spin`, the server retains their slot, broadcasts the offline state, and schedules a 20-second expiration. If the player has not reconnected at expiry, it advances to the next connected player. On disconnect while `result_open`, it immediately closes the popup and advances. A host's disconnect transfers host ownership to the earliest remaining player.

## Constraints

- Rooms accept 2–8 players; only the host starts at 2+ players.
- Joining after game start or at capacity fails clearly.
- Turn order is entry order and only connected players receive turns.
- Only the player who opened a result can dismiss it.
- All state is in-memory: restarting the process empties rooms.
