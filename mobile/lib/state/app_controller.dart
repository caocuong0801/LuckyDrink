import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config/features.dart';
import '../net/protocol.dart';
import '../net/room_client.dart';
import 'settings.dart';

class Notice {
  const Notice(this.id, this.message);
  final int id;
  final String message;
}

/// Vietnamese, user-facing text for Contract v1 error codes.
String friendlyError(ClientError error) => switch (error.code) {
  'ROOM_NOT_FOUND' => 'Không tìm thấy phòng. Kiểm tra lại mã phòng.',
  'ROOM_FULL' => 'Phòng đã đủ 8 người.',
  'GAME_ALREADY_STARTED' => 'Trò chơi đã bắt đầu, không thể vào thêm.',
  'NOT_HOST' => 'Chỉ chủ phòng mới bấm được Bắt đầu.',
  'NOT_ENOUGH_PLAYERS' => 'Cần ít nhất 2 người để bắt đầu.',
  'NOT_YOUR_TURN' => 'Chưa tới lượt của bạn.',
  'NOT_RESULT_OWNER' => 'Chỉ người vừa quay mới tắt được kết quả.',
  'INVALID_PHASE' => 'Thao tác này không dùng được lúc này.',
  'INVALID_RECONNECT' => 'Phiên chơi đã hết hạn. Hãy tạo hoặc vào lại phòng.',
  ErrorCodes.connectionFailed || ErrorCodes.notConnected => error.message,
  _ => error.message.isNotEmpty ? error.message : 'Có lỗi: ${error.code}',
};

/// Bridges the pure-Dart [RoomClient] to Flutter widgets.
class AppController extends ChangeNotifier {
  AppController({
    required this.client,
    required this.settings,
    this.onLeave,
    this.onlineEnabled = kOnlineModeEnabled,
  }) {
    _stateSub = client.states.listen((_) => notifyListeners());
    _errorSub = client.errors.listen((e) => _notify(friendlyError(e)));
  }

  final RoomClient client;
  final Settings settings;

  /// When false (default) the saved online session is not resumed at launch:
  /// the online mode is hidden and must not reconnect by itself.
  final bool onlineEnabled;

  /// Wi-Fi mode replaces "leave" (the host must end the room for everybody).
  final Future<void> Function()? onLeave;

  late final StreamSubscription<ClientState> _stateSub;
  late final StreamSubscription<ClientError> _errorSub;

  ClientState get state => client.state;
  bool _busy = false;
  bool get busy => _busy;

  Notice? _notice;
  Notice? get notice => _notice;
  int _noticeCounter = 0;

  Future<void> start() async {
    if (onlineEnabled) await client.tryResume();
  }

  Future<void> createRoom(String name) =>
      _guarded(name, () => client.createRoom(name.trim()));

  Future<void> joinRoom(String code, String name) =>
      _guarded(name, () => client.joinRoom(code, name.trim()));

  Future<void> _guarded(String name, Future<ClientError?> Function() op) async {
    if (_busy) return;
    settings.displayName = name.trim();
    _busy = true;
    notifyListeners();
    try {
      final error = await op();
      if (error != null) _notify(friendlyError(error));
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  void setServerUrl(String value) {
    settings.serverUrl = value.trim();
    _applyUrl(value.trim());
  }

  void resetServerUrl() {
    settings.resetServerUrl();
    _applyUrl(settings.serverUrl);
    notifyListeners();
  }

  void _applyUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri != null && (uri.scheme == 'ws' || uri.scheme == 'wss')) {
      client.url = uri;
    }
  }

  void startGame() => client.startGame();
  void spin() => client.spin();
  void dismissResult() => client.dismissResult();
  Future<void> leave() => onLeave != null ? onLeave!() : client.leave();
  void onAppResumed() => client.onAppResumed();

  void showMessage(String message) => _notify(message);

  void _notify(String message) {
    _notice = Notice(++_noticeCounter, message);
    notifyListeners();
  }

  @override
  void dispose() {
    _stateSub.cancel();
    _errorSub.cancel();
    client.dispose();
    super.dispose();
  }
}
