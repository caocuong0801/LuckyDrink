// Three real RoomClients against a real server, run twice with the same tests:
//
//  1. the in-app Dart host server (`lib/lan`), started inside the test on
//     127.0.0.1 with an OS-chosen port: always runs.
//  2. the Rust server (PR #1), only when you point the test at one:
//
//       cargo run --bin luckydrink-server &           # in the repo root
//       LUCKYDRINK_E2E_URL=ws://127.0.0.1:3000/ws flutter test test/e2e_server_test.dart
//
// Passing the same suite on both is the strongest evidence that the Dart
// server speaks exactly the same Contract v1. Each run takes ~30 s (one test
// waits out the 20 s reconnect grace).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/lan/host_server.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/protocol.dart';
import 'package:luckydrink/net/room_client.dart';
import 'package:luckydrink/net/transport.dart';

final _rustUrl = Platform.environment['LUCKYDRINK_E2E_URL'];

/// The server under test; set by the enclosing group.
late Uri _target;

/// Real sockets, but the test can sever them and block reconnects.
class Net {
  final transports = <SocketTransport>[];
  bool blocked = false;

  Future<SocketTransport> connect(Uri url) async {
    if (blocked) throw const SocketException('blocked by test');
    final t = await IoSocketTransport.connect(url);
    transports.add(t);
    return t;
  }

  Future<void> sever() => transports.last.close();
}

class Player {
  Player(this.name) {
    client = RoomClient(
      url: _target,
      credentials: MemoryCredentialsStore(),
      connector: net.connect,
      backoff: (_) => const Duration(milliseconds: 200),
    );
    client.errors.listen(errors.add);
  }

  final String name;
  final net = Net();
  late final RoomClient client;
  final errors = <ClientError>[];

  ClientState get s => client.state;
  RoomState get room => s.room!;

