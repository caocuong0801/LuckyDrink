import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/room_client.dart';
import 'package:luckydrink/app.dart';
import 'package:luckydrink/state/app_controller.dart';
import 'package:luckydrink/state/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppController> _controller(Map<String, Object> initial) async {
  SharedPreferences.setMockInitialValues(initial);
  final prefs = await SharedPreferences.getInstance();
  return AppController(
    client: RoomClient(
      url: Uri.parse('ws://test/ws'),
      credentials: MemoryCredentialsStore(),
    ),
    settings: Settings(prefs),
  );
}

void main() {
  testWidgets('first launch shows the 18+ notice, accepting remembers it', (
    tester,
  ) async {
    final c = await _controller({});
    await tester.pumpWidget(LuckyDrinkApp(controller: c));
    expect(find.byKey(const ValueKey('age_gate_title')), findsOneWidget);
    expect(find.byKey(const ValueKey('drink_drive_note')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('age_gate_accept')));
    await tester.pump();
    expect(find.byKey(const ValueKey('age_gate_title')), findsNothing);
    expect(find.byKey(const ValueKey('drink_drive_note')), findsOneWidget);
    expect(c.settings.ageGateAccepted, isTrue);
  });

  testWidgets('second launch skips the notice', (tester) async {
    final c = await _controller({Settings.ageGateKey: true});
    await tester.pumpWidget(LuckyDrinkApp(controller: c));
    expect(find.byKey(const ValueKey('age_gate_title')), findsNothing);
    expect(find.byKey(const ValueKey('drink_drive_note')), findsOneWidget);
  });

  testWidgets('under 18 cannot continue and is offered to close the app', (
    tester,
  ) async {
    final c = await _controller({});
    await tester.pumpWidget(LuckyDrinkApp(controller: c));
    await tester.tap(find.byKey(const ValueKey('age_gate_decline')));
    await tester.pump();
    expect(find.byKey(const ValueKey('age_gate_underage')), findsOneWidget);
    expect(find.byKey(const ValueKey('age_gate_accept')), findsNothing);
    expect(c.settings.ageGateAccepted, isFalse);
  });
}
