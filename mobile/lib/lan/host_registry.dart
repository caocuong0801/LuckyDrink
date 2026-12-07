// Session and room registry for the Wi-Fi host. Port of `Registry` in
// `src/server.rs`: rotating reconnect tokens, one live connection per player,
// and the 20 s grace window for a disconnected current player.
//
// Wi-Fi-only additions (they never reach an online server):
//  * `host_id` never moves (`Room.transferHost == false`).
//  * [setHostAway]: the host app went to the background. The host counts as
//    disconnected, every command is rejected, and after [grace] the room is
//    closed with `room_closed(host_lost)`.
//  * [closeRoom]: tells every peer `room_closed` and drops them.
//
// Time and timers are injectable so tests can drive them with `fake_async`.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../local/local_wheel.dart';
import '../net/protocol.dart';
import 'room_engine.dart';

const reconnectGrace = Duration(seconds: 20);

typedef Clock = int Function();
typedef TimerFactory = Timer Function(Duration delay, void Function() action);

int systemClockMs() => DateTime.now().millisecondsSinceEpoch;

/// Where the registry pushes frames for one attached socket.
abstract interface class PeerChannel {
  /// A JSON text frame for this player.
  void send(String frame);

  /// The registry no longer wants this peer: a newer connection replaced it, or
  /// the room closed. Close the socket.
  void dropped();
}

class RegistryException implements Exception {
  const RegistryException(this.code, this.message);

  static const roomNotFound = RegistryException(
    'ROOM_NOT_FOUND',
    'Không tìm thấy phòng',
  );
  static const invalidReconnect = RegistryException(
    'INVALID_RECONNECT',
    'Phiên kết nối lại không hợp lệ',
  );

  factory RegistryException.fromRoom(RoomError error) => switch (error) {
    RoomError.roomFull => const RegistryException(
      'ROOM_FULL',
      'Phòng đã đủ 8 người',
    ),
    RoomError.alreadyStarted => const RegistryException(
      'GAME_ALREADY_STARTED',
      'Trò chơi đã bắt đầu',
    ),
    RoomError.notHost => const RegistryException(
      'NOT_HOST',
      'only the host can start the game',
    ),
    RoomError.notEnoughPlayers => const RegistryException(
      'NOT_ENOUGH_PLAYERS',
      'at least two players are required',
    ),
    RoomError.notCurrentPlayer => const RegistryException(
      'NOT_YOUR_TURN',
      "it is not this player's turn",
    ),
    RoomError.notSpinner => const RegistryException(
      'NOT_RESULT_OWNER',
      'only the player who spun can dismiss the result',
    ),
    RoomError.invalidPhase => const RegistryException(
      'INVALID_PHASE',
      'command is not valid in the current game phase',
    ),
    RoomError.unknownPlayer => const RegistryException(
      'INVALID_ACTION',
      'player does not belong to this room',
    ),
    RoomError.invalidSegment => const RegistryException(
      'INVALID_ACTION',
      'selected wheel segment does not exist',
    ),
  };

  final String code;
  final String message;

  @override
  String toString() => 'RegistryException($code)';
}

/// Frame builders. Same shape as `ServerMessage` in `src/protocol.rs`.
abstract final class ServerFrames {
  static String session(Session s) => jsonEncode({
    'type': 'session',
    'room_code': s.roomCode,
    'player_id': s.playerId,
    'reconnect_token': s.reconnectToken,
  });

  static String roomState(RoomState state) =>
      jsonEncode({'type': 'room_state', 'state': state.toJson()});

  static String error(String code, String message) =>
      jsonEncode({'type': 'error', 'code': code, 'message': message});

  static String roomClosed(RoomClosedReason reason) =>
      jsonEncode({'type': 'room_closed', 'reason': reason.wire});
}

class _Peer {
  _Peer(this.connectionId, this.channel);
  final int connectionId;
  final PeerChannel channel;
}

class _ManagedRoom {
  _ManagedRoom(this.room);
  final Room room;
  final tokens = <String, String>{};
  final peers = <String, _Peer>{};
  final graceTimers = <String, Timer>{};
  bool hostAway = false;
  Timer? hostAwayTimer;
}

class HostRegistry {
  HostRegistry({
    this.transferHost = false,
    this.grace = reconnectGrace,
    Clock? clock,
    TimerFactory? timer,
    Random? random,
    this.roomCode,
    this.onRoomClosed,
  }) : _clock = clock ?? systemClockMs,
       _timer = timer ?? Timer.new,
       _random = random ?? Random.secure();

