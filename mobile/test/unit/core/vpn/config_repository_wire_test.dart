// 23.1 / Pitfall 7 — Nyquist audit 2026-11-30.
//
// Genuinely uncovered integration edge: `mapApiError` is tested in isolation
// and `ConfigRepository.fetch` is tested for the BFF's own
// `no_active_key`/`server_not_found` body codes, but nothing asserts that a
// genuine HTTP 200 envelope carrying an ARTEMIDA wire code + numeric
// `retryAfterSec` reaches the FSM as a stable failure with bounded seconds.
// A regression that reordered status-before-body (false success) or dropped
// `retryAfterSec` on the throw would slip past every existing test.
//
// No network, no provider text in copy, no config inspection.
import "dart:typed_data";

import "package:dio/dio.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/vpn/config_repository.dart";

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._body);

  final String _body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        _body,
        200, // the config route answers 200 even on provider failure
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        },
      );

  @override
  void close({bool force = false}) {}
}

ConfigRepository _repo(String body) => ConfigRepository(
      Dio(BaseOptions(baseUrl: "http://localhost"))
        ..httpClientAdapter = _StubAdapter(body),
    );

void main() {
  test("200 rate_limited envelope fails closed with bounded retry seconds",
      () async {
    // The provider `message` is a leaky fragment that must never cross.
    const body =
        '{"ok":false,"error":"rate_limited","retryAfterSec":9,'
        '"message":"insufficient balance SUPERSECRET-CONFIG-FRAGMENT",'
        '"requestId":"req-abc-123"}';

    try {
      await _repo(body).fetch("srv-1");
      fail("a 200 {ok:false,error} envelope must not become a false success");
    } on ConfigRepositoryException catch (error) {
      expect(error.code, "unreachable");
      expect(error.retryAfterSec, 9);
      expect(error.toString(), "ConfigRepositoryException: unreachable");
      for (final fragment in const <String>[
        "SUPERSECRET",
        "insufficient balance",
        "req-abc-123",
        "rate_limited",
      ]) {
        expect(error.toString().contains(fragment), isFalse,
            reason: "provider text leaked: $fragment");
      }
    }
  });

  test("200 wire-code failure ignores a string retry value (no parse/echo)",
      () async {
    const body =
        '{"ok":false,"error":"unavailable",'
        '"retryAfterSec":"Retry-After: 9"}';

    try {
      await _repo(body).fetch("srv-1");
      fail("expected a stable failure");
    } on ConfigRepositoryException catch (error) {
      expect(error.code, "unreachable");
      expect(error.retryAfterSec, 0);
    }
  });

  test("200 wire-code failure clamps an oversized retry value to 60", () async {
    const body =
        '{"ok":false,"error":"bad_gateway","retryAfterSec":999}';

    try {
      await _repo(body).fetch("srv-1");
      fail("expected a stable failure");
    } on ConfigRepositoryException catch (error) {
      expect(error.code, "unreachable");
      expect(error.retryAfterSec, 60);
    }
  });
}
