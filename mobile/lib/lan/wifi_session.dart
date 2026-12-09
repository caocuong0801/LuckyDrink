// One Wi-Fi game from this phone's point of view: either it hosts (runs the
// server and plays through a loopback RoomClient) or it joins a host.
//
// Both kinds expose a [RoomClient], so the ordinary Lobby and Game screens
// work unchanged.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;

import '../net/credentials.dart';
import '../net/protocol.dart';
import '../net/room_client.dart';
import '../net/transport.dart' show Connector;
import 'host_server.dart';
import 'invite.dart';
import 'lan_address.dart';
import 'lan_connector.dart';
import 'local_network.dart';
import 'screen_awake.dart';

/// The Game Designer's 5 s limit for reaching the host.
const lanConnectTimeout = Duration(seconds: 5);

/// How long the guests/host wait for an absent host before the room ends.
const hostAbsenceLimit = Duration(seconds: 20);

abstract class WifiSession {
  RoomClient get client;
  bool get isHost;

  /// Leaves the room. For the host this ends the room for everybody.
  Future<void> leave();
  Future<void> dispose();
}

typedef AddressLister = Future<List<String>> Function();

class HostSession extends ChangeNotifier implements WifiSession {
  HostSession._(
    this.server,
    this.client,
    this.awake,
    this._listAddresses,
    this._now,
  );

  /// Starts the server, creates the room and joins it as player 1.
  /// Returns the session or the error to show.
  static Future<(HostSession?, ClientError?)> start(
    String displayName, {
    HostServer? server,
    ScreenAwake awake = const WakelockScreenAwake(),
    AddressLister? listAddresses,
    DateTime Function()? now,
    Duration addressRefresh = const Duration(seconds: 2),
  }) async {
    final hostServer = server ?? HostServer();
    try {
      await hostServer.start();
    } catch (_) {
      return (
        null,
        const ClientError(
          ErrorCodes.connectionFailed,
          'Không mở được phòng trên máy này. Kiểm tra Wi-Fi rồi thử lại.',
        ),
      );
    }
    final client = RoomClient(
      url: Uri.parse('ws://127.0.0.1:${hostServer.port}/ws'),
      credentials: MemoryCredentialsStore(),
      connectTimeout: lanConnectTimeout,
      responseTimeout: lanConnectTimeout,
    );
    final session = HostSession._(
      hostServer,
      client,
      awake,
      listAddresses ?? listLanAddresses,
      now ?? DateTime.now,
    );
    // The registry ends the room itself when the host is away for 20 s while
    // the process is alive (Android): stop serving and let the screen sleep.
    hostServer.registry.onRoomClosed = (_) => unawaited(session._release());
    final error = await client.createRoom(displayName);
    if (error != null) {
      await session.dispose();
      return (null, error);
    }
    await awake.enable();
    await session.refreshAddresses();
    session._timer = Timer.periodic(addressRefresh, (_) {
      unawaited(session.refreshAddresses());
    });
    return (session, null);
  }

  final HostServer server;
  @override
  final RoomClient client;
  final ScreenAwake awake;
  final AddressLister _listAddresses;
  final DateTime Function() _now;

  @override
  bool get isHost => true;

  Timer? _timer;
  List<String> _addresses = const [];
  DateTime? _awaySince;
  bool _disposed = false;

  /// Private IPv4 addresses of this phone; refreshed every 2 s so the QR code
  /// follows a hotspot that was switched on after the room was created.
  List<String> get addresses => _addresses;

  String? get roomCode => client.state.session?.roomCode;

  /// The text of the QR code, or null while there is no address to offer.
  String? get qrData {
    final code = roomCode;
    if (code == null || _addresses.isEmpty) return null;
    return LanInvite(
      roomCode: code,
      addresses: [for (final ip in _addresses) HostAddress(ip, server.port)],
    ).toQrData();
  }

  List<HostAddress> get hostAddresses => [
    for (final ip in _addresses) HostAddress(ip, server.port),
  ];

  Future<void> refreshAddresses() async {
    final next = await _listAddresses();
    if (_disposed || listEquals(next, _addresses)) return;
    _addresses = next;
    notifyListeners();
  }

  /// App lifecycle. `paused` = in the background = the host counts as lost.
  /// `inactive` (Control Center, incoming call) is deliberately ignored.
  Future<void> onLifecycle(AppLifecycleState state) async {
    final code = roomCode;
    if (code == null || _disposed) return;
    if (state == AppLifecycleState.paused) {
      _awaySince ??= _now();
      server.registry.setHostAway(code, true);
    } else if (state == AppLifecycleState.resumed) {
      await _returned(code);
    }
  }

