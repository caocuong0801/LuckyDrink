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

  test('2–8 player text matches the server character for character', () {
    for (var i = 0; i < serverWheel.length; i++) {
      expect(
        localWheel[i].groupText,
        serverWheel[i].challenge,
        reason: 'segment ${serverWheel[i].id}',
      );
    }
  });

  test('2–8 player text is in Unicode NFC (no combining marks)', () {
    final combining = RegExp(r'[̀-ͯ]');
    for (final s in localWheel) {
      expect(combining.hasMatch(s.groupText), isFalse, reason: s.id);
      expect(combining.hasMatch(s.soloText), isFalse, reason: s.id);
    }
  });

  test('solo text only needs ids the server has; still 12 segments', () {
    final serverIds = serverWheel.map((s) => s.id).toSet();
    final solo = localWheelSegments(solo: true);
    expect(solo, hasLength(12));
    for (final s in solo) {
      expect(serverIds, contains(s.id));
      expect(s.challenge, isNotEmpty);
    }
  });

  test('exactly the 7 group-only segments are reworded for one player', () {
    final reworded = {
      for (final s in localWheel)
        if (s.soloText != s.groupText) s.id,
    };
    expect(reworded, {
      'choose_sip',
      'table_sip',
      'switch_seats',
      'praise_someone',
      'animal_imitation',
      'group_photo_pose',
      'skip_challenge',
    });
  });

  test('no solo text asks for other people', () {
    const groupWords = [
      'cả bàn',
      'một người',
      'người bên phải',
      'ảnh nhóm',
      'chọn một',
    ];
    for (final s in localWheel) {
      final text = s.soloText.toLowerCase();
      for (final w in groupWords) {
        expect(text.contains(w), isFalse, reason: '${s.id}: "$w"');
      }
    }
  });

  test('solo wheel labels only override ids that exist', () {
    final ids = localWheel.map((s) => s.id).toSet();
    expect(ids.containsAll(soloWheelLabels.keys), isTrue);
  });
}
