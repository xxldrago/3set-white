import "dart:io";

import "package:flutter_riverpod/flutter_riverpod.dart";

/// Real captive-portal probe through the live tunnel (D-02/D-03).
///
/// Uses the same `dart:io` HTTP seam proven by `connected_stats.dart`, with
/// redirects DISABLED so the intercepting `302` is observed instead of being
/// followed to a portal `200` page. The HTTP (not HTTPS) generate_204 endpoint
/// is deliberate: a captive network can only redirect a plain-HTTP request.
///
/// Only a `302` whose `Location` begins with `http://` classifies as a portal.
/// `204`, `200`, secure (`https://`) redirects, timeouts and errors all fail
/// open with [CaptiveProbeResult.none]. The response body and the raw
/// `Location` value are never logged, stored or shown in any UI surface — the
/// only value leaving this module is the boolean-ish [CaptiveProbeResult].
const String captiveProbeUrl =
    "http://connectivitycheck.gstatic.com/generate_204";

/// Locked 2-second budget; the tunnel may be up but the portal slow (D-02).
const Duration captiveProbeTimeout = Duration(seconds: 2);

/// Minimal, secret-free HTTP response crossing the probe seam.
///
/// No response body is ever read: portal HTML is untrusted provider text and
/// must not reach memory, logs or UI. Only the status and the scheme of the
/// `Location` header are relevant to classification.
class CaptiveProbeResponse {
  /// Creates a response with a status code and an optional `Location` header.
  const CaptiveProbeResponse({required this.statusCode, this.location});

  /// HTTP status code of the first (unfollowed) response.
  final int statusCode;

  /// Raw `Location` header, used only for scheme classification in-memory.
  final String? location;
}

/// Injectable GET seam for the real generate_204 probe.
typedef CaptiveHttpGet = Future<CaptiveProbeResponse> Function(
  Uri uri, {
  required Duration timeout,
});

/// Production GET over `dart:io` `HttpClient`.
///
/// `followRedirects = false` is mandatory (Pitfall 5): following the redirect
/// hides the `302` behind a portal `200`. The body is intentionally not read.
Future<CaptiveProbeResponse> dartIoCaptiveGet(
  Uri uri, {
  required Duration timeout,
}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    // Dart 3.14: redirect control lives on HttpClientRequest, not HttpClient.
    request.followRedirects = false;
    final response = await request.close().timeout(timeout);
    return CaptiveProbeResponse(
      statusCode: response.statusCode,
      location: response.headers.value("location"),
    );
  } finally {
    client.close(force: true);
  }
}

/// Strict classifier: only `302` to an insecure (`http://`) Location is a portal.
///
/// Exact string equality on the scheme, no normalization of provider text and
/// no synthesized redirect. Every other outcome is a non-portal (fail open).
bool isCaptiveRedirect(CaptiveProbeResponse response) =>
    response.statusCode == 302 &&
    (response.location?.startsWith("http://") ?? false);

/// The only two outcomes of a probe; no portal page text can be carried.
enum CaptiveProbeResult {
  /// No portal observed (204/200/https redirect/timeout/error).
  none,
  /// An insecure captive redirect was observed through the tunnel.
  portal,
}

/// Performs one real probe and classifies it, failing closed on any error.
Future<CaptiveProbeResult> probeCaptivePortal({
  CaptiveHttpGet get = dartIoCaptiveGet,
  Duration timeout = captiveProbeTimeout,
}) async {
  try {
    final response = await get(Uri.parse(captiveProbeUrl), timeout: timeout);
    return isCaptiveRedirect(response)
        ? CaptiveProbeResult.portal
        : CaptiveProbeResult.none;
  } on Object {
    // Fail open and silent: no raw HTTP text in logs, state or UI.
    return CaptiveProbeResult.none;
  }
}

/// Injectable probe result; tests supply a deterministic classification with
/// no network and no timer waiting.
typedef CaptiveProbe = Future<CaptiveProbeResult> Function();

/// Seam for the real tunnel probe (overridden in unit tests).
final Provider<CaptiveProbe> captiveProbeProvider = Provider<CaptiveProbe>(
  (ref) => () => probeCaptivePortal(),
);
