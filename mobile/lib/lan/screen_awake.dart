// Keeps the screen on while a Wi-Fi room is alive. A locked host would drop
// the server; a locked guest would be counted as disconnected and lose a turn.
import 'package:wakelock_plus/wakelock_plus.dart';

abstract class ScreenAwake {
  Future<void> enable();
  Future<void> disable();
}

class WakelockScreenAwake implements ScreenAwake {
  const WakelockScreenAwake();

  @override
  Future<void> enable() async {
    try {
      await WakelockPlus.enable();
    } catch (_) {
      // No plugin (tests, unsupported platform): not fatal.
    }
  }

  @override
  Future<void> disable() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {}
  }
}
