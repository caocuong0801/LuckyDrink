// Headless LuckyDrink client built on the same RoomClient the app uses.
//
//   dart run tool/bot.dart --name Bot1 --create [--start-when 3] [--rounds 1]
//   dart run tool/bot.dart --name Bot2 --join ABC123 [--rounds 1]
//
// Prints one line per observed event so a shell script can follow the game.
import 'dart:async';
import 'dart:io';

import 'package:luckydrink/net/credentials.dart';
import 'package:luckydrink/net/protocol.dart';
import 'package:luckydrink/net/room_client.dart';

Future<void> main(List<String> args) async {
  String opt(String name, String fallback) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
  }

  final url = opt('url', 'ws://127.0.0.1:3000/ws');
  final name = opt('name', 'Bot');
  final joinCode = opt('join', '');
  final startWhen = int.parse(opt('start-when', '0'));
  final rounds = int.parse(opt('rounds', '1')); // my own completed spins
  final think = Duration(milliseconds: int.parse(opt('think-ms', '800')));
  final spinDelay = int.parse(opt('spin-delay-ms', '0'));

  void log(String m) => stdout.writeln('[$name] $m');

  final client = RoomClient(
    url: Uri.parse(url),
    credentials: MemoryCredentialsStore(),
  );
  final error = joinCode.isEmpty
      ? await client.createRoom(name)
      : await client.joinRoom(joinCode, name);
  if (error != null) {
    log('ERROR $error');
    exit(2);
  }

  var myCompleted = 0;
  var started = false;
  int? lastSpin;
  client.errors.listen((e) => log('SERVER_ERROR ${e.code}'));
  final done = Completer<void>();
  client.states.listen((s) {
    final room = s.room;
    if (room == null) return;
    final me = s.myPlayerId;
    if (room.phase == Phase.lobby) {
      log(
        'LOBBY code=${room.code} players=${room.players.map((p) => p.name).join(",")}',
      );
      if (startWhen > 0 &&
          !started &&
          room.players.length >= startWhen &&
          room.hostId == me) {
        started = true;
        log('START');
        client.startGame();
      }
      return;
    }
    final current = room.playerById(room.currentPlayerId)?.name;
    if (room.phase == Phase.waitingForSpin) {
      log('TURN current=$current grace=${room.grace != null}');
      if (s.isMyTurn && myCompleted < rounds) {
        Timer(think + Duration(milliseconds: spinDelay), () => client.spin());
      }
    } else if (room.phase == Phase.resultOpen) {
      final r = room.result!;
      if (lastSpin != r.spinId) {
        lastSpin = r.spinId;
        log(
          'RESULT spin=${r.spinId} segment=${r.segmentId} '
          'spinner=${room.playerById(r.spinnerId)?.name}',
        );
      }
      if (r.spinnerId == me) {
        Timer(think, () {
          myCompleted++;
          log('DISMISS spin=${r.spinId}');
          client.dismissResult();
          if (myCompleted >= rounds && !done.isCompleted) done.complete();
        });
      }
    }
  });
  log(
    'CONNECTED code=${client.state.session?.roomCode} player=${client.state.myPlayerId}',
  );
  await done.future.timeout(
    const Duration(minutes: 3),
    onTimeout: () {
      log('TIMEOUT');
    },
  );
  await Future<void>.delayed(const Duration(seconds: 2)); // let others observe
  log('DONE');
  await client.dispose();
  exit(0);
}
