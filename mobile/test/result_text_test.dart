import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/net/protocol.dart';
import 'package:luckydrink/ui/result_overlay.dart';
import 'package:luckydrink/ui/result_text.dart';
import 'package:luckydrink/ui/wheel.dart';

List<Player> _players(List<String> names, {Set<String> offline = const {}}) => [
  for (var i = 0; i < names.length; i++)
    Player(
      id: 'p${i + 1}',
      name: names[i],
      connected: !offline.contains(names[i]),
    ),
];

ResultText _text(String segment, String spinner, List<Player> players) =>
    resultTextFor(
      segmentId: segment,
      challenge: 'server text',
      spinnerId: spinner,
      players: players,
    );

void main() {
  group('left / right / next', () {
    final five = _players(['An', 'Bình', 'Chi', 'Dũng', 'Em']);

    test('left is the previous joiner, right the next, both wrap', () {
      expect(leftOf(five, 2).name, 'Bình');
      expect(rightOf(five, 2).name, 'Dũng');
      expect(leftOf(five, 0).name, 'Em');
      expect(rightOf(five, 4).name, 'An');
    });

    test('with two players left and right are the same person', () {
      final two = _players(['An', 'Bình']);
      expect(leftOf(two, 0).name, 'Bình');
      expect(rightOf(two, 0).name, 'Bình');
    });

    test('offline players still count for left / right', () {
      final p = _players(['An', 'Bình', 'Chi'], offline: {'Bình'});
      expect(rightOf(p, 0).name, 'Bình');
      expect(leftOf(p, 2).name, 'Bình');
    });

    test('next turn skips offline players and wraps', () {
      final p = _players(['An', 'Bình', 'Chi'], offline: {'Bình'});
      expect(nextTurnAfter(p, 0)!.name, 'Chi');
      expect(nextTurnAfter(p, 2)!.name, 'An');
    });

    test('next turn can come back to the spinner; null if nobody online', () {
      final alone = _players(['An', 'Bình'], offline: {'Bình'});
      expect(nextTurnAfter(alone, 0)!.name, 'An');
      final none = _players(['An', 'Bình'], offline: {'An', 'Bình'});
      expect(nextTurnAfter(none, 0), isNull);
    });
  });

  group('popup wording', () {
    final players = _players(['An', 'Bình', 'Chi']);

    test('own rewards', () {
      expect(_text('drink_1', 'p2', players).title, 'Bình nhận thưởng');
      expect(_text('drink_half', 'p2', players).title, 'Bình nhận thưởng một nửa');
      expect(_text('drink_2', 'p2', players).title, 'Bình nhận thưởng gấp đôi');
      expect(_text('drink_1', 'p2', players).kicker, 'Bình quay được');
      expect(_text('drink_1', 'p2', players).subtitle, isNull);
    });

    test('left and right keep the fixed wording, no neighbour name', () {
      final left = _text('left_drinks', 'p2', players);
      expect(left.title, 'Người bên trái nhận thưởng');
      expect(left.subtitle, 'Người ngồi bên trái\nBình');
      final right = _text('right_drinks', 'p3', players);
      expect(right.title, 'Người bên phải nhận thưởng');
      expect(right.subtitle, 'Người ngồi bên phải\nChi');
    });

    test('choose, all, skip', () {
      expect(
        _text('choose_drinker', 'p1', players).title,
        'An chọn 1 người',
      );
      expect(
        _text('choose_drinker', 'p1', players).subtitle,
        'Người được chọn nhận thưởng',
      );
      expect(_text('all_drink', 'p1', players).title, 'Cả bàn cùng nhận thưởng');
      final skip = _text('skip_turn', 'p1', players);
      expect(skip.title, 'Không ai nhận thưởng');
      expect(skip.subtitle, 'Lượt chuyển sang Bình');
    });

    test('skip names who really plays next, not the offline neighbour', () {
      final p = _players(['An', 'Bình', 'Chi'], offline: {'Bình'});
      expect(_text('skip_turn', 'p1', p).subtitle, 'Lượt chuyển sang Chi');
    });

    test('unknown segment falls back to the server text', () {
      expect(_text('mystery', 'p1', players).title, 'server text');
    });
  });

  testWidgets('popup shows a 20-character name in full, wrapped', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 667));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const long = 'Nguyễn Thị Thu Hương';
    final players = _players(['An', long]);
    await tester.pumpWidget(
      MaterialApp(
        home: ResultOverlay(
          spinnerName: long,
          text: _text('choose_drinker', 'p2', players),
          canDismiss: false,
          onDismiss: () {},
          reduceMotion: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('$long quay được'), findsOneWidget);
    expect(find.text('$long chọn 1 người'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wheel draws the 8 slices with their icons, no overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 667));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final segments = [
      for (final id in wheelStyles.keys)
        WheelSegment(id: id, challenge: wheelStyles[id]!.label),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: WheelView(segments: segments, angle: 0)),
      ),
    );
    await tester.pumpAndSettle();
    expect(segments, hasLength(8));
    expect(find.byType(WheelView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
