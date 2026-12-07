// UI-driven round for ONE device. Run the same file on three devices (or
// simulators) with different roles; the room code is handed to the guests.
//
//   flutter test integration_test/round_test.dart -d <host-device> \
//     --dart-define=ROLE=host --dart-define=NAME=An
//   flutter test integration_test/round_test.dart -d <guest-device> \
//     --dart-define=ROLE=guest --dart-define=NAME=Binh --dart-define=ROOM_CODE=ABC123
//
// Two modes (--dart-define=MODE=online|wifi, default online):
//  * online: needs a Rust server reachable at the platform default URL (see
//    mobile/README.md) or --dart-define=WS_URL=ws://<LAN-IP>:3000/ws, and a
//    build with --dart-define=LUCKYDRINK_ONLINE=true (online mode is hidden).
//  * wifi: no server. The host phone creates the room; the guests enter the
//    host's `ip:port` (ADDR) and ROOM_CODE through the manual-entry form (a QR
//    code cannot be scanned by a test). See tool/three_device_round.sh.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:luckydrink/main.dart' as app;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const role = String.fromEnvironment('ROLE', defaultValue: 'host');
const name = String.fromEnvironment('NAME', defaultValue: 'An');
const roomCode = String.fromEnvironment('ROOM_CODE');
const mode = String.fromEnvironment('MODE', defaultValue: 'online');
const hostAddr = String.fromEnvironment('ADDR');
const wifi = mode == 'wifi';
const players = int.fromEnvironment('PLAYERS', defaultValue: 3);
const holdMs = int.fromEnvironment('HOLD_MS', defaultValue: 4000);

