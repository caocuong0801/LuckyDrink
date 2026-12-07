// Socket-level tests of the in-app server. Ports of tests/heartbeat.rs (real
// sockets on loopback, short intervals) plus the reverse direction: a guest
// notices a silent host.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/lan/host_registry.dart';
import 'package:luckydrink/lan/host_server.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/protocol.dart';
import 'package:luckydrink/net/room_client.dart';
import 'package:luckydrink/net/transport.dart';

const fast = ConnectionConfig(
  pingInterval: Duration(milliseconds: 100),
  handshakeTimeout: Duration(milliseconds: 400),
);

/// A raw client that records frames. [silence] pauses reading, so the
/// WebSocket cannot answer pings: a half-open peer as seen by the server.
class Raw {
  Raw._(this.socket) {
    _sub = socket.listen((f) {
      if (f is String) frames.add(jsonDecode(f) as Map<String, dynamic>);
    }, onDone: () => closed.complete());
  }

  static Future<Raw> open(Uri url) async =>
      Raw._(await WebSocket.connect(url.toString()));

  final WebSocket socket;
  late final StreamSubscription<dynamic> _sub;
  final frames = <Map<String, dynamic>>[];
  final closed = Completer<void>();

  void send(Map<String, dynamic> frame) => socket.add(jsonEncode(frame));
  void silence() => _sub.pause();