  Future<void> _returned(String code) async {
    final since = _awaySince;
    if (since == null) return;
    _awaySince = null;
    final away = _now().difference(since);
    if (away >= hostAbsenceLimit || !server.registry.hasRooms) {
      await _endLost(code);
      return;
    }
    // iOS may have revoked the listening socket while suspended.
    if (!await server.ensureListening()) {
      await _endLost(code);
      return;
    }
    server.registry.setHostAway(code, false);
    client.onAppResumed();
  }

  Future<void> _endLost(String code) async {
    server.registry.closeRoom(code, RoomClosedReason.hostLost);
    await client.closeLocally(RoomClosedReason.hostLost);
    await _release();
  }

  @override
  Future<void> leave() async {
    final code = roomCode;
    // Detach this phone's own client first (its generation is bumped before
    // the first await), so the `room_closed` frame meant for the guests does
    // not also pop the "room ended" screen on the host's phone.
    final left = client.leave();
    if (code != null) {
      server.registry.closeRoom(code, RoomClosedReason.hostEnded);
    }
    await left;
    await _release();
  }

  Future<void> _release() async {
    _timer?.cancel();
    _timer = null;
    await awake.disable();
    await server.stop();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final code = roomCode;
    if (code != null) {
      server.registry.closeRoom(code, RoomClosedReason.hostEnded);
    }
    await _release();
    await client.dispose();
    super.dispose();
  }
}

class GuestSession implements WifiSession {
  GuestSession._(this.client, this.awake);

  /// Joins the room of [invite]. Returns the session or the error to show.
  static Future<(GuestSession?, ClientError?)> join(
    LanInvite invite,
    String displayName, {
    ScreenAwake awake = const WakelockScreenAwake(),
    LocalNetwork localNetwork = const ChannelLocalNetwork(),
    Connector? connector,
    Duration connectTimeout = lanConnectTimeout,
  }) async {
    final lan = LanConnector(invite.addresses);
    final client = RoomClient(
      url: invite.addresses.first.wsUri,
      credentials: MemoryCredentialsStore(),
      connector: connector ?? lan.call,
      connectTimeout: connectTimeout,
      responseTimeout: connectTimeout,
      hostLossTimeout: hostAbsenceLimit,
    );
    final error = await client.joinRoom(invite.roomCode, displayName);
    if (error != null) {
      await client.dispose();
      return (null, await _explain(error, invite, localNetwork));
    }
    await awake.enable();
    return (GuestSession._(client, awake), null);
  }

  /// Turns a transport failure into the message the Game Designer wrote:
  /// "denied in Settings" and "cannot reach the host" need different advice.
  static Future<ClientError> _explain(
    ClientError error,
    LanInvite invite,
    LocalNetwork localNetwork,
  ) async {
    final transport =
        error.code == ErrorCodes.connectionFailed ||
        error.code == ErrorCodes.connectionClosed;
    if (!transport) return error;
    if (Platform.isIOS) {
      final probe = await localNetwork.probe(invite.addresses.first);
      if (probe == ProbeResult.denied) {
        return const ClientError(localNetworkDenied, localNetworkDeniedText);
      }
    }
    return const ClientError(hostUnreachable, hostUnreachableText);
  }

  @override
  final RoomClient client;
  final ScreenAwake awake;

  @override
  bool get isHost => false;

  @override
  Future<void> leave() async {
    await client.leave();
    await awake.disable();
  }

  @override
  Future<void> dispose() async {
    await awake.disable();
    await client.dispose();
  }
}

const localNetworkDenied = 'LOCAL_NETWORK_DENIED';
const hostUnreachable = 'HOST_UNREACHABLE';

const localNetworkDeniedText =
    'Chưa cho phép tìm thiết bị trong mạng nội bộ. '
    'Bật trong Cài đặt > Quay Là Dzô rồi thử lại.';
const hostUnreachableText =
    'Không kết nối được tới chủ phòng. Kiểm tra hai máy cùng Wi-Fi hoặc cùng '
    'hotspot của chủ phòng, tắt dữ liệu di động rồi thử lại. Nếu Wi-Fi chặn '
    'máy nhìn thấy nhau, chủ phòng bật hotspot.';
const cameraDeniedText =
    'Chưa cho phép dùng camera. Bật trong Cài đặt rồi thử lại, hoặc nhập tay.';
