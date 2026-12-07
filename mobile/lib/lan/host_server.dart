// The WebSocket server that runs inside the host's app. Port of the socket
// layer in `src/server.rs`, speaking the same Contract v1 frames.
//
//  * Listens on 0.0.0.0, so Wi-Fi and hotspot clients can both reach it.
//  * `create_room` is only accepted from this phone (loopback); the host's own
//    `RoomClient` connects to `ws://127.0.0.1:<port>/ws` like any guest.
//  * Every socket is pinged every [ConnectionConfig.pingInterval]; `dart:io`
//    closes a socket that missed a pong, so a half-open peer is noticed in
//    one to two intervals (5–10 s by default) and enters the normal grace path.
//  * A socket that sends no first frame within [ConnectionConfig.handshakeTimeout]
//    is closed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../net/protocol.dart';
import 'host_registry.dart';

class ConnectionConfig {
  const ConnectionConfig({
    this.pingInterval = const Duration(seconds: 5),
    this.handshakeTimeout = const Duration(seconds: 10),
  });

  final Duration pingInterval;
  final Duration handshakeTimeout;
}

/// First port tried, then the next [portFallbackCount], then any free port.
const defaultHostPort = 47391;
const portFallbackCount = 8;

class HostServer {
  HostServer({
    HostRegistry? registry,
    this.config = const ConnectionConfig(),
    this.preferredPort = defaultHostPort,
  }) : registry = registry ?? HostRegistry();

  final HostRegistry registry;
  final ConnectionConfig config;
  final int preferredPort;

  HttpServer? _http;
  final _sockets = <WebSocket>{};
  int _port = 0;

  /// The port that is really open (what the QR code must contain).
  int get port => _port;
  bool get isRunning => _http != null;

  Future<void> start() async {
    if (_http != null) return;
    final (server, port) = await _bind(preferredPort);
    _http = server;
    _port = port;
    _listen(server);
  }

  /// Re-opens the listening socket on the same port if the OS took it away
  /// (iOS may revoke it while the app is suspended). The room state lives in
  /// memory and survives. Returns false when the port cannot be re-opened.
  Future<bool> ensureListening() async {
    if (await _probe()) return true;
    final old = _http;
    _http = null;
    await old?.close(force: true);
    try {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
      _http = server;
      _listen(server);
      return true;
    } on SocketException {
      return false;
    }
  }

  /// Test hook: closes the listening socket the way iOS may while the app is
  /// suspended, without touching rooms or open sockets.
  Future<void> debugKillListener() async => _http?.close(force: true);

