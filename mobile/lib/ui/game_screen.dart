import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../net/protocol.dart';
import '../net/room_client.dart';
import '../state/app_controller.dart';
import 'result_overlay.dart';
import 'theme.dart';
import 'widgets.dart';
import 'result_text.dart';
import 'wheel.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.controller,
    this.lockSpin = false,
  });
  final AppController controller;

  /// Wi-Fi mode: the host is absent, so nobody can spin until it is back.
  final bool lockSpin;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  static const _spinDuration = Duration(milliseconds: 2400);
  static const _revealFallback = Duration(seconds: 3);

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: _spinDuration,
  );
  double _angleFrom = 0;
  double _angleTo = 0;
  double _angle = 0;

  /// Spin whose popup may be shown (animation finished or never needed).
  int? _revealedSpinId;
  int? _handledSpinId;
  Timer? _fallback;
  Timer? _ticker;
  bool _spinTapped = false;
  bool _reduceMotion = false;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      setState(() => _angle = spinAngleAt(_anim.value, _angleFrom, _angleTo));
    });
    _anim.addStatusListener((status) {
      if (status == AnimationStatus.completed) _reveal(_handledSpinId);
    });
    // Late join / reconnect straight into an open result: park the wheel on
    // it and show the popup without animating.
    final room = c.state.room;
    final result = room?.result;
    if (room != null && result != null) {
      _angle = _angleTo = _targetFor(room, result);
      _revealedSpinId = result.spinId;
    }
    c.addListener(_onController);
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && c.state.room?.grace != null) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void dispose() {
    c.removeListener(_onController);
    _fallback?.cancel();
    _ticker?.cancel();
    _anim.dispose();
    super.dispose();
  }

  double _targetFor(RoomState room, SpinResult result) {
    final index = room.wheel.indexWhere((s) => s.id == result.segmentId);
    return angleForSegment(math.max(index, 0), math.max(room.wheel.length, 1));
  }

  void _onController() {
    if (!mounted) return;
    final state = c.state;
    final room = state.room;
    final result = room?.result;
    if (result == null) {
      // Result closed (dismissed, or the spinner dropped): reset local state.
      _spinTapped = false;
      _fallback?.cancel();
      if (_anim.isAnimating) _anim.stop();
    } else if (state.animateSpinId == result.spinId &&
        _handledSpinId != result.spinId) {
      _startSpin(room!, result);
    } else if (state.animateSpinId != result.spinId &&
        _revealedSpinId != result.spinId) {
      // Result we never saw happen (reconnect): show it immediately.
      _angle = _targetFor(room!, result);
      _revealedSpinId = result.spinId;
    }
    setState(() {});
  }

  void _startSpin(RoomState room, SpinResult result) {
    _handledSpinId = result.spinId;
    HapticFeedback.mediumImpact();
    final target = _targetFor(room, result);
    // Always spin forward: 4 full turns plus the remaining distance.
    final twoPi = 2 * math.pi;
    final delta = ((target - _angle) % twoPi + twoPi) % twoPi;
    _angleFrom = _angle;
    _angleTo = _angle + 4 * twoPi + delta;
    _fallback?.cancel();
    _fallback = Timer(_revealFallback, () => _reveal(result.spinId));
    if (_reduceMotion) {
      _angle = _angleTo;
      Timer(const Duration(milliseconds: 150), () => _reveal(result.spinId));
      return;
    }
    _anim.forward(from: 0);
  }

  void _reveal(int? spinId) {
    if (!mounted || spinId == null) return;
    _fallback?.cancel();
    final current = c.state.room?.result;
    if (current?.spinId != spinId) return;
    HapticFeedback.lightImpact();
    setState(() => _revealedSpinId = spinId);
  }

  void _onSpinPressed(RoomState room) {
    final state = c.state;
    if (state.status != ConnectionStatus.connected) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Đang mất kết nối, chờ kết nối lại…')),
        );
      return;
    }
    if (!state.isMyTurn) {
      final who = room.playerById(room.currentPlayerId)?.name;
      final text = who == null
          ? 'Đang chờ người chơi tiếp theo…'
          : 'Đang chờ lượt của $who';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
      return;
    }
    if (_spinTapped) return;
    setState(() => _spinTapped = true);
    c.spin();
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rời phòng?'),
        content: const Text(
          'Nếu đang tới lượt bạn, cả phòng sẽ phải chờ tối đa 20 giây.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Ở lại'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rời phòng'),
          ),
        ],
      ),
    );
    if (leave == true) await c.leave();
  }

  @override
  Widget build(BuildContext context) {
    final state = c.state;
    final room = state.room!;
    final result = room.result;
    final animating = result != null && state.animateSpinId == result.spinId;
    final popupVisible =
        result != null && (!animating || _revealedSpinId == result.spinId);
    final current = room.playerById(room.currentPlayerId);
    final online = state.status == ConnectionStatus.connected;
    final canSpin =
        online &&
        state.isMyTurn &&
        room.phase == Phase.waitingForSpin &&
        !_spinTapped &&
        !widget.lockSpin &&
        room.grace == null;

    return PopScope(
      // Back never closes the result popup; otherwise it asks to leave.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !popupVisible) _confirmLeave();
      },
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              AnimatedOpacity(
                key: const ValueKey('game_body'),
                opacity: online ? 1 : 0.45,
                duration: const Duration(milliseconds: 200),
                child: Column(
                  children: [
                    _Header(
                      room: room,
                      myId: state.myPlayerId,
                      onLeave: _confirmLeave,
                    ),
                    _StatusBar(
                      room: room,
                      currentName: current?.name,
                      isMe: state.isMyTurn,
                    ),
                    if (room.grace != null) _GraceBanner(room: room),
                    Expanded(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 380),
                            child: WheelView(
                              segments: room.wheel,
                              angle: _angle,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: SpinButton(
                        enabled: canSpin,
                        onPressed: () => _onSpinPressed(room),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
                      child: ResponsibleNote(),
                    ),
                  ],
                ),
              ),
              if (popupVisible)
                Positioned.fill(
                  child: ResultOverlay(
                    key: ValueKey(result.spinId),
                    spinnerName:
                        room.playerById(result.spinnerId)?.name ?? 'Người chơi',
                    text: resultTextFor(
                      segmentId: result.segmentId,
                      challenge: result.challenge,
                      spinnerId: result.spinnerId,
                      players: room.players,
                    ),
                    canDismiss: online && result.spinnerId == state.myPlayerId,
                    offline: !online,
                    onDismiss: c.dismissResult,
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

class _Header extends StatelessWidget {
  const _Header({
    required this.room,
    required this.myId,
    required this.onLeave,
  });
  final RoomState room;
  final String? myId;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Row(
        children: [
          RoomCodeChip(code: room.code, fontSize: 18),
          const SizedBox(width: 12),
          Expanded(
            child: PlayerStrip(
              players: room.players,
              currentPlayerId: room.currentPlayerId,
            ),
          ),
          IconButton(
            key: const ValueKey('leave_button'),
            tooltip: 'Rời phòng',
            onPressed: onLeave,
            icon: const Icon(Icons.logout_rounded, color: Palette.muted),
          ),
        ],
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.room,
    required this.currentName,
    required this.isMe,
  });
  final RoomState room;
  final String? currentName;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final String text;
    if (isMe) {
      text = room.phase == Phase.resultOpen
          ? 'Hoàn thành thử thách rồi bấm Đã xong'
          : 'Đến lượt bạn — bấm QUAY!';
    } else if (currentName == null) {
      text = 'Đang chờ người chơi kết nối lại…';
    } else {
      text = 'Lượt của $currentName';
    }
    return StatusBox(text: text, highlight: isMe);
  }
}

/// The rounded "whose turn / what to do" banner above the wheel.
class StatusBox extends StatelessWidget {
  const StatusBox({super.key, required this.text, required this.highlight});
  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('status_bar'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(
        color: highlight ? Palette.lime : Palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: highlight ? Palette.navy : Palette.text,
        ),
      ),
    );
  }
}

