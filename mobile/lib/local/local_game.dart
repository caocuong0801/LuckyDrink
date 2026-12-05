import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../net/protocol.dart';
import 'local_wheel.dart';

/// Rules shared by the setup screen and the tests.
abstract final class LocalRules {
  static const minPlayers = 1;
  static const maxPlayers = 8;
  static const maxNameLength = 20;

  /// `Người chơi {n}` with the smallest `n` not used by [taken]
  /// (case-insensitive).
  static String defaultName(Iterable<String> taken) {
    final used = {for (final t in taken) t.trim().toLowerCase()};
    var n = 1;
    while (used.contains('người chơi $n'.toLowerCase())) {
      n++;
    }
    return 'Người chơi $n';
  }

  /// Error text for the name at [index], or null when it is fine.
  static String? validateName(List<String> names, int index) {
    final name = names[index].trim();
    if (name.isEmpty) return 'Nhập tên';
    final lower = name.toLowerCase();
    for (var i = 0; i < names.length; i++) {
      if (i != index && names[i].trim().toLowerCase() == lower) {
        return 'Tên này đã có';
      }
    }
    return null;
  }
}

enum LocalPhase { waitingForSpin, spinning, resultOpen }

/// One pass-the-phone game, entirely on this device: turn order is entry
/// order and wraps; the spin result is picked locally. Nothing is persisted.
class LocalGame extends ChangeNotifier {
  LocalGame({required List<String> names, math.Random? random})
    : players = List.unmodifiable([
        for (var i = 0; i < names.length; i++)
          Player(id: 'local-${i + 1}', name: names[i].trim(), connected: true),
      ]),
      _random = random ?? math.Random() {
    assert(
      players.length >= LocalRules.minPlayers &&
          players.length <= LocalRules.maxPlayers,
    );
  }

  final List<Player> players;
  final math.Random _random;

  int _currentIndex = 0;
  LocalPhase _phase = LocalPhase.waitingForSpin;
  int _spinId = 0;
  int? _segmentIndex;

  bool get solo => players.length == 1;
  Player get current => players[_currentIndex];
  LocalPhase get phase => _phase;

  /// Increments on every spin; lets the UI tell one spin from the next.
  int get spinId => _spinId;

  /// Index into [localWheel] of the spin in progress / on display.
  int? get segmentIndex => _segmentIndex;

  /// Challenge text of the current result for this player count.
  String? get challenge {
    final i = _segmentIndex;
    return i == null ? null : localWheel[i].challenge(solo: solo);
  }

  /// Picks the result and starts the spin. Ignored unless it is waiting.
  bool spin() {
    if (_phase != LocalPhase.waitingForSpin) return false;
    _segmentIndex = _random.nextInt(localWheel.length);
    _spinId++;
    _phase = LocalPhase.spinning;
    notifyListeners();
    return true;
  }

  /// The wheel stopped: show the challenge popup.
  void reveal() {
    if (_phase != LocalPhase.spinning) return;
    _phase = LocalPhase.resultOpen;
    notifyListeners();
  }

  /// "Đã xong": close the popup and pass the turn on.
  void dismiss() {
    if (_phase != LocalPhase.resultOpen) return;
    _currentIndex = (_currentIndex + 1) % players.length;
    _phase = LocalPhase.waitingForSpin;
    notifyListeners();
  }
}
