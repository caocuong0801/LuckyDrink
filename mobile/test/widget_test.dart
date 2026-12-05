import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/app.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/room_client.dart';
import 'package:luckydrink/state/app_controller.dart';
import 'package:luckydrink/state/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

const _two = [('player-1', 'An', true), ('player-2', 'Bình', true)];

class Rig {
  late AppController controller;
  final transports = <FakeTransport>[];
  late String me;
  FakeTransport get server => transports.last;

  static Future<Rig> start(WidgetTester tester, {required String me}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final rig = Rig()..me = me;
    final client = RoomClient(
      url: Uri.parse('ws://test/ws'),
      credentials: MemoryCredentialsStore(),
      backoff: (_) => Duration.zero,
      connector: (_) async {
        final t = FakeTransport(
          onSend: (t, frame) {
            if (frame['type'] == 'create_room' ||
                frame['type'] == 'join_room') {
              t.serverSend(sessionFrame('ABC123', rig.me, 'tok'));
            }
          },
        );
        rig.transports.add(t);
        return t;
      },
    );
    rig.controller = AppController(client: client, settings: Settings(prefs));
    await tester.pumpWidget(LuckyDrinkApp(controller: rig.controller));
    return rig;
  }

  Future<void> teardown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await controller.client.dispose();
  }
}

Future<void> enterRoom(
  WidgetTester tester,
  Rig rig,
  Map<String, dynamic> frame,
) async {
  await tester.enterText(find.byKey(const ValueKey('name_field')), 'An');
  await tester.tap(find.byKey(const ValueKey('create_room')));
  await tester.pump(const Duration(milliseconds: 50));
  rig.server.serverSend(frame);
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('home: empty name is rejected, code field normalises input', (
    tester,
  ) async {
    final rig = await Rig.start(tester, me: 'player-1');
    await tester.tap(find.byKey(const ValueKey('create_room')));
    await tester.pump();
    expect(find.text('Nhập tên của bạn'), findsOneWidget);
    expect(rig.transports, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('code_field')),
      'ab c-1234567',
    );
    await tester.pump();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('code_field')),
    );
    expect(field.controller!.text, 'ABC123');
    await rig.teardown(tester);
  });

  testWidgets('lobby: host sees Start only enabled with 2+ players', (
    tester,
  ) async {
    final rig = await Rig.start(tester, me: 'player-1');
    await enterRoom(tester, rig, roomStateFrame());
    expect(find.text('ABC123'), findsOneWidget);
    expect(find.text('Người chơi 1/8'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('start_game')))
          .onPressed,
      isNull,
    );

    rig.server.serverSend(roomStateFrame(players: _two));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Người chơi 2/8'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('start_game')))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('start_game')));
    expect(rig.server.sent.last, {'type': 'start_game'});
    await rig.teardown(tester);
  });

  testWidgets('lobby: guest sees waiting-for-host, no Start button', (
    tester,
  ) async {
    final rig = await Rig.start(tester, me: 'player-2');
    await enterRoom(tester, rig, roomStateFrame(players: _two));
    expect(find.byKey(const ValueKey('start_game')), findsNothing);
    expect(find.byKey(const ValueKey('waiting_host')), findsOneWidget);
    await rig.teardown(tester);
  });

  testWidgets(
    'game: my turn spins, popup appears after the animation, I can dismiss',
    (tester) async {
      final rig = await Rig.start(tester, me: 'player-1');
      await enterRoom(
        tester,
        rig,
        roomStateFrame(
          phase: 'waiting_for_spin',
          players: _two,
          current: 'player-1',
        ),
      );
      expect(find.text('Đến lượt bạn — bấm QUAY!'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('spin_button')));
      await tester.pump();
      expect(rig.server.sent.last, {'type': 'spin'});

      rig.server.serverSend(
        roomStateFrame(
          phase: 'result_open',
          players: _two,
          current: 'player-1',
          result: resultJson(1, 'player-1', 'fun_rule'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      // Wheel is still spinning: no popup yet.
      expect(find.byKey(const ValueKey('result_popup')), findsNothing);
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('result_popup')), findsOneWidget);
      expect(find.text('Thử thách fun_rule'), findsOneWidget);
      final dismiss = tester.widget<FilledButton>(
        find.byKey(const ValueKey('dismiss_button')),
      );
      expect(dismiss.onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('dismiss_button')));
      expect(rig.server.sent.last, {'type': 'dismiss_result'});

      rig.server.serverSend(
        roomStateFrame(
          phase: 'waiting_for_spin',
          players: _two,
          current: 'player-2',
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('result_popup')), findsNothing);
      expect(find.text('Lượt của Bình'), findsOneWidget);
      await rig.teardown(tester);
    },
  );

  testWidgets('game: viewer cannot dismiss and gets a hint when tapping QUAY', (
    tester,
  ) async {
    final rig = await Rig.start(tester, me: 'player-2');
    await enterRoom(
      tester,
      rig,
      roomStateFrame(
        phase: 'waiting_for_spin',
        players: _two,
        current: 'player-1',
      ),
    );
    expect(find.text('Lượt của An'), findsOneWidget);

    final sentBefore = rig.server.sent.length;
    await tester.tap(find.byKey(const ValueKey('spin_button')));
    await tester.pump();
    expect(find.text('Đang chờ lượt của An'), findsOneWidget);
    expect(
      rig.server.sent.length,
      sentBefore,
      reason: 'no spin frame for a viewer',
    );

    rig.server.serverSend(
      roomStateFrame(
        phase: 'result_open',
        players: _two,
        current: 'player-1',
        result: resultJson(1, 'player-1', 'sing_a_line'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('result_popup')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('dismiss_button')))
          .onPressed,
      isNull,
    );
    expect(find.text('Chờ An xác nhận'), findsOneWidget);

    // Spinner dropped: server closes the popup and advances.
    rig.server.serverSend(
      roomStateFrame(
        phase: 'waiting_for_spin',
        players: const [('player-1', 'An', false), ('player-2', 'Bình', true)],
        current: 'player-2',
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('result_popup')), findsNothing);
    expect(find.text('Đến lượt bạn — bấm QUAY!'), findsOneWidget);
    await rig.teardown(tester);
  });

  testWidgets(
    'game: reconnecting into an open result shows the popup without animating',
    (tester) async {
      final rig = await Rig.start(tester, me: 'player-2');
      await enterRoom(
        tester,
        rig,
        roomStateFrame(
          phase: 'result_open',
          players: _two,
          current: 'player-1',
          result: resultJson(4, 'player-1', 'water_break'),
        ),
      );
      expect(find.byKey(const ValueKey('result_popup')), findsOneWidget);
      await rig.teardown(tester);
    },
  );

  testWidgets('game: grace banner shows the offline player and countdown', (
    tester,
  ) async {
    final rig = await Rig.start(tester, me: 'player-2');
    final ends = DateTime.now().millisecondsSinceEpoch + 12000;
    await enterRoom(
      tester,
      rig,
      roomStateFrame(
        phase: 'waiting_for_spin',
        players: const [('player-1', 'An', false), ('player-2', 'Bình', true)],
        current: 'player-1',
        grace: {'player_id': 'player-1', 'ends_at_unix_ms': ends},
      ),
    );
    expect(find.byKey(const ValueKey('grace_banner')), findsOneWidget);
    expect(find.textContaining('An đang kết nối lại'), findsOneWidget);
    await rig.teardown(tester);
  });
}
