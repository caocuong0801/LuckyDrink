import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/protocol.dart';
import 'package:luckydrink/net/room_client.dart';

import 'support/fakes.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

class Harness {
  Harness({this.script}) {
    client = RoomClient(
      url: Uri.parse('ws://test/ws'),
      credentials: store,
      backoff: (_) => Duration.zero,
      connector: (url) async {
        if (failConnects > 0) {
          failConnects--;
          throw const FormatException('refused');
        }
        final t = FakeTransport(onSend: script?.call(this));
        transports.add(t);
        return t;
      },
    );
  }

  final store = MemoryCredentialsStore();
  late final RoomClient client;
  final transports = <FakeTransport>[];
  int failConnects = 0;
  int tokenCounter = 0;

  /// Default server behaviour: accept first frames, hand out rotating tokens.
  void Function(FakeTransport, Map<String, dynamic>) Function(Harness)? script;

  FakeTransport get last => transports.last;
}

void Function(FakeTransport, Map<String, dynamic>) happyServer(Harness h) {
  return (t, frame) {
    switch (frame['type']) {
      case 'create_room':
        t.serverSend(
          sessionFrame('ABC123', 'player-1', 'tok-${++h.tokenCounter}'),
        );
        t.serverSend(roomStateFrame());
      case 'join_room':
        t.serverSend(
          sessionFrame(
            frame['room_code'] as String,
            'player-2',
            'tok-${++h.tokenCounter}',
          ),
        );
        t.serverSend(
          roomStateFrame(
            players: const [
              ('player-1', 'An', true),
              ('player-2', 'Bình', true),
            ],
          ),
        );
      case 'reconnect':
        if (frame['reconnect_token'] == 'stale') {
          t.serverSend({
            'type': 'error',
            'code': 'INVALID_RECONNECT',
            'message': 'Phiên kết nối lại không hợp lệ',
          });
          t.serverClose();
          return;
        }
        t.serverSend(
          sessionFrame(
            frame['room_code'] as String,
            frame['player_id'] as String,
            'tok-${++h.tokenCounter}',
          ),
        );
        t.serverSend(
          roomStateFrame(
            phase: 'waiting_for_spin',
            current: 'player-1',
            players: const [
              ('player-1', 'An', true),
              ('player-2', 'Bình', true),
            ],
          ),
        );
    }
  };
}

