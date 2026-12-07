// Connects a guest to the host: tries every address of the invite in parallel
// and keeps the first socket that opens.
//
// A refused connection is retried every [retryEvery] until [deadline]: on iOS
// the first attempt can fail right away while the "Local Network" permission
// dialog is still on screen, and the second attempt succeeds once the player
// taps Allow.
import 'dart:async';

import '../net/transport.dart';
import 'invite.dart';

typedef RawConnect = Future<SocketTransport> Function(Uri url);

class LanConnector {
  LanConnector(
    List<HostAddress> addresses, {
    this.deadline = const Duration(milliseconds: 4500),
    this.retryEvery = const Duration(seconds: 1),
    RawConnect? connect,
    DateTime Function()? now,
  }) : _addresses = List.of(addresses),
       _connect = connect ?? IoSocketTransport.connect,
       _now = now ?? DateTime.now;

  final Duration deadline;
  final Duration retryEvery;
  final RawConnect _connect;
  final DateTime Function() _now;
  final List<HostAddress> _addresses;

  /// The address that answered last, or the first one if none did yet.
  HostAddress get preferred => _addresses.first;

  /// Matches [Connector]: the host of `url` is ignored, [addresses] are used.
  Future<SocketTransport> call(Uri _) async {
    final result = Completer<SocketTransport>();
    var pending = _addresses.length;
    final stopAt = _now().add(deadline);
    var finished = false;

    Future<void> attempt(HostAddress address) async {
      while (!finished) {
        try {
          final remaining = stopAt.difference(_now());
          final transport = await _connect(address.wsUri)
              .timeout(remaining.isNegative ? Duration.zero : remaining);
          if (finished) {
            // Someone else won while we were connecting: do not leave a stray
            // socket open on the host.
            unawaited(transport.close());
            return;
          }
          finished = true;
          _addresses
            ..remove(address)
            ..insert(0, address);
          result.complete(transport);
          return;
        } catch (_) {
          if (_now().add(retryEvery).isAfter(stopAt)) break;
          await Future<void>.delayed(retryEvery);
        }
      }
      if (--pending == 0 && !result.isCompleted) {
        finished = true;
        result.completeError(
          const LanConnectException('no host address answered in time'),
        );
      }
    }

    for (final address in _addresses.toList()) {
      unawaited(attempt(address));
    }
    return result.future;
  }
}

class LanConnectException implements Exception {
  const LanConnectException(this.message);
  final String message;

  @override
  String toString() => 'LanConnectException($message)';
}
