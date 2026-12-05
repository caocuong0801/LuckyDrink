# Authoritative Room Server Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build an in-memory Rust WebSocket server that authoritatively runs the LuckyDrink room and turn loop.

**Architecture:** A pure `room` module validates and transitions room state. Axum WebSocket handlers authenticate a temporary session, delegate every command to a shared registry, and broadcast snapshots through Tokio channels. A delayed task asks the registry to expire a disconnected current player after 20 seconds.

**Tech Stack:** Rust 2021, Axum, Tokio, Serde, UUID, Rand.

**Spec:** `docs/superpowers/specs/2026-12-05-authoritative-room-server-design.md`

## Global Constraints

- Only the server selects wheel segments and changes game state.
- The room supports 2–8 players, with a 20-second reconnect grace period.
- State is memory-only and WebSocket messages are typed JSON envelopes.

## Review Focus

- A non-current player attempting `spin` must leave the room unchanged.
- A non-spinner attempting `dismiss_result` must leave the popup open.
- A reconnect must preserve the entry-order slot and host ownership.
- The timer must not advance a player who has already reconnected.
- A current spinner disconnecting while the result is open must not leave the room locked.

### Task 1: Project and domain state machine

**Files:**
- Create: `Cargo.toml`, `src/lib.rs`, `src/room.rs`, `tests/room_flow.rs`

**Interfaces:**
- Produces `Room`, `PlayerId`, `RoomError`, `RoomSnapshot`, and transition methods used by the transport.

- [ ] Write focused failing tests for host-only start, turn ownership, popup dismissal, reconnection, and disconnect recovery.
- [ ] Run `cargo test --test room_flow` and confirm failures are from missing room APIs.
- [ ] Implement minimal deterministic room transitions and fixed 12-segment wheel data.
- [ ] Run `cargo test --test room_flow` and confirm it passes.

### Task 2: WebSocket protocol and registry

**Files:**
- Create: `src/protocol.rs`, `src/server.rs`, `src/main.rs`
- Modify: `src/lib.rs`

**Interfaces:**
- Consumes the room module and exposes `app() -> Router`.
- Produces typed JSON requests/responses and broadcasts complete snapshots.

- [ ] Write failing serialization and registry tests for accepted commands and rejected actions.
- [ ] Run focused tests and confirm missing protocol/registry implementation.
- [ ] Implement Axum route, connection lifecycle, session credentials, broadcasts, and guarded expiry task.
- [ ] Run focused tests and confirm they pass.

### Task 3: Operator handoff

**Files:**
- Modify: `README.md`

- [ ] Document local server startup, WebSocket endpoint, JSON protocol overview, and in-memory limitation.
- [ ] Run `cargo fmt --check`, `cargo test`, and `cargo build`.
- [ ] Commit the verified slice.
