// Widget tests of the Wi-Fi mode: Home, QR/manual join, host lobby and the
// host-absence UI. Real sockets on loopback are driven through
// `tester.runAsync`; the camera is replaced by a stub scanner.
import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/lan/host_server.dart';
import 'package:luckydrink/lan/invite.dart';
import 'package:luckydrink/lan/local_network.dart';
import 'package:luckydrink/lan/screen_awake.dart';
import 'package:luckydrink/lan/wifi_session.dart';
import 'package:luckydrink/net/protocol.dart';
import 'package:luckydrink/net/room_client.dart';
import 'package:luckydrink/net/transport.dart';
import 'package:luckydrink/state/settings.dart';
import 'package:luckydrink/ui/game_screen.dart' show SpinButton;
import 'package:luckydrink/ui/wifi/scan_screen.dart';
import 'package:luckydrink/ui/wifi/wifi_flow.dart';
import 'package:luckydrink/app.dart';
import 'package:luckydrink/state/app_controller.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAwake implements ScreenAwake {
  bool on = false;
  int enables = 0;
  @override
  Future<void> enable() async {
    on = true;
    enables++;
  }

  @override
  Future<void> disable() async => on = false;
}

class FakeLocalNetwork implements LocalNetwork {
  final prompts = <String>[];
  @override
  Future<void> prompt(String lanIp) async => prompts.add(lanIp);
  @override
  Future<ProbeResult> probe(HostAddress address) async =>
      ProbeResult.unreachable;
}

Finder k(String key) => find.byKey(ValueKey(key));

Widget stubScanner(
  BuildContext context,
  void Function(String) onCode,
  void Function(bool) onError,
) => const SizedBox.expand(key: ValueKey('stub_camera'));

/// Lets real socket I/O and widget frames advance together.
Future<void> settle(
  WidgetTester tester, {
  bool Function()? until,
  int tries = 100,
}) async {
  for (var i = 0; i < tries; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 30));
    if (until != null && until()) return;
  }
  if (until != null) fail('condition not reached');
}

Future<Settings> settings() async {
  SharedPreferences.setMockInitialValues({Settings.ageGateKey: true});
  return Settings(await SharedPreferences.getInstance());
}

Future<AppController> homeController() async => AppController(
  client: RoomClient(
    url: Uri.parse('ws://test/ws'),
    credentials: MemoryCredentialsStore(),
  ),
  settings: await settings(),
);