void main() {
  test('createRoom persists the session and goes connected', () async {
    final h = Harness(script: happyServer);
    final error = await h.client.createRoom('An');
    expect(error, isNull);
    await settle();
    expect(h.client.state.status, ConnectionStatus.connected);
    expect(h.client.state.room!.code, 'ABC123');
    expect(h.store.session!.reconnectToken, 'tok-1');
    expect(h.transports.single.sent.single, {
      'type': 'create_room',
      'display_name': 'An',
    });
  });

  test('joinRoom uppercases and strips the typed code', () async {
    final h = Harness(script: happyServer);
    await h.client.joinRoom(' abc-123 ', 'Bình');
    expect(h.transports.single.sent.single['room_code'], 'ABC123');
  });

  test(
    'server error on the first frame is returned and nothing is stored',
    () async {
      final h = Harness(
        script: (_) => (t, frame) {
          t.serverSend({
            'type': 'error',
            'code': 'ROOM_FULL',
            'message': 'Phòng đã đủ 8 người',
          });
          t.serverClose();
        },
      );
      final error = await h.client.joinRoom('ABC123', 'Bình');
      expect(error!.code, 'ROOM_FULL');
      await settle();
      expect(h.client.state.status, ConnectionStatus.idle);
      expect(h.store.session, isNull);
      expect(h.transports, hasLength(1)); // no reconnect loop after an error
    },
  );

  test('unreachable server reports CONNECTION_FAILED', () async {
    final h = Harness(script: happyServer)..failConnects = 1;
    final error = await h.client.createRoom('An');
    expect(error!.code, ErrorCodes.connectionFailed);
    expect(h.client.state.status, ConnectionStatus.idle);
  });

  test('socket drop reconnects with the stored token and rotates it', () async {
    final h = Harness(script: happyServer);
    await h.client.createRoom('An');
    await settle();
    final first = h.last;
    await first.serverClose();
    await settle();
    await settle();
    expect(h.transports, hasLength(2));
    expect(h.last.sent.single, {
      'type': 'reconnect',
      'room_code': 'ABC123',
      'player_id': 'player-1',
      'reconnect_token': 'tok-1',
    });
    expect(h.client.state.status, ConnectionStatus.connected);
    expect(h.store.session!.reconnectToken, 'tok-2');
    // The superseded socket closing again must NOT start another reconnect.
    await settle();
    expect(h.transports, hasLength(2));
  });

  test('keeps retrying with backoff while the network is down', () async {
    final h = Harness(script: happyServer);
    await h.client.createRoom('An');
    await settle();
    h.failConnects = 3;
    await h.last.serverClose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(h.client.state.status, ConnectionStatus.connected);
    expect(h.transports, hasLength(2));
  });

  test(
    'INVALID_RECONNECT while resuming clears credentials and surfaces it',
    () async {
      final h = Harness(script: happyServer);
      await h.store.save(
        const Session(
          roomCode: 'ABC123',
          playerId: 'player-1',
          reconnectToken: 'stale',
        ),
      );
      final errors = <ClientError>[];
      h.client.errors.listen(errors.add);
      expect(await h.client.tryResume(), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(h.store.session, isNull);
      expect(h.client.state.status, ConnectionStatus.idle);
      expect(h.client.state.session, isNull);
      expect(errors.single.code, ErrorCodes.invalidReconnect);
      expect(h.transports, hasLength(1));
    },
  );

  test('tryResume restores the room from stored credentials', () async {
    final h = Harness(script: happyServer);
    await h.store.save(
      const Session(
        roomCode: 'ABC123',
        playerId: 'player-1',
        reconnectToken: 'good',
      ),
    );
    expect(await h.client.tryResume(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(h.client.state.status, ConnectionStatus.connected);
    expect(h.client.state.room!.phase, Phase.waitingForSpin);
    expect(h.store.session!.reconnectToken, 'tok-1');
  });

  test(
    'actions while disconnected are not sent and report NOT_CONNECTED',
    () async {
      final h = Harness(script: happyServer);
      await h.client.createRoom('An');
      await settle();
      h.failConnects = 1000;
      await h.last.serverClose();
      await settle();
      final errors = <ClientError>[];
      h.client.errors.listen(errors.add);
      final before = h.last.sent.length;
      h.client.spin();
      await settle();
      expect(errors.single.code, ErrorCodes.notConnected);
      expect(h.last.sent.length, before);
      await h.client.dispose();
    },
  );

  group('animateSpinId', () {
    Future<Harness> connected() async {
      final h = Harness(script: happyServer);
      await h.client.createRoom('An');
      await settle();
      return h;
    }

    test('a result that appears live is animated once', () async {
      final h = await connected();
      h.last.serverSend(
        roomStateFrame(
          phase: 'waiting_for_spin',
          current: 'player-1',
          players: const [('player-1', 'An', true), ('player-2', 'Bình', true)],
        ),
      );
      h.last.serverSend(
        roomStateFrame(
          phase: 'result_open',
          current: 'player-1',
          result: resultJson(1, 'player-1', 'fun_rule'),
          players: const [('player-1', 'An', true), ('player-2', 'Bình', true)],
        ),
      );
      await settle();
      expect(h.client.state.animateSpinId, 1);
      h.last.serverSend(
        roomStateFrame(
          phase: 'waiting_for_spin',
          current: 'player-2',
          players: const [('player-1', 'An', true), ('player-2', 'Bình', true)],
        ),
      );
      await settle();
      expect(h.client.state.animateSpinId, isNull);
    });

    test('a result first seen on (re)connect is not animated', () async {
      final h = Harness(
        script: (_) => (t, frame) {
          t.serverSend(sessionFrame('ABC123', 'player-2', 'tok'));
          t.serverSend(
            roomStateFrame(
              phase: 'result_open',
              current: 'player-1',
              result: resultJson(7, 'player-1', 'sing_a_line'),
              players: const [
                ('player-1', 'An', true),
                ('player-2', 'Bình', true),
              ],
            ),
          );
        },
      );
      await h.client.joinRoom('ABC123', 'Bình');
      await settle();
      expect(h.client.state.room!.result!.spinId, 7);
      expect(h.client.state.animateSpinId, isNull);
    });

    test('current_player_id null is a valid state', () async {
      final h = await connected();
      h.last.serverSend(
        roomStateFrame(
          phase: 'waiting_for_spin',
          current: null,
          players: const [('player-1', 'An', false)],
        ),
      );
      await settle();
      expect(h.client.state.room!.currentPlayerId, isNull);
      expect(h.client.state.isMyTurn, isFalse);
    });
  });

  test('leave clears credentials and returns to idle', () async {
    final h = Harness(script: happyServer);
    await h.client.createRoom('An');
    await settle();
    await h.client.leave();
    expect(h.store.session, isNull);
    expect(h.client.state.status, ConnectionStatus.idle);
    expect(h.client.state.room, isNull);
    await h.last.serverClose();
    await settle();
    expect(h.transports, hasLength(1)); // leaving must not trigger reconnect
  });
}
