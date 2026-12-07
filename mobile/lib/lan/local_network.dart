// iOS Local Network permission helpers (channel `luckydrink/local_network`,
// implemented in `ios/Runner/LocalNetworkChannel.swift`). Apple has no API for
// the permission state (TN3179), so the app provokes the dialog early and, when
// a connection fails, asks the system *why*.
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'invite.dart';

enum ProbeResult { ok, denied, unreachable }

abstract class LocalNetwork {
  /// Makes iOS show the "Local Network" dialog now, before the first scan.
  Future<void> prompt(String lanIp);

  /// Why can we (not) reach [address]? Always `unreachable` off iOS.
  Future<ProbeResult> probe(HostAddress address);
}

class ChannelLocalNetwork implements LocalNetwork {
  const ChannelLocalNetwork();

  static const _channel = MethodChannel('luckydrink/local_network');

  @override
  Future<void> prompt(String lanIp) async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>('prompt', {'host': lanIp});
    } on PlatformException {
      // Best effort.
    } on MissingPluginException {
      // Best effort.
    }
  }

  @override
  Future<ProbeResult> probe(HostAddress address) async {
    if (!Platform.isIOS) return ProbeResult.unreachable;
    try {
      final r = await _channel.invokeMethod<String>('probe', {
        'host': address.ip,
        'port': address.port,
      });
      return switch (r) {
        'ok' => ProbeResult.ok,
        'denied' => ProbeResult.denied,
        _ => ProbeResult.unreachable,
      };
    } on PlatformException {
      return ProbeResult.unreachable;
    } on MissingPluginException {
      return ProbeResult.unreachable;
    }
  }
}
