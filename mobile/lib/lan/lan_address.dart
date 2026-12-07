// Which IPv4 addresses of this phone a guest can reach, for the QR code.
//
// We do not guess from interface names (`en0`, `wlan0`): Apple says they are
// not API and Android vendors name them differently. Instead we keep every
// private IPv4 address that does not belong to a cellular or VPN interface and
// put *all* of them in the QR code; the guest tries them in parallel.
import 'dart:io';

import 'invite.dart';

/// Interfaces that are never a shared LAN (cellular modem, VPN tunnels, NAT64).
const _excludedPrefixes = [
  'rmnet', // Android cellular
  'ccmni', // MediaTek cellular
  'pdp_ip', // iOS cellular
  'clat', // Android 464XLAT
  'tun',
  'utun', // iOS/macOS VPN
  'ipsec',
  'ppp',
  'lo',
];

/// Personal Hotspot on iOS always serves this address, but the interface may
/// only appear once the first client has joined, so it is always offered.
const iosHotspotAddress = '172.20.10.1';

class NetInterface {
  const NetInterface(this.name, this.addresses);
  final String name;
  final List<String> addresses;
}

/// Pure filter, so it can be unit-tested without a network.
List<String> selectLanAddresses(
  List<NetInterface> interfaces, {
  required bool isIos,
}) {
  final out = <String>[];
  for (final nic in interfaces) {
    final name = nic.name.toLowerCase();
    if (_excludedPrefixes.any(name.startsWith)) continue;
    for (final ip in nic.addresses) {
      if (isPrivateIpv4(ip) && !out.contains(ip)) out.add(ip);
    }
  }
  if (isIos && !out.contains(iosHotspotAddress)) out.add(iosHotspotAddress);
  return out;
}

/// Reads this phone's interfaces. [isIos] defaults to the running platform.
Future<List<String>> listLanAddresses({bool? isIos}) async {
  final nics = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
  );
  return selectLanAddresses([
    for (final n in nics)
      NetInterface(n.name, [for (final a in n.addresses) a.address]),
  ], isIos: isIos ?? Platform.isIOS);
}