  /// `false` for Wi-Fi rooms. Tests of the ported online rules pass `true`.
  final bool transferHost;
  final Duration grace;

  /// Called after [closeRoom] finished; the server shuts itself down here.
  final void Function(RoomClosedReason reason)? onRoomClosed;

  /// Tests pin the room code; the default is 6 random hex digits like Rust.
  final String Function(Set<String> taken)? roomCode;

  final Clock _clock;
  final TimerFactory _timer;
  final Random _random;
  final _rooms = <String, _ManagedRoom>{};
  int _nextConnectionId = 1;

  bool get hasRooms => _rooms.isNotEmpty;

  Session createRoom(String displayName) {
    final code = _nextRoomCode();
    final room = Room(code, displayName, transferHost: transferHost);
    final playerId = room.snapshot().hostId;
    final token = _newToken();
    final managed = _ManagedRoom(room)..tokens[playerId] = token;
    _rooms[code] = managed;
    return Session(roomCode: code, playerId: playerId, reconnectToken: token);
  }

  Session joinRoom(String roomCode, String displayName) {
    final managed = _rooms[roomCode];
    if (managed == null) throw RegistryException.roomNotFound;
    final String playerId;
    try {
      playerId = managed.room.addPlayer(displayName);
    } on RoomException catch (e) {
      throw RegistryException.fromRoom(e.error);
    }
    final token = _newToken();
    managed.tokens[playerId] = token;
    _publish(roomCode);
    return Session(
      roomCode: roomCode,
      playerId: playerId,
      reconnectToken: token,
    );
  }

  Session reconnect(String roomCode, String playerId, String token) {
    final managed = _rooms[roomCode];
    if (managed == null) throw RegistryException.roomNotFound;
    if (managed.tokens[playerId] != token) {
      throw RegistryException.invalidReconnect;
    }
    try {
      managed.room.reconnect(playerId);
    } on RoomException catch (e) {
      throw RegistryException.fromRoom(e.error);
    }
    _cancelGrace(managed, playerId);
    final next = _newToken();
    managed.tokens[playerId] = next;
    // The older socket is replaced: drop it so it cannot act any more.
    managed.peers.remove(playerId)?.channel.dropped();
    _publish(roomCode);
    return Session(
      roomCode: roomCode,
      playerId: playerId,
      reconnectToken: next,
    );
  }

  RoomState startGame(Session session) =>
      _mutate(session, (room, id) => room.start(id));

  /// [segment] is for tests; the host picks a random segment.
  RoomState spin(Session session, {int? segment}) => _mutate(
    session,
    (room, id) => room.spin(id, segment ?? _random.nextInt(localWheel.length)),
  );

  RoomState dismissResult(Session session) =>
      _mutate(session, (room, id) => room.dismissResult(id));

  /// Registers [channel] as the live socket of [session]. Returns the
  /// connection id (for [disconnect]) and the current snapshot.
  (int, RoomState) attach(Session session, PeerChannel channel) {
    final managed = _authenticated(session);
    final id = _nextConnectionId++;
    managed.peers[session.playerId] = _Peer(id, channel);
    return (id, managed.room.snapshot());
  }

  RoomState snapshot(Session session) =>
      _authenticated(session).room.snapshot();

  /// The socket [connectionId] of [session] is gone.
  void disconnect(Session session, int connectionId) {
    final managed = _rooms[session.roomCode];
    if (managed == null) return;
    final peer = managed.peers[session.playerId];
    if (peer == null || peer.connectionId != connectionId) return;
    managed.peers.remove(session.playerId);
    if (_markDisconnected(managed, session.playerId)) {
      _scheduleExpiry(managed, session);
    }
    _publish(session.roomCode);
  }

  /// The host app left (`away == true`) or came back (`false`) while the
  /// server process is still alive. Wi-Fi mode only.
  void setHostAway(String roomCode, bool away) {
    final managed = _rooms[roomCode];
    if (managed == null || managed.hostAway == away) return;
    managed.hostAway = away;
    final hostId = managed.room.hostId;
    if (away) {
      if (_markDisconnected(managed, hostId)) {
        final token = managed.tokens[hostId]!;
        _scheduleExpiry(
          managed,
          Session(roomCode: roomCode, playerId: hostId, reconnectToken: token),
        );
      }
      managed.hostAwayTimer = _timer(
        grace,
        () => closeRoom(roomCode, RoomClosedReason.hostLost),
      );
    } else {
      managed.hostAwayTimer?.cancel();
      managed.hostAwayTimer = null;
      managed.room.reconnect(hostId);
      _cancelGrace(managed, hostId);
    }
    _publish(roomCode);
  }

