// 23.9 / T-23-12 / T-23-13 / T-23-SC: narrow, fakeable crash-reporting seam.
//
// This file owns the single event-dispatch boundary and nothing else. An event
// is a name plus a small map of stable codes/durations: no link, token, amount,
// entitlement, config, fd, subscription detail or payment effect ever crosses
// this boundary (T-23-12). There is NO remote SDK, DSN or Firebase project
// here: no remote crash provider is present and no fabricated event is emitted.
// Any future SDK install requires its own blocking-human package-legitimacy
// gate.
import "package:flutter_riverpod/flutter_riverpod.dart";

/// The complete, closed event vocabulary. Exactly two names exist; both are
/// emitted only from real guarded transitions (tunnel-up and provisioned).
const String connectSuccessEvent = "connect_success";
/// The payment event, emitted only from a provisioned purchase outcome.
const String paymentCompleteEvent = "payment_complete";

/// All and only the names this seam may ever dispatch (T-23-13).
const Set<String> crashEventNames = <String>{
  connectSuccessEvent,
  paymentCompleteEvent,
};

/// Narrow seam over crash reporting so unit tests never touch an SDK or the
/// network. Only stable codes/durations are allowed in the fields map; no
/// config, subscription link, token, fd, amount or raw error text is attached.
abstract class CrashReporter {
  /// Creates a reporter.
  const CrashReporter();

  /// Dispatches one whitelisted [name] with privacy-safe [fields].
  Future<void> event(
    String name, {
    Map<String, Object?> fields = const <String, Object?>{},
  });
}

/// No-op provider. It is deliberately silent: until a DSN and a human-approved
/// SDK exist, nothing leaves the device and no delivery is claimed.
class NoOpCrashReporter implements CrashReporter {
  /// Creates the no-op reporter.
  const NoOpCrashReporter();

  @override
  // Intentionally empty — no SDK, no DSN, no network, no field logging.
  Future<void> event(
    String name, {
    Map<String, Object?> fields = const <String, Object?>{},
  }) =>
      Future<void>.value();
}

/// The one reporter instance, behind a fakeable seam. Override in tests with a
/// recorder to assert the two-event vocabulary and field privacy.
final Provider<CrashReporter> crashReporterProvider =
    Provider<CrashReporter>((ref) => const NoOpCrashReporter());
