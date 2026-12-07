import 'package:material_ui/material_ui.dart';

import '../../net/protocol.dart';
import '../theme.dart';

/// Shown when a Wi-Fi room ended. Texts are the Game Designer's.
class RoomClosedScreen extends StatelessWidget {
  const RoomClosedScreen({
    super.key,
    required this.reason,
    required this.onHome,
  });

  final RoomClosedReason reason;
  final VoidCallback onHome;

  static String messageFor(RoomClosedReason reason) => switch (reason) {
    RoomClosedReason.hostEnded => 'Chủ phòng đã kết thúc phòng',
    RoomClosedReason.hostLost => 'Phòng đã kết thúc vì mất chủ phòng',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.door_front_door_rounded,
                size: 72,
                color: Palette.coral,
              ),
              const SizedBox(height: 16),
              Text(
                messageFor(reason),
                key: const ValueKey('room_closed_message'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: Palette.text,
                ),
              ),
              const SizedBox(height: 28),
              FilledButton(
                key: const ValueKey('room_closed_home'),
                onPressed: onHome,
                child: const Text('Về màn hình chính'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
