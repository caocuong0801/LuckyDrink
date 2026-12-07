import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/lan/invite.dart';
import 'package:luckydrink/lan/lan_connector.dart';
import 'package:luckydrink/net/transport.dart';

import '../support/fakes.dart';

const a = HostAddress('192.168.1.2', 47391);
const b = HostAddress('172.20.10.1', 47391);

void main() {
  test(
    'the first address that answers wins and later sockets are closed',
    () async {
      final opened = <String, FakeTransport>{};
      final connector = LanConnector(
        [a, b],
        connect: (url) async {
          if (url.host == a.ip) {
            await Future<void>.delayed(const Duration(milliseconds: 80));
          }
          return opened[url.host] = FakeTransport();
        },
      );
      final winner = await connector(Uri.parse('ws://ignored/ws'));
      expect(winner, same(opened[b.ip]));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(opened[a.ip]!.closedByClient, isTrue, reason: 'no stray socket');
      expect(connector.preferred, b, reason: 'reconnects try the winner first');
    },
  );

  test('refused connections are retried until the player taps Allow', () {
    fakeAsync((async) {
      var attempts = 0;
      final connector = LanConnector(
        [a],
        now: () => async.getClock(DateTime(2026)).now(),
        connect: (url) async {
          if (++attempts < 3) throw const FormatException('refused');
          return FakeTransport();
        },
      );
      SocketTransport? got;
      connector(Uri.parse('ws://x/ws')).then((t) => got = t);
      async.elapse(const Duration(seconds: 3));
      expect(attempts, 3);
      expect(got, isNotNull);
    });
  });

  test('gives up inside the deadline when nothing answers', () {
    fakeAsync((async) {
      final connector = LanConnector(
        [a, b],
        now: () => async.getClock(DateTime(2026)).now(),
        connect: (url) =>
            Future<SocketTransport>.error(const FormatException('unreachable')),
      );
      Object? error;
      connector(Uri.parse('ws://x/ws')).catchError((Object e) {
        error = e;
        return FakeTransport();
      });
      async.elapse(const Duration(seconds: 5));
      expect(error, isA<LanConnectException>());
    });
  });

  test('a connect that hangs is cut off at the deadline', () {
    fakeAsync((async) {
      final connector = LanConnector(
        [a],
        now: () => async.getClock(DateTime(2026)).now(),
        connect: (url) => Completer<SocketTransport>().future,
      );
      Object? error;
      connector(Uri.parse('ws://x/ws')).catchError((Object e) {
        error = e;
        return FakeTransport();
      });
      async.elapse(const Duration(seconds: 6));
      expect(error, isNotNull);
    });
  });
}
