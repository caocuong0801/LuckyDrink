import 'dart:async';
import 'dart:convert';

import 'package:luckydrink/net/transport.dart';

class FakeTransport implements SocketTransport {
  FakeTransport({this.onSend});

  final _incoming = StreamController<String>();
  final sent = <Map<String, dynamic>>[];
  void Function(FakeTransport self, Map<String, dynamic> frame)? onSend;
  bool closedByClient = false;

  @override
  Stream<String> get incoming => _incoming.stream;

  @override
  void send(String frame) {
    final decoded = jsonDecode(frame) as Map<String, dynamic>;
    sent.add(decoded);
    onSend?.call(this, decoded);
  }

  @override
  Future<void> close() async {
    closedByClient = true;
    if (!_incoming.isClosed) await _incoming.close();
  }

  /// Server → client frame.
  void serverSend(Map<String, dynamic> frame) =>
      _incoming.add(jsonEncode(frame));

  /// Server (or network) closes the socket.
  Future<void> serverClose() async {
    if (!_incoming.isClosed) await _incoming.close();
  }
}

Map<String, dynamic> sessionFrame(String room, String player, String token) => {
  'type': 'session',
  'room_code': room,
  'player_id': player,
  'reconnect_token': token,
};

const wheelIds = [
  'small_sip',
  'choose_sip',
  'table_sip',
  'switch_seats',
  'embarrassing_story',
  'praise_someone',
  'animal_imitation',
  'sing_a_line',
  'group_photo_pose',
  'fun_rule',
  'skip_challenge',
  'water_break',
];

Map<String, dynamic> roomStateFrame({
  String code = 'ABC123',
  String phase = 'lobby',
  List<(String id, String name, bool connected)> players = const [
    ('player-1', 'An', true),
  ],
  String host = 'player-1',
  String? current,
  Map<String, dynamic>? result,
  Map<String, dynamic>? grace,
}) => {
  'type': 'room_state',
  'state': {
    'code': code,
    'host_id': host,
    'phase': phase,
    'players': [
      for (final p in players) {'id': p.$1, 'name': p.$2, 'connected': p.$3},
    ],
    'current_player_id': current,
    'result': result,
    'wheel': [
      for (final id in wheelIds) {'id': id, 'challenge': 'Thử thách $id'},
    ],
    'grace': grace,
  },
};

Map<String, dynamic> resultJson(int spinId, String spinner, String segment) => {
  'spin_id': spinId,
  'spinner_id': spinner,
  'segment_id': segment,
  'challenge': 'Thử thách $segment',
};
