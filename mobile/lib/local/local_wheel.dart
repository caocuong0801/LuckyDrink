/// Offline copy of the default wheel (8 drink segments) for "Chơi 1 máy".
///
/// Same 8 segments, ids, order and text as the server's `WHEEL`
/// (`src/room.rs`). `test/local_wheel_test.dart` pins it to the wheel in the
/// captured server frames so the two cannot drift apart.
library;

import '../net/protocol.dart';

class LocalSegment {
  const LocalSegment(this.id, this.challenge);

  final String id;
  final String challenge;
}

const localWheel = <LocalSegment>[
  LocalSegment('drink_1', 'Nhận thưởng'),
  LocalSegment('drink_half', 'Thưởng một nửa'),
  LocalSegment('drink_2', 'Thưởng gấp đôi'),
  LocalSegment('left_drinks', 'Bên trái nhận thưởng'),
  LocalSegment('right_drinks', 'Bên phải nhận thưởng'),
  LocalSegment('choose_drinker', 'Chỉ định người nhận'),
  LocalSegment('all_drink', 'Cả bàn cùng thưởng'),
  LocalSegment('skip_turn', 'Qua lượt'),
];

/// The wheel as the shared wheel widget expects it.
final localWheelSegments = List<WheelSegment>.unmodifiable([
  for (final s in localWheel) WheelSegment(id: s.id, challenge: s.challenge),
]);
