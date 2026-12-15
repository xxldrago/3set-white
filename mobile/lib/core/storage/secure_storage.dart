import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Singleton wrapper for [FlutterSecureStorage] with platform-specific configuration.
///
/// Uses hardware-backed encryption on both Android (Keystore) and iOS (Keychain).
///
/// One instance for the whole app is deliberate. Every [FlutterSecureStorage]
/// shares the same Android KeyStore alias unless [AndroidOptions.storageNamespace]
/// isolates it, so a second instance with a different cipher algorithm makes the
/// plugin "migrate" the alias (and fall back to wiping all data) on every
/// operation. Biometric gating is done at the app level by `BiometricGate`
/// (`local_auth`), never by a second secure-storage instance.
class SecureStorage {
  SecureStorage._();

  static final SecureStorage _instance = SecureStorage._();

  /// The singleton instance.
  static SecureStorage get instance => _instance;

  /// Single storage used for every secret: JWT pair, user id, pending order id.
  ///
  /// Keep the default RSA key wrapping: the AES-GCM key cipher in
  /// flutter_secure_storage is the *biometric* one (AndroidKeyStore key with
  /// user authentication), so using it for ordinary reads makes the plugin
  /// demand a biometric prompt and wipe data when none is enrolled.
  late final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      enforceBiometrics: false,
      preferencesKeyPrefix: '3set_vpn',
      storageNamespace: '3set_vpn',
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
      synchronizable: false,
    ),
    // macOS: the data protection keychain needs the restricted
    // keychain-access-groups entitlement (a provisioning profile). The app
    // does not share items between apps, so use the login keychain instead.
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
      synchronizable: false,
      usesDataProtectionKeychain: false,
    ),
  );

  /// The one storage instance. Writes and reads never require biometrics;
  /// the session is gated by `BiometricGate` on app resume instead.
  FlutterSecureStorage get storage => _storage;

  /// Clears all stored data.
  Future<void> clearAll() async {
    await _storage.deleteAll();
  }
}