class _GraceBanner extends StatelessWidget {
  const _GraceBanner({required this.room});
  final RoomState room;

  @override
  Widget build(BuildContext context) {
    final grace = room.grace!;
    final name = room.playerById(grace.playerId)?.name ?? 'Người chơi';
    // The server sends an absolute deadline; clamp to its 20 s window so a
    // skewed device clock cannot show nonsense.
    final msLeft = grace.endsAtUnixMs - DateTime.now().millisecondsSinceEpoch;
    final secs = (msLeft / 1000).ceil().clamp(0, 20);
    return Container(
      key: const ValueKey('grace_banner'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Palette.coral.withValues(alpha: 0.18),
        border: Border.all(color: Palette.coral, width: 2),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.wifi_off_rounded, color: Palette.coral),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '$name đang kết nối lại — ${secs}s',
              style: const TextStyle(
                color: Palette.text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SpinButton extends StatelessWidget {
  const SpinButton({super.key, required this.enabled, required this.onPressed});
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // Disabled looks disabled but stays tappable, so a viewer who taps gets
    // "Đang chờ lượt của <tên>".
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'QUAY',
      child: SizedBox(
        height: 72,
        width: double.infinity,
        child: Material(
          color: enabled ? Palette.lime : Palette.slate,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Palette.navy, width: 3),
          ),
          child: InkWell(
            key: const ValueKey('spin_button'),
            customBorder: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            onTap: onPressed,
            child: Center(
              child: Text(
                'QUAY',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                  color: enabled ? Palette.navy : Palette.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal avatar row. With 8 players it does not fit on a phone, so it
/// keeps the current player scrolled into view (centred when possible).
class PlayerStrip extends StatefulWidget {
  const PlayerStrip({
    super.key,
    required this.players,
    required this.currentPlayerId,
  });
  final List<Player> players;
  final String? currentPlayerId;

  static const avatarSize = 36.0;
  static const gap = 6.0;

  @override
  State<PlayerStrip> createState() => _PlayerStripState();
}

class _PlayerStripState extends State<PlayerStrip> {
  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _reveal(animate: false),
    );
  }

  @override
  void didUpdateWidget(PlayerStrip old) {
    super.didUpdateWidget(old);
    if (old.currentPlayerId != widget.currentPlayerId ||
        old.players.length != widget.players.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _reveal({bool animate = true}) {
    if (!mounted || !_controller.hasClients) return;
    final index = widget.players.indexWhere(
      (p) => p.id == widget.currentPlayerId,
    );
    if (index < 0) return;
    const slot = PlayerStrip.avatarSize + PlayerStrip.gap;
    final position = _controller.position;
    final target = (index * slot - (position.viewportDimension - slot) / 2)
        .clamp(0.0, position.maxScrollExtent);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!animate || reduce) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final players = widget.players;
    return SizedBox(
      key: const ValueKey('player_strip'),
      height: 48,
      child: ListView.separated(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        itemCount: players.length,
        separatorBuilder: (_, _) => const SizedBox(width: PlayerStrip.gap),
        itemBuilder: (context, i) => Center(
          child: PlayerAvatar(
            key: ValueKey('strip_avatar_${players[i].id}'),
            player: players[i],
            slot: i,
            size: PlayerStrip.avatarSize,
            highlight: players[i].id == widget.currentPlayerId,
          ),
        ),
      ),
    );
  }
}