void main() {
  group('Home', () {
    testWidgets('online hidden by default: Wi-Fi + Chơi 1 máy only', (
      tester,
    ) async {
      final c = await homeController();
      await tester.pumpWidget(LuckyDrinkApp(controller: c));
      expect(k('wifi_play'), findsOneWidget);
      expect(find.text('Chơi chung Wi-Fi'), findsOneWidget);
      expect(k('local_play'), findsOneWidget);
      for (final gone in [
        'create_room',
        'join_room',
        'name_field',
        'code_field',
        'server_settings',
      ]) {
        expect(k(gone), findsNothing, reason: gone);
      }
      await tester.pumpWidget(const SizedBox());
      await c.client.dispose();
    });

    testWidgets('flag on brings the online mode back untouched', (
      tester,
    ) async {
      final c = await homeController();
      await tester.pumpWidget(LuckyDrinkApp(controller: c, showOnline: true));
      for (final back in [
        'create_room',
        'join_room',
        'name_field',
        'server_settings',
        'wifi_play',
        'local_play',
      ]) {
        await tester.ensureVisible(k(back));
        expect(k(back), findsOneWidget, reason: back);
      }
      await tester.pumpWidget(const SizedBox());
      await c.client.dispose();
    });

    testWidgets('a hidden online mode does not resume a saved session', (
      tester,
    ) async {
      final store = MemoryCredentialsStore(
        const Session(
          roomCode: 'ABC123',
          playerId: 'player-1',
          reconnectToken: 'old',
        ),
      );
      var connects = 0;
      final client = RoomClient(
        url: Uri.parse('ws://test/ws'),
        credentials: store,
        connector: (_) async {
          connects++;
          throw StateError('no server');
        },
      );
      final c = AppController(client: client, settings: await settings());
      await c.start();
      await tester.pump(const Duration(seconds: 2));
      expect(connects, 0);
      expect(c.state.session, isNull);
      await client.dispose();
    });

    testWidgets('Wi-Fi button opens the Wi-Fi entry screen', (tester) async {
      final c = await homeController();
      await tester.pumpWidget(LuckyDrinkApp(controller: c));
      await tester.tap(k('wifi_play'));
      await tester.pumpAndSettle();
      expect(k('wifi_host'), findsOneWidget);
      expect(k('wifi_join'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await c.client.dispose();
    });
  });

  group('ScanScreen', () {
    Future<void> open(
      WidgetTester tester,
      void Function(LanInvite?) got,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const ValueKey('open'),
                onPressed: () async => got(
                  await Navigator.of(context).push<LanInvite>(
                    MaterialPageRoute(
                      builder: (_) =>
                          const ScanScreen(scannerBuilder: stubScanner),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(k('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('manual entry: bad input shows the right message', (
      tester,
    ) async {
      LanInvite? got;
      await open(tester, (i) => got = i);
      await tester.tap(k('toggle_manual'));
      await tester.pumpAndSettle();

      await tester.enterText(k('manual_address_field'), '8.8.8.8');
      await tester.enterText(k('manual_room_field'), 'ABC123');
      await tester.tap(k('manual_join'));
      await tester.pump();
      expect(find.textContaining('Địa chỉ chưa đúng'), findsOneWidget);

      await tester.enterText(k('manual_address_field'), '192.168.1.5');
      await tester.enterText(k('manual_room_field'), 'AB');
      await tester.tap(k('manual_join'));
      await tester.pump();
      expect(find.textContaining('6 ký tự'), findsOneWidget);
      expect(got, isNull);
    });

    testWidgets('manual entry returns the same invite as a QR would', (
      tester,
    ) async {
      LanInvite? got;
      await open(tester, (i) => got = i);
      await tester.tap(k('toggle_manual'));
      await tester.pumpAndSettle();
      await tester.enterText(k('manual_address_field'), '192.168.1.5:50000');
      await tester.enterText(k('manual_room_field'), 'k7q2xm');
      await tester.tap(k('manual_join'));
      await tester.pumpAndSettle();
      expect(got!.roomCode, 'K7Q2XM');
      expect(got!.addresses.single, const HostAddress('192.168.1.5', 50000));
    });

    testWidgets('a QR that is not LuckyDrink shows the Game Designer text', (
      tester,
    ) async {
      late void Function(String) onCode;
      await tester.pumpWidget(
        MaterialApp(
          home: ScanScreen(
            scannerBuilder: (context, cb, _) {
              onCode = cb;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      onCode('https://example.com');
      await tester.pump();
      expect(
        find.text(
          'Mã này không phải phòng Quay Là Dzô. Quét lại mã trên màn hình chủ phòng.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('camera denied: message + manual form', (tester) async {
      late void Function(bool) onError;
      await tester.pumpWidget(
        MaterialApp(
          home: ScanScreen(
            scannerBuilder: (context, _, cb) {
              onError = cb;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      onError(true);
      await tester.pump();
      expect(find.text(cameraDeniedText), findsOneWidget);
      expect(k('manual_address_field'), findsOneWidget);
    });
  });

  group('Wi-Fi host and guests', () {
    late FakeAwake awake;
    late HostSession? hostSession;
    late List<GuestSession> guests;

    setUp(() {
      awake = FakeAwake();
      guests = [];
      hostSession = null;
    });

    /// Real sockets must be closed in the real zone (`runAsync`): awaiting
    /// them from the fake-async test zone never completes.
    Future<void> closeAll(WidgetTester tester) => tester.runAsync(() async {
      for (final g in guests) {
        await g.dispose();
      }
      await hostSession?.dispose();
    });

    void wifiTest(
      String name,
      Future<void> Function(WidgetTester tester) body,
    ) => testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        // Dispose the widgets first (their cleanup starts in the fake zone),
        // let it drain, then close whatever real sockets are left.
        await tester.pumpWidget(const SizedBox());
        await settle(tester, tries: 3);
        await closeAll(tester);
      }
    });

    Future<HostSession> startHost(WidgetTester tester) async {
      final (s, e) = (await tester.runAsync(
        () => HostSession.start(
          'An',
          server: HostServer(preferredPort: 0),
          awake: awake,
          listAddresses: () async => ['192.168.1.23', '172.20.10.1'],
        ),
      ))!;
      expect(e, isNull);
      return hostSession = s!;
    }

    Future<GuestSession> joinGuest(
      WidgetTester tester,
      HostSession host,
      String name,
    ) async {
      final (s, e) = (await tester.runAsync(
        () => GuestSession.join(
          LanInvite(
            roomCode: host.roomCode!,
            addresses: [HostAddress('192.168.1.23', host.server.port)],
          ),
          name,
          awake: FakeAwake(),
          connector: (_) => IoSocketTransport.connect(
            Uri.parse('ws://127.0.0.1:${host.server.port}/ws'),
          ),
        ),
      ))!;
      expect(e, isNull);
      guests.add(s!);
      return s;
    }

    wifiTest('host: QR + address + room code; guests appear; Start works', (
      tester,
    ) async {
      final host = await startHost(tester);
      expect(awake.on, isTrue, reason: 'screen kept on from room creation');
      final c = AppController(
        client: host.client,
        settings: await settings(),
        onLeave: host.leave,
      );
      // Host lobby through the real flow widget with a ready session.
      await tester.pumpWidget(
        MaterialApp(
          home: WifiFlow(
            settings: c.settings,
            startHost: (_) async => (host, null),
            localNetwork: FakeLocalNetwork(),
            lanAddressForPrompt: () async => null,
          ),
        ),
      );
      await tester.enterText(k('name_field'), 'An');
      await tester.tap(k('wifi_host'));
      await settle(tester, until: () => k('invite_qr').evaluate().isNotEmpty);

      expect(k('invite_qr'), findsOneWidget);
      expect(
        find.textContaining('192.168.1.23:${host.server.port}'),
        findsOneWidget,
      );
      expect(
        find.textContaining('172.20.10.1:${host.server.port}'),
        findsOneWidget,
      );
      expect(find.text(host.roomCode!), findsOneWidget);
      expect(
        host.qrData,
        'luckydrink://join?v=1&room=${host.roomCode}'
        '&addr=192.168.1.23:${host.server.port}'
        '&addr=172.20.10.1:${host.server.port}',
      );
      final startButton = tester.widget<FilledButton>(k('start_game'));
      expect(startButton.onPressed, isNull, reason: 'needs 2 players');

      await joinGuest(tester, host, 'Bình');
      await settle(
        tester,
        until: () => find.text('Người chơi 2/8').evaluate().isNotEmpty,
      );
      expect(tester.widget<FilledButton>(k('start_game')).onPressed, isNotNull);
      await tester.tap(k('start_game'));
      await settle(tester, until: () => k('spin_button').evaluate().isNotEmpty);
      expect(k('spin_button'), findsOneWidget);

      // Close the sockets in the real zone first: dart:io's close timer must
      // not be created inside the fake-async test zone.
      await tester.runAsync(host.dispose);
      hostSession = null;
      await tester.pumpWidget(const SizedBox());
    });

    wifiTest('host leaves: guest sees the room ended; no reconnect', (
      tester,
    ) async {
      final host = await startHost(tester);
      final guest = await joinGuest(tester, host, 'Bình');
      await settle(tester, until: () => guest.client.state.room != null);

      await tester.runAsync(host.leave);
      await settle(
        tester,
        until: () => guest.client.state.closedReason != null,
      );
      expect(guest.client.state.closedReason, RoomClosedReason.hostEnded);
      expect(host.client.state.closedReason, isNull, reason: 'host goes Home');
      expect(awake.on, isFalse);
      expect(host.server.isRunning, isFalse);
    });

    wifiTest('guest UI: host in the background → banner + QUAY locked; '
        'host back → normal again', (tester) async {
      final host = await startHost(tester);
      final guestClient = (await joinGuest(tester, host, 'Bình')).client;
      final prefs = await settings();
      // (No AppController here: its stream subscriptions would live in the
      // fake-async zone and block closing the client in `closeAll`.)
      await settle(tester, until: () => guestClient.state.room != null);
      host.client.startGame();
      await settle(
        tester,
        until: () => guestClient.state.room?.phase == Phase.waitingForSpin,
      );
      // Make it the guest's turn, so only the host-away lock stops the spin.
      host.client.spin();
      await settle(tester, until: () => guestClient.state.room?.result != null);
      host.client.dismissResult();
      await settle(tester, until: () => guestClient.state.isMyTurn);

      final session = guests.single;
      // Like the app: the flow is pushed on top of Home.
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const ValueKey('open_flow'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WifiFlow(
                      settings: prefs,
                      joinGuest: (_, _) async => (session, null),
                      localNetwork: FakeLocalNetwork(),
                      lanAddressForPrompt: () async => null,
                      scannerBuilder: (context, onCode, _) => TextButton(
                        key: const ValueKey('fake_scan'),
                        onPressed: () => onCode(
                          LanInvite(
                            roomCode: 'ABC123',
                            addresses: const [
                              HostAddress('192.168.1.23', 47391),
                            ],
                          ).toQrData(),
                        ),
                        child: const Text('scan'),
                      ),
                    ),
                  ),
                ),
                child: const Text('open flow'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(k('open_flow'));
      await tester.pumpAndSettle();
      await tester.enterText(k('name_field'), 'Bình');
      await tester.tap(k('wifi_join'));
      await tester.pumpAndSettle();
      await tester.tap(k('fake_scan'));
      await settle(tester, until: () => k('spin_button').evaluate().isNotEmpty);

      expect(k('host_absent_banner'), findsNothing);
      expect(
        tester.widget<SpinButton>(find.byType(SpinButton)).enabled,
        isTrue,
        reason: 'my turn and host present: can spin',
      );

      await tester.runAsync(() => host.onLifecycle(AppLifecycleState.paused));
      await settle(
        tester,
        until: () => k('host_absent_banner').evaluate().isNotEmpty,
      );
      expect(find.textContaining('Chủ phòng đang mất kết nối'), findsOneWidget);
      expect(
        tester.widget<SpinButton>(find.byType(SpinButton)).enabled,
        isFalse,
        reason: 'QUAY locked while the host is away',
      );

      await tester.runAsync(() => host.onLifecycle(AppLifecycleState.resumed));
      await settle(
        tester,
        until: () => k('host_absent_banner').evaluate().isEmpty,
      );
      expect(
        tester.widget<SpinButton>(find.byType(SpinButton)).enabled,
        isTrue,
      );

      // Host ends the room: guest sees the Game Designer's text, then Home.
      await tester.runAsync(host.leave);
      await settle(
        tester,
        until: () => k('room_closed_message').evaluate().isNotEmpty,
      );
      expect(find.text('Chủ phòng đã kết thúc phòng'), findsOneWidget);
      await tester.tap(k('room_closed_home'));
      await tester.pumpAndSettle();
      expect(k('wifi_host'), findsNothing, reason: 'flow popped');
      expect(k('open_flow'), findsOneWidget, reason: 'back on Home');
      // WifiFlow disposed the guest session when it popped.
      guests.clear();
    });

    wifiTest('host lifecycle: inactive is ignored, paused is away', (
      tester,
    ) async {
      final host = await startHost(tester);
      await joinGuest(tester, host, 'Bình');
      final code = host.roomCode!;
      await tester.runAsync(() => host.onLifecycle(AppLifecycleState.inactive));
      expect(host.server.registry.isHostAway(code), isFalse);
      await tester.runAsync(() => host.onLifecycle(AppLifecycleState.paused));
      expect(host.server.registry.isHostAway(code), isTrue);
      await tester.runAsync(() => host.onLifecycle(AppLifecycleState.resumed));
      expect(host.server.registry.isHostAway(code), isFalse);
    });

    wifiTest('host back after more than 20 s: the room is over', (
      tester,
    ) async {
      var now = DateTime(2026, 12, 7, 12);
      final (s, _) = (await tester.runAsync(
        () => HostSession.start(
          'An',
          server: HostServer(preferredPort: 0),
          awake: awake,
          listAddresses: () async => ['192.168.1.23'],
          now: () => now,
        ),
      ))!;
      hostSession = s!;
      final guest = await joinGuest(tester, s, 'Bình');
      await settle(tester, until: () => guest.client.state.room != null);

      await tester.runAsync(() => s.onLifecycle(AppLifecycleState.paused));
      now = now.add(const Duration(seconds: 25));
      await tester.runAsync(() => s.onLifecycle(AppLifecycleState.resumed));
      await settle(tester, until: () => s.client.state.closedReason != null);
      expect(s.client.state.closedReason, RoomClosedReason.hostLost);
      expect(s.server.isRunning, isFalse);
      expect(awake.on, isFalse);
    });

    wifiTest('iOS revoked the listening socket: the same port is re-opened '
        'and the guest keeps playing', (tester) async {
      final host = await startHost(tester);
      final guest = await joinGuest(tester, host, 'Bình');
      await settle(tester, until: () => guest.client.state.room != null);
      final port = host.server.port;

      await tester.runAsync(() => host.onLifecycle(AppLifecycleState.paused));
      await tester.runAsync(host.server.debugKillListener);
      await tester.runAsync(() => host.onLifecycle(AppLifecycleState.resumed));

      expect(host.server.port, port);
      expect(await tester.runAsync(host.server.ensureListening), isTrue);
      expect(host.server.registry.isHostAway(host.roomCode!), isFalse);
      expect(host.client.state.closedReason, isNull);
    });
  });
}
