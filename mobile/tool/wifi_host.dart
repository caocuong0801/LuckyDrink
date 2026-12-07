// Headless Wi-Fi host for manual checks (no UI): runs the same server the app
// runs and plays as "Mac". Start it, join from a phone/emulator with the printed
// address and room code, then press Enter... or it starts the game by itself as
// soon as `--min` players are in.
//
//   dart run tool/wifi_host.dart [--min 2]
import 'dart:async';
import 'dart:io';

import 'package:luckydrink/lan/host_server.dart';
import 'package:luckydrink/lan/lan_address.dart';
import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/room_client.dart';

Future<void> main(List<String> args) async {
  final min = args.length > 1 && args.first == '--min' ? int.parse(args[1]) : 2;
  final server = HostServer();
  await server.start();
  final client = RoomClient(
    url: Uri.parse('ws://127.0.0.1:${server.port}/ws'),
    credentials: MemoryCredentialsStore(),
  );
  final error = await client.createRoom('Mac');
  if (error != null) {
    stderr.writeln('could not create the room: $error');
    exit(1);
  }
  final code = client.state.session!.roomCode;
  final addresses = await listLanAddresses();
  stdout.writeln('ROOM_CODE=$code');
  for (final a in addresses) {
    stdout.writeln('ADDR=$a:${server.port}');
  }
  var started = false;
  client.states.listen((s) {
    final room = s.room;
    if (room == null) return;
    if (!started && room.players.length >= min) {
      started = true;
      stdout.writeln('STARTING with ${room.players.length} players');
      client.startGame();
    }
    stdout.writeln(
      'STATE phase=${room.phase.name} players='
      '${room.players.map((p) => '${p.name}${p.connected ? '' : '(off)'}').join(',')}'
      ' current=${room.currentPlayerId}',
    );
    // The Mac spins and dismisses when it is its turn.
    if (s.isMyTurn && room.result == null && started) {
      Timer(const Duration(seconds: 2), client.spin);
    }
    if (room.result?.spinnerId == s.myPlayerId) {
      Timer(const Duration(seconds: 3), client.dismissResult);
    }
  });
  await ProcessSignal.sigint.watch().first;
  await server.stop();
}
