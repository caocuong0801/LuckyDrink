// Contract v1 wire models. Pure Dart: no Flutter imports, so the same code is
// used by the app, the unit tests and the headless bot in `tool/bot.dart`.
import 'dart:convert';

enum Phase {
  lobby,
  waitingForSpin,
  resultOpen;

  String get wire => switch (this) {
    Phase.lobby => 'lobby',
    Phase.waitingForSpin => 'waiting_for_spin',
    Phase.resultOpen => 'result_open',
  };

  static Phase parse(String? value) => switch (value) {
    'lobby' => Phase.lobby,
    'waiting_for_spin' => Phase.waitingForSpin,
    'result_open' => Phase.resultOpen,
    _ => throw FormatException('unknown phase: $value'),
  };
}

class Player {
  const Player({required this.id, required this.name, required this.connected});

  factory Player.fromJson(Map<String, dynamic> json) => Player(
    id: json['id'] as String,
    name: json['name'] as String,
    connected: json['connected'] as bool,
  );

  final String id;
  final String name;
  final bool connected;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'connected': connected,
  };
}

class WheelSegment {
  const WheelSegment({required this.id, required this.challenge});

  factory WheelSegment.fromJson(Map<String, dynamic> json) => WheelSegment(
    id: json['id'] as String,
    challenge: json['challenge'] as String,
  );

  final String id;
  final String challenge;

  Map<String, dynamic> toJson() => {'id': id, 'challenge': challenge};
}

class SpinResult {
  const SpinResult({
    required this.spinId,
    required this.spinnerId,
    required this.segmentId,
    required this.challenge,
  });

  factory SpinResult.fromJson(Map<String, dynamic> json) => SpinResult(
    spinId: (json['spin_id'] as num).toInt(),
    spinnerId: json['spinner_id'] as String,
    segmentId: json['segment_id'] as String,
    challenge: json['challenge'] as String,
  );

  final int spinId;
  final String spinnerId;
  final String segmentId;
  final String challenge;

  Map<String, dynamic> toJson() => {
    'spin_id': spinId,
    'spinner_id': spinnerId,
    'segment_id': segmentId,
    'challenge': challenge,
  };
}

class Grace {
  const Grace({required this.playerId, required this.endsAtUnixMs});

  factory Grace.fromJson(Map<String, dynamic> json) => Grace(
    playerId: json['player_id'] as String,
    endsAtUnixMs: (json['ends_at_unix_ms'] as num).toInt(),
  );

  final String playerId;
  final int endsAtUnixMs;

  Map<String, dynamic> toJson() => {
    'player_id': playerId,
    'ends_at_unix_ms': endsAtUnixMs,
  };
}

/// The complete server-owned room snapshot (`room_state.state`).
class RoomState {
  const RoomState({
    required this.code,
    required this.hostId,
    required this.phase,
    required this.players,
    required this.currentPlayerId,
    required this.result,
    required this.wheel,
    required this.grace,
  });

  factory RoomState.fromJson(Map<String, dynamic> json) => RoomState(
    code: json['code'] as String,
    hostId: json['host_id'] as String,
    phase: Phase.parse(json['phase'] as String?),
    players: [
      for (final p in json['players'] as List<dynamic>)
        Player.fromJson(p as Map<String, dynamic>),
    ],
    // `null` is a valid state (e.g. lobby, or everyone offline).
    currentPlayerId: json['current_player_id'] as String?,
    result: json['result'] == null
        ? null
        : SpinResult.fromJson(json['result'] as Map<String, dynamic>),
    wheel: [
      for (final s in json['wheel'] as List<dynamic>)
        WheelSegment.fromJson(s as Map<String, dynamic>),
    ],
    grace: json['grace'] == null
        ? null
        : Grace.fromJson(json['grace'] as Map<String, dynamic>),
  );

  final String code;
  final String hostId;
  final Phase phase;
  final List<Player> players; // join order
  final String? currentPlayerId;
  final SpinResult? result;
  final List<WheelSegment> wheel;
  final Grace? grace;

  /// The exact `room_state.state` object the Rust server sends.
  Map<String, dynamic> toJson() => {
    'code': code,
    'host_id': hostId,
    'phase': phase.wire,
    'players': [for (final p in players) p.toJson()],
    'current_player_id': currentPlayerId,
    'result': result?.toJson(),
    'wheel': [for (final w in wheel) w.toJson()],
    'grace': grace?.toJson(),
  };

