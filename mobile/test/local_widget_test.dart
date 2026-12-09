import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/app.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/protocol.dart';
import 'package:luckydrink/net/room_client.dart';
import 'package:luckydrink/state/app_controller.dart';
import 'package:luckydrink/state/settings.dart';
import 'package:luckydrink/ui/local_game_screen.dart';
import 'package:luckydrink/ui/local_setup_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_game_test.dart' show SeqRandom;

class Rig {
  late AppController controller;

  /// Every attempt to open a socket. "Chơi 1 máy" must never add to this.
  int connectAttempts = 0;

  static Future<Rig> start(WidgetTester tester, {Session? savedSession}) async {
    SharedPreferences.setMockInitialValues({Settings.ageGateKey: true});
    final prefs = await SharedPreferences.getInstance();
    final rig = Rig();
    final client = RoomClient(
      url: Uri.parse('ws://test/ws'),
      credentials: MemoryCredentialsStore(savedSession),
      backoff: (_) => const Duration(seconds: 30),
      connector: (_) async {
        rig.connectAttempts++;
        throw StateError('network is off');
      },
    );
    rig.controller = AppController(
      client: client,
      settings: Settings(prefs),
      onlineEnabled: true, // the online mode is hidden by default (CKH-16)
    );
    await tester.pumpWidget(
      LuckyDrinkApp(controller: rig.controller, showOnline: true),
    );
    if (savedSession != null) {
      await rig.controller.start();
      await tester.pump();
    }
    return rig;
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await controller.client.dispose();
  }
}

Finder k(String key) => find.byKey(ValueKey(key));

Future<void> openLocalSetup(WidgetTester tester) async {
  // The online Home (showOnline: true) now also has the Wi-Fi button.
  await tester.ensureVisible(k('local_play'));
  await tester.tap(k('local_play'));
  await tester.pumpAndSettle();
}

String fieldText(WidgetTester tester, String key) =>
    tester.widget<TextField>(k(key)).controller!.text;

