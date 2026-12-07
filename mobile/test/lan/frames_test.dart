// The Dart host must emit exactly the frames the Rust server emits: the same
// keys, the same value shapes. `server_frames.jsonl` was captured from the
// real Rust server.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/lan/host_registry.dart';
import 'package:luckydrink/net/protocol.dart';

/// Recursive key shape: map keys, list element shapes, scalar kinds.
Object? shape(Object? v) => switch (v) {
  Map() => {for (final e in v.entries) e.key: shape(e.value)},
  List() => v.isEmpty ? <Object?>[] : [shape(v.first)],
  null => 'null',
  String() => 'string',
  bool() => 'bool',
  num() => 'num',
  _ => v.runtimeType.toString(),
};

class _Sink implements PeerChannel {
  final frames = <String>[];
  @override
  void send(String frame) => frames.add(frame);
  @override
  void dropped() {}
}

void main() {
  final captured = File('test/fixtures/server_frames.jsonl')
      .readAsLinesSync()
      .where((l) => l.trim().isNotEmpty)
      .map((l) => jsonDecode(l) as Map<String, dynamic>)
      .toList();

  Map<String, dynamic> firstOfType(String type) =>
      captured.firstWhere((f) => f['type'] == type);

  test('session and room_state frames have the Rust key shape', () {
    final registry = HostRegistry();
    final host = registry.createRoom('An');
    final guest = registry.joinRoom(host.roomCode, 'Bình');
    final sink = _Sink();
    final (_, state) = registry.attach(host, sink);
    registry.startGame(host);
    registry.spin(host, segment: 4);

    final sessionFrame =
        jsonDecode(ServerFrames.session(guest)) as Map<String, dynamic>;
    expect(shape(sessionFrame), shape(firstOfType('session')));

    final lobby = jsonDecode(ServerFrames.roomState(state));
    final rustLobby = captured.firstWhere(
      (f) => f['type'] == 'room_state' && f['state']['phase'] == 'lobby',
    );
    expect(shape(lobby), shape(rustLobby));

    final resultFrame = jsonDecode(sink.frames.last) as Map<String, dynamic>;
    final rustResult = captured.firstWhere(
      (f) => f['type'] == 'room_state' && f['state']['phase'] == 'result_open',
    );
    expect(shape(resultFrame), shape(rustResult));
  });

  test('the wheel is byte-identical to the captured Rust wheel', () {
    final registry = HostRegistry();
    final host = registry.createRoom('An');
    final wheel = jsonDecode(
      ServerFrames.roomState(registry.snapshot(host)),
    )['state']['wheel'];
    final rust = captured.firstWhere((f) => f['type'] == 'room_state');
    expect(wheel, rust['state']['wheel']);
  });

  test(
    'every frame the Dart host produces parses with ServerMessage.parse',
    () {
      final registry = HostRegistry();
      final host = registry.createRoom('An');
      final guest = registry.joinRoom(host.roomCode, 'Bình');
      final sink = _Sink();
      registry.attach(guest, sink);
      registry.startGame(host);
      registry.spin(host, segment: 0);
      registry.dismissResult(host);
      registry.closeRoom(host.roomCode, RoomClosedReason.hostLost);

      final parsed = [for (final f in sink.frames) ServerMessage.parse(f)];
      expect(parsed.whereType<RoomStateMessage>(), isNotEmpty);
      expect(parsed.last, isA<RoomClosedMessage>());
      expect(
        (parsed.last as RoomClosedMessage).reason,
        RoomClosedReason.hostLost,
      );
      expect(
        ServerMessage.parse(ServerFrames.error('ROOM_FULL', 'x')),
        isA<ErrorMessage>(),
      );
    },
  );

  test('room_closed is unknown to an old client, not an error', () {
    // The Rust-era parser path: unknown types must not throw.
    final m = ServerMessage.parse('{"type":"something_new"}');
    expect(m, isA<UnknownMessage>());
  });
}
