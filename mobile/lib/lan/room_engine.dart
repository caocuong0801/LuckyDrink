// Room rules for the Wi-Fi host. A 1:1 Dart port of `src/room.rs`: the same
// phases, the same errors, the same turn order and the same 12-segment wheel,
// so a Wi-Fi room behaves exactly like an online one.
//
// The only deliberate difference is [Room.transferHost]: the online server
// hands the host role to the earliest connected player when the host drops; a
// Wi-Fi room cannot (the server lives inside the host's app), so it keeps the
// original `host_id`.
import '../local/local_wheel.dart';
import '../net/protocol.dart';

const maxPlayers = 8;

enum RoomError {
  roomFull,
  alreadyStarted,
  notHost,
  notEnoughPlayers,
  invalidPhase,
  notCurrentPlayer,
  notSpinner,
  unknownPlayer,
  invalidSegment,
}

class RoomException implements Exception {
  const RoomException(this.error);
  final RoomError error;

  @override
  String toString() => 'RoomException($error)';
}

class _Player {
  _Player(this.id, this.name);
  final String id;
  final String name;
  bool connected = true;
}

class Room {
  Room(this.code, String hostName, {this.transferHost = true})
    : hostId = 'player-1' {
    _players.add(_Player(hostId, hostName));
  }

  final String code;

  /// Online mode: the host role follows the earliest connected player.
  /// Wi-Fi mode passes `false`: `host_id` never changes.
  final bool transferHost;

  String hostId;
  final _players = <_Player>[];
  Phase _phase = Phase.lobby;
  int? _currentIndex;
  SpinResult? _result;
  Grace? _grace;
  int _nextPlayerNumber = 2;
  int _nextSpinId = 1;

  String addPlayer(String name) {
    if (_phase != Phase.lobby) {
      throw const RoomException(RoomError.alreadyStarted);
    }
    if (_players.length == maxPlayers) {
      throw const RoomException(RoomError.roomFull);
    }
    final id = 'player-$_nextPlayerNumber';
    _nextPlayerNumber++;
    _players.add(_Player(id, name));
    return id;
  }

  void start(String actorId) {
    if (actorId != hostId) throw const RoomException(RoomError.notHost);
    if (_players.length < 2) {
      throw const RoomException(RoomError.notEnoughPlayers);
    }
    if (_phase != Phase.lobby) {
      throw const RoomException(RoomError.invalidPhase);
    }
    _phase = Phase.waitingForSpin;
    final first = _players.indexWhere((p) => p.connected);
    _currentIndex = first < 0 ? null : first;
  }

  void spin(String actorId, int segmentIndex) {
    if (_phase != Phase.waitingForSpin) {
      throw const RoomException(RoomError.invalidPhase);
    }
    if (_currentPlayerId != actorId) {
      throw const RoomException(RoomError.notCurrentPlayer);
    }
    if (segmentIndex < 0 || segmentIndex >= localWheel.length) {
      throw const RoomException(RoomError.invalidSegment);
    }
    final segment = localWheel[segmentIndex];
    _result = SpinResult(
      spinId: _nextSpinId,
      spinnerId: actorId,
      segmentId: segment.id,
      challenge: segment.groupText,
    );
    _nextSpinId++;
    _phase = Phase.resultOpen;
  }

  void dismissResult(String actorId) {
    final result = _result;
    if (result == null) throw const RoomException(RoomError.invalidPhase);
    if (result.spinnerId != actorId) {
      throw const RoomException(RoomError.notSpinner);
    }
    _result = null;
    _phase = Phase.waitingForSpin;
    _advanceTurn();
  }

  void disconnect(String playerId) {
    final player = _find(playerId);
    player.connected = false;
    if (transferHost && hostId == playerId) {
      final next = _players.where((p) => p.connected).firstOrNull;
      if (next != null) hostId = next.id;
    }
    if (_phase == Phase.resultOpen && _result?.spinnerId == playerId) {
      _result = null;
      _phase = Phase.waitingForSpin;
      _advanceTurn();
    }
  }

  void reconnect(String playerId) {
    final player = _find(playerId);
    player.connected = true;
    if (_grace?.playerId == playerId) _grace = null;
    if (_phase == Phase.waitingForSpin && _currentIndex == null) {
      final first = _players.indexWhere((p) => p.connected);
      _currentIndex = first < 0 ? null : first;
    }
  }

  void beginGrace(String playerId, int endsAtUnixMs) {
    final player = _find(playerId);
    if (_phase != Phase.waitingForSpin ||
        _currentPlayerId != playerId ||
        player.connected) {
      throw const RoomException(RoomError.invalidPhase);
    }
    _grace = Grace(playerId: playerId, endsAtUnixMs: endsAtUnixMs);
  }

  void expireCurrentPlayer(String playerId) {
    if (_currentPlayerId != playerId) return;
    final player = _find(playerId);
    if (_phase == Phase.waitingForSpin && !player.connected) _advanceTurn();
    if (_grace?.playerId == playerId) _grace = null;
  }

  RoomState snapshot() => RoomState(
    code: code,
    hostId: hostId,
    phase: _phase,
    players: [
      for (final p in _players)
        Player(id: p.id, name: p.name, connected: p.connected),
    ],
    currentPlayerId: _currentPlayerId,
    result: _result,
    wheel: [
      for (final s in localWheel)
        WheelSegment(id: s.id, challenge: s.groupText),
    ],
    grace: _grace,
  );

  _Player _find(String id) {
    for (final p in _players) {
      if (p.id == id) return p;
    }
    throw const RoomException(RoomError.unknownPlayer);
  }

  String? get _currentPlayerId {
    final i = _currentIndex;
    if (i == null || i >= _players.length) return null;
    return _players[i].id;
  }

  void _advanceTurn() {
    final current = _currentIndex;
    if (current == null) return;
    // Like the Rust server: skip *every* player that is offline right now.
    _currentIndex = null;
    for (var offset = 1; offset <= _players.length; offset++) {
      final index = (current + offset) % _players.length;
      if (_players[index].connected) {
        _currentIndex = index;
        return;
      }
    }
  }
}
