import 'package:material_ui/material_ui.dart';

import '../net/protocol.dart';
import 'theme.dart';

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    final runes = parts.first.runes.toList();
    return String.fromCharCodes(runes.take(2)).toUpperCase();
  }
  return (String.fromCharCodes([parts.first.runes.first]) +
          String.fromCharCodes([parts.last.runes.first]))
      .toUpperCase();
}

/// Coloured circle with initials; colour is fixed by join-order slot.
class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({
    super.key,
    required this.player,
    required this.slot,
    this.size = 44,
    this.highlight = false,
  });

  final Player player;
  final int slot;
  final double size;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final color = Palette.avatars[slot % Palette.avatars.length];
    return Opacity(
      opacity: player.connected ? 1 : 0.4,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: highlight ? Palette.text : Palette.navy,
            width: highlight ? 4 : 3,
          ),
        ),
        child: Text(
          initials(player.name),
          style: TextStyle(
            color: Palette.navy,
            fontWeight: FontWeight.w900,
            fontSize: size * 0.38,
          ),
        ),
      ),
    );
  }
}

class RoomCodeChip extends StatelessWidget {
  const RoomCodeChip({super.key, required this.code, this.fontSize = 22});
  final String code;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Text(
    code,
    key: const ValueKey('room_code_text'),
    style: TextStyle(
      fontFamily: 'Menlo',
      fontFamilyFallback: const ['monospace', 'Courier'],
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      letterSpacing: 4,
      color: Palette.lime,
    ),
  );
}

class ResponsibleNote extends StatelessWidget {
  const ResponsibleNote({super.key});

  @override
  Widget build(BuildContext context) => const Text(
    '18+ · Chơi có chừng mực — đổi phần thưởng thành nước lọc hoặc thử thách, hoặc bỏ qua bất cứ lúc nào.',
    textAlign: TextAlign.center,
    style: TextStyle(color: Palette.muted, fontSize: 13, height: 1.3),
  );
}
