import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Full-screen result popup. Deliberately has no close affordance: only the
/// spinner gets an enabled "Đã xong" button, everyone else waits.
class ResultOverlay extends StatelessWidget {
  const ResultOverlay({
    super.key,
    required this.spinnerName,
    required this.challenge,
    required this.canDismiss,
    required this.onDismiss,
    required this.reduceMotion,
    this.offline = false,
    this.title,
  });

  final String spinnerName;
  final String challenge;
  final bool canDismiss;
  final VoidCallback onDismiss;
  final bool reduceMotion;

  /// Replaces the default "{spinnerName} vừa quay được" heading.
  final String? title;

  /// Socket is down: the popup stays (the server decides when it closes) but
  /// is dimmed and cannot be confirmed until we are back online.
  final bool offline;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: reduceMotion ? 150 : 300),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: reduceMotion ? 1 : 0.85 + 0.15 * t,
          child: child,
        ),
      ),
      child: Container(
        key: const ValueKey('result_popup'),
        color: const Color(0xE610172A), // modal scrim, absorbs all taps
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _BurstPainter()),
              ),
            ),
            Opacity(
              opacity: offline ? 0.55 : 1,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 420),
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                decoration: BoxDecoration(
                  color: Palette.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Palette.navy, width: 3),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title ?? '$spinnerName vừa quay được',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Palette.muted,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      challenge,
                      key: const ValueKey('result_challenge'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Palette.coral,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 28),
                    FilledButton(
                      key: const ValueKey('dismiss_button'),
                      onPressed: canDismiss ? onDismiss : null,
                      child: const Text('Đã xong'),
                    ),
                    if (offline) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Đang mất kết nối — chờ kết nối lại…',
                        key: ValueKey('popup_offline'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Palette.coral, fontSize: 15),
                      ),
                    ] else if (!canDismiss) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Chờ $spinnerName xác nhận',
                        key: const ValueKey('waiting_confirm'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Palette.muted,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  const _BurstPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.longestSide;
    final paint = Paint()..color = Palette.coral.withValues(alpha: 0.06);
    const rays = 16;
    for (var i = 0; i < rays; i += 2) {
      final a0 = 2 * math.pi * i / rays;
      final a1 = 2 * math.pi * (i + 1) / rays;
      canvas.drawPath(
        Path()
          ..moveTo(center.dx, center.dy)
          ..lineTo(
            center.dx + radius * math.cos(a0),
            center.dy + radius * math.sin(a0),
          )
          ..lineTo(
            center.dx + radius * math.cos(a1),
            center.dy + radius * math.sin(a1),
          )
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
