import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/net/protocol.dart';

/// `server_frames.jsonl` was captured from the real Rust server (PR #1,
/// fe10874): create_room, join_room, start_game, spin, dismiss_result, a
/// player dropping (grace) and an invalid frame.
void main() {
  final frames = File('test/fixtures/server_frames.jsonl')
      .readAsLinesSync()
      .where((l) => l.trim().isNotEmpty)
      .map(ServerMessage.parse)
      .toList();

  test('parses every captured server frame', () {
    expect(frames, hasLength(8));
    expect(frames.first, isA<SessionMessage>());
    expect(frames.last, isA<ErrorMessage>());
  });

  test('session frame', () {
    final s = (frames[0] as SessionMessage).session;
    expect(s.playerId, 'player-1');
    expect(s.roomCode, hasLength(6));
    expect(s.reconnectToken, isNotEmpty);
  });

  test('lobby room_state has join-ordered players and a 12-segment wheel', () {
    final room = (frames[2] as RoomStateMessage).state;
    expect(room.phase, Phase.lobby);
    expect(room.players.map((p) => p.name), ['An', 'Bình']);
    expect(room.currentPlayerId, isNull);
    expect(room.result, isNull);
    expect(room.grace, isNull);
    expect(room.wheel, hasLength(12));
    expect(room.hostId, 'player-1');
  });

  test('result_open carries spin_id, spinner_id, segment_id and challenge', () {
    final room = (frames[4] as RoomStateMessage).state;
    expect(room.phase, Phase.resultOpen);
    final result = room.result!;
    expect(result.spinId, 1);
    expect(result.spinnerId, 'player-1');
    expect(room.wheel.map((s) => s.id), contains(result.segmentId));
    expect(result.challenge, isNotEmpty);
  });

  test('grace deadline is exposed while the current player is offline', () {
    final room = (frames[6] as RoomStateMessage).state;
    expect(room.phase, Phase.waitingForSpin);
    expect(room.players[1].connected, isFalse);
    expect(room.grace!.playerId, 'player-2');
    expect(room.grace!.endsAtUnixMs, greaterThan(1700000000000));
  });

  test('error frame', () {
    final e = frames.last as ErrorMessage;
    expect(e.code, 'INVALID_MESSAGE');
  });

  test('rejects malformed frames and tolerates unknown types', () {
    expect(() => ServerMessage.parse('nope'), throwsFormatException);
    expect(() => ServerMessage.parse('[]'), throwsFormatException);
    expect(
      () => ServerMessage.parse('{"type":"room_state","state":{}}'),
      throwsFormatException,
    );
    expect(
      ServerMessage.parse('{"type":"future_thing"}'),
      isA<UnknownMessage>(),
    );
  });

  test('commands match the documented envelope', () {
    expect(
      Commands.createRoom('An'),
      '{"type":"create_room","display_name":"An"}',
    );
    expect(
      Commands.joinRoom('ABC123', 'Bình'),
      '{"type":"join_room","room_code":"ABC123","display_name":"Bình"}',
    );
    expect(
      Commands.reconnect(
        const Session(
          roomCode: 'ABC123',
          playerId: 'player-1',
          reconnectToken: 't',
        ),
      ),
      '{"type":"reconnect","room_code":"ABC123","player_id":"player-1","reconnect_token":"t"}',
    );
  });
}
