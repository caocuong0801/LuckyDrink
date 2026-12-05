import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/local/local_game.dart';
import 'package:luckydrink/local/local_wheel.dart';

/// Returns the queued values from `nextInt`, then keeps repeating the last.
class SeqRandom implements math.Random {
  SeqRandom(this.values);
  final List<int> values;
  int i = 0;

  @override
  int nextInt(int max) => values[math.min(i++, values.length - 1)] % max;
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
}

void main() {
  group('LocalRules', () {
    test('default name uses the smallest unused number', () {
      expect(LocalRules.defaultName(const []), 'Người chơi 1');
      expect(LocalRules.defaultName(['Người chơi 1']), 'Người chơi 2');
      expect(
        LocalRules.defaultName(['Người chơi 1', 'Người chơi 3']),
        'Người chơi 2',
      );
      expect(LocalRules.defaultName(['NGƯỜI CHƠI 1']), 'Người chơi 2');
      expect(LocalRules.defaultName(['An', 'Bình']), 'Người chơi 1');
    });

    test('validation: empty, duplicate (case-insensitive, trimmed), ok', () {
      expect(LocalRules.validateName(['  '], 0), 'Nhập tên');
      expect(LocalRules.validateName(['An', ' an '], 1), 'Tên này đã có');
      expect(LocalRules.validateName(['An', ' an '], 0), 'Tên này đã có');
      expect(LocalRules.validateName(['An', 'Bình'], 1), isNull);
    });
  });

  group('LocalGame', () {
    test('turns follow entry order and wrap to the first player', () {
      final game = LocalGame(names: ['An', 'Bình', 'Chi']);
      final order = <String>[];
      for (var i = 0; i < 7; i++) {
        order.add(game.current.name);
        expect(game.spin(), isTrue);
        game.reveal();
        game.dismiss();
      }
      expect(order, ['An', 'Bình', 'Chi', 'An', 'Bình', 'Chi', 'An']);
    });

    test('one player always gets the turn back', () {
      final game = LocalGame(names: ['An']);
      expect(game.solo, isTrue);
      for (var i = 0; i < 5; i++) {
        expect(game.current.name, 'An');
        game.spin();
        game.reveal();
        game.dismiss();
      }
    });

    test('phases only move forward; stray calls are ignored', () {
      final game = LocalGame(names: ['An', 'Bình'], random: SeqRandom([2]));
      expect(game.phase, LocalPhase.waitingForSpin);
      game.reveal();
      game.dismiss();
      expect(game.phase, LocalPhase.waitingForSpin);
      expect(game.current.name, 'An');

      expect(game.spin(), isTrue);
      expect(game.phase, LocalPhase.spinning);
      expect(game.spin(), isFalse, reason: 'no double spin');
      game.dismiss();
      expect(game.phase, LocalPhase.spinning);
      expect(game.current.name, 'An', reason: 'turn does not move mid-spin');

      game.reveal();
      expect(game.phase, LocalPhase.resultOpen);
      expect(game.spin(), isFalse, reason: 'no spin while popup is open');
      game.dismiss();
      expect(game.current.name, 'Bình');
    });

    test('result is a segment of the wheel, solo text only for one player', () {
      final solo = LocalGame(names: ['An'], random: SeqRandom([1]))..spin();
      expect(solo.segmentIndex, 1);
      expect(solo.challenge, localWheel[1].soloText);

      final group = LocalGame(names: ['An', 'Bình'], random: SeqRandom([1]))
        ..spin();
      expect(group.challenge, localWheel[1].groupText);
    });

    test('every segment can come up and spin ids count up', () {
      final seen = <int>{};
      final game = LocalGame(names: ['An', 'Bình'], random: math.Random(7));
      for (var i = 0; i < 600; i++) {
        game.spin();
        expect(game.spinId, i + 1);
        seen.add(game.segmentIndex!);
        game.reveal();
        game.dismiss();
      }
      expect(seen, hasLength(12));
    });

    test('player ids are unique and names are trimmed', () {
      final game = LocalGame(names: [' An ', 'Bình']);
      expect(game.players.map((p) => p.name), ['An', 'Bình']);
      expect(game.players.map((p) => p.id).toSet(), hasLength(2));
    });
  });
}
