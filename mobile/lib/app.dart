import 'package:material_ui/material_ui.dart';

import 'config/features.dart';
import 'net/protocol.dart';
import 'net/room_client.dart';
import 'state/app_controller.dart';
import 'ui/age_gate_screen.dart';
import 'ui/game_screen.dart';
import 'ui/home_screen.dart';
import 'ui/lobby_screen.dart';
import 'ui/theme.dart';

class LuckyDrinkApp extends StatelessWidget {
  const LuckyDrinkApp({
    super.key,
    required this.controller,
    this.showOnline = kOnlineModeEnabled,
  });
  final AppController controller;
  final bool showOnline;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quay Là Dzô',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: AppRoot(controller: controller, showOnline: showOnline),
    );
  }
}

class AppRoot extends StatefulWidget {
  const AppRoot({
    super.key,
    required this.controller,
    this.showOnline = kOnlineModeEnabled,
  });
  final AppController controller;
  final bool showOnline;

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> with WidgetsBindingObserver {
  int _shownNotice = 0;
  late bool _ageAccepted = widget.controller.settings.ageGateAccepted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_showNotice);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_showNotice);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.controller.onAppResumed();
  }

  void _showNotice() {
    final notice = widget.controller.notice;
    if (notice == null || notice.id == _shownNotice || !mounted) return;
    _shownNotice = notice.id;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(notice.message)));
  }

  @override
  Widget build(BuildContext context) {
    if (!_ageAccepted) {
      return AgeGateScreen(
        onAccept: () {
          widget.controller.settings.acceptAgeGate();
          setState(() => _ageAccepted = true);
        },
      );
    }
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        final room = state.room;
        final Widget screen;
        if (room == null) {
          screen = state.session != null
              ? _ConnectingScreen(onCancel: widget.controller.leave)
              : HomeScreen(
                  controller: widget.controller,
                  showOnline: widget.showOnline,
                );
        } else if (room.phase == Phase.lobby) {
          screen = LobbyScreen(controller: widget.controller);
        } else {
          screen = GameScreen(controller: widget.controller);
        }
        final reconnecting =
            room != null &&
            state.status != ConnectionStatus.connected &&
            state.session != null;
        return Stack(
          children: [
            Positioned.fill(child: screen),
            if (reconnecting)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _ReconnectBanner(),
              ),
          ],
        );
      },
    );
  }
}

class _ReconnectBanner extends StatelessWidget {
  const _ReconnectBanner();

  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('reconnect_banner'),
    color: Palette.coral,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Palette.navy,
              ),
            ),
            SizedBox(width: 10),
            Text(
              'Mất kết nối — đang kết nối lại…',
              style: TextStyle(
                color: Palette.navy,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ConnectingScreen extends StatelessWidget {
  const _ConnectingScreen({required this.onCancel});
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          const Text(
            'Đang kết nối lại phòng…',
            style: TextStyle(color: Palette.muted, fontSize: 16),
          ),
          const SizedBox(height: 16),
          // Escape hatch when there is no network: forget the old room and
          // go Home, where "Chơi 1 máy" works offline.
          TextButton(
            key: const ValueKey('cancel_reconnect'),
            onPressed: onCancel,
            child: const Text('Bỏ phòng cũ'),
          ),
        ],
      ),
    ),
  );
}
