// Port of tests/room_flow.rs, plus the one Wi-Fi-only rule: the host role
// never moves.
import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/lan/room_engine.dart';
import 'package:luckydrink/net/protocol.dart';

Matcher throwsRoom(RoomError error) =>
    throwsA(isA<RoomException>().having((e) => e.error, 'error', error));

({Room room, String an, String binh, String chi}) threePlayers({
  bool transferHost = true,
}) {
  final room = Room('ABC123', 'An', transferHost: transferHost);
  final an = room.snapshot().hostId;
  final binh = room.addPlayer('Binh');
  final chi = room.addPlayer('Chi');
  return (room: room, an: an, binh: binh, chi: chi);
}

void main() {
  test('only host can start with at least two players', () {
    final room = Room('ABC123', 'An');
    final an = room.snapshot().hostId;
    expect(() => room.start(an), throwsRoom(RoomError.notEnoughPlayers));
    final binh = room.addPlayer('Binh');

    expect(() => room.start(binh), throwsRoom(RoomError.notHost));
    room.start(an);

    final state = room.snapshot();
    expect(state.phase, Phase.waitingForSpin);
    expect(state.currentPlayerId, an);
  });

  test('non-current player cannot spin; current player opens the result', () {
    final t = threePlayers();
    t.room.start(t.an);

    expect(
      () => t.room.spin(t.binh, 4),
      throwsRoom(RoomError.notCurrentPlayer),
    );
    t.room.spin(t.an, 4);

    final state = t.room.snapshot();
    expect(state.phase, Phase.resultOpen);
    expect(state.result!.segmentId, 'embarrassing_story');
  });

  test('only the spinner can dismiss and the turn advances', () {
    final t = threePlayers();
    t.room.start(t.an);
    t.room.spin(t.an, 0);

    expect(
      () => t.room.dismissResult(t.binh),
      throwsRoom(RoomError.notSpinner),
    );
    t.room.dismissResult(t.an);

    final state = t.room.snapshot();
    expect(state.phase, Phase.waitingForSpin);
    expect(state.currentPlayerId, t.binh);
    expect(state.result, isNull);
  });

  test('reconnect keeps the slot while the current player is in grace', () {
    final t = threePlayers();
    t.room.start(t.an);
    t.room.disconnect(t.an);
    t.room.reconnect(t.an);

    final state = t.room.snapshot();
    expect(state.currentPlayerId, t.an);
    expect([for (final p in state.players) p.id], [t.an, t.binh, t.chi]);
    expect(state.players[0].connected, isTrue);
  });

  test('expired current player is skipped; dropping during a result advances '
      'immediately', () {
    final t = threePlayers();
    t.room.start(t.an);
    t.room.disconnect(t.an);
    t.room.expireCurrentPlayer(t.an);
    expect(t.room.snapshot().currentPlayerId, t.binh);

    t.room.spin(t.binh, 1);
    t.room.disconnect(t.binh);
    final state = t.room.snapshot();
    expect(state.phase, Phase.waitingForSpin);
    expect(state.currentPlayerId, t.chi);
    expect(state.result, isNull);
  });

  test('reconnect after everybody was offline restores a current player', () {
    final t = threePlayers();
    t.room.start(t.an);
    t.room.disconnect(t.an);
    t.room.disconnect(t.binh);
    t.room.disconnect(t.chi);
    t.room.expireCurrentPlayer(t.an);
    expect(t.room.snapshot().currentPlayerId, isNull);

    t.room.reconnect(t.binh);
    expect(t.room.snapshot().currentPlayerId, t.binh);
    t.room.spin(t.binh, 0);
  });

  test('grace is visible, then cleared by reconnect or expiry', () {
    final t = threePlayers();
    t.room.start(t.an);
    t.room.disconnect(t.an);
    t.room.beginGrace(t.an, 123456);
    expect(t.room.snapshot().grace!.endsAtUnixMs, 123456);

    t.room.reconnect(t.an);
    expect(t.room.snapshot().grace, isNull);

    t.room.disconnect(t.an);
    t.room.beginGrace(t.an, 123457);
    t.room.expireCurrentPlayer(t.an);
    final state = t.room.snapshot();
    expect(state.grace, isNull);
    expect(state.currentPlayerId, t.binh);
  });

  test('online rule is unchanged: host role moves to the earliest connected '
      'player', () {
    final t = threePlayers();
    t.room.disconnect(t.an);
    expect(t.room.snapshot().hostId, t.binh);
  });

  test('Wi-Fi rule: when the host drops, host_id does not change', () {
    final t = threePlayers(transferHost: false);
    t.room.start(t.an);
    t.room.disconnect(t.an);
    final state = t.room.snapshot();
    expect(state.hostId, t.an);
    expect(state.playerById(t.an)!.connected, isFalse);
    expect(state.players[1].connected, isTrue);
  });

  test('8 players max and nobody joins after the start', () {
    final room = Room('ABC123', 'P1');
    for (var i = 2; i <= 8; i++) {
      room.addPlayer('P$i');
    }
    expect(() => room.addPlayer('P9'), throwsRoom(RoomError.roomFull));
    room.start('player-1');
    expect(() => room.addPlayer('P9'), throwsRoom(RoomError.alreadyStarted));
  });
}