  Player? playerById(String? id) {
    if (id == null) return null;
    for (final p in players) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// Credentials returned by the server's `session` frame and persisted locally.
class Session {
  const Session({
    required this.roomCode,
    required this.playerId,
    required this.reconnectToken,
  });

  factory Session.fromJson(Map<String, dynamic> json) => Session(
    roomCode: json['room_code'] as String,
    playerId: json['player_id'] as String,
    reconnectToken: json['reconnect_token'] as String,
  );

  final String roomCode;
  final String playerId;
  final String reconnectToken;
}

sealed class ServerMessage {
  const ServerMessage();

  /// Throws [FormatException] for anything that is not a valid v1 frame.
  static ServerMessage parse(String frame) {
    final Object? decoded;
    try {
      decoded = jsonDecode(frame);
    } on FormatException {
      throw FormatException('server frame is not JSON: $frame');
    }
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('server frame is not an object: $frame');
    }
    try {
      switch (decoded['type']) {
        case 'session':
          return SessionMessage(Session.fromJson(decoded));
        case 'room_state':
          return RoomStateMessage(
            RoomState.fromJson(decoded['state'] as Map<String, dynamic>),
          );
        case 'room_closed':
          return RoomClosedMessage(
            RoomClosedReason.parse(decoded['reason'] as String?),
          );
        case 'error':
          return ErrorMessage(
            code: decoded['code'] as String,
            message: decoded['message'] as String? ?? '',
          );
        default:
          return UnknownMessage(decoded['type']?.toString() ?? '');
      }
    } on TypeError catch (e) {
      throw FormatException('malformed ${decoded['type']} frame: $e');
    }
  }
}

class SessionMessage extends ServerMessage {
  const SessionMessage(this.session);
  final Session session;
}

class RoomStateMessage extends ServerMessage {
  const RoomStateMessage(this.state);
  final RoomState state;
}

class ErrorMessage extends ServerMessage {
  const ErrorMessage({required this.code, required this.message});
  final String code;
  final String message;
}

/// Why a Wi-Fi room ended. Only the in-app host server sends `room_closed`
/// (an extension of Contract v1); the Rust server never does, and older
/// clients ignore it as an [UnknownMessage].
enum RoomClosedReason {
  /// The host left the room or ended the game on purpose.
  hostEnded('host_ended'),

  /// The host went away (app in background, crash, lost network) for too long.
  hostLost('host_lost');

  const RoomClosedReason(this.wire);
  final String wire;

  static RoomClosedReason parse(String? value) => value == 'host_ended'
      ? RoomClosedReason.hostEnded
      : RoomClosedReason.hostLost;
}

class RoomClosedMessage extends ServerMessage {
  const RoomClosedMessage(this.reason);
  final RoomClosedReason reason;
}

class UnknownMessage extends ServerMessage {
  const UnknownMessage(this.type);
  final String type;
}

/// Stable error codes of Contract v1 that the client reacts to.
abstract final class ErrorCodes {
  static const roomNotFound = 'ROOM_NOT_FOUND';
  static const invalidReconnect = 'INVALID_RECONNECT';
  // Client-side pseudo codes (never sent by the server).
  static const connectionFailed = 'CONNECTION_FAILED';
  static const connectionClosed = 'CONNECTION_CLOSED';
  static const notConnected = 'NOT_CONNECTED';
}

/// Client → server frames.
abstract final class Commands {
  static String createRoom(String displayName) =>
      jsonEncode({'type': 'create_room', 'display_name': displayName});

  static String joinRoom(String roomCode, String displayName) => jsonEncode({
    'type': 'join_room',
    'room_code': roomCode,
    'display_name': displayName,
  });

  static String reconnect(Session s) => jsonEncode({
    'type': 'reconnect',
    'room_code': s.roomCode,
    'player_id': s.playerId,
    'reconnect_token': s.reconnectToken,
  });

  static const startGame = '{"type":"start_game"}';
  static const spin = '{"type":"spin"}';
  static const dismissResult = '{"type":"dismiss_result"}';
}
