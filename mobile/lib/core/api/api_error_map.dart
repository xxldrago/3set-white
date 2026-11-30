import "../vpn/error_mapping.dart" show ErrorCode;

/// Exact ARTEMIDA wire-code vocabulary, mirrored from `lib/artemida.ts`
/// (`ArtemidaCode`) and the BFF stable-code envelope (23.1).
///
/// Matching is exact string equality — no normalization, no case folding, no
/// provider `message`, request id or raw body is ever accepted or forwarded.
enum ApiWireCode {
  unauthorized("unauthorized"),
  paymentRequired("payment_required"),
  conflict("conflict"),
  rateLimited("rate_limited"),
  badGateway("bad_gateway"),
  unavailable("unavailable"),
  notFound("not_found"),
  unknown("unknown");

  const ApiWireCode(this.wire);

  final String wire;
}

/// Upper bound for a rendered retry interval; larger provider values clamp.
const int maxRetryAfterSec = 60;

/// Maps an exact wire string to its code; null/empty/unknown fail closed.
ApiWireCode apiWireCodeFrom(String? wire) {
  if (wire == null) return ApiWireCode.unknown;
  for (final code in ApiWireCode.values) {
    if (code.wire == wire) return code;
  }
  return ApiWireCode.unknown;
}

/// Pure result of one mapping: a stable FSM code plus a bounded retry interval.
class ApiErrorMapping {
  /// Creates a mapping with [retryAfterSec] in seconds (0 = no interval).
  const ApiErrorMapping(this.code, this.retryAfterSec);

  /// Existing stable code from `error_mapping.dart`; never provider text.
  final ErrorCode code;

  /// Bounded, non-negative retry seconds; 0 when absent or non-numeric.
  final int retryAfterSec;
}

/// Consumes ONLY a numeric retry value — never a header string or body text.
int _boundedRetry(Object? value) {
  if (value is! num || !value.isFinite) return 0;
  final seconds = value.toInt();
  if (seconds <= 0) return 0;
  return seconds > maxRetryAfterSec ? maxRetryAfterSec : seconds;
}

/// Single client-side mapper for the ARTEMIDA wire family (23.1).
///
/// Accepts only the body `error` string and an optional numeric retry value.
/// It never accepts a provider `message`, request id, config fragment or raw
/// HTTP body, is idempotent, and holds no mutable state. Every unmapped input
/// collapses to [ErrorCode.configInvalid] with no retry interval and no throw.
ApiErrorMapping mapApiError(String? wire, Object? retryAfterSec) {
  final code = switch (apiWireCodeFrom(wire)) {
    ApiWireCode.unauthorized => ErrorCode.authFailed,
    ApiWireCode.paymentRequired => ErrorCode.noActiveKey,
    ApiWireCode.conflict => ErrorCode.configInvalid,
    ApiWireCode.rateLimited => ErrorCode.unreachable,
    ApiWireCode.badGateway => ErrorCode.unreachable,
    ApiWireCode.unavailable => ErrorCode.unreachable,
    ApiWireCode.notFound => ErrorCode.configInvalid,
    ApiWireCode.unknown => ErrorCode.configInvalid,
  };
  return ApiErrorMapping(code, _boundedRetry(retryAfterSec));
}