Future<void> spinAndWait(WidgetTester tester) async {
  await tester.tap(k('spin_button'));
  await tester.pump();
  expect(find.text('Đang quay…'), findsOneWidget);
  await tester.pump(const Duration(milliseconds: 2500));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('home: Chơi 1 máy sits under Vào phòng and needs no name', (
    tester,
  ) async {
    final rig = await Rig.start(tester);
    expect(find.text('Chơi 1 máy'), findsOneWidget);
    final joinY = tester.getTopLeft(k('join_room')).dy;
    final localY = tester.getTopLeft(k('local_play')).dy;
    expect(localY, greaterThan(joinY));

    await openLocalSetup(tester); // name field left empty on purpose
    expect(find.text('Nhập tên của bạn'), findsNothing);
    expect(find.byType(LocalSetupScreen), findsOneWidget);
    expect(rig.connectAttempts, 0);
    await rig.teardown(tester);
  });

  testWidgets('setup: two default rows, no remove icon, 2–8 subtitle', (
    tester,
  ) async {
    final rig = await Rig.start(tester);
    await openLocalSetup(tester);
    expect(find.text('Chơi 1 máy'), findsOneWidget);
    expect(find.text('Thêm 2–8 người theo thứ tự lượt.'), findsOneWidget);
    expect(find.textContaining('một mình'), findsNothing);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(fieldText(tester, 'local_name_0'), 'Người chơi 1');
    expect(fieldText(tester, 'local_name_1'), 'Người chơi 2');
    expect(k('local_remove_0'), findsNothing);
    expect(k('local_remove_1'), findsNothing);
    expect(find.text('+ Thêm người'), findsOneWidget);
    expect(find.text('Bắt đầu'), findsOneWidget);
    await rig.teardown(tester);
  });

  testWidgets('setup: back icon returns Home without asking', (tester) async {
    final rig = await Rig.start(tester);
    await openLocalSetup(tester);
    await tester.tap(k('local_back'));
    await tester.pumpAndSettle();
    expect(find.byType(LocalSetupScreen), findsNothing);
    expect(k('create_room'), findsOneWidget);
    await rig.teardown(tester);
  });

  testWidgets('setup: add up to 8, max note, smallest unused default, remove', (
    tester,
  ) async {
    // Tall screen so all 8 rows are built (the list is lazy).
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = await Rig.start(tester);
    await openLocalSetup(tester);
    for (var i = 0; i < 6; i++) {
      await tester.tap(k('local_add_player'));
      await tester.pump();
    }
    expect(fieldText(tester, 'local_name_2'), 'Người chơi 3');
    expect(fieldText(tester, 'local_name_7'), 'Người chơi 8');
    expect(find.text('Tối đa 8 người'), findsOneWidget);
    expect(
      tester.widget<TextButton>(k('local_add_player')).onPressed,
      isNull,
      reason: 'add is disabled at 8',
    );

    // Remove the 3rd player: the next added one reuses "Người chơi 3".
    await tester.tap(k('local_remove_2'));
    await tester.pumpAndSettle();
    expect(find.text('Tối đa 8 người'), findsNothing);
    expect(find.byType(TextField), findsNWidgets(7));
    await tester.tap(k('local_add_player'));
    await tester.pumpAndSettle();
    expect(fieldText(tester, 'local_name_8'), 'Người chơi 3');
    await rig.teardown(tester);
  });

  testWidgets('setup: removing down to 2 rows hides the remove icon again', (
    tester,
  ) async {
    final rig = await Rig.start(tester);
    await openLocalSetup(tester);
    await tester.tap(k('local_add_player'));
    await tester.pump();
    expect(k('local_remove_0'), findsOneWidget);
    expect(k('local_remove_2'), findsOneWidget);
    await tester.tap(k('local_remove_1'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    expect(k('local_remove_0'), findsNothing);
    expect(k('local_remove_2'), findsNothing);
    await rig.teardown(tester);
  });

  testWidgets('setup: empty and duplicate names are rejected, stay on setup', (
    tester,
  ) async {
    final rig = await Rig.start(tester);
    await openLocalSetup(tester);

    await tester.enterText(k('local_name_0'), '   ');
    await tester.enterText(k('local_name_1'), 'An');
    await tester.tap(k('local_start'));
    await tester.pump();
    expect(find.text('Nhập tên'), findsOneWidget);
    expect(find.byType(LocalGameScreen), findsNothing);

    await tester.enterText(k('local_name_0'), ' an ');
    await tester.pump();
    expect(find.text('Nhập tên'), findsNothing, reason: 'error clears on edit');
    await tester.tap(k('local_start'));
    await tester.pump();
    expect(find.text('Tên này đã có'), findsNWidgets(2));
    expect(find.byType(LocalGameScreen), findsNothing);

    await tester.enterText(k('local_name_1'), 'Bình');
    await tester.tap(k('local_start'));
    await tester.pumpAndSettle();
    expect(find.byType(LocalGameScreen), findsOneWidget);
    await rig.teardown(tester);
  });

  testWidgets('default start: 2 players, server text, no solo wording', (
    tester,
  ) async {
    final rig = await Rig.start(tester);
    await openLocalSetup(tester);
    await tester.tap(k('local_start'));
    await tester.pumpAndSettle();

    expect(k('player_strip'), findsOneWidget);
    for (var round = 0; round < 4; round++) {
      final name = 'Người chơi ${round % 2 + 1}';
      expect(find.text('Lượt của $name'), findsOneWidget);
      await spinAndWait(tester);
      expect(find.text('$name quay được'), findsOneWidget);
      expect(tester.widget<Text>(k('result_challenge')).data, isNotEmpty);
      expect(find.text('Thử thách của bạn'), findsNothing);
      await tester.tap(k('dismiss_button'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Đến lượt bạn — bấm QUAY!'), findsNothing);
    expect(rig.connectAttempts, 0, reason: 'fully offline');
    await rig.teardown(tester);
  });

  testWidgets('several players: strict order, wraps, names on screen', (
    tester,
  ) async {
    final rig = await Rig.start(tester);
    // Open the setup screen with a fixed random so results are known.
    await tester.pumpWidget(
      MaterialApp(home: LocalSetupScreen(random: SeqRandom([1, 2, 3, 4]))),
    );
    await tester.tap(k('local_add_player'));
    await tester.pump();
    await tester.enterText(k('local_name_0'), 'An');
    await tester.enterText(k('local_name_1'), 'Bình');
    await tester.enterText(k('local_name_2'), 'Chi');
    await tester.tap(k('local_start'));
    await tester.pumpAndSettle();

    expect(k('player_strip'), findsOneWidget);
    // Segments 1..4 are: một nửa, gấp đôi, bên trái, bên phải.
    final expectedSeq = [
      ('An', 'An nhận thưởng một nửa'),
      ('Bình', 'Bình nhận thưởng gấp đôi'),
      ('Chi', 'Người bên trái nhận thưởng'),
      ('An', 'Người bên phải nhận thưởng'),
    ];
    for (final (name, title) in expectedSeq) {
      expect(find.text('Lượt của $name'), findsOneWidget);
      await spinAndWait(tester);
      expect(find.text('$name quay được'), findsOneWidget);
      expect(find.text('$name: làm thử thách rồi bấm Đã xong'), findsOneWidget);
      expect(
        tester.widget<Text>(k('result_challenge')).data,
        title,
        reason: 'popup title is built from the segment and the seating order',
      );
      await tester.tap(k('dismiss_button'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Lượt của Bình'), findsOneWidget);
    await rig.teardown(tester);
  });

  testWidgets('spin button ignores taps while spinning', (tester) async {
    final rig = await Rig.start(tester);
    await openLocalSetup(tester);
    await tester.tap(k('local_start'));
    await tester.pumpAndSettle();
    await tester.tap(k('spin_button'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(k('spin_button'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Đang quay…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(k('result_popup'), findsOneWidget);
    await rig.teardown(tester);
  });

  testWidgets('game: exit asks first; Ở lại stays, Thoát goes Home', (
    tester,
  ) async {
    final rig = await Rig.start(tester);
    await openLocalSetup(tester);
    await tester.tap(k('local_start'));
    await tester.pumpAndSettle();

    await tester.tap(k('local_exit_button'));
    await tester.pumpAndSettle();
    expect(find.text('Thoát ván?'), findsOneWidget);
    expect(find.text('Ván đang chơi sẽ mất, không lưu lại.'), findsOneWidget);
    await tester.tap(find.text('Ở lại'));
    await tester.pumpAndSettle();
    expect(find.byType(LocalGameScreen), findsOneWidget);

    await tester.tap(k('local_exit_button'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thoát'));
    await tester.pumpAndSettle();
    expect(find.byType(LocalGameScreen), findsNothing);
    expect(k('create_room'), findsOneWidget);
    await rig.teardown(tester);
  });

  testWidgets('no server: a stale saved room cannot trap you away from offline '
      'play', (tester) async {
    final rig = await Rig.start(
      tester,
      savedSession: const Session(
        roomCode: 'ABC123',
        playerId: 'player-1',
        reconnectToken: 'old',
      ),
    );
    expect(find.text('Đang kết nối lại phòng…'), findsOneWidget);
    expect(k('local_play'), findsNothing);
    await tester.tap(k('cancel_reconnect'));
    await tester.pumpAndSettle();
    // Let the abandoned resume loop's backoff timer run out.
    await tester.pump(const Duration(seconds: 31));
    expect(k('local_play'), findsOneWidget);
    await openLocalSetup(tester);
    await tester.tap(k('local_start'));
    await tester.pumpAndSettle();
    await spinAndWait(tester);
    expect(k('result_popup'), findsOneWidget);
    await rig.teardown(tester);
  });
}