  Future<bool> _probe() async {
    if (_http == null) return false;
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        _port,
        timeout: const Duration(seconds: 1),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Stops listening and closes every socket (code 1000).
  Future<void> stop() async {
    final server = _http;
    _http = null;
    final sockets = _sockets.toList();
    _sockets.clear();
    await Future.wait([
      for (final s in sockets) s.close(WebSocketStatus.normalClosure),
    ]);
    await server?.close(force: true);
  }

  static Future<(HttpServer, int)> _bind(int preferred) async {
    for (var i = 0; i <= portFallbackCount; i++) {
      final candidate = preferred + i;
      try {
        final s = await HttpServer.bind(InternetAddress.anyIPv4, candidate);
        return (s, s.port);
      } on SocketException {
        // Busy: try the next one.
      }
    }
    final s = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    return (s, s.port);
  }

  void _listen(HttpServer server) {
    server.listen((request) async {
      if (request.uri.path != '/ws' ||
          !WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final isLocal = request.connectionInfo?.remoteAddress.isLoopback ?? false;
      final WebSocket socket;
      try {
        socket = await WebSocketTransformer.upgrade(request);
      } catch (_) {
        return;
      }
      _sockets.add(socket);
      unawaited(
        _Connection(registry, socket, config, isLocal).run().whenComplete(() {
          _sockets.remove(socket);
        }),
      );
    });
  }
}

class _Connection implements PeerChannel {
  _Connection(this.registry, this.socket, this.config, this.isLocal);

  final HostRegistry registry;
  final WebSocket socket;
  final ConnectionConfig config;
  final bool isLocal;

  Session? _session;
  int? _connectionId;
  bool _closed = false;

  @override
  void send(String frame) {
    if (_closed) return;
    try {
      socket.add(frame);
    } catch (_) {}
  }

  @override
  void dropped() {
    _closed = true;
    unawaited(socket.close(WebSocketStatus.normalClosure).catchError((_) {}));
  }

  void _sendError(String code, String message) =>
      send(ServerFrames.error(code, message));

  Future<void> run() async {
    // `dart:io` pings and closes the socket on a missed pong.
    socket.pingInterval = config.pingInterval;
    final handshake = Timer(config.handshakeTimeout, () {
      if (_session == null) unawaited(socket.close(WebSocketStatus.goingAway));
    });
    try {
      await for (final frame in socket) {
        if (frame is! String) continue;
        if (_session == null) {
          handshake.cancel();
          if (!_authenticate(frame)) break;
        } else {
          _command(frame);
        }
      }
    } catch (_) {
      // Socket error: same as a close.
    } finally {
      handshake.cancel();
      final session = _session;
      final id = _connectionId;
      _closed = true;
      if (session != null && id != null) registry.disconnect(session, id);
      // Reached after a rejected first frame too: flush the error and close.
      unawaited(socket.close().catchError((_) {}));
    }
  }

  /// Handles the first frame. Returns false when the socket must be closed.
  bool _authenticate(String frame) {
    final Map<String, dynamic> command;
    try {
      final decoded = jsonDecode(frame);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      command = decoded;
    } on FormatException {
      _sendError('INVALID_MESSAGE', 'JSON message không hợp lệ');
      return false;
    }
    final Session session;
    try {
      switch (command['type']) {
        case 'create_room':
          if (!isLocal) {
            _sendError(
              'INVALID_ACTION',
              'Chỉ máy chủ phòng mới tạo được phòng',
            );
            return false;
          }
          session = registry.createRoom(command['display_name'] as String);
        case 'join_room':
          session = registry.joinRoom(
            command['room_code'] as String,
            command['display_name'] as String,
          );
        case 'reconnect':
          session = registry.reconnect(
            command['room_code'] as String,
            command['player_id'] as String,
            command['reconnect_token'] as String,
          );
        case 'start_game' || 'spin' || 'dismiss_result':
          _sendError(
            'SESSION_REQUIRED',
            'Hãy tạo phòng, vào phòng hoặc kết nối lại trước',
          );
          return false;
        default:
          _sendError('INVALID_MESSAGE', 'JSON message không hợp lệ');
          return false;
      }
    } on RegistryException catch (e) {
      _sendError(e.code, e.message);
      return false;
    } on TypeError {
      _sendError('INVALID_MESSAGE', 'JSON message không hợp lệ');
      return false;
    }
    final (connectionId, state) = registry.attach(session, this);
    _session = session;
    _connectionId = connectionId;
    send(ServerFrames.session(session));
    send(ServerFrames.roomState(state));
    return true;
  }

  void _command(String frame) {
    final Object? decoded;
    try {
      decoded = jsonDecode(frame);
    } on FormatException {
      _sendError('INVALID_MESSAGE', 'JSON message không hợp lệ');
      return;
    }
    final type = decoded is Map<String, dynamic> ? decoded['type'] : null;
    final session = _session!;
    try {
      switch (type) {
        case 'start_game':
          registry.startGame(session);
        case 'spin':
          registry.spin(session);
        case 'dismiss_result':
          registry.dismissResult(session);
        case 'create_room' || 'join_room' || 'reconnect':
          _sendError(
            'ALREADY_AUTHENTICATED',
            'Phiên này đã gắn với một người chơi',
          );
        default:
          _sendError('INVALID_MESSAGE', 'JSON message không hợp lệ');
      }
    } on RegistryException catch (e) {
      _sendError(e.code, e.message);
    }
  }
}
