// Stable per-installation identifier for address-keyed rate limits.
//
// The Telegram nonce endpoint limits one installation as well as one source
// address, so clients behind a single CGNAT address do not consume each
// other's budget. The value is random, never derived from the device, and is
// sent only to the backend as the `x-installation-id` header.
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/storage/token_store.dart';

/// Reads one persisted value; throws when storage is unavailable.
typedef InstallationIdRead = Future<String?> Function(String key);

/// Persists one value; throws when storage is unavailable.
typedef InstallationIdWrite = Future<void> Function(String key, String value);

/// Generates and persists one random installation id (32 lowercase hex chars).
///
/// The id survives logout on purpose: it is a bucket key, not a session.
class InstallationId {
  InstallationId({
    required InstallationIdRead read,
    required InstallationIdWrite write,
    this.storageTimeout = const Duration(seconds: 3),
  })  : _read = read,
        _write = write;

  /// Upper bound on one storage call.
  ///
  /// A blocked keychain (device locked, platform channel stuck) must never
  /// stall sign-in, so a call that takes longer is treated as unavailable.
  final Duration storageTimeout;

  /// Storage key; matches the backend's `^[A-Za-z0-9_-]{8,64}$` shape.
  static const String storageKey = 'installation_id';

  static final RegExp _valid = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  final InstallationIdRead _read;
  final InstallationIdWrite _write;
  String? _cached;

  /// Returns the id, generating and persisting it on first use.
  ///
  /// Returns `null` when the stored value cannot be read, including a read
  /// that outlives [storageTimeout]: the caller then sends no header and only
  /// the address backstop applies. A failed or timed-out write still returns
  /// the fresh id, so this process keeps a stable bucket.
  Future<String?> resolve() async {
    final cached = _cached;
    if (cached != null) return cached;

    String? stored;
    try {
      stored = await _read(storageKey).timeout(storageTimeout);
    } on Object {
      return null;
    }
    if (stored != null && _valid.hasMatch(stored)) {
      return _cached = stored;
    }

    final generated = _generate();
    _cached = generated;
    try {
      await _write(storageKey, generated).timeout(storageTimeout);
    } on Object {
      // Not a secret: an unwritten id only costs one fresh bucket next launch.
    }
    return generated;
  }

  /// 16 random bytes rendered as 32 lowercase hex characters.
  static String _generate() {
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}

/// Riverpod provider for the installation id store.
final installationIdProvider = Provider<InstallationId>((ref) {
  final storage = ref.read(secureStorageProvider).storage;
  return InstallationId(
    read: (key) => storage.read(key: key),
    write: (key, value) => storage.write(key: key, value: value),
  );
});
