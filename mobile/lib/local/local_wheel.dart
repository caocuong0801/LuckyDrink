/// Offline copy of the default wheel for "Chơi 1 máy".
///
/// [LocalSegment.groupText] is the server's own text (`WHEEL` in
/// `src/room.rs`) and is pinned to the captured server frames by
/// `test/local_wheel_test.dart`. [LocalSegment.soloText] exists only on the
/// client: it is what a lone player sees for segments that need other people.
library;

import '../net/protocol.dart';

class LocalSegment {
  const LocalSegment(this.id, this.groupText, [String? soloText])
    : soloText = soloText ?? groupText;

  final String id;

  /// Text for 2–8 players (identical to the server).
  final String groupText;

  /// Text when only one player is in the game.
  final String soloText;

  String challenge({required bool solo}) => solo ? soloText : groupText;
}

/// Same 12 segments, ids, order and odds as the online wheel.
const localWheel = <LocalSegment>[
  LocalSegment('small_sip', 'Uống 1 ngụm nhỏ'),
  LocalSegment(
    'choose_sip',
    'Chọn một người uống 1 ngụm nhỏ',
    'Tự chọn: uống 1 ngụm nhỏ hoặc đứng lên nhảy 5 giây',
  ),
  LocalSegment(
    'table_sip',
    'Cả bàn uống 1 ngụm nhỏ',
    'Tự nâng ly chúc mình, uống 1 ngụm nhỏ',
  ),
  LocalSegment(
    'switch_seats',
    'Đổi chỗ với người bên phải',
    'Đổi tư thế ngồi thật buồn cười trong 5 giây',
  ),
  LocalSegment('embarrassing_story', 'Kể một chuyện xấu hổ trong 15 giây'),
  LocalSegment(
    'praise_someone',
    'Nói lời khen thật lòng với một người',
    'Khen chính mình một câu thật lòng',
  ),
  LocalSegment(
    'animal_imitation',
    'Bắt chước một con vật, cả bàn đoán',
    'Bắt chước một con vật trong 5 giây',
  ),
  LocalSegment('sing_a_line', 'Hát 1 câu của bài bất kỳ'),
  LocalSegment(
    'group_photo_pose',
    'Tạo dáng ảnh nhóm trong 5 giây',
    'Tạo dáng selfie trong 5 giây',
  ),
  LocalSegment('fun_rule', 'Đặt một luật vui cho 1 vòng kế tiếp'),
  LocalSegment(
    'skip_challenge',
    'Miễn thử thách — lượt vẫn theo thứ tự',
    'Miễn thử thách — qua lượt này',
  ),
  LocalSegment('water_break', 'Uống nước / nghỉ 1 lượt'),
];

/// The wheel as the shared wheel widget expects it.
List<WheelSegment> localWheelSegments({required bool solo}) => [
  for (final s in localWheel)
    WheelSegment(
      id: s.id,
      challenge: s.challenge(solo: solo),
    ),
];

/// Short wheel labels that differ for a single player. Every other segment
/// keeps the label the online wheel already uses.
const soloWheelLabels = {
  'choose_sip': 'Tự chọn\nuống 1 ngụm',
  'table_sip': 'Tự nâng ly\nuống 1 ngụm',
  'switch_seats': 'Đổi tư thế\nngồi',
  'praise_someone': 'Khen\nchính mình',
  'group_photo_pose': 'Tạo dáng\nselfie',
};
