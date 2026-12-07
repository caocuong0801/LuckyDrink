// Port of tests/protocol_flow.rs against the Dart registry, plus the Wi-Fi
// host-absence rules. Timers run on `fake_async`, so the 20 s windows are
// instant and exact.
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/lan/host_registry.dart';
import 'package:luckydrink/net/protocol.dart';

class Peer implements PeerChannel {
  final frames = <Map<String, dynamic>>[];
  bool wasDropped = false;

  @override
  void send(String frame) =>
      frames.add(jsonDecode(frame) as Map<String, dynamic>);

  @override
  void dropped() => wasDropped = true;

  Iterable<Map<String, dynamic>> get states => frames
      .where((f) => f['type'] == 'room_state')
      .map((f) => f['state'] as Map<String, dynamic>);
  Map<String, dynamic> get lastState => states.last;
  List<String> get types => [for (final f in frames) f['type'] as String];
}

Matcher throwsCode(String code) =>
    throwsA(isA<RegistryException>().having((e) => e.code, 'code', code));

({HostRegistry registry, Session host, Session guest}) started({
  bool transferHost = false,
  Clock? clock,
}) {
  final registry = HostRegistry(transferHost: transferHost, clock: clock);
  final host = registry.createRoom('An');
  final guest = registry.joinRoom(host.roomCode, 'Bình');
  registry.startGame(host);
  return (registry: registry, host: host, guest: guest);
}

