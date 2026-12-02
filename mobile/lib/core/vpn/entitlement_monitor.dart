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

import "package:dio/dio.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../features/subscription/models/subscription.dart";
import "../api/endpoints.dart";
import "../auth/auth_notifier.dart" show dioClientProvider;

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
/// instead of waiting a real interval.
typedef EntitlementTimer = Timer Function(
  Duration duration,
  void Function() callback,
);

/// Default probe: reads `GET /api/mobile/subscription` through the shared Dio
/// client DIRECTLY.
///
/// It deliberately does not go through `userSubscriptionProvider`: that provider
/// backs the Shop screen, and invalidating it would reload the whole screen
/// every re-check (every 30 minutes). The watchdog must be invisible to the UI,
/// so it keeps its own request and never touches UI provider state.
final Provider<EntitlementProbe> entitlementProbeProvider =
    Provider<EntitlementProbe>((ref) {
  return () async {
    final Response<dynamic> response;
    try {
      response = await ref
          .read(dioClientProvider)
          .dio
          .get<dynamic>(Endpoints.subscription);
    } on DioException catch (error) {
      // A domain refusal may arrive with a non-200 status; read the envelope.
      return _entitlementFromBody(error.response?.data);
    } on Object {
      return const EntitlementStatus.unknown();
    }
    return _entitlementFromBody(response.data);
  };
});

/// Maps a `/api/mobile/subscription` body to an entitlement observation.
///
/// `no_active_key` is a definite loss (the server's connectable-key predicate
/// already applied the grace window); any other error or shape is `unknown`, so
/// the caller fails open. No provider text or raw body is ever logged.
EntitlementStatus _entitlementFromBody(dynamic data) {
  if (data is! Map) return const EntitlementStatus.unknown();
  final body = Map<String, dynamic>.from(data);
  if (body["ok"] != true) {
    return body["error"] == "no_active_key"
        ? const EntitlementStatus(hasKey: false)
        : const EntitlementStatus.unknown();
  }
  try {
    final status = SubscriptionStatus.fromJson(body);
    return EntitlementStatus(
      hasKey: status.ok,
      expiresAt: DateTime.tryParse(status.expiresAt ?? "")?.toLocal(),
    );
  } on Object {
    return const EntitlementStatus.unknown();
  }
}

/// How often a live tunnel re-reads the server entitlement (revocation path).
///
/// Each tick costs one ARTEMIDA subscription lookup plus three database reads
/// per connected client, so the revocation latency trade-off is 30 minutes:
/// `/subscription` is also read once on connect and again exactly at the
/// server-reported expiry instant. A revoked key therefore keeps tunnelling
/// for at most half an hour.
final Provider<Duration> entitlementRecheckIntervalProvider =
    Provider<Duration>((ref) => const Duration(minutes: 30));

/// Default timer factory; overridden in unit tests.
final Provider<EntitlementTimer> entitlementTimerProvider =
    Provider<EntitlementTimer>(
  (ref) => (duration, callback) => Timer(duration, callback),
);