  Future<void> until(
    bool Function(Player p) test, {
    Duration timeout = const Duration(seconds: 10),
    String? why,
  }) async {
    final end = DateTime.now().add(timeout);
    while (!test(this)) {
      if (DateTime.now().isAfter(end)) {
        fail(
          '$name timed out waiting for ${why ?? 'condition'}; '
          'phase=${s.room?.phase} current=${s.room?.currentPlayerId} '
          'status=${s.status}',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<ClientError> nextError(void Function() trigger) async {
    final next = client.errors.first.timeout(const Duration(seconds: 5));
    trigger();
    return next;
  }
}

void main() {
  late Player an, binh, chi;

  Future<void> startRoom() async {
    an = Player('An');
    binh = Player('Bình');
    chi = Player('Chi');
    expect(await an.client.createRoom('An'), isNull);
    final code = an.s.session!.roomCode;
    expect(await binh.client.joinRoom(code, 'Bình'), isNull);
    expect(await chi.client.joinRoom(code.toLowerCase(), 'Chi'), isNull);
    for (final p in [an, binh, chi]) {
      await p.until((p) => p.s.room?.players.length == 3, why: '3 players');
    }
    an.client.startGame();
    for (final p in [an, binh, chi]) {
      await p.until(
        (p) => p.s.room?.phase == Phase.waitingForSpin,
        why: 'game start',
      );
    }
  }

  tearDown(() async {
    for (final p in [an, binh, chi]) {
      await p.client.dispose();
    }
  });

  void suite() {
    {
      test('lobby, turn order, shared result, only the spinner dismisses, wrap-around', () async {
        an = Player('An');
        binh = Player('Bình');
        chi = Player('Chi');
        await an.client.createRoom('An');
        final code = an.s.session!.roomCode;
        expect(code, matches(RegExp(r'^[0-9A-F]{6}$')));
        await binh.client.joinRoom(code, 'Bình');
        await chi.client.joinRoom(code, 'Chi');
        for (final p in [an, binh, chi]) {
          await p.until((p) => p.s.room?.players.length == 3);
          expect(p.room.players.map((x) => x.name), [
            'An',
            'Bình',
            'Chi',
          ], reason: 'join order is identical on every device');
          expect(p.room.phase, Phase.lobby);
        }

        // Lobby guards.
        expect((await binh.nextError(binh.client.startGame)).code, 'NOT_HOST');

        an.client.startGame();
        for (final p in [an, binh, chi]) {
          await p.until((p) => p.s.room?.phase == Phase.waitingForSpin);
          expect(p.room.currentPlayerId, an.s.myPlayerId);
        }

        // A late joiner is refused with a clear code.
        final late = Player('Muộn');
        expect(
          (await late.client.joinRoom(code, 'Muộn'))!.code,
          'GAME_ALREADY_STARTED',
        );
        await late.client.dispose();

        // Two full laps: An, Bình, Chi, An, Bình, Chi.
        final order = [an, binh, chi, an, binh, chi];
        for (var i = 0; i < order.length; i++) {
          final spinner = order[i];
          final viewers = [an, binh, chi].where((p) => p != spinner).toList();
          for (final p in [an, binh, chi]) {
            await p.until(
              (p) => p.s.room?.currentPlayerId == spinner.s.myPlayerId,
              why: 'turn of ${spinner.name}',
            );
          }
          expect(
            (await viewers.first.nextError(viewers.first.client.spin)).code,
            'NOT_YOUR_TURN',
          );
          spinner.client.spin();
          for (final p in [an, binh, chi]) {
            await p.until(
              (p) => p.s.room?.phase == Phase.resultOpen,
              why: 'result popup',
            );
          }
          final r = an.room.result!;
          for (final p in [binh, chi]) {
            expect(p.room.result!.spinId, r.spinId);
            expect(
              p.room.result!.segmentId,
              r.segmentId,
              reason: 'same segment on every device',
            );
            expect(p.room.result!.challenge, r.challenge);
          }
          expect(r.spinnerId, spinner.s.myPlayerId);
          expect(an.room.wheel.map((s) => s.id), contains(r.segmentId));
          // Viewers cannot dismiss.
          expect(
            (await viewers.first.nextError(viewers.first.client.dismissResult))
                .code,
            'NOT_RESULT_OWNER',
          );
          expect(an.room.phase, Phase.resultOpen);
          spinner.client.dismissResult();
          for (final p in [an, binh, chi]) {
            await p.until((p) => p.s.room?.phase == Phase.waitingForSpin);
            expect(p.room.result, isNull);
          }
        }
        // After 6 turns we wrapped back to An.
        for (final p in [an, binh, chi]) {
          await p.until((p) => p.room.currentPlayerId == an.s.myPlayerId);
        }
      });

      test(
        'socket drop + reconnect keeps the slot and rotates the token',
        () async {
          await startRoom();
          final oldToken = an.s.session!.reconnectToken;
          await an.net.sever();
          await an.until(
            (p) =>
                p.s.status == ConnectionStatus.connected &&
                p.s.session!.reconnectToken != oldToken,
            why: 'reconnect with rotated token',
          );
          expect(an.s.myPlayerId, 'player-1');
          for (final p in [an, binh, chi]) {
            await p.until(
              (p) =>
                  p.room.currentPlayerId == 'player-1' &&
                  p.room.grace == null &&
                  p.room.players.every((x) => x.connected),
            );
          }
          // The reconnected player can still spin.
          an.client.spin();
          for (final p in [an, binh, chi]) {
            await p.until((p) => p.s.room?.phase == Phase.resultOpen);
          }
          // Reconnecting into an open result must not animate.
          final chiToken = chi.s.session!.reconnectToken;
          await chi.net.sever();
          await chi.until(
            (p) =>
                p.s.status == ConnectionStatus.connected &&
                p.s.session!.reconnectToken != chiToken &&
                p.s.room?.phase == Phase.resultOpen,
            why: 'chi reconnected into the open result',
          );
          expect(chi.s.animateSpinId, isNull);
          an.client.dismissResult();
        },
      );

      test(
        'spinner dropping while the popup is open closes it and advances',
        () async {
          await startRoom();
          an.client.spin();
          for (final p in [an, binh, chi]) {
            await p.until((p) => p.s.room?.phase == Phase.resultOpen);
          }
          an.net.blocked = true;
          await an.net.sever();
          for (final p in [binh, chi]) {
            await p.until(
              (p) =>
                  p.s.room?.phase == Phase.waitingForSpin &&
                  p.room.currentPlayerId == 'player-2',
              why: 'popup closed, turn passed to Bình',
            );
            expect(p.room.result, isNull);
          }
          // An returns: back in the list, but not given the old result/turn.
          an.net.blocked = false;
          await an.until((p) => p.s.status == ConnectionStatus.connected);
          expect(an.room.phase, Phase.waitingForSpin);
          expect(an.room.currentPlayerId, 'player-2');
          expect(an.room.result, isNull);
        },
      );

      test('current player offline: 20 s grace is visible, then only they are skipped', () async {
        await startRoom();
        an.net.blocked = true; // stay offline
        await an.net.sever();
        for (final p in [binh, chi]) {
          await p.until(
            (p) => p.s.room?.grace != null,
            why: 'grace banner data',
          );
          expect(p.room.grace!.playerId, 'player-1');
          expect(p.room.currentPlayerId, 'player-1');
          final msLeft =
              p.room.grace!.endsAtUnixMs -
              DateTime.now().millisecondsSinceEpoch;
          expect(msLeft, inInclusiveRange(15000, 21000));
          // Spinning is impossible for others during the grace window.
        }
        expect((await binh.nextError(binh.client.spin)).code, 'NOT_YOUR_TURN');
        final started = DateTime.now();
        for (final p in [binh, chi]) {
          await p.until(
            (p) => p.room.currentPlayerId == 'player-2',
            timeout: const Duration(seconds: 25),
            why: 'skip after grace',
          );
          expect(p.room.grace, isNull);
          expect(p.room.players.where((x) => !x.connected).map((x) => x.name), [
            'An',
          ]);
        }
        final waited = DateTime.now().difference(started).inSeconds;
        expect(waited, inInclusiveRange(15, 24));
      }, timeout: const Timeout(Duration(seconds: 60)));

      test('stale credentials after a server restart are dropped', () async {
        an = Player('An');
        binh = Player('Bình');
        chi = Player('Chi');
        await an.client.createRoom('An');
        final saved = an.s.session!;
        final ghost = Player('Ghost');
        await ghost.client.credentials.save(
          Session(
            roomCode: saved.roomCode,
            playerId: saved.playerId,
            reconnectToken: 'not-the-token',
          ),
        );
        final err = ghost.client.errors.first;
        await ghost.client.tryResume();
        expect(
          (await err.timeout(const Duration(seconds: 5))).code,
          ErrorCodes.invalidReconnect,
        );
        expect(ghost.s.session, isNull);
        expect(await ghost.client.credentials.load(), isNull);
        await ghost.client.dispose();
      });
    }
  }

  group('3 clients against the Dart host server', () {
    late HostServer server;
    setUpAll(() async {
      server = HostServer(preferredPort: 0);
      await server.start();
      _target = Uri.parse('ws://127.0.0.1:${server.port}/ws');
    });
    tearDownAll(() => server.stop());
    suite();
  });

  group(
    '3 clients against the Rust server',
    skip: _rustUrl == null ? 'set LUCKYDRINK_E2E_URL' : false,
    () {
      setUpAll(() => _target = Uri.parse(_rustUrl!));
      suite();
    },
  );
}
