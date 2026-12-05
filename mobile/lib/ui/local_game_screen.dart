import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../local/local_game.dart';
import '../local/local_wheel.dart';
import 'game_screen.dart' show PlayerStrip, SpinButton, StatusBox;
import 'result_overlay.dart';
import 'theme.dart';
import 'wheel.dart';

/// "Chơi 1 máy" game: one wheel on this device, turns pass in entry order.
/// Mirrors the online screen's look and spin motion but needs no server.
class LocalGameScreen extends StatefulWidget {
  LocalGameScreen({super.key, required this.names, this.random})
    : assert(names.isNotEmpty);

  final List<String> names;

  /// Injectable for tests.
  final math.Random? random;

  @override
  State<LocalGameScreen> createState() => _LocalGameScreenState();
}

class _LocalGameScreenState extends State<LocalGameScreen>
    with SingleTickerProviderStateMixin {
  static const _spinDuration = Duration(milliseconds: 2400);

  late final LocalGame _game = LocalGame(
    names: widget.names,
    random: widget.random,
  );
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: _spinDuration,
  );
  double _angleFrom = 0;
  double _angleTo = 0;
  double _angle = 0;
  int _animatedSpinId = 0;
  Timer? _reduceMotionTimer;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      setState(() => _angle = spinAngleAt(_anim.value, _angleFrom, _angleTo));
    });
    _anim.addStatusListener((status) {
      if (status == AnimationStatus.completed) _game.reveal();
    });
    _game.addListener(_onGame);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void dispose() {
    _game.removeListener(_onGame);
    _reduceMotionTimer?.cancel();
    _anim.dispose();
    _game.dispose();
    super.dispose();
  }

  void _onGame() {
    if (!mounted) return;
    if (_game.phase == LocalPhase.spinning && _animatedSpinId != _game.spinId) {
      _startSpin();
    }
    setState(() {});
  }

  void _startSpin() {
    _animatedSpinId = _game.spinId;
    HapticFeedback.mediumImpact();
    final twoPi = 2 * math.pi;
    final target = angleForSegment(_game.segmentIndex!, localWheel.length);
    final delta = ((target - _angle) % twoPi + twoPi) % twoPi;
    _angleFrom = _angle;
    // Always spin forward: 4 full turns plus the remaining distance.
    _angleTo = _angle + 4 * twoPi + delta;
    if (_reduceMotion) {
      _angle = _angleTo;
      _reduceMotionTimer?.cancel();
      _reduceMotionTimer = Timer(
        const Duration(milliseconds: 150),
        _game.reveal,
      );
      return;
    }
    _anim.forward(from: 0);
  }

  Future<void> _confirmExit() async {
    final exit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Thoát ván?'),
        content: const Text('Ván đang chơi sẽ mất, không lưu lại.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Ở lại'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Thoát'),
          ),
        ],
      ),
    );
    if (exit == true && mounted) Navigator.of(context).pop();
  }

  String _statusText() {
    final name = _game.current.name;
    return switch (_game.phase) {
      LocalPhase.waitingForSpin =>
        _game.solo ? 'Đến lượt bạn — bấm QUAY!' : 'Lượt của $name',
      LocalPhase.spinning => 'Đang quay…',
      LocalPhase.resultOpen =>
        _game.solo
            ? 'Làm thử thách rồi bấm Đã xong'
            : '$name: làm thử thách rồi bấm Đã xong',
    };
  }

  @override
  Widget build(BuildContext context) {
    final solo = _game.solo;
    final popupVisible = _game.phase == LocalPhase.resultOpen;
    final canSpin = _game.phase == LocalPhase.waitingForSpin;

    return PopScope(
      // Back never closes the popup; otherwise it asks before leaving.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !popupVisible) _confirmExit();
      },
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                    child: Row(
                      children: [
                        const Text(
                          'Chơi 1 máy',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: Palette.text,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: solo
                              ? const SizedBox(height: 48)
                              : PlayerStrip(
                                  players: _game.players,
                                  currentPlayerId: _game.current.id,
                                ),
                        ),
                        IconButton(
                          key: const ValueKey('local_exit_button'),
                          tooltip: 'Thoát về trang chủ',
                          onPressed: _confirmExit,
                          icon: const Icon(
                            Icons.logout_rounded,
                            color: Palette.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusBox(
                    text: _statusText(),
                    highlight: _game.phase == LocalPhase.waitingForSpin,
                  ),
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: WheelView(
                            segments: localWheelSegments(solo: solo),
                            angle: _angle,
                            solo: solo,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    child: SpinButton(
                      enabled: canSpin,
                      onPressed: () {
                        if (canSpin) _game.spin();
                      },
                    ),
                  ),
                ],
              ),
              if (popupVisible)
                Positioned.fill(
                  child: ResultOverlay(
                    key: ValueKey(_game.spinId),
                    spinnerName: _game.current.name,
                    title: solo ? 'Thử thách của bạn' : null,
                    challenge: _game.challenge!,
                    canDismiss: true,
                    onDismiss: _game.dismiss,
                    reduceMotion: _reduceMotion,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
