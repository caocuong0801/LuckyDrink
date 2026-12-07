// Protocol + reconnect state machine for Contract v1. Pure Dart (no Flutter).
//
// Rules this class enforces (see the README "Wire protocol" section):
//  * `room_state.state` is the whole truth; each frame replaces the previous.
//  * Every `session` frame carries a *rotated* token: persist it immediately.
//  * Gameplay actions are never retried after a socket error. We reconnect and
//    render whatever the server says now.
//  * `INVALID_RECONNECT` / `ROOM_NOT_FOUND` while resuming => drop credentials.
import 'dart:async';
import 'dart:math' as math;

import 'credentials.dart';
import 'protocol.dart';
import 'transport.dart';

enum ConnectionStatus { idle, connecting, connected, reconnecting }

class ClientError {
  const ClientError(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

class ClientState {
  const ClientState({
    this.status = ConnectionStatus.idle,
    this.session,
    this.room,
    this.animateSpinId,
    this.closedReason,
    this.hostLossDeadline,
  });

  final ConnectionStatus status;
  final Session? session;
  final RoomState? room;

  /// Set only for a `spin_id` that appeared while we were watching live.
  /// A result we only learn about on (re)connect must not be animated.
  final int? animateSpinId;

  /// Wi-Fi mode only: the room ended and the player has not acknowledged it
  /// yet. Everything else in the state is already cleared.
  final RoomClosedReason? closedReason;

  /// Wi-Fi mode only: while reconnecting, when this client gives up and treats
  /// the host as lost (20 s after the connection dropped).
  final DateTime? hostLossDeadline;

  String? get myPlayerId => session?.playerId;
  bool get isMyTurn =>
      room?.currentPlayerId != null && room?.currentPlayerId == myPlayerId;

  ClientState copyWith({
    ConnectionStatus? status,
    Session? Function()? session,
    RoomState? Function()? room,
    int? Function()? animateSpinId,
    RoomClosedReason? Function()? closedReason,
    DateTime? Function()? hostLossDeadline,
  }) => ClientState(
    status: status ?? this.status,
    session: session != null ? session() : this.session,
    room: room != null ? room() : this.room,
    animateSpinId: animateSpinId != null ? animateSpinId() : this.animateSpinId,
    closedReason: closedReason != null ? closedReason() : this.closedReason,
    hostLossDeadline: hostLossDeadline != null
        ? hostLossDeadline()
        : this.hostLossDeadline,
  );
}

typedef BackoffPolicy = Duration Function(int attempt);

Duration defaultBackoff(int attempt) {
  const steps = [300, 800, 1500, 3000];
  return Duration(milliseconds: steps[math.min(attempt, steps.length - 1)]);
}

class RoomClient {
  RoomClient({
    required this.url,
    required this.credentials,
    Connector? connector,
    this.backoff = defaultBackoff,
    this.connectTimeout = const Duration(seconds: 8),
    this.responseTimeout = const Duration(seconds: 8),
    this.hostLossTimeout,
  }) : _connector = connector ?? IoSocketTransport.connect;

  /// Server endpoint; may be edited between connections.
  Uri url;
  final CredentialsStore credentials;
  final BackoffPolicy backoff;
  final Duration connectTimeout;
  final Duration responseTimeout;

  /// Wi-Fi mode only. The host cannot hand its role over, so when the
  /// connection stays down this long the client gives up and reports
  /// [RoomClosedReason.hostLost]. `null` (online mode) keeps retrying forever.
  final Duration? hostLossTimeout;
  final Connector _connector;

  final _states = StreamController<ClientState>.broadcast();
  final _errors = StreamController<ClientError>.broadcast();

  ClientState _state = const ClientState();
  ClientState get state => _state;
  Stream<ClientState> get states => _states.stream;

  /// Transient, user-visible errors (toasts). Includes stale-session drops.
  Stream<ClientError> get errors => _errors.stream;

  SocketTransport? _transport;

  /// Bumped for every socket we open. Callbacks of an older socket are ignored
  /// so a server-closed stale socket can never trigger a reconnect loop.
  int _generation = 0;
  bool _resuming = false;
  Completer<void>? _kick;
  int _lastSeenSpinId = 0;
  bool _firstStateOfConnection = true;
  bool _disposed = false;
  Timer? _hostLossTimer;

  // ---- public API ---------------------------------------------------------

  /// Resumes a persisted session on app start. Returns true if one existed.
  Future<bool> tryResume() async {
    final saved = await credentials.load();
    if (saved == null) return false;
    _emit(
      _state.copyWith(
        status: ConnectionStatus.reconnecting,
        session: () => saved,
      ),
    );
    unawaited(_resumeLoop());
    return true;
  }

  /// Returns null on success, otherwise the error to show.
  Future<ClientError?> createRoom(String displayName) =>
      _open(Commands.createRoom(displayName));

  Future<ClientError?> joinRoom(String roomCode, String displayName) =>
      _open(Commands.joinRoom(normalizeRoomCode(roomCode), displayName));

  void startGame() => _act(Commands.startGame);
  void spin() => _act(Commands.spin);
  void dismissResult() => _act(Commands.dismissResult);

  /// v1 has no `leave` frame: leaving closes the socket and forgets the
  /// credentials. The server then treats us as disconnected.
  Future<void> leave() async {
    _generation++; // detach callbacks first
    _resuming = false;
    _cancelHostLossTimer();
    _wake();
    final t = _transport;
    _transport = null;
    await credentials.clear();
    _lastSeenSpinId = 0;
    _emit(const ClientState());
    await t?.close();
  }

  /// Wi-Fi mode: ends the room on this device without waiting for a frame,
  /// e.g. the host app came back after more than 20 s in the background.
  Future<void> closeLocally(RoomClosedReason reason) => _roomClosed(reason);

  /// Wi-Fi mode: the player saw the "room ended" message and goes Home.
  void acknowledgeClosed() {
    if (_state.closedReason != null) _emit(const ClientState());
  }

  /// Call when the app returns to the foreground: skip the backoff wait.
  void onAppResumed() {
    if (_state.session != null &&
        _state.status == ConnectionStatus.reconnecting) {
      _wake();
    }
  }

  /// Ends a pending backoff wait. Safe to call repeatedly.
  void _wake() {
    final kick = _kick;
    if (kick != null && !kick.isCompleted) kick.complete();
  }

  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    _resuming = false;
    _cancelHostLossTimer();
    _wake();
    final t = _transport;
    _transport = null;
    await t?.close();
    await _states.close();
    await _errors.close();
  }

  static String normalizeRoomCode(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  // ---- internals ----------------------------------------------------------

  void _act(String frame) {
    final t = _transport;
    if (t == null || _state.status != ConnectionStatus.connected) {
      _errors.add(
        const ClientError(
          ErrorCodes.notConnected,
          'Đang mất kết nối, vui lòng chờ kết nối lại…',
        ),
      );
      return;
    }
    t.send(frame);
  }

  Future<ClientError?> _open(String firstFrame) async {
    if (_state.status == ConnectionStatus.connecting ||
        _state.status == ConnectionStatus.connected ||
        _resuming) {
      return const ClientError('BUSY', 'Đang kết nối…');
    }
    _emit(_state.copyWith(status: ConnectionStatus.connecting));
    final error = await _openSocket(firstFrame);
    if (error != null) {
      _emit(const ClientState());
    }
    return error;
  }

  /// Opens a socket, sends [firstFrame] and waits for `session` or `error`.
  Future<ClientError?> _openSocket(String firstFrame) async {
    final generation = ++_generation;
    final previous = _transport;
    _transport = null;
    unawaited(previous?.close());

    final SocketTransport transport;
    try {
      transport = await _connector(url).timeout(connectTimeout);
    } catch (_) {
      return const ClientError(
        ErrorCodes.connectionFailed,
        'Không kết nối được máy chủ. Kiểm tra địa chỉ máy chủ và mạng.',
      );
    }
    if (generation != _generation || _disposed) {
      unawaited(transport.close());
      return const ClientError(ErrorCodes.connectionClosed, 'Đã hủy');
    }
    _transport = transport;
    _firstStateOfConnection = true;
    final handshake = Completer<ClientError?>();
    transport.incoming.listen(
      (frame) => _onFrame(generation, frame, handshake),
      onDone: () => _onClosed(generation, handshake),
      onError: (Object _) => _onClosed(generation, handshake),
      cancelOnError: true,
    );
    transport.send(firstFrame);
    return handshake.future.timeout(
      responseTimeout,
      onTimeout: () {
        if (generation == _generation) {
          _transport = null;
          unawaited(transport.close());
        }
        return const ClientError(
          ErrorCodes.connectionFailed,
          'Máy chủ không phản hồi.',
        );
      },
    );
  }

  void _onFrame(
    int generation,
    String frame,
    Completer<ClientError?> handshake,
  ) {
    if (generation != _generation) return;
    final ServerMessage message;
    try {
      message = ServerMessage.parse(frame);
    } on FormatException {
      return; // ignore garbage; server frames are trusted to be v1
    }
    switch (message) {
      case SessionMessage(:final session):
        _cancelHostLossTimer();
        // Persist the rotated token before anything else can fail.
        unawaited(credentials.save(session));
        _emit(
          _state.copyWith(
            status: ConnectionStatus.connected,
            session: () => session,
            hostLossDeadline: () => null,
          ),
        );
        if (!handshake.isCompleted) handshake.complete(null);
      case RoomStateMessage(:final state):
        _applyRoom(state);
      case ErrorMessage(:final code, :final message):
        if (!handshake.isCompleted) {
          handshake.complete(ClientError(code, message));
        } else if (code == ErrorCodes.invalidReconnect ||
            code == ErrorCodes.roomNotFound) {
          unawaited(_dropSession(ClientError(code, message)));
        } else {
          _errors.add(ClientError(code, message));
        }
      case RoomClosedMessage(:final reason):
        unawaited(_roomClosed(reason));
      case UnknownMessage():
        break;
    }
  }

  /// The host ended the room. Bump the generation and drop the credentials
  /// *before* the socket's `onDone` runs, otherwise `_onClosed` would start a
  /// reconnect loop and the player would see "reconnecting" instead of
  /// "the room has ended".
  Future<void> _roomClosed(RoomClosedReason reason) async {
    _generation++;
    _resuming = false;
    _cancelHostLossTimer();
    _wake();
    final t = _transport;
    _transport = null;
    _lastSeenSpinId = 0;
    _emit(ClientState(closedReason: reason));
    await credentials.clear();
    await t?.close();
  }

  void _cancelHostLossTimer() {
    _hostLossTimer?.cancel();
    _hostLossTimer = null;
  }

  void _startHostLossTimer() {
    final timeout = hostLossTimeout;
    if (timeout == null || _hostLossTimer != null) return;
    _emit(_state.copyWith(hostLossDeadline: () => DateTime.now().add(timeout)));
    _hostLossTimer = Timer(timeout, () {
      _hostLossTimer = null;
      if (_disposed || _state.session == null) return;
      unawaited(_roomClosed(RoomClosedReason.hostLost));
    });
  }

  void _onClosed(int generation, Completer<ClientError?> handshake) {
    if (generation != _generation || _disposed) return;
    _transport = null;
    if (!handshake.isCompleted) {
      handshake.complete(
        const ClientError(ErrorCodes.connectionClosed, 'Kết nối bị đóng.'),
      );
    }
    if (_state.session != null && !_resuming) {
      _emit(_state.copyWith(status: ConnectionStatus.reconnecting));
      _startHostLossTimer();
      unawaited(_resumeLoop());
    }
  }

  Future<void> _resumeLoop() async {
    if (_resuming) return;
    _resuming = true;
    var attempt = 0;
    try {
      while (_resuming && !_disposed) {
        final session = _state.session;
        if (session == null) break;
        _kick = Completer<void>();
        await Future.any([
          Future<void>.delayed(backoff(attempt++)),
          _kick!.future,
        ]);
        if (!_resuming || _disposed || _state.session == null) break;
        final error = await _openSocket(Commands.reconnect(_state.session!));
        if (error == null) break; // connected: `session` frame updated state
        if (error.code == ErrorCodes.invalidReconnect ||
            error.code == ErrorCodes.roomNotFound) {
          await _dropSession(error);
          break;
        }
        // Network trouble: keep trying with backoff.
      }
    } finally {
      _resuming = false;
    }
  }

  Future<void> _dropSession(ClientError reason) async {
    _generation++;
    _resuming = false;
    _cancelHostLossTimer();
    final t = _transport;
    _transport = null;
    await credentials.clear();
    _lastSeenSpinId = 0;
    _emit(const ClientState());
    _errors.add(reason);
    await t?.close();
  }

  void _applyRoom(RoomState room) {
    final result = room.result;
    int? animate = _state.animateSpinId;
    if (result == null || result.spinId != animate || _firstStateOfConnection) {
      animate = null; // a fresh connection never replays an animation
    }
    if (result != null && result.spinId > _lastSeenSpinId) {
      // Unseen result: animate only if we watched it happen live.
      if (!_firstStateOfConnection) animate = result.spinId;
      _lastSeenSpinId = result.spinId;
    }
    _firstStateOfConnection = false;
    _emit(_state.copyWith(room: () => room, animateSpinId: () => animate));
  }

  void _emit(ClientState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }
}
