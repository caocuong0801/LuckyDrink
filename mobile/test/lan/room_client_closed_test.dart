// Wi-Fi extension of RoomClient: `room_closed` and the host-loss countdown.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/protocol.dart';
import 'package:luckydrink/net/room_client.dart';

import '../support/fakes.dart';

class Rig {
  Rig({Duration? hostLossTimeout}) {
    client = RoomClient(
      url: Uri.parse('ws://test/ws'),
      credentials: store,
      backoff: (_) => const Duration(seconds: 1),
      hostLossTimeout: hostLossTimeout,
      connector: (url) async {
        connects++;
        if (refuse) throw const FormatException('refused');
        final t = FakeTransport(
          onSend: (t, frame) {
            t.serverSend(sessionFrame('ABC123', 'player-2', 'tok-$connects'));
            t.serverSend(
              roomStateFrame(
                players: const [
                  ('player-1', 'An', true),
                  ('player-2', 'B', true),
                ],
              ),
            );
          },
        );
        transports.add(t);
        return t;
      },
    );
  }

  final store = MemoryCredentialsStore();
  late final RoomClient client;
  final transports = <FakeTransport>[];
  int connects = 0;
  bool refuse = false;
}

Future<void> pump() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  test(
    'room_closed(host_ended): closed state, credentials gone, no reconnect',
    () async {
      final rig = Rig();
      expect(await rig.client.joinRoom('abc123', 'B'), isNull);
      expect(await rig.store.load(), isNotNull);

      final t = rig.transports.last;
      t.serverSend({'type': 'room_closed', 'reason': 'host_ended'});
      // The socket closing right after the frame must not start a reconnect.
      await t.serverClose();
      await pump();
      await Future<void>.delayed(const Duration(seconds: 2));

      final s = rig.client.state;
      expect(s.closedReason, RoomClosedReason.hostEnded);
      expect(s.session, isNull);
      expect(s.room, isNull);
      expect(s.status, ConnectionStatus.idle);
      expect(await rig.store.load(), isNull);
      expect(rig.connects, 1, reason: 'no reconnect after room_closed');
      await rig.client.dispose();
    },
  );

  test('room_closed(host_lost) carries its own reason', () async {
    final rig = Rig();
    await rig.client.joinRoom('ABC123', 'B');
    rig.transports.last.serverSend({
      'type': 'room_closed',
      'reason': 'host_lost',
    });
    await pump();
    expect(rig.client.state.closedReason, RoomClosedReason.hostLost);
    await rig.client.dispose();
  });

  test('acknowledgeClosed returns to a clean idle state', () async {
    final rig = Rig();
    await rig.client.joinRoom('ABC123', 'B');
    rig.transports.last.serverSend({
      'type': 'room_closed',
      'reason': 'host_ended',
    });
    await pump();
    rig.client.acknowledgeClosed();
    expect(rig.client.state.closedReason, isNull);
    expect(rig.client.state.session, isNull);
    await rig.client.dispose();
  });

  test('online mode (no hostLossTimeout) ignores room_closed-less drops: it '
      'keeps reconnecting forever', () {
    fakeAsync((async) {
      final rig = Rig();
      unawaited(rig.client.joinRoom('ABC123', 'B'));
      async.flushMicrotasks();
      rig.refuse = true;
      unawaited(rig.transports.last.serverClose());
      async.elapse(const Duration(minutes: 5));
      expect(rig.client.state.closedReason, isNull);
      expect(rig.client.state.status, ConnectionStatus.reconnecting);
      expect(rig.client.state.hostLossDeadline, isNull);
      unawaited(rig.client.dispose());
      async.flushMicrotasks();
    });
  });

  group('Wi-Fi host loss (20 s)', () {
    test('socket drop + no way back: gives up with host_lost after 20 s', () {
      fakeAsync((async) {
        final rig = Rig(hostLossTimeout: const Duration(seconds: 20));
        unawaited(rig.client.joinRoom('ABC123', 'B'));
        async.flushMicrotasks();
        rig.refuse = true;
        unawaited(rig.transports.last.serverClose());
        async.flushMicrotasks();

        expect(rig.client.state.status, ConnectionStatus.reconnecting);
        expect(rig.client.state.hostLossDeadline, isNotNull);

        async.elapse(const Duration(seconds: 19));
        expect(rig.client.state.closedReason, isNull);
        async.elapse(const Duration(seconds: 2));

        expect(rig.client.state.closedReason, RoomClosedReason.hostLost);
        expect(rig.client.state.session, isNull);
        final connectsAtClose = rig.connects;
        async.elapse(const Duration(seconds: 30));
        expect(rig.connects, connectsAtClose, reason: 'reconnect loop stopped');
        unawaited(rig.client.dispose());
        async.flushMicrotasks();
      });
    });

    test(
      'host back inside 20 s: reconnects and the countdown is cancelled',
      () {
        fakeAsync((async) {
          final rig = Rig(hostLossTimeout: const Duration(seconds: 20));
          unawaited(rig.client.joinRoom('ABC123', 'B'));
          async.flushMicrotasks();
          rig.refuse = true;
          unawaited(rig.transports.last.serverClose());
          async.elapse(const Duration(seconds: 8));
          rig.refuse = false;
          async.elapse(const Duration(seconds: 3));

          expect(rig.client.state.status, ConnectionStatus.connected);
          expect(rig.client.state.hostLossDeadline, isNull);
          async.elapse(const Duration(minutes: 1));
          expect(rig.client.state.closedReason, isNull);
          expect(rig.client.state.session, isNotNull);
          unawaited(rig.client.dispose());
          async.flushMicrotasks();
        });
      },
    );

    test('leaving cancels the countdown', () {
      fakeAsync((async) {
        final rig = Rig(hostLossTimeout: const Duration(seconds: 20));
        unawaited(rig.client.joinRoom('ABC123', 'B'));
        async.flushMicrotasks();
        rig.refuse = true;
        unawaited(rig.transports.last.serverClose());
        async.elapse(const Duration(seconds: 5));
        unawaited(rig.client.leave());
        async.elapse(const Duration(seconds: 60));
        expect(rig.client.state.closedReason, isNull);
        unawaited(rig.client.dispose());
        async.flushMicrotasks();
      });
    });
  });
}
