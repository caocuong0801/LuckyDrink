// What a guest needs to join a Wi-Fi room, and how it travels in a QR code.
//
//   luckydrink://join?v=1&room=K7Q2XM&addr=192.168.1.23:47391&addr=172.20.10.1:47391
//
// `addr` repeats when the host has several networks (Wi-Fi *and* hotspot): the
// guest tries them all and keeps the first that answers. The QR scanner and the
// manual-entry form share this parser, so both accept exactly the same input.
//
// Only private IPv4 addresses are accepted. Android's network security config
// cannot express "local network only", so this is what keeps a pasted
// `ws://` URL from leaving the LAN.
import '../net/room_client.dart';
import 'host_server.dart' show defaultHostPort;

const inviteScheme = 'luckydrink';
const inviteVersion = '1';

enum InviteProblem { notLuckyDrink, badAddress, badRoomCode }

class InviteException implements Exception {
  const InviteException(this.problem);
  final InviteProblem problem;

  /// Vietnamese text for the player, as decided by the Game Designer.
  String get message => switch (problem) {
    InviteProblem.notLuckyDrink => 'Mã này không phải phòng Quay Là Dzô. Quét lại mã trên màn hình chủ phòng.',
    InviteProblem.badAddress =>
      'Địa chỉ chưa đúng. Nhập dạng 192.168.1.23 hoặc 192.168.1.23:47391, '
          'đúng như trên màn hình chủ phòng.',
    InviteProblem.badRoomCode =>
      'Mã phòng gồm 6 ký tự, đúng như trên màn hình chủ phòng.',
  };

  @override
  String toString() => 'InviteException($problem)';
}

class HostAddress {
  const HostAddress(this.ip, this.port);

  final String ip;
  final int port;

  Uri get wsUri => Uri(scheme: 'ws', host: ip, port: port, path: '/ws');

  /// `ip:port`, as written in the QR code and shown under it.
  String get label => '$ip:$port';

  @override
  bool operator ==(Object other) =>
      other is HostAddress && other.ip == ip && other.port == port;

  @override
  int get hashCode => Object.hash(ip, port);

  @override
  String toString() => label;
}

class LanInvite {
  const LanInvite({required this.roomCode, required this.addresses});

  final String roomCode;
  final List<HostAddress> addresses;

  /// Parses the text of a scanned QR code.
  factory LanInvite.parse(String raw) {
    final Uri uri;
    try {
      uri = Uri.parse(raw.trim());
    } on FormatException {
      throw const InviteException(InviteProblem.notLuckyDrink);
    }
    if (uri.scheme != inviteScheme ||
        uri.host != 'join' ||
        uri.queryParametersAll['v']?.firstOrNull != inviteVersion) {
      throw const InviteException(InviteProblem.notLuckyDrink);
    }
    final room = uri.queryParameters['room'];
    final rawAddrs = uri.queryParametersAll['addr'] ?? const <String>[];
    if (room == null || rawAddrs.isEmpty) {
      throw const InviteException(InviteProblem.notLuckyDrink);
    }
    return LanInvite(
      roomCode: _parseRoom(room),
      addresses: _unique([for (final a in rawAddrs) _parseAddr(a)]),
    );
  }

  /// Builds an invite from the two manual-entry fields. The address accepts
  /// `IP`, `IP:port` or `ws://IP:port/ws`; a missing port means
  /// [defaultHostPort].
  factory LanInvite.manual(String address, String room) =>
      LanInvite(roomCode: _parseRoom(room), addresses: [_parseAddr(address)]);

  /// The text for the host's QR code.
  String toQrData() {
    final query = [
      'v=$inviteVersion',
      'room=${Uri.encodeQueryComponent(roomCode)}',
      for (final a in addresses) 'addr=${a.label}',
    ].join('&');
    return '$inviteScheme://join?$query';
  }

  static List<HostAddress> _unique(List<HostAddress> all) =>
      all.toSet().toList();

  static String _parseRoom(String raw) {
    final code = RoomClient.normalizeRoomCode(raw);
    if (code.length != 6) {
      throw const InviteException(InviteProblem.badRoomCode);
    }
    return code;
  }

  static HostAddress _parseAddr(String raw) {
    var text = raw.trim();
    if (text.startsWith('ws://')) text = text.substring(5);
    final slash = text.indexOf('/');
    if (slash >= 0) text = text.substring(0, slash);
    final colon = text.indexOf(':');
    final ip = colon < 0 ? text : text.substring(0, colon);
    final portText = colon < 0 ? null : text.substring(colon + 1);
    final port = portText == null ? defaultHostPort : int.tryParse(portText);
    if (port == null || port < 1 || port > 65535 || !isPrivateIpv4(ip)) {
      throw const InviteException(InviteProblem.badAddress);
    }
    return HostAddress(ip, port);
  }
}

/// RFC 1918: 10/8, 172.16/12, 192.168/16.
bool isPrivateIpv4(String ip) {
  final parts = ip.split('.');
  if (parts.length != 4) return false;
  final octets = <int>[];
  for (final p in parts) {
    if (p.isEmpty || p.length > 3 || !RegExp(r'^\d+$').hasMatch(p)) {
      return false;
    }
    final n = int.parse(p);
    if (n > 255) return false;
    octets.add(n);
  }
  return octets[0] == 10 ||
      (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
      (octets[0] == 192 && octets[1] == 168);
}
