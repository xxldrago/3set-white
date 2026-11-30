import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/api/api_error_map.dart";
import "package:mobile/core/vpn/config_repository.dart";
import "package:mobile/core/vpn/error_mapping.dart";

void main() {
  test("all six ARTEMIDA wire codes map to stable codes with frozen RU copy",
      () {
    const cases = <String, String>{
      "unauthorized": "Нет активного ключа",
      "payment_required": "Нет активного ключа",
      "conflict": "Не удалось подготовить подключение",
      "rate_limited": "Сервер недоступен",
      "bad_gateway": "Сервер недоступен",
      "unavailable": "Сервер недоступен",
    };
    for (final entry in cases.entries) {
      final mapped = mapApiError(entry.key, null);
      expect(
        errorToastFor(mapped.code).message,
        entry.value,
        reason: entry.key,
      );
      expect(mapped.retryAfterSec, 0, reason: entry.key);
    }
    // not_found / unknown fall back to the existing stable default.
    expect(mapApiError("not_found", null).code, ErrorCode.configInvalid);
    expect(mapApiError("unknown", null).code, ErrorCode.configInvalid);
  });

  test("stable codes are the existing allowlisted vocabulary only", () {
    expect(mapApiError("unauthorized", null).code, ErrorCode.authFailed);
    expect(mapApiError("payment_required", null).code, ErrorCode.noActiveKey);
    expect(
      mapApiError("conflict", null).code,
      ErrorCode.configInvalid,
    );
    for (final wire in <String>["rate_limited", "bad_gateway", "unavailable"]) {
      expect(mapApiError(wire, null).code, ErrorCode.unreachable,
          reason: wire);
    }
  });

  test("retryAfterSec is consumed as a number and rendered bounded", () {
    final mapped = mapApiError("rate_limited", 9);
    expect(mapped.code, ErrorCode.unreachable);
    expect(mapped.retryAfterSec, 9);
    expect(retryAfterToast(mapped.retryAfterSec).message,
        "Повторить через 9 с");
    expect(retryAfterToast(mapped.retryAfterSec).retry, isTrue);

    // Never parse a header string or provider text into the interval.
    expect(mapApiError("rate_limited", "9").retryAfterSec, 0);
    expect(mapApiError("rate_limited", "Retry-After: 9").retryAfterSec, 0);
    expect(mapApiError("rate_limited", null).retryAfterSec, 0);
    expect(mapApiError("rate_limited", -4).retryAfterSec, 0);
    expect(mapApiError("rate_limited", 0).retryAfterSec, 0);
    // Bounded to the locked maximum; never an unbounded provider value.
    expect(mapApiError("unavailable", 999).retryAfterSec, maxRetryAfterSec);
    expect(retryAfterToast(999).message, "Повторить через 60 с");
  });

  test("empty, null, absent and unknown codes fail closed without throwing",
      () {
    for (final wire in <String?>[null, "", "  ", "SIGABRT", "artemida:401"]) {
      final mapped = mapApiError(wire, null);
      expect(mapped.code, ErrorCode.configInvalid, reason: "$wire");
      expect(mapped.retryAfterSec, 0, reason: "$wire");
      expect(errorToastFor(mapped.code).message,
          "Не удалось подготовить подключение");
    }
    expect(apiWireCodeFrom(null), ApiWireCode.unknown);
    expect(apiWireCodeFrom("unauthorized"), ApiWireCode.unauthorized);
  });

  test("exact wire equality — no normalization of provider text", () {
    expect(apiWireCodeFrom("UNAUTHORIZED"), ApiWireCode.unknown);
    expect(apiWireCodeFrom(" unauthorized"), ApiWireCode.unknown);
    expect(apiWireCodeFrom("unauthorized "), ApiWireCode.unknown);
    expect(apiWireCodeFrom("unauthorized: 401"), ApiWireCode.unknown);
  });

  test("pure and idempotent — independent of call order, no shared state", () {
    final first = mapApiError("bad_gateway", 3);
    final second = mapApiError("unauthorized", 7);
    final again = mapApiError("bad_gateway", 3);
    expect(first.code, again.code);
    expect(first.retryAfterSec, again.retryAfterSec);
    expect(first.code, ErrorCode.unreachable);
    expect(second.code, ErrorCode.authFailed);
    expect(second.retryAfterSec, 7);
  });

  test("no subscription link, token, config, descriptor or provider text leaks",
      () {
    const leakyFragments = <String>[
      "vless://",
      "Bearer eyJhbGciOi",
      "SUPERSECRET-CONFIG-FRAGMENT",
      "fd=42",
      "requestId=abc-123",
      "insufficient balance for key",
    ];
    final rendered = StringBuffer();
    for (final fragment in leakyFragments) {
      // A leaky string in the wire slot must fail closed, not be echoed.
      final mapped = mapApiError(fragment, fragment);
      expect(mapped.code, ErrorCode.configInvalid);
      expect(mapped.retryAfterSec, 0);
      rendered.writeln(errorToastFor(mapped.code).message);
      rendered.writeln(retryAfterToast(mapped.retryAfterSec).message);
      rendered.writeln(mapped.code.wire);
    }
    final text = rendered.toString();
    for (final fragment in leakyFragments) {
      expect(text.contains(fragment), isFalse, reason: fragment);
    }
  });

  test("ConfigRepositoryException carries only stable code + bounded seconds",
      () {
    const exception = ConfigRepositoryException("no_active_key");
    expect(exception.code, "no_active_key");
    expect(exception.retryAfterSec, 0);
    expect(exception.toString(), "ConfigRepositoryException: no_active_key");
    final withRetry = ConfigRepositoryException("unreachable", retryAfterSec: 9);
    expect(withRetry.retryAfterSec, 9);
  });
}
