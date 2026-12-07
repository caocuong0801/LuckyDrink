// Thin socket abstraction so RoomClient can be driven by a fake in tests.
import 'dart:async';
import 'dart:io';

abstract class SocketTransport {
  /// Text frames from the server. Completes (onDone) when the socket closes.
  Stream<String> get incoming;
  void send(String frame);
  Future<void> close();
}

typedef Connector = Future<SocketTransport> Function(Uri url);

class IoSocketTransport implements SocketTransport {
  IoSocketTransport._(this._socket, Duration pingInterval) {
    // Detect half-open connections (Wi-Fi switch, sleeping phone) in ~10 s.
    _socket.pingInterval = pingInterval;
  }

  static Future<SocketTransport> connect(
    Uri url, {
    Duration pingInterval = const Duration(seconds: 5),
  }) async => IoSocketTransport._(
    await WebSocket.connect(url.toString()),
    pingInterval,
  );

  final WebSocket _socket;

  @override
  Stream<String> get incoming =>
      _socket.where((frame) => frame is String).cast<String>();

  @override
  void send(String frame) => _socket.add(frame);

  @override
  Future<void> close() async {
    try {
      await _socket.close();
    } catch (_) {}
  }
}
