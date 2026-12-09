import '../net/protocol.dart';

/// What the result popup says for one spin (CKH-18, wording by the Game
/// Designer). Computed on every device from the `segment_id` and the room's
/// player list, so the server only needs to send the segment.
class ResultText {
  const ResultText({required this.kicker, required this.title, this.subtitle});

  /// Small line above the title: "{Q} quay được".
  final String kicker;

  /// Big bold line, for example "Bình nhận thưởng một nửa".
  final String title;

  /// Smaller line under the title, or null.
  final String? subtitle;
}

/// The player seated just before ("bên trái") the one at [index]: the player
/// who joined right before them, wrapping to the last one. Everybody in the
/// room counts, connected or not.
Player leftOf(List<Player> players, int index) =>
    players[(index - 1 + players.length) % players.length];

/// The player who joined right after ("bên phải") the one at [index],
/// wrapping to the first. With two players this is the same person as
/// [leftOf].
Player rightOf(List<Player> players, int index) =>
    players[(index + 1) % players.length];

/// Who really gets the next turn once [spinnerIndex] dismisses the popup:
/// the first connected player after them in join order (same rule as the
/// server's `advance_turn`, which also skips offline players and may come
/// back to the spinner). Null when nobody is online.
Player? nextTurnAfter(List<Player> players, int spinnerIndex) {
  for (var offset = 1; offset <= players.length; offset++) {
    final p = players[(spinnerIndex + offset) % players.length];
    if (p.connected) return p;
  }
  return null;
}

/// Popup text for [segmentId] spun by [spinnerId]. Unknown segment ids fall
/// back to the server's own [challenge] text so a newer server never breaks
/// an older app.
ResultText resultTextFor({
  required String segmentId,
  required String challenge,
  required String spinnerId,
  required List<Player> players,
}) {
  final index = players.indexWhere((p) => p.id == spinnerId);
  final q = index < 0 ? 'Người chơi' : players[index].name;
  final kicker = '$q quay được';
  final known = index >= 0;

  switch (segmentId) {
    case 'drink_1':
      return ResultText(kicker: kicker, title: '$q nhận thưởng');
    case 'drink_half':
      return ResultText(kicker: kicker, title: '$q nhận thưởng một nửa');
    case 'drink_2':
      return ResultText(kicker: kicker, title: '$q nhận thưởng gấp đôi');
    case 'left_drinks' when known:
      return ResultText(
        kicker: kicker,
        title: 'Người bên trái nhận thưởng',
        subtitle: 'Người ngồi bên trái\n$q',
      );
    case 'right_drinks' when known:
      return ResultText(
        kicker: kicker,
        title: 'Người bên phải nhận thưởng',
        subtitle: 'Người ngồi bên phải\n$q',
      );
    case 'choose_drinker':
      return ResultText(
        kicker: kicker,
        title: '$q chọn 1 người',
        subtitle: 'Người được chọn nhận thưởng',
      );
    case 'all_drink':
      return ResultText(
        kicker: kicker,
        title: 'Cả bàn cùng nhận thưởng',
        subtitle: 'Mỗi người nhận một phần thưởng',
      );
    case 'skip_turn':
      final next = known ? nextTurnAfter(players, index) : null;
      return ResultText(
        kicker: kicker,
        title: 'Không ai nhận thưởng',
        subtitle: next == null
            ? 'Lượt chuyển sang người kế tiếp'
            : 'Lượt chuyển sang ${next.name}',
      );
  }
  return ResultText(kicker: kicker, title: challenge);
}
