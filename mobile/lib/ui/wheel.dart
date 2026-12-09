import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../net/protocol.dart';
import 'theme.dart';

/// Per-segment look, keyed by the server's stable `segment_id` (CKH-18):
/// text on the slice (max 2 lines, never a player name), fill colour and the
/// icon in `assets/wheel/icons/`. Unknown ids fall back to the server's own
/// challenge text on a neutral slice with no icon.
class WheelStyle {
  const WheelStyle(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final String icon;
}

const wheelStyles = <String, WheelStyle>{
  'drink_1': WheelStyle('Nhận\nthưởng', Color(0xFFFF7A1A), 'slot_1_uong_1_ly'),
  'drink_half': WheelStyle(
    'Thưởng\nmột nửa',
    Color(0xFFFFD60A),
    'slot_2_uong_nua_ly',
  ),
  'drink_2': WheelStyle('Thưởng\ngấp đôi', Color(0xFFFF5470), 'slot_3_uong_2_ly'),
  'left_drinks': WheelStyle(
    'Bên trái\nnhận thưởng',
    Color(0xFF2EC4B6),
    'slot_4_ben_trai_uong',
  ),
  'right_drinks': WheelStyle(
    'Bên phải\nnhận thưởng',
    Color(0xFF4D8BFF),
    'slot_5_ben_phai_uong',
  ),
  'choose_drinker': WheelStyle(
    'Chỉ định\nngười nhận',
    Color(0xFF3DDC84),
    'slot_6_chi_dinh_nguoi_uong',
  ),
  'all_drink': WheelStyle(
    'Cả bàn\ncùng thưởng',
    Color(0xFFF15BB5),
    'slot_7_tat_ca_cung_uong',
  ),
  'skip_turn': WheelStyle('Qua lượt', Color(0xFFA8E063), 'slot_8_qua_luot'),
};

String wheelLabel(WheelSegment s) => wheelStyles[s.id]?.label ?? s.challenge;

Color _fillFor(WheelSegment s, int i) =>
    wheelStyles[s.id]?.color ?? (i.isEven ? Palette.surface : Palette.slate);

/// Where on the wheel (fractions of the radius) the icon and the label sit.
const _iconRadius = 0.32;
const _labelRadius = 0.66;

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
  const WheelView({super.key, required this.segments, required this.angle});
  final List<WheelSegment> segments;
  final double angle;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(top: 30),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest;
                  final geometry = _Geometry(size);
                  final slice = 2 * math.pi / math.max(segments.length, 1);
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _WheelPainter(segments, angle),
                        ),
                      ),
                      // Icons stay upright while the wheel turns, so they are
                      // placed by angle instead of rotating with the canvas.
                      for (var i = 0; i < segments.length; i++)
                        if (wheelStyles[segments[i].id] case final style?)
                          _icon(geometry, style, -math.pi / 2 + i * slice),
                    ],
                  );
                },
              ),
            ),
          ),
          const _Pointer(),
        ],
      ),
    );
  }

  Widget _icon(_Geometry g, WheelStyle style, double mid) {
    final side = math.max(28.0, math.min(32.0, g.radius * 0.18));
    final at =
        g.center + Offset.fromDirection(mid + angle, g.radius * _iconRadius);
    return Positioned(
      left: at.dx - side / 2,
      top: at.dy - side / 2,
      width: side,
      height: side,
      child: ExcludeSemantics(
        child: SvgPicture.asset(
          'assets/wheel/icons/${style.icon}.svg',
          width: side,
          height: side,
        ),
      ),
    );
  }
}

class _Geometry {
  _Geometry(Size size)
    : center = Offset(size.width / 2, size.height / 2),
      radius = math.min(size.width, size.height) / 2 - 3;
  final Offset center;
  final double radius;
}

class _Pointer extends StatelessWidget {
  const _Pointer();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 44,
    height: 54,
    child: CustomPaint(painter: _PointerPainter()),
  );
}

class _PointerPainter extends CustomPainter {
  const _PointerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(3, 3)
      ..lineTo(size.width - 3, 3)
      ..lineTo(size.width / 2, size.height - 3)
      ..close();
    canvas.drawPath(path, Paint()..color = Palette.coral);
    canvas.drawPath(
      path,
      Paint()
        ..color = Palette.text
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.segments, this.angle);
  final List<WheelSegment> segments;
  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final count = segments.length;
    if (count == 0) return;
    final g = _Geometry(size);
    final radius = g.radius;
    final center = g.center;
    final slice = 2 * math.pi / count;
    final rect = Rect.fromCircle(center: center, radius: radius);
    // 13 px on an iPhone SE (radius ~160), a little bigger on large phones.
    final fontSize = (radius / 12).clamp(13.0, 16.0);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    canvas.translate(-center.dx, -center.dy);

    for (var i = 0; i < count; i++) {
      // Slice i is centred i slices clockwise from 12 o'clock (-90°).
      final mid = -math.pi / 2 + i * slice;
      canvas.drawArc(
        rect,
        mid - slice / 2,
        slice,
        true,
        Paint()..color = _fillFor(segments[i], i),
      );
      canvas.drawArc(
        rect,
        mid - slice / 2,
        slice,
        true,
        Paint()
          ..color = Palette.navy
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );

      final painter = TextPainter(
        text: TextSpan(
          text: wheelLabel(segments[i]),
          style: TextStyle(
            color: Palette.navy,
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: radius * 0.62);
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(mid);
      // Text runs along the radius, centred in the outer part of the slice.
      canvas.translate(radius * _labelRadius, 0);
      // Slices on the lower half (at rest) would read upside down: turn their
      // text 180° so it reads towards the centre instead.
      if (i * slice >= math.pi - 1e-6) canvas.rotate(math.pi);
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    }

    // Outer rim.
    canvas.drawCircle(
      center,
      radius - 4,
      Paint()
        ..color = Palette.lime
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8,
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Palette.navy
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    // Hub.
    canvas.drawCircle(center, radius * 0.13, Paint()..color = Palette.text);
    canvas.drawCircle(
      center,
      radius * 0.13,
      Paint()
        ..color = Palette.navy
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) =>
      old.angle != angle || old.segments != segments;
}