Future<void> pumpFor(WidgetTester t, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> waitUntil(
  WidgetTester t,
  bool Function() test,
  String why, {
  Duration timeout = const Duration(seconds: 90),
}) async {
  final end = DateTime.now().add(timeout);
  while (!test()) {
    if (DateTime.now().isAfter(end)) fail('[$name] timed out: $why');
    await t.pump(const Duration(milliseconds: 100));
  }
}

bool shown(Key key) => find.byKey(key).evaluate().isNotEmpty;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('$role $name plays one full round of $players', (tester) async {
    // Fresh install semantics: no stale credentials from earlier runs.
    await (await SharedPreferences.getInstance()).clear();
    app.main();
    await pumpFor(tester, const Duration(seconds: 2));

    if (wifi) {
      await tester.tap(find.byKey(const ValueKey('wifi_play')));
      await pumpFor(tester, const Duration(seconds: 1));
    }
    await tester.enterText(find.byKey(const ValueKey('name_field')), name);
    if (role == 'host') {
      await tester.tap(
        find.byKey(ValueKey(wifi ? 'wifi_host' : 'create_room')),
      );
      await waitUntil(
        tester,
        () => shown(const ValueKey('room_code_text')),
        'lobby after create',
      );
      final code = tester
          .widget<Text>(find.byKey(const ValueKey('room_code_text')))
          .data!;
      debugPrint('ROOM_CODE=$code');
      if (wifi) {
        await waitUntil(
          tester,
          () => shown(const ValueKey('manual_address')),
          'host address under the QR code',
        );
        final text = tester
            .widget<Text>(find.byKey(const ValueKey('manual_address')))
            .data!;
        // "Hoặc nhập tay: 192.168.1.5:47391 · 172.20.10.1:47391"
        final addrs = RegExp(r'\d+\.\d+\.\d+\.\d+:\d+')
            .allMatches(text)
            .map((m) => m.group(0)!)
            .join(',');
        debugPrint('ADDR=$addrs');
        expect(shown(const ValueKey('invite_qr')), isTrue, reason: 'QR shown');
      }
      await waitUntil(
        tester,
        () => find.text('Người chơi $players/8').evaluate().isNotEmpty,
        '$players players in the lobby',
        timeout: const Duration(minutes: 6),
      );
      debugPrint('LOBBY_FULL name=$name');
      await pumpFor(tester, const Duration(seconds: 2));
      await tester.tap(find.byKey(const ValueKey('start_game')));
    } else {
      if (wifi) {
        await tester.tap(find.byKey(const ValueKey('wifi_join')));
        await pumpFor(tester, const Duration(seconds: 2));
        // No camera on a simulator (the screen opens the form by itself);
        // with a camera, switch to manual entry.
        if (!shown(const ValueKey('manual_address_field'))) {
          await tester.tap(find.byKey(const ValueKey('toggle_manual')));
          await pumpFor(tester, const Duration(milliseconds: 500));
        }
        await tester.enterText(
          find.byKey(const ValueKey('manual_address_field')),
          hostAddr,
        );
        await tester.enterText(
          find.byKey(const ValueKey('manual_room_field')),
          roomCode,
        );
        await tester.tap(find.byKey(const ValueKey('manual_join')));
      } else {
        await tester.enterText(
          find.byKey(const ValueKey('code_field')),
          roomCode,
        );
        await tester.tap(find.byKey(const ValueKey('join_room')));
      }
      await waitUntil(
        tester,
        () => shown(const ValueKey('room_code_text')),
        'lobby after join',
      );
      debugPrint('JOINED name=$name');
      await waitUntil(
        tester,
        () => shown(const ValueKey('waiting_host')),
        'waiting-for-host text',
      );
    }

    await waitUntil(
      tester,
      () => shown(const ValueKey('spin_button')),
      'game screen',
    );
    debugPrint('GAME_STARTED name=$name');

    var rounds = 0;
    var spun = false;
    while (rounds < players) {
      final popup = shown(const ValueKey('result_popup'));
      final myTurn = find
          .text('Đến lượt bạn — bấm QUAY!')
          .evaluate()
          .isNotEmpty;
      if (myTurn && !popup && !spun) {
        await pumpFor(tester, const Duration(seconds: 1));
        await tester.tap(find.byKey(const ValueKey('spin_button')));
        await waitUntil(
          tester,
          () => shown(const ValueKey('result_popup')),
          'popup after my spin',
        );
        final challenge = tester
            .widget<Text>(find.byKey(const ValueKey('result_challenge')))
            .data;
        final dismiss = tester.widget<FilledButton>(
          find.byKey(const ValueKey('dismiss_button')),
        );
        expect(dismiss.onPressed, isNotNull, reason: 'spinner can dismiss');
        debugPrint(
          'POPUP_OPEN name=$name round=${rounds + 1} spinner=me '
          'challenge="$challenge"',
        );
        await pumpFor(tester, Duration(milliseconds: holdMs));
        await tester.tap(find.byKey(const ValueKey('dismiss_button')));
        await waitUntil(
          tester,
          () => !shown(const ValueKey('result_popup')),
          'popup closed after my dismiss',
        );
        spun = true;
        rounds++;
        debugPrint('POPUP_CLOSED name=$name round=$rounds');
      } else if (popup) {
        final challenge = tester
            .widget<Text>(find.byKey(const ValueKey('result_challenge')))
            .data;
        final dismiss = tester.widget<FilledButton>(
          find.byKey(const ValueKey('dismiss_button')),
        );
        expect(dismiss.onPressed, isNull, reason: 'viewer cannot dismiss');
        expect(shown(const ValueKey('waiting_confirm')), isTrue);
        debugPrint(
          'POPUP_OPEN name=$name round=${rounds + 1} spinner=other '
          'challenge="$challenge"',
        );
        await waitUntil(
          tester,
          () => !shown(const ValueKey('result_popup')),
          'popup closed by the spinner',
          timeout: const Duration(seconds: 30),
        );
        rounds++;
        debugPrint('POPUP_CLOSED name=$name round=$rounds');
      } else {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    debugPrint('ROUND_COMPLETE name=$name rounds=$rounds');
    await pumpFor(tester, const Duration(seconds: 2));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