void main() {
  test('frames use the Contract v1 envelope with stable error codes', () {
    expect(
      ServerFrames.error('ROOM_FULL', 'Phòng đã đủ 8 người'),
      '{"type":"error","code":"ROOM_FULL","message":"Phòng đã đủ 8 người"}',
    );
    expect(Phase.waitingForSpin.wire, 'waiting_for_spin');
    expect(
      ServerFrames.roomClosed(RoomClosedReason.hostEnded),
      '{"type":"room_closed","reason":"host_ended"}',
    );
    expect(
      ServerFrames.roomClosed(RoomClosedReason.hostLost),
      '{"type":"room_closed","reason":"host_lost"}',
    );
    for (final (code, make) in <(String, RegistryException)>[
      ('ROOM_NOT_FOUND', RegistryException.roomNotFound),
      ('INVALID_RECONNECT', RegistryException.invalidReconnect),
    ]) {
      expect(make.code, code);
    }
  });

  test('every Rust error code is produced', () {
    final r = HostRegistry();
    expect(() => r.joinRoom('NOPE00', 'x'), throwsCode('ROOM_NOT_FOUND'));
    final host = r.createRoom('An');
    expect(() => r.startGame(host), throwsCode('NOT_ENOUGH_PLAYERS'));
    final guest = r.joinRoom(host.roomCode, 'B');
    expect(() => r.startGame(guest), throwsCode('NOT_HOST'));
    expect(() => r.spin(host), throwsCode('INVALID_PHASE'));
    for (var i = 3; i <= 8; i++) {
      r.joinRoom(host.roomCode, 'P$i');
    }
    expect(() => r.joinRoom(host.roomCode, 'P9'), throwsCode('ROOM_FULL'));
    r.startGame(host);
    expect(
      () => r.joinRoom(host.roomCode, 'late'),
      throwsCode('GAME_ALREADY_STARTED'),
    );
    expect(() => r.spin(guest), throwsCode('NOT_YOUR_TURN'));
    r.spin(host, segment: 0);
    expect(() => r.dismissResult(guest), throwsCode('NOT_RESULT_OWNER'));
    final stale = Session(
      roomCode: host.roomCode,
      playerId: host.playerId,
      reconnectToken: 'wrong',
    );
    expect(() => r.spin(stale), throwsCode('INVALID_RECONNECT'));
  });

  test(
    'registry rejects an invalid actor and broadcasts authoritative state',
    () {
      final registry = HostRegistry();
      final host = registry.createRoom('An');
      final guest = registry.joinRoom(host.roomCode, 'Bình');

      expect(registry.startGame(host).phase, Phase.waitingForSpin);
      expect(() => registry.spin(guest), throwsCode('NOT_YOUR_TURN'));
      final opened = registry.spin(host, segment: 2);
      expect(opened.phase, Phase.resultOpen);
      expect(opened.result!.spinnerId, host.playerId);
      expect(
        () => registry.dismissResult(guest),
        throwsCode('NOT_RESULT_OWNER'),
      );

      final peer = Peer();
      registry.attach(host, peer);
      registry.dismissResult(host);
      expect(peer.lastState['phase'], 'waiting_for_spin');
      expect(peer.lastState['current_player_id'], guest.playerId);
    },
  );

  test('reconnect rotates the token and revokes the old session', () {
    final t = started();
    final oldPeer = Peer();
    t.registry.attach(t.host, oldPeer);

    final resumed = t.registry.reconnect(
      t.host.roomCode,
      t.host.playerId,
      t.host.reconnectToken,
    );
    expect(resumed.reconnectToken, isNot(t.host.reconnectToken));
    expect(oldPeer.wasDropped, isTrue, reason: 'old peer must be dropped');
    expect(() => t.registry.spin(t.host), throwsCode('INVALID_RECONNECT'));
    expect(t.registry.spin(resumed).phase, Phase.resultOpen);
    expect(
      () => t.registry.reconnect(t.host.roomCode, t.host.playerId, 'x'),
      throwsCode('INVALID_RECONNECT'),
    );
  });

  test('disconnect exposes the grace window and reconnect clears it', () {
    var now = 1000000;
    final t = started(clock: () => now);
    final (connectionId, _) = t.registry.attach(t.host, Peer());

    t.registry.disconnect(t.host, connectionId);
    final during = t.registry.snapshot(t.host);
    expect(during.grace!.playerId, t.host.playerId);
    expect(during.grace!.endsAtUnixMs, now + 20000);

    final resumed = t.registry.reconnect(
      t.host.roomCode,
      t.host.playerId,
      t.host.reconnectToken,
    );
    expect(t.registry.snapshot(resumed).grace, isNull);
  });

  test('a stale connection closing does not drop the new session', () {
    final t = started();
    final (oldConnection, _) = t.registry.attach(t.host, Peer());
    final resumed = t.registry.reconnect(
      t.host.roomCode,
      t.host.playerId,
      t.host.reconnectToken,
    );
    t.registry.attach(resumed, Peer());

    t.registry.disconnect(t.host, oldConnection);
    final state = t.registry.snapshot(resumed);
    expect(state.players.every((p) => p.connected), isTrue);
    expect(state.grace, isNull);
  });

  group('turn timing (fake clock)', () {
    test('a silent current player is skipped after exactly 20 s', () {
      fakeAsync((async) {
        final t = started();
        final (hostConn, _) = t.registry.attach(t.host, Peer());
        final guestPeer = Peer();
        t.registry.attach(t.guest, guestPeer);

        t.registry.disconnect(t.host, hostConn);
        expect(guestPeer.lastState['grace'], isNotNull);
        async.elapse(const Duration(seconds: 19, milliseconds: 900));
        expect(guestPeer.lastState['current_player_id'], t.host.playerId);

        async.elapse(const Duration(milliseconds: 200));
        expect(guestPeer.lastState['current_player_id'], t.guest.playerId);
        expect(guestPeer.lastState['grace'], isNull);
      });
    });

    test('coming back inside 20 s keeps the turn', () {
      fakeAsync((async) {
        final t = started();
        final (hostConn, _) = t.registry.attach(t.host, Peer());
        t.registry.disconnect(t.host, hostConn);
        async.elapse(const Duration(seconds: 10));
        final resumed = t.registry.reconnect(
          t.host.roomCode,
          t.host.playerId,
          t.host.reconnectToken,
        );
        async.elapse(const Duration(seconds: 30));
        expect(t.registry.snapshot(resumed).currentPlayerId, t.host.playerId);
      });
    });

    test('the spinner dropping with the popup open advances at once', () {
      fakeAsync((async) {
        final t = started();
        final (hostConn, _) = t.registry.attach(t.host, Peer());
        t.registry.spin(t.host, segment: 3);
        t.registry.disconnect(t.host, hostConn);
        final state = t.registry.snapshot(t.guest);
        expect(state.phase, Phase.waitingForSpin);
        expect(state.currentPlayerId, t.guest.playerId);
        expect(state.result, isNull);
      });
    });
  });

  group('Wi-Fi host absence', () {
    test(
      'when the host drops, host_id stays and the guests see connected:false',
      () {
        final t = started();
        final guestPeer = Peer();
        t.registry.attach(t.guest, guestPeer);
        final (hostConn, _) = t.registry.attach(t.host, Peer());

        t.registry.disconnect(t.host, hostConn);
        final state = guestPeer.lastState;
        expect(state['host_id'], t.host.playerId);
        final host = (state['players'] as List).first as Map;
        expect(host['connected'], false);
      },
    );

    test('host in the background: commands are refused with INVALID_PHASE', () {
      fakeAsync((async) {
        final t = started();
        final guestPeer = Peer();
        t.registry.attach(t.guest, guestPeer);
        t.registry.setHostAway(t.host.roomCode, true);

        final host = (guestPeer.lastState['players'] as List).first as Map;
        expect(host['connected'], false);
        expect(() => t.registry.spin(t.host), throwsCode('INVALID_PHASE'));
        expect(() => t.registry.spin(t.guest), throwsCode('INVALID_PHASE'));
        expect(t.registry.isHostAway(t.host.roomCode), isTrue);
      });
    });

    test('host back inside 20 s: the room continues in the same state', () {
      fakeAsync((async) {
        final closed = <RoomClosedReason>[];
        final registry = HostRegistry(onRoomClosed: closed.add);
        final host = registry.createRoom('An');
        final guest = registry.joinRoom(host.roomCode, 'Bình');
        registry.startGame(host);
        final guestPeer = Peer();
        registry.attach(guest, guestPeer);

        registry.setHostAway(host.roomCode, true);
        async.elapse(const Duration(seconds: 15));
        registry.setHostAway(host.roomCode, false);
        async.elapse(const Duration(seconds: 60));

        expect(closed, isEmpty);
        final state = registry.snapshot(guest);
        expect(state.hostId, host.playerId);
        expect(state.playerById(host.playerId)!.connected, isTrue);
        expect(state.currentPlayerId, host.playerId, reason: 'turn kept');
        expect(registry.spin(host, segment: 1).phase, Phase.resultOpen);
      });
    });

    test('host away for 20 s: room_closed(host_lost) to every guest', () {
      fakeAsync((async) {
        final closed = <RoomClosedReason>[];
        final registry = HostRegistry(onRoomClosed: closed.add);
        final host = registry.createRoom('An');
        final guest = registry.joinRoom(host.roomCode, 'Bình');
        final guestPeer = Peer();
        registry.attach(guest, guestPeer);

        registry.setHostAway(host.roomCode, true);
        async.elapse(const Duration(seconds: 19));
        expect(guestPeer.types, isNot(contains('room_closed')));
        async.elapse(const Duration(seconds: 2));

        expect(guestPeer.frames.last, {
          'type': 'room_closed',
          'reason': 'host_lost',
        });
        expect(guestPeer.wasDropped, isTrue);
        expect(closed, [RoomClosedReason.hostLost]);
        expect(registry.hasRooms, isFalse);
        expect(
          () => registry.reconnect(
            host.roomCode,
            guest.playerId,
            guest.reconnectToken,
          ),
          throwsCode('ROOM_NOT_FOUND'),
        );
      });
    });

    test('host ends the room: room_closed(host_ended) and no timers left', () {
      fakeAsync((async) {
        final registry = HostRegistry();
        final host = registry.createRoom('An');
        final guest = registry.joinRoom(host.roomCode, 'Bình');
        registry.startGame(host);
        final guestPeer = Peer();
        final hostPeer = Peer();
        registry.attach(guest, guestPeer);
        registry.attach(host, hostPeer);

        registry.closeRoom(host.roomCode, RoomClosedReason.hostEnded);

        expect(guestPeer.frames.last['reason'], 'host_ended');
        expect(hostPeer.frames.last['reason'], 'host_ended');
        expect(guestPeer.wasDropped && hostPeer.wasDropped, isTrue);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a second "away" signal does not restart the grace window', () {
      fakeAsync((async) {
        final t = started();
        final (hostConn, _) = t.registry.attach(t.host, Peer());
        t.registry.setHostAway(t.host.roomCode, true);
        final endsAt = t.registry.snapshot(t.guest).grace!.endsAtUnixMs;
        async.elapse(const Duration(seconds: 5));
        // The host's own loopback socket closes after the app was suspended.
        t.registry.disconnect(t.host, hostConn);
        expect(t.registry.snapshot(t.guest).grace!.endsAtUnixMs, endsAt);
      });
    });
  });
}