  bool isHostAway(String roomCode) => _rooms[roomCode]?.hostAway ?? false;

  /// Ends the room: every peer gets `room_closed(reason)` and is dropped.
  void closeRoom(String roomCode, RoomClosedReason reason) {
    final managed = _rooms.remove(roomCode);
    if (managed == null) return;
    managed.hostAwayTimer?.cancel();
    for (final timer in managed.graceTimers.values) {
      timer.cancel();
    }
    final frame = ServerFrames.roomClosed(reason);
    final peers = managed.peers.values.toList();
    managed.peers.clear();
    for (final peer in peers) {
      peer.channel.send(frame);
      peer.channel.dropped();
    }
    onRoomClosed?.call(reason);
  }

  /// Closes every room (server shutdown).
  void closeAll(RoomClosedReason reason) {
    for (final code in _rooms.keys.toList()) {
      closeRoom(code, reason);
    }
  }

  // ---- internals ----------------------------------------------------------

  /// Marks the player offline and opens the grace window if it is their turn.
  /// Returns whether a grace window was opened. A player that is already
  /// offline is left alone, so a second signal cannot restart the 20 s.
  bool _markDisconnected(_ManagedRoom managed, String playerId) {
    final before = managed.room.snapshot();
    final player = before.playerById(playerId);
    if (player == null || !player.connected) return false;
    try {
      managed.room.disconnect(playerId);
    } on RoomException {
      return false;
    }
    final wasCurrent =
        before.phase == Phase.waitingForSpin &&
        before.currentPlayerId == playerId;
    if (!wasCurrent) return false;
    try {
      managed.room.beginGrace(playerId, _clock() + grace.inMilliseconds);
      return true;
    } on RoomException {
      return false;
    }
  }

  void _scheduleExpiry(_ManagedRoom managed, Session session) {
    managed.graceTimers[session.playerId]?.cancel();
    managed.graceTimers[session.playerId] = _timer(
      grace,
      () => _expireCurrentPlayer(session),
    );
  }

  void _cancelGrace(_ManagedRoom managed, String playerId) {
    managed.graceTimers.remove(playerId)?.cancel();
  }

  void _expireCurrentPlayer(Session session) {
    final managed = _rooms[session.roomCode];
    if (managed == null) return;
    managed.graceTimers.remove(session.playerId);
    // A reconnect rotated the token: this timer belongs to an older session.
    if (managed.tokens[session.playerId] != session.reconnectToken) return;
    final before = jsonEncode(managed.room.snapshot().toJson());
    try {
      managed.room.expireCurrentPlayer(session.playerId);
    } on RoomException {
      return;
    }
    if (before != jsonEncode(managed.room.snapshot().toJson())) {
      _publish(session.roomCode);
    }
  }

  RoomState _mutate(
    Session session,
    void Function(Room room, String playerId) action,
  ) {
    final managed = _authenticated(session);
    // Host app is in the background: freeze the game for everybody.
    if (managed.hostAway) {
      throw RegistryException.fromRoom(RoomError.invalidPhase);
    }
    try {
      action(managed.room, session.playerId);
    } on RoomException catch (e) {
      throw RegistryException.fromRoom(e.error);
    }
    final snapshot = managed.room.snapshot();
    _publish(session.roomCode);
    return snapshot;
  }

  _ManagedRoom _authenticated(Session session) {
    final managed = _rooms[session.roomCode];
    if (managed == null) throw RegistryException.roomNotFound;
    if (managed.tokens[session.playerId] != session.reconnectToken) {
      throw RegistryException.invalidReconnect;
    }
    return managed;
  }

  void _publish(String roomCode) {
    final managed = _rooms[roomCode];
    if (managed == null) return;
    final frame = ServerFrames.roomState(managed.room.snapshot());
    for (final peer in managed.peers.values.toList()) {
      peer.channel.send(frame);
    }
  }

  String _newToken() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  String _nextRoomCode() {
    final taken = _rooms.keys.toSet();
    final custom = roomCode;
    if (custom != null) return custom(taken);
    const alphabet = '0123456789ABCDEF';
    while (true) {
      final code = List.generate(
        6,
        (_) => alphabet[_random.nextInt(alphabet.length)],
      ).join();
      if (!taken.contains(code)) return code;
    }
  }
}
