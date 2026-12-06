/// Offline copy of the default wheel for "Chơi 1 máy".
///
/// Same 12 segments, ids, order and text as the server's `WHEEL`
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
  LocalSegment('small_sip', 'Uống 1 ngụm nhỏ'),
  LocalSegment('choose_sip', 'Chọn một người uống 1 ngụm nhỏ'),
  LocalSegment('table_sip', 'Cả bàn uống 1 ngụm nhỏ'),
  LocalSegment('switch_seats', 'Đổi chỗ với người bên phải'),
  LocalSegment('embarrassing_story', 'Kể một chuyện xấu hổ trong 15 giây'),
  LocalSegment('praise_someone', 'Nói lời khen thật lòng với một người'),
  LocalSegment('animal_imitation', 'Bắt chước một con vật, cả bàn đoán'),
  LocalSegment('sing_a_line', 'Hát 1 câu của bài bất kỳ'),
  LocalSegment('group_photo_pose', 'Tạo dáng ảnh nhóm trong 5 giây'),
  LocalSegment('fun_rule', 'Đặt một luật vui cho 1 vòng kế tiếp'),
  LocalSegment('skip_challenge', 'Miễn thử thách — lượt vẫn theo thứ tự'),
  LocalSegment('water_break', 'Uống nước / nghỉ 1 lượt'),
];

/// The wheel as the shared wheel widget expects it.
final localWheelSegments = List<WheelSegment>.unmodifiable([
  for (final s in localWheel) WheelSegment(id: s.id, challenge: s.challenge),
]);
