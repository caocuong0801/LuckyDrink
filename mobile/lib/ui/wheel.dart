import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../net/protocol.dart';
import '../local/local_wheel.dart' show soloWheelLabels;
import 'theme.dart';

/// Short wheel labels keyed by the server's stable `segment_id`. Unknown ids
/// fall back to the server's own challenge text.
const _shortLabels = {
  'small_sip': 'Uống 1\nngụm nhỏ',
  'choose_sip': 'Chọn người\nuống 1 ngụm',
  'table_sip': 'Cả bàn\nuống 1 ngụm',
  'switch_seats': 'Đổi chỗ\nbên phải',
  'embarrassing_story': 'Kể chuyện\nxấu hổ',
  'praise_someone': 'Khen thật\nlòng',
  'animal_imitation': 'Bắt chước\ncon vật',
  'sing_a_line': 'Hát\n1 câu',
  'group_photo_pose': 'Tạo dáng\nảnh nhóm',
  'fun_rule': 'Luật vui\n1 vòng',
  'skip_challenge': 'Miễn\nthử thách',
  'water_break': 'Uống nước\n/ nghỉ',
};

/// Wheel label for [s]. With [solo] (one player, offline mode) a few
/// segments use a self-directed label instead.
String wheelLabel(WheelSegment s, {bool solo = false}) =>
    (solo ? soloWheelLabels[s.id] : null) ?? _shortLabels[s.id] ?? s.challenge;

/// Wheel rotation (radians, clockwise) that puts segment [index] under the
/// fixed pointer at 12 o'clock.
double angleForSegment(int index, int count) => -2 * math.pi * index / count;

/// The 2.4 s motion from the style guide: 0.2 s anticipation, 1.8 s
/// decelerate, 0.4 s settle. [t] is 0..1 over the whole animation.
double spinAngleAt(double t, double from, double to) {
  const total = 2.4;
  final seconds = t * total;
  const anticipation = 0.18; // radians (~10°) pulled back
  const overshoot = 0.10; // radians (~6°) past the target, then settle
  if (seconds < 0.2) {
    return from - anticipation * Curves.easeOut.transform(seconds / 0.2);
  }
  if (seconds < 2.0) {
    final p = Curves.easeOutCubic.transform((seconds - 0.2) / 1.8);
    final start = from - anticipation;
    final end = to + overshoot;
    return start + (end - start) * p;
  }
  final p = Curves.easeInOut.transform((seconds - 2.0) / 0.4);
  return to + overshoot * (1 - p);
}

class WheelView extends StatelessWidget {
  const WheelView({
    super.key,
    required this.segments,
    required this.angle,
    this.solo = false,
  });
  final List<WheelSegment> segments;
  final double angle;
  final bool solo;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(top: 18),
              child: CustomPaint(painter: _WheelPainter(segments, angle, solo)),
            ),
          ),
          const _Pointer(),
        ],
      ),
    );
  }
}

class _Pointer extends StatelessWidget {
  const _Pointer();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 40,
    height: 50,
    child: CustomPaint(painter: _PointerPainter()),
  );
}

class _PointerPainter extends CustomPainter {
  const _PointerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(2, 2)
      ..lineTo(size.width - 2, 2)
      ..lineTo(size.width / 2, size.height - 2)
      ..close();
    canvas.drawPath(path, Paint()..color = Palette.coral);
    canvas.drawPath(
      path,
      Paint()
        ..color = Palette.navy
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.segments, this.angle, this.solo);
  final List<WheelSegment> segments;
  final double angle;
  final bool solo;

  @override
  void paint(Canvas canvas, Size size) {
    final count = segments.length;
    if (count == 0) return;
    final radius = math.min(size.width, size.height) / 2 - 3;
    final center = Offset(size.width / 2, size.height / 2);
    final slice = 2 * math.pi / count;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    canvas.translate(-center.dx, -center.dy);

    for (var i = 0; i < count; i++) {
      // Slice i is centred i slices clockwise from 12 o'clock (-90°).
      final mid = -math.pi / 2 + i * slice;
      final fill = Paint()
        ..color = i.isEven ? Palette.surface : const Color(0xFF2A3A5E);
      canvas.drawArc(rect, mid - slice / 2, slice, true, fill);
      canvas.drawArc(
        rect,
        mid - slice / 2,
        slice,
        true,
        Paint()
          ..color = Palette.navy
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );

      final painter = TextPainter(
        text: TextSpan(
          text: wheelLabel(segments[i], solo: solo),
          style: TextStyle(
            color: Palette.text,
            fontSize: radius / 14,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: radius * 0.52);
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(mid);
      // Text runs along the radius, centred in the outer part of the slice.
      canvas.translate(radius * 0.62, 0);
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    }

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Palette.navy
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
    canvas.drawCircle(center, radius * 0.1, Paint()..color = Palette.lime);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) =>
      old.angle != angle || old.segments != segments || old.solo != solo;
}
