import 'package:flutter_test/flutter_test.dart';
import 'package:luckydrink/lan/invite.dart';
import 'package:luckydrink/lan/lan_address.dart';

Matcher throwsProblem(InviteProblem p) =>
    throwsA(isA<InviteException>().having((e) => e.problem, 'problem', p));

void main() {
  group('QR text', () {
    const qr =
        'luckydrink://join?v=1&room=K7Q2XM&addr=192.168.1.23:47391&addr=172.20.10.1:47391';

    test('parses room and every address', () {
      final invite = LanInvite.parse(qr);
      expect(invite.roomCode, 'K7Q2XM');
      expect(invite.addresses, [
        const HostAddress('192.168.1.23', 47391),
        const HostAddress('172.20.10.1', 47391),
      ]);
      expect(
        invite.addresses.first.wsUri.toString(),
        'ws://192.168.1.23:47391/ws',
      );
    });

    test('round-trips through toQrData', () {
      final invite = LanInvite.parse(qr);
      expect(invite.toQrData(), qr);
      expect(LanInvite.parse(invite.toQrData()).addresses, invite.addresses);
    });

    test('duplicate addresses collapse', () {
      final invite = LanInvite.parse(
        'luckydrink://join?v=1&room=ABC123&addr=10.0.0.5:1&addr=10.0.0.5:1',
      );
      expect(invite.addresses, hasLength(1));
    });

    test('anything that is not a v1 LuckyDrink code is rejected', () {
      for (final bad in [
        'https://example.com',
        'ws://192.168.1.23:47391/ws',
        'luckydrink://join?room=K7Q2XM&addr=192.168.1.23:47391', // no v
        'luckydrink://join?v=2&room=K7Q2XM&addr=192.168.1.23:47391',
        'luckydrink://other?v=1&room=K7Q2XM&addr=192.168.1.23:47391',
        'luckydrink://join?v=1&addr=192.168.1.23:47391', // no room
        'luckydrink://join?v=1&room=K7Q2XM', // no addr
        'hello',
        '',
      ]) {
        expect(
          () => LanInvite.parse(bad),
          throwsProblem(InviteProblem.notLuckyDrink),
          reason: bad,
        );
      }
    });

    test(
      'public or malformed addresses are refused: no ws:// to the Internet',
      () {
        for (final bad in ['8.8.8.8:47391', 'example.com:47391', '1.2.3.4']) {
          expect(
            () =>
                LanInvite.parse('luckydrink://join?v=1&room=K7Q2XM&addr=$bad'),
            throwsProblem(InviteProblem.badAddress),
            reason: bad,
          );
        }
      },
    );
  });

  group('manual entry shares the parser', () {
    test('IP, IP:port and the full ws URL all work', () {
      for (final (input, expected) in [
        ('192.168.1.23', const HostAddress('192.168.1.23', 47391)),
        ('192.168.1.23:50000', const HostAddress('192.168.1.23', 50000)),
        ('ws://10.0.0.7:47392/ws', const HostAddress('10.0.0.7', 47392)),
        ('  172.20.10.1  ', const HostAddress('172.20.10.1', 47391)),
      ]) {
        final invite = LanInvite.manual(input, 'k7q2xm');
        expect(invite.addresses.single, expected, reason: input);
        expect(invite.roomCode, 'K7Q2XM');
      }
    });

    test('room code is normalised and must be 6 characters', () {
      expect(LanInvite.manual('10.0.0.1', ' k7-q2 xm ').roomCode, 'K7Q2XM');
      expect(
        () => LanInvite.manual('10.0.0.1', 'K7Q2X'),
        throwsProblem(InviteProblem.badRoomCode),
      );
      expect(
        () => LanInvite.manual('10.0.0.1', ''),
        throwsProblem(InviteProblem.badRoomCode),
      );
    });

    test('bad addresses', () {
      for (final bad in [
        '',
        'abc',
        '8.8.8.8',
        '300.1.1.1',
        '192.168.1',
        '192.168.1.1:0',
        '192.168.1.1:99999',
        '192.168.1.1:x',
        '172.32.0.1',
        '169.254.1.1',
      ]) {
        expect(
          () => LanInvite.manual(bad, 'ABC123'),
          throwsProblem(InviteProblem.badAddress),
          reason: bad,
        );
      }
    });
  });

  test('isPrivateIpv4 follows RFC 1918', () {
    for (final ok in [
      '10.0.0.1',
      '10.255.255.255',
      '172.16.0.1',
      '172.31.9.9',
      '192.168.0.1',
    ]) {
      expect(isPrivateIpv4(ok), isTrue, reason: ok);
    }
    for (final no in [
      '11.0.0.1',
      '172.15.0.1',
      '172.32.0.1',
      '192.169.0.1',
      '127.0.0.1',
      '0.0.0.0',
      '1.1.1.1',
    ]) {
      expect(isPrivateIpv4(no), isFalse, reason: no);
    }
  });

  group('selectLanAddresses', () {
    test(
      'keeps private Wi-Fi and hotspot addresses, drops cellular and VPN',
      () {
        final out = selectLanAddresses(const [
          NetInterface('wlan0', ['192.168.1.23']),
          NetInterface('rmnet_data0', ['10.20.30.40']),
          NetInterface('ap0', ['192.168.43.1']),
          NetInterface('tun0', ['10.8.0.2']),
          NetInterface('dummy0', ['169.254.1.1']),
        ], isIos: false);
        expect(out, ['192.168.1.23', '192.168.43.1']);
      },
    );

    test('iOS always offers the Personal Hotspot address last', () {
      final out = selectLanAddresses(const [
        NetInterface('en0', ['192.168.1.50']),
        NetInterface('pdp_ip0', ['10.1.1.1']),
        NetInterface('utun3', ['10.9.9.9']),
      ], isIos: true);
      expect(out, ['192.168.1.50', '172.20.10.1']);
    });

    test('iOS does not duplicate 172.20.10.1 once the interface exists', () {
      final out = selectLanAddresses(const [
        NetInterface('bridge100', ['172.20.10.1']),
      ], isIos: true);
      expect(out, ['172.20.10.1']);
    });

    test('Android with no network returns nothing', () {
      expect(selectLanAddresses(const [], isIos: false), isEmpty);
    });
  });
}
