// Server-derived entitlement probe for the live-tunnel watchdog.
//
// The tunnel must not outlive the entitlement it was opened for: a key that
// expires past the server's grace window, or is revoked/disabled by the
// provider, has to stop the tunnel instead of tunnelling for free. /config only
// gates at connect time, so the client re-checks the single
// `GET /api/mobile/subscription` source while connected.
//
// This module NEVER computes a grace window or an entitlement decision itself
// (D-10): the server's connectable-key predicate already applies the 24h grace
// and returns `no_active_key` once it ends. `hasKey == null` means "could not
// determine" and every caller must fail OPEN (an offline probe never drops a
// working tunnel).
import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../features/subscription/providers.dart"
    show SubscriptionFailure, userSubscriptionProvider;

/// One entitlement observation for the live tunnel.
class EntitlementStatus {
  /// Creates a definite observation.
  const EntitlementStatus({required this.hasKey, this.expiresAt});

  /// Creates an indeterminate observation (transport/unknown failure).
  const EntitlementStatus.unknown()
      : hasKey = null,
        expiresAt = null;

  /// `null` = unknown → the caller must fail open and keep the tunnel.
  final bool? hasKey;

  /// Absolute instant the server reports for the key, used only to schedule
  /// the next check exactly at the deadline. Never used as an entitlement
  /// decision on its own.
  final DateTime? expiresAt;
}

/// Reads the current entitlement; never throws (returns `unknown` instead).
typedef EntitlementProbe = Future<EntitlementStatus> Function();

/// Timer seam so unit tests can fire the periodic/deadline check directly
/// instead of waiting five real minutes.
typedef EntitlementTimer = Timer Function(
  Duration duration,
  void Function() callback,
);

/// Default probe: the same `/api/mobile/subscription` provider the Shop reads,
/// invalidated so every check is a real server observation.
final Provider<EntitlementProbe> entitlementProbeProvider =
    Provider<EntitlementProbe>((ref) {
  return () async {
    try {
      ref.invalidate(userSubscriptionProvider);
      final status = await ref.read(userSubscriptionProvider.future);
      return EntitlementStatus(
        hasKey: status.ok,
        expiresAt: DateTime.tryParse(status.expiresAt ?? "")?.toLocal(),
      );
    } on SubscriptionFailure catch (failure) {
      // The route returns this code when the shared connectable-key predicate
      // finds nothing: expired past grace, revoked, disabled or trial-expired.
      if (failure.code == "no_active_key") {
        return const EntitlementStatus(hasKey: false);
      }
      // 401 / provider_error / network: not an entitlement answer → fail open.
      return const EntitlementStatus.unknown();
    } on Object {
      return const EntitlementStatus.unknown();
    }
  };
});

/// How often a live tunnel re-reads the server entitlement (revocation path).
final Provider<Duration> entitlementRecheckIntervalProvider =
    Provider<Duration>((ref) => const Duration(minutes: 5));

/// Default timer factory; overridden in unit tests.
final Provider<EntitlementTimer> entitlementTimerProvider =
    Provider<EntitlementTimer>(
  (ref) => (duration, callback) => Timer(duration, callback),
);
