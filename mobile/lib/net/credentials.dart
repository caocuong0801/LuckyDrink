import 'protocol.dart';

/// Persists the reconnect credentials between app launches.
abstract class CredentialsStore {
  Future<Session?> load();
  Future<void> save(Session session);
  Future<void> clear();
}

class MemoryCredentialsStore implements CredentialsStore {
  MemoryCredentialsStore([this.session]);
  Session? session;

  @override
  Future<Session?> load() async => session;

  @override
  Future<void> save(Session session) async => this.session = session;

  @override
  Future<void> clear() async => session = null;
}
