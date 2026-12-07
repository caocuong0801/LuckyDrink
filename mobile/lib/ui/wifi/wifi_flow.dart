// "Chơi chung Wi-Fi": one phone hosts, the others join by QR code.
//
// `WifiFlow` is pushed from Home. It owns the Wi-Fi session and reuses the
// ordinary Lobby and Game screens through an [AppController] bound to the
// session's RoomClient.
import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../lan/invite.dart';
import '../../lan/lan_address.dart';
import '../../lan/local_network.dart';
import '../../lan/wifi_session.dart';
import '../../net/protocol.dart';
import '../../net/room_client.dart';
import '../../state/app_controller.dart';
import '../../state/settings.dart';
import '../game_screen.dart';
import '../lobby_screen.dart';
import '../theme.dart';
import '../widgets.dart';
import 'closed_screen.dart';
import 'invite_card.dart';
import 'scan_screen.dart';

typedef HostStarter = Future<(HostSession?, ClientError?)> Function(
  String name,
);
typedef GuestJoiner = Future<(GuestSession?, ClientError?)> Function(
  LanInvite invite,
  String name,
);

class WifiFlow extends StatefulWidget {
  const WifiFlow({
    super.key,
    required this.settings,
    this.startHost = _defaultHost,
    this.joinGuest = _defaultGuest,
    this.localNetwork = const ChannelLocalNetwork(),
    this.scannerBuilder,
    this.lanAddressForPrompt,
  });

  final Settings settings;
  final HostStarter startHost;
  final GuestJoiner joinGuest;
  final LocalNetwork localNetwork;
  final ScannerBuilder? scannerBuilder;

  /// An address in this phone's subnet, used to provoke the iOS Local Network
  /// dialog before the first scan. Defaults to a guess from the real network.
  final Future<String?> Function()? lanAddressForPrompt;

  static Future<(HostSession?, ClientError?)> _defaultHost(String name) =>
      HostSession.start(name);
  static Future<(GuestSession?, ClientError?)> _defaultGuest(
    LanInvite invite,
    String name,
  ) => GuestSession.join(invite, name);

  @override
  State<WifiFlow> createState() => _WifiFlowState();
}

class _WifiFlowState extends State<WifiFlow> with WidgetsBindingObserver {
  final _name = TextEditingController();
  WifiSession? _session;
  AppController? _controller;
  String? _nameError;
  String? _error;
  bool _busy = false;
  bool _leaving = false;
  int _shownNotice = 0;

