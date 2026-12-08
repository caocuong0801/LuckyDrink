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
  bool offline = false; // connector refuses while true
  FakeTransport get server => transports.last;

  static Future<Rig> start(WidgetTester tester, {required String me}) async {
    SharedPreferences.setMockInitialValues({Settings.ageGateKey: true});
    final prefs = await SharedPreferences.getInstance();
    final rig = Rig()..me = me;
    final client = RoomClient(
      url: Uri.parse('ws://test/ws'),
      credentials: MemoryCredentialsStore(),
      backoff: (_) => const Duration(milliseconds: 100),
      connector: (_) async {
        if (rig.offline) throw StateError('network down');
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
    rig.controller = AppController(
      client: client,
      settings: Settings(prefs),
      onlineEnabled: true, // the online mode is hidden by default (CKH-16)
    );
    await tester.pumpWidget(
      LuckyDrinkApp(controller: rig.controller, showOnline: true),
    );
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
          result: resultJson(4, 'player-1', 'skip_turn'),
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

  testWidgets(
    'N1: with 8 players the current player stays visible in the avatar strip',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final rig = await Rig.start(tester, me: 'player-1');
      final eight = [
        for (var i = 1; i <= 8; i++) ('player-$i', 'Người $i', true),
      ];
      await enterRoom(
        tester,
        rig,
        roomStateFrame(
          phase: 'waiting_for_spin',
          players: eight,
          current: 'player-1',
        ),
      );

      bool visible(String id) {
        final strip = tester.getRect(
          find.byKey(const ValueKey('player_strip')),
        );
        final avatar = tester.getRect(find.byKey(ValueKey('strip_avatar_$id')));
        return avatar.left >= strip.left - 0.5 &&
            avatar.right <= strip.right + 0.5;
      }

      // Sanity: the strip really is too narrow for everybody.
      final strip = tester.getRect(find.byKey(const ValueKey('player_strip')));
      expect(strip.width, lessThan(8 * 42.0));

      for (final id in [
        'player-1',
        'player-6',
        'player-8',
        'player-3',
        'player-7',
      ]) {
        rig.server.serverSend(
          roomStateFrame(
            phase: 'waiting_for_spin',
            players: eight,
            current: id,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        for (var i = 0; i < 6; i++) {
          // several frames: the scroll is animated
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(visible(id), isTrue, reason: '$id must be scrolled into view');
      }
      await rig.teardown(tester);
    },
  );

  testWidgets('N2: offline dims the game, locks QUAY and the popup button', (
    tester,
  ) async {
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
    double bodyOpacity() => tester
        .widget<AnimatedOpacity>(find.byKey(const ValueKey('game_body')))
        .opacity;
    expect(bodyOpacity(), 1);

    // Network drops: the connector refuses, so we stay in "reconnecting".
    rig.offline = true;
    await rig.server.serverClose();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
    expect(rig.controller.state.status, ConnectionStatus.reconnecting);
    expect(find.byKey(const ValueKey('reconnect_banner')), findsOneWidget);
    expect(bodyOpacity(), lessThan(0.6));

    final sentBefore = rig.server.sent.length;
    await tester.tap(find.byKey(const ValueKey('spin_button')));
    await tester.pump();
    expect(find.text('Đang mất kết nối, chờ kết nối lại…'), findsOneWidget);
    expect(
      rig.server.sent.length,
      sentBefore,
      reason: 'nothing is sent offline',
    );

    await rig.controller.client.leave();
    await tester.pump(const Duration(seconds: 1));
    await rig.teardown(tester);
  });

  testWidgets('N2: popup stays but "Đã xong" is locked while offline', (
    tester,
  ) async {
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
    rig.server.serverSend(
      roomStateFrame(
        phase: 'result_open',
        players: _two,
        current: 'player-1',
        result: resultJson(1, 'player-1', 'fun_rule'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump(const Duration(milliseconds: 400));
    FilledButton dismiss() => tester.widget<FilledButton>(
      find.byKey(const ValueKey('dismiss_button')),
    );
    expect(dismiss().onPressed, isNotNull);

    rig.offline = true;
    await rig.server.serverClose();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('result_popup')), findsOneWidget);
    expect(dismiss().onPressed, isNull);
    expect(find.byKey(const ValueKey('popup_offline')), findsOneWidget);

    await rig.controller.client.leave();
    await tester.pump(const Duration(seconds: 1));
    await rig.teardown(tester);
  });
}