  Future<Map<String, dynamic>> waitFor(
    bool Function(Map<String, dynamic>) test, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final end = DateTime.now().add(timeout);
    var seen = 0;
    while (DateTime.now().isBefore(end)) {
      for (; seen < frames.length; seen++) {
        if (test(frames[seen])) return frames[seen];
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('timed out; frames so far: $frames');
  }

  Future<Map<String, dynamic>> state(bool Function(Map<String, dynamic>) t) =>
      waitFor(
        (f) =>
            f['type'] == 'room_state' && t(f['state'] as Map<String, dynamic>),
      ).then((f) => f['state'] as Map<String, dynamic>);
}

Future<(Raw host, Raw guest, String code)> startedRoom(Uri url) async {
  final host = await Raw.open(url);
  host.send({'type': 'create_room', 'display_name': 'An'});
  final session = await host.waitFor((f) => f['type'] == 'session');
  final code = session['room_code'] as String;
  final guest = await Raw.open(url);
  guest.send({'type': 'join_room', 'room_code': code, 'display_name': 'Bình'});
  await guest.waitFor((f) => f['type'] == 'room_state');
  host.send({'type': 'start_game'});
  await host.state((s) => s['phase'] == 'waiting_for_spin');
  return (host, guest, code);
}

void main() {
  late HostServer server;
  late Uri url;

  Future<void> boot([ConnectionConfig config = fast]) async {
    server = HostServer(config: config, preferredPort: 0);
    await server.start();
    url = Uri.parse('ws://127.0.0.1:${server.port}/ws');
  }

  tearDown(() => server.stop());

  test('silent current player enters grace without a close frame', () async {
    await boot();
    final (host, guest, _) = await startedRoom(url);

    host.silence(); // open, but never answers: no pong, no close
    final since = DateTime.now();
    final state = await guest.state(
      (s) =>
          s['grace'] != null &&
          s['grace']['player_id'] == s['current_player_id'],
    );
    final detected = DateTime.now().difference(since);
    expect(state['grace']['player_id'], 'player-1');
    expect(
      detected,
      lessThan(const Duration(seconds: 3)),
      reason: 'a silent peer must be detected',
    );
    expect(
      detected,
      greaterThanOrEqualTo(
        fast.pingInterval - const Duration(milliseconds: 20),
      ),
    );
  });

  test('responsive peer survives longer than the idle timeout', () async {
    await boot();
    final (host, guest, _) = await startedRoom(url);

    await Future<void>.delayed(fast.pingInterval * 12);
    expect(host.closed.isCompleted, isFalse, reason: 'host socket open');
    expect(guest.closed.isCompleted, isFalse, reason: 'guest socket open');
    host.send({'type': 'spin'});
    final state = await host.state((s) => s['phase'] == 'result_open');
    expect(state['grace'], isNull);
  });

  test('socket that never sends a first frame is closed', () async {
    await boot();
    final idle = await Raw.open(url);
    await idle.closed.future.timeout(const Duration(seconds: 3));
  });

  test('first-frame errors use the Rust codes and close the socket', () async {
    await boot();
    final a = await Raw.open(url);
    a.send({'type': 'spin'});
    expect(
      (await a.waitFor((f) => f['type'] == 'error'))['code'],
      'SESSION_REQUIRED',
    );
    await a.closed.future.timeout(const Duration(seconds: 2));

    final b = await Raw.open(url);
    b.socket.add('not json');
    expect(
      (await b.waitFor((f) => f['type'] == 'error'))['code'],
      'INVALID_MESSAGE',
    );

    final c = await Raw.open(url);
    c.send({'type': 'join_room', 'room_code': 'ZZZZZZ', 'display_name': 'x'});
    expect(
      (await c.waitFor((f) => f['type'] == 'error'))['code'],
      'ROOM_NOT_FOUND',
    );
  });

  test('a second first-frame after login is ALREADY_AUTHENTICATED', () async {
    await boot();
    final (host, _, code) = await startedRoom(url);
    host.send({'type': 'join_room', 'room_code': code, 'display_name': 'x'});
    expect(
      (await host.waitFor((f) => f['type'] == 'error'))['code'],
      'ALREADY_AUTHENTICATED',
    );
  });

  test('guest notices a silent host and starts reconnecting', () async {
    // A fake host: completes the join, then stops reading, so it never
    // answers the guest's pings (a half-open host).
    final fake = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => fake.close(force: true));
    fake.listen((request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      late StreamSubscription<dynamic> sub;
      sub = ws.listen((_) {
        ws.add(
          jsonEncode({
            'type': 'session',
            'room_code': 'ABC123',
            'player_id': 'player-2',
            'reconnect_token': 't',
          }),
        );
        sub.pause();
      });
    });
    final guest = RoomClient(
      url: Uri.parse('ws://127.0.0.1:${fake.port}/ws'),
      credentials: MemoryCredentialsStore(),
      connector: (u) =>
          IoSocketTransport.connect(u, pingInterval: fast.pingInterval),
      backoff: (_) => const Duration(milliseconds: 100),
    );
    addTearDown(guest.dispose);

    expect(await guest.joinRoom('ABC123', 'Bình'), isNull);
    expect(guest.state.status, ConnectionStatus.connected);
    await guest.states
        .firstWhere((s) => s.status == ConnectionStatus.reconnecting)
        .timeout(const Duration(seconds: 3));
  });

  test('ensureListening re-opens the same port and keeps the room', () async {
    await boot();
    final (host, _, code) = await startedRoom(url);
    final port = server.port;
    expect(await server.ensureListening(), isTrue, reason: 'already healthy');

    await server.debugKillListener();
    expect(await server.ensureListening(), isTrue);
    expect(server.port, port);

    // The room survived: a newcomer cannot join (started), but the error is
    // GAME_ALREADY_STARTED and not ROOM_NOT_FOUND.
    final late = await Raw.open(url);
    late.send({'type': 'join_room', 'room_code': code, 'display_name': 'x'});
    expect(
      (await late.waitFor((f) => f['type'] == 'error'))['code'],
      'GAME_ALREADY_STARTED',
    );
    expect(host.closed.isCompleted, isFalse);
  });

  test('room_closed reaches every socket, then the sockets close', () async {
    final registry = HostRegistry();
    server = HostServer(registry: registry, config: fast, preferredPort: 0);
    await server.start();
    url = Uri.parse('ws://127.0.0.1:${server.port}/ws');
    final (host, guest, code) = await startedRoom(url);

    registry.closeRoom(code, RoomClosedReason.hostEnded);

    for (final raw in [host, guest]) {
      final f = await raw.waitFor((f) => f['type'] == 'room_closed');
      expect(f['reason'], 'host_ended');
      await raw.closed.future.timeout(const Duration(seconds: 2));
    }
  });
}
