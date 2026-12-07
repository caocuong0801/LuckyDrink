import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/local/local_wheel.dart';
import 'package:luckydrink/net/protocol.dart';

/// Keeps the offline wheel in step with the server's `WHEEL` (src/room.rs),
/// using the wheel captured from the real server.
void main() {
  final serverWheel = () {
    for (final line in File(
      'test/fixtures/server_frames.jsonl',
    ).readAsLinesSync()) {
      if (line.trim().isEmpty) continue;
      final message = ServerMessage.parse(line);
      if (message is RoomStateMessage && message.state.wheel.isNotEmpty) {
        return message.state.wheel;
      }
    }
    throw StateError('fixture has no room_state with a wheel');
  }();

  test('server fixture has the 12-segment wheel', () {
    expect(serverWheel, hasLength(12));
  });

  test('offline wheel has exactly 12 segments', () {
    expect(localWheel, hasLength(12));
  });

  test('ids and order match the server, one by one', () {
    expect(
      localWheel.map((s) => s.id).toList(),
      serverWheel.map((s) => s.id).toList(),
    );
  });

  test('text matches the server character for character', () {
    for (var i = 0; i < serverWheel.length; i++) {
      expect(
        localWheel[i].challenge,
        serverWheel[i].challenge,
        reason: 'segment ${serverWheel[i].id}',
      );
    }
  });

  test('text is in Unicode NFC (no combining marks)', () {
    final combining = RegExp(r'[̀-ͯ]');
    for (final s in localWheel) {
      expect(combining.hasMatch(s.challenge), isFalse, reason: s.id);
    }
  });

  test('widget wheel carries the server segments unchanged', () {
    expect(localWheelSegments, hasLength(12));
    for (var i = 0; i < serverWheel.length; i++) {
      expect(localWheelSegments[i].id, serverWheel[i].id);
      expect(localWheelSegments[i].challenge, serverWheel[i].challenge);
    }
  });
}