  @override
  void initState() {
    super.initState();
    _name.text = widget.settings.displayName;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_provokeLocalNetworkPrompt());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.removeListener(_showNotice);
    final session = _session;
    final controller = _controller;
    _name.dispose();
    // The controller owns (and disposes) the RoomClient; the session releases
    // the server and the wakelock.
    unawaited(() async {
      await session?.dispose();
      controller?.dispose();
    }());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final session = _session;
    if (session is HostSession) unawaited(session.onLifecycle(state));
    if (state == AppLifecycleState.resumed) _controller?.onAppResumed();
  }

  /// iOS shows the "Local Network" dialog the first time the app talks to the
  /// LAN. Doing it now, on a harmless screen, means the dialog is already
  /// answered when the player scans.
  Future<void> _provokeLocalNetworkPrompt() async {
    final ip = await (widget.lanAddressForPrompt ?? _guessLanAddress)();
    if (ip != null) await widget.localNetwork.prompt(ip);
  }

  bool _validName() {
    final ok = _name.text.trim().isNotEmpty;
    setState(() => _nameError = ok ? null : 'Nhập tên của bạn');
    return ok;
  }

  void _adopt(WifiSession session) {
    widget.settings.displayName = _name.text.trim();
    final controller = AppController(
      client: session.client,
      settings: widget.settings,
      onLeave: session.leave,
    )..addListener(_showNotice);
    setState(() {
      _session = session;
      _controller = controller;
      _error = null;
    });
  }

  Future<void> _host() async {
    if (!_validName() || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final (session, error) = await widget.startHost(_name.text.trim());
    if (!mounted) {
      await session?.dispose();
      return;
    }
    setState(() => _busy = false);
    if (session == null) {
      setState(() => _error = friendlyError(error!));
      return;
    }
    _adopt(session);
  }

  Future<void> _scan() async {
    if (!_validName() || _busy) return;
    FocusScope.of(context).unfocus();
    final invite = await Navigator.of(context).push<LanInvite>(
      MaterialPageRoute(
        builder: (_) => ScanScreen(scannerBuilder: widget.scannerBuilder),
      ),
    );
    if (invite == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final (session, error) = await widget.joinGuest(invite, _name.text.trim());
    if (!mounted) {
      await session?.dispose();
      return;
    }
    setState(() => _busy = false);
    if (session == null) {
      setState(() => _error = _guestError(error!));
      return;
    }
    _adopt(session);
  }

  String _guestError(ClientError error) => switch (error.code) {
    localNetworkDenied || hostUnreachable => error.message,
    _ => friendlyError(error),
  };

  void _showNotice() {
    final notice = _controller?.notice;
    if (notice == null || notice.id == _shownNotice || !mounted) return;
    _shownNotice = notice.id;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(notice.message)));
  }

  // `pop`, not `maybePop`: the Lobby/Game PopScope would turn it into a dialog.
  void _goHome() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return _entry(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller,
        if (_session case final Listenable l) l,
      ]),
      builder: (context, _) => _room(context, controller),
    );
  }

  Widget _room(BuildContext context, AppController controller) {
    final state = controller.state;
    final room = state.room;
    final closed = state.closedReason;
    if (closed != null) {
      return RoomClosedScreen(
        reason: closed,
        onHome: () {
          controller.client.acknowledgeClosed();
          _goHome();
        },
      );
    }
    if (room == null && state.session == null) {
      // Left the room on purpose: back to Home (once).
      if (!_leaving) {
        _leaving = true;
        SchedulerBinding.instance.addPostFrameCallback((_) => _goHome());
      }
      return const Scaffold(body: SizedBox.shrink());
    }
    final session = _session!;
    final Widget screen;
    if (room == null) {
      screen = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else if (room.phase == Phase.lobby) {
      screen = LobbyScreen(
        controller: controller,
        invite: session is HostSession ? _inviteCard(session, room) : null,
        inviteHint: session is HostSession
            ? 'Mời bạn bè quét mã QR — cần ít nhất 2 người.'
            : 'Chờ chủ phòng bắt đầu.',
      );
    } else {
      screen = GameScreen(
        controller: controller,
        lockSpin: _hostAbsent(room, state),
      );
    }
    return Stack(
      children: [
        Positioned.fill(child: screen),
        if (room != null && !_amHost(room, state) && _hostAbsent(room, state))
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: HostAbsentBanner(
              deadline: state.hostLossDeadline,
              hostStillConnected:
                  room.playerById(room.hostId)?.connected ?? false,
            ),
          ),
      ],
    );
  }

  bool _amHost(RoomState room, ClientState state) =>
      room.hostId == state.myPlayerId;

  /// The host is gone (flag in the room state) or *this* phone lost the
  /// connection, and from a guest's seat those two look the same.
  bool _hostAbsent(RoomState room, ClientState state) {
    if (_amHost(room, state)) return false;
    final host = room.playerById(room.hostId);
    return host?.connected == false ||
        state.status != ConnectionStatus.connected;
  }

  Widget _inviteCard(HostSession session, RoomState room) => InviteCard(
    roomCode: room.code,
    qrData: session.qrData,
    addresses: session.hostAddresses,
    onCopied: _controller!.showMessage,
  );

  Widget _entry(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      title: const Text('Chơi chung Wi-Fi'),
    ),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.wifi_rounded, size: 64, color: Palette.cyan),
                const SizedBox(height: 8),
                const Text(
                  'Cả bàn chung một Wi-Fi (hoặc hotspot của chủ phòng) là chơi '
                  'được. Không cần Internet, không cần máy tính.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Palette.muted, fontSize: 16),
                ),
                const SizedBox(height: 24),
                TextField(
                  key: const ValueKey('name_field'),
                  controller: _name,
                  maxLength: 20,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Tên của bạn',
                    errorText: _nameError,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('wifi_host'),
                  onPressed: _busy ? null : _host,
                  child: const Text('Tạo phòng (làm chủ phòng)'),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const ValueKey('wifi_join'),
                  onPressed: _busy ? null : _scan,
                  child: const Text('Vào phòng bằng mã QR'),
                ),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.only(top: 20),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      _error!,
                      key: const ValueKey('wifi_error'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Palette.coral,
                        fontSize: 15,
                        height: 1.35,
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                const ResponsibleNote(),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<String?> _guessLanAddress() async {
  final addresses = await listLanAddresses();
  if (addresses.isEmpty) return '192.168.0.1';
  final parts = addresses.first.split('.');
  return '${parts[0]}.${parts[1]}.${parts[2]}.1';
}

/// "Chủ phòng đang mất kết nối, N giây" — counts down from the moment the
/// absence was noticed; the room is closed by the host's `room_closed` frame
/// or by this client's own 20 s limit.
class HostAbsentBanner extends StatefulWidget {
  const HostAbsentBanner({
    super.key,
    required this.deadline,
    required this.hostStillConnected,
  });

  /// From `ClientState.hostLossDeadline`; null when only the room state said
  /// the host is away, in which case we count from first sight.
  final DateTime? deadline;
  final bool hostStillConnected;

  @override
  State<HostAbsentBanner> createState() => _HostAbsentBannerState();
}

class _HostAbsentBannerState extends State<HostAbsentBanner> {
  late final DateTime _firstSeen = DateTime.now();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => mounted ? setState(() {}) : null,
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = widget.deadline ?? _firstSeen.add(hostAbsenceLimit);
    final left = end.difference(DateTime.now()).inMilliseconds;
    final secs = (left / 1000).ceil().clamp(0, hostAbsenceLimit.inSeconds);
    return Material(
      key: const ValueKey('host_absent_banner'),
      color: Palette.coral,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Palette.navy,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Chủ phòng đang mất kết nối, $secs giây',
                  style: const TextStyle(
                    color: Palette.navy,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
