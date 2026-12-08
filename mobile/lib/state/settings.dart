import 'dart:io' show Platform;

import 'package:shared_preferences/shared_preferences.dart';

import '../net/credentials.dart';
import '../net/protocol.dart';

/// `--dart-define=WS_URL=ws://192.168.1.20:3000/ws` overrides the default.
const _definedUrl = String.fromEnvironment('WS_URL');

/// Android emulators reach the host machine at 10.0.2.2; the iOS Simulator
/// shares the host network, so loopback works.
String defaultServerUrl() {
  if (_definedUrl.isNotEmpty) return _definedUrl;
  if (Platform.isAndroid) return 'ws://10.0.2.2:3000/ws';
  return 'ws://127.0.0.1:3000/ws';
}

class Settings {
  Settings(this._prefs);
  final SharedPreferences _prefs;

  static const _nameKey = 'display_name';
  static const _urlKey = 'server_url';
  static const ageGateKey = 'age_gate_accepted';

  String get displayName => _prefs.getString(_nameKey) ?? '';
  set displayName(String value) => _prefs.setString(_nameKey, value);

  /// A `WS_URL` dart-define wins over a stale saved value only until the user
  /// edits the field, which is why the saved value is checked first.
  String get serverUrl => _prefs.getString(_urlKey) ?? defaultServerUrl();
  set serverUrl(String value) => _prefs.setString(_urlKey, value);
  void resetServerUrl() => _prefs.remove(_urlKey);

  /// True once the player confirmed they are 18+ on the first-launch notice.
  bool get ageGateAccepted => _prefs.getBool(ageGateKey) ?? false;
  Future<bool> acceptAgeGate() => _prefs.setBool(ageGateKey, true);
}

class PrefsCredentialsStore implements CredentialsStore {
  PrefsCredentialsStore(this._prefs);
  final SharedPreferences _prefs;

  static const _room = 'cred_room_code';
  static const _player = 'cred_player_id';
  static const _token = 'cred_reconnect_token';

  @override
  Future<Session?> load() async {
    final room = _prefs.getString(_room);
    final player = _prefs.getString(_player);
    final token = _prefs.getString(_token);
    if (room == null || player == null || token == null) return null;
    return Session(roomCode: room, playerId: player, reconnectToken: token);
  }

  @override
  Future<void> save(Session session) async {
    await _prefs.setString(_room, session.roomCode);
    await _prefs.setString(_player, session.playerId);
    await _prefs.setString(_token, session.reconnectToken);
  }

  @override
  Future<void> clear() async {
    await _prefs.remove(_room);
    await _prefs.remove(_player);
    await _prefs.remove(_token);
  }
}
