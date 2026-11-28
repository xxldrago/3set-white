# Phase 23: Hardening & Release - Pattern Map

**Mapped:** 2026-11-29
**Files analyzed:** 27 (source, config, tests, templates; external-blocker items listed separately)
**Analogs found:** 21 / 27 (6 have no in-repo analog — CI/store/GPL templates)
**Tracked-source gate:** every analog path below was verified with `git ls-files --error-unmatch` on 2026-11-29 and is git-TRACKED. No `.gsd/capabilities/*` mirror, generated file, or lockfile is named as an analog.

## Hard Constraints (non-negotiable — apply to every plan action)

These are locked by CONTEXT.md D-01–D-04, AGENTS.md, and RESEARCH.md §Anti-Patterns / §Common Pitfalls. Planner MUST carry them into every relevant action/verification.

1. **No simulation, ever.** Real `generate_204` probe through the live tunnel; real backend-built config; real metrics. No synthetic `302`, no fake DNS-leak call, no `dnsleaktest.com` in CI, no `"load"`/demo flag, no fabricated screenshots or store submissions. (CONTEXT §Established Patterns; D-02/D-04; RESEARCH Pitfalls 1–10.)
2. **No secret/token/link/config leak.** Never log or render `ArtemidaError.message`, raw `DioException`, raw HTTP body, share link, config fragment, token, fd, or provider text. Only stable wire codes + fixed RU copy. Structured logs are exactly `{code, state, durationMs}` or `{from, to, reason}`. (error_mapping.dart:94-107; connection_notifier.dart:26-37; config_repository.dart:7-21.)
3. **Kill switch stays always-on.** Never add a toggle, never weaken `strict_route`/`auto_route`, never change `::/0` coverage. The captive-portal path uses the existing `disconnect()` → `idle` and the existing kill-switch notice; it does not create a bypass. (CONTEXT D-03; connection_notifier.dart:119-132; mobile-config.ts:44-56.)
4. **No native VPN code change without explicit need.** Captive detection is Dart-only. The only native edits permitted are (a) the iOS fallback DNS mirror in `PacketTunnelProvider.swift` (otherwise IPv6 DNS survives when options absent) and (b) the additive Android battery-permission channel. Do **not** add iOS `UIBackgroundModes` — the NE packet tunnel is a separate background process already (RESEARCH Pitfall 9). (CONTEXT §Integration Points; RESEARCH Pattern 2.)
5. **Backend is the sole config source.** DNS/server selection stays in `lib/mobile-config.ts`; the client never assembles config. Use Cloudflare secondary `1.0.0.1` from CONTEXT D-01 — NOT `1.0.1.1` from the orchestrator brief (RESEARCH A1). Required shape: UDP servers with `server`/`server_port` (never `address`), `detour: chosenTag`, `strategy: "ipv4_only"`, `dns_address: ["172.18.0.2"]` only, and `{action:"hijack-dns"}` first in `route.rules`. `libbox.CheckConfig` is schema-only and accepted IPv6/no-hijack — the "no IPv6 DNS" assertion must be a unit test. (RESEARCH Pattern 1, Pitfalls 1–3.)
6. **External blockers are source-only/deferred, never marked done.** Store submissions, TestFlight, five testers, Sentry DSN/package, GPL legal sign-off, privacy URL publication, iOS entitlement approval, and `git push` must be recorded BLOCKED with a human-evidence requirement. Workflow/Fastfile/metadata/GPL artifacts are templates with secret **names only**, never values. (CONTEXT §Specifics; RESEARCH Pitfall 10; VALIDATION §Manual-Only.)
7. **Any new pub/Ruby gem package requires `checkpoint:human-verify` before install.** No `flutter pub add`, `gem install`, or `npm install` in this phase. `sentry_flutter` and `fastlane` stay uninstalled; the crash seam is a no-op provider. (CONTEXT §Established Patterns; RESEARCH §Package Legitimacy Audit.)

## File Classification

| New/Modified File | Role | Data Flow | Closest Analog (git-tracked) | Match Quality |
|-------------------|------|-----------|------------------------------|---------------|
| `lib/mobile-config.ts` | utility (pure config builder) | transform | `lib/mobile-config.ts` (self, modify in place) | exact |
| `tests/unit/mobile-config-route.test.ts` | test | request-response / transform | `tests/unit/mobile-config-route.test.ts` (self) | exact |
| `mobile/native/libbox_shim/main_test.go` | test (schema validation) | transform | `mobile/native/libbox_shim/main_test.go` (self) | exact |
| `mobile/ios/PacketTunnel/PacketTunnelProvider.swift` | provider (native NE config) | transform | `mobile/ios/PacketTunnel/PacketTunnelProvider.swift` (self) | exact |
| `mobile/lib/core/vpn/captive_portal_probe.dart` (NEW) | service | request-response | `mobile/lib/core/vpn/connected_stats.dart` | role-match |
| `mobile/lib/core/vpn/connection_notifier.dart` | controller (notifier/FSM) | event-driven | `mobile/lib/core/vpn/connection_notifier.dart` (self) + `mobile/test/unit/core/vpn/reconnect_test.dart` | exact |
| `mobile/lib/core/vpn/error_mapping.dart` | utility (code→copy) | transform | `mobile/lib/core/vpn/error_mapping.dart` (self) | exact |
| `mobile/lib/core/vpn/config_repository.dart` | service (repository) | request-response | `mobile/lib/core/vpn/config_repository.dart` (self) | exact |
| `mobile/lib/core/api/api_error_map.dart` (NEW) | utility (stable-code map) | transform | `mobile/lib/core/vpn/error_mapping.dart` + `lib/artemida.ts` | role-match |
| `mobile/lib/core/crash/crash_reporter.dart` (NEW) | provider (seam) | event-driven | `mobile/lib/core/notifications/local_notifications.dart` + `connection_notifier.dart:26-37` | role-match |
| `mobile/android/app/src/main/AndroidManifest.xml` | config (manifest) | request-response | `mobile/android/app/src/main/AndroidManifest.xml` (self) | exact |
| `mobile/android/.../MainActivity.kt`, `VpnService.kt` (additive channel) | middleware (native method channel) | request-response | `mobile/android/.../VpnService.kt` (`VpnMethodChannel`) | exact |
| `mobile/lib/core/settings/battery_optimization.dart` (NEW) | service/provider | request-response + event-driven | `mobile/lib/core/settings/auto_connect_listener.dart` | role-match |
| `mobile/lib/features/auth/screens/register_screen.dart` | component (screen) | request-response | `mobile/lib/features/auth/screens/telegram_wait_screen.dart` (launchUrl) | role-match |
| `mobile/LICENSES/GPL-3.0-NOTICE` (NEW) | config (legal source artifact) | batch | — (no analog) | none |
| `.github/workflows/android.yml` (NEW) | config (CI) | batch | — (no `.github/` in repo) | none |
| `.github/workflows/ios.yml` (NEW) | config (CI) | batch | — (no `.github/` in repo) | none |
| `mobile/android/fastlane/Fastfile` (NEW) | config (CI template) | batch | — (no fastlane dir) | none |
| `mobile/ios/fastlane/Fastfile` (NEW) | config (CI template) | batch | — (no fastlane dir) | none |
| `mobile/fastlane/metadata/...` (NEW) | config (store metadata template) | batch | — (no analog) | none |
| `mobile/pubspec.yaml` | config (version) | batch | `mobile/pubspec.yaml` (self) | exact |
| `package.json` | config (version) | batch | `package.json` (self) | exact |
| `mobile/test/unit/core/api/api_error_map_test.dart` (NEW) | test | transform | `mobile/test/unit/core/vpn/error_mapping_test.dart` | role-match |
| `mobile/test/unit/core/vpn/captive_portal_test.dart` (NEW) | test (FSM) | event-driven | `mobile/test/unit/core/vpn/reconnect_test.dart` | role-match |
| `mobile/test/unit/core/settings/battery_optimization_test.dart` (NEW) | test | request-response | `mobile/test/unit/core/settings/auto_connect_test.dart` | role-match |
| `mobile/test/unit/features/auth/privacy_link_test.dart` (NEW) | test (widget) | request-response | `mobile/test/widget/features/auth/register_screen_test.dart` | role-match |
| `mobile/test/unit/core/crash/crash_reporter_test.dart` (NEW) | test | event-driven | `mobile/test/unit/core/notifications/expiry_notification_listener_test.dart` | role-match |

## Pattern Assignments

### `lib/mobile-config.ts` (utility, transform) — MODIFY
**Analog:** the file itself (pure, no env/network/DB/logging). Preserve its header contract:
```ts
// lib/mobile-config.ts:1-10
// pure Server → complete sing-box v1.14.4 TUN config ... No env, no next/headers,
// no DB, no network, no logging. Never throws ... Secrets in the outbound are the
// payload the authenticated client needs — they are not rendered in metadata.
```
Current DNS vector to replace (`lib/mobile-config.ts:43-56,90-99`):
```ts
address: ["172.18.0.1/30", "fdfe:dcba:9876::1/126"],   // KEEP (kill switch ::/0)
dns_mode: "hijack",
dns_address: ["172.18.0.2", "fdfe:dcba:9876::2"],      // REMOVE IPv6 entry
dns: { servers: [{ type: "local", tag: "local" }], final: "local" },
route: chosenTag ? { rules: [{ outbound: chosenTag }], final: chosenTag } : { final: "direct" },
```
Target shape (RESEARCH Pattern 1, verified against real `libbox.CheckConfig` 1.14.4):
```ts
dns: {
  servers: [
    { type: "udp", tag: "cf-v4-1", server: "1.1.1.1", server_port: 53, detour: chosenTag },
    { type: "udp", tag: "cf-v4-2", server: "1.0.0.1", server_port: 53, detour: chosenTag },
  ],
  strategy: "ipv4_only",
  final: "cf-v4-1",
},
route: chosenTag
  ? { rules: [{ action: "hijack-dns" }, { outbound: chosenTag }], final: chosenTag }
  : { final: "direct" },
```
`dns_address: ["172.18.0.2"]` only. Update the `MobileConfig` interface's `dns`/`route` field types at `mobile-config.ts:23-41` to fit. Remember `detour` is mandatory (new UDP servers dial DIRECT otherwise) and `hijack-dns` must be the FIRST rule.

---

### `tests/unit/mobile-config-route.test.ts` (test) — MODIFY
**Analog:** itself; existing assertions at lines 210-228:
```ts
expect(config.dns).toEqual({ servers: [{ type: 'local', tag: 'local' }], final: 'local' });
expect(config.inbounds[0]).toMatchObject({
  address: ['172.18.0.1/30', 'fdfe:dcba:9876::1/126'],
  dns_address: ['172.18.0.2', 'fdfe:dcba:9876::2'], ...
});
expect(config.route).toEqual({ rules: [{ outbound: tagOf(VLESS) }], final: tagOf(VLESS) });
```
Add explicit assertions: `dns.servers` exactly the two UDP CF servers, `dns.strategy === "ipv4_only"`, `dns_address` has no `:`/`fdfe`, `route.rules[0].action === "hijack-dns"`. Keep the no-leak assertions at lines 234-238 (`not.toContain('vless://')`, `SUPERSECRET`, `"load"`, `"links"`). Do NOT replace these unit assertions with a `CheckConfig`-only check — it is schema-only (RESEARCH Pattern 1).

---

### `mobile/native/libbox_shim/main_test.go` (test, transform) — MODIFY
**Analog:** itself; `fullTUNConfig` at lines 15-53 builds the verified vector:
```go
"dns": map[string]any{
  "servers": []any{map[string]any{"type": "local", "tag": "local"}},
  "final":   "local",
},
"inbounds": []any{ map[string]any{
  "address": []string{"172.18.0.1/30", "fdfe:dcba:9876::1/126"},
  "dns_mode": "hijack",
  "dns_address": []string{"172.18.0.2", "fdfe:dcba:9876::2"}, ...
}},
"route": map[string]any{
  "rules": []any{map[string]any{"outbound": "srv-smoke"}},
  "final": "srv-smoke",
},
```
Update the DNS vector + route rule to the IPv4-only shape. Keep the file's discipline: **never call `libbox_start_with_tun`** (non-TUN fd aborts with SIGABRT); validation stays `libbox.CheckConfig` (lines 11-14). Keep `go test ./...` as the verification.

---

### `mobile/ios/PacketTunnel/PacketTunnelProvider.swift` (provider, transform) — MODIFY
**Analog:** itself; fallback DNS at lines 28-38:
```swift
static let fallback = TunnelValues(
  mtu: 1500,
  dnsServers: ["172.18.0.2", "fdfe:dcba:9876::2"],
  address: "172.18.0.1", ... addressV6: "fdfe:dcba:9876::1", prefixV6: 126,
  includedRoutesV6: [(destination: "::", prefix: 0)]
)
```
Change `dnsServers` to `["172.18.0.2"]` only. **Keep** `addressV6`/`includedRoutesV6` — the always-on kill switch must still route `::/0`. Preserve the compile-only header (lines 1-5: not built/signed until Apple approves entitlement; no config/token/raw NSError committed). Do not add `UIBackgroundModes`.

---

### `mobile/lib/core/vpn/captive_portal_probe.dart` (NEW service, request-response)
**Analog:** `mobile/lib/core/vpn/connected_stats.dart` (real tunnel HTTP + injectable seam). Verbatim seam to extend (lines 34-60):
```dart
typedef TunnelHttpGet = Future<TunnelHttpResponse> Function(
  Uri uri, { required Duration timeout });

Future<TunnelHttpResponse> dartIoGet(Uri uri, {required Duration timeout}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    final response = await request.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    return TunnelHttpResponse(statusCode: response.statusCode, body: body);
  } finally {
    client.close(force: true);
  }
}
```
Production client must set `client.followRedirects = false` and read `response.headers.value("location")` (RESEARCH Pitfall 5). Use the **HTTP** generate_204 URL for captives: `const captiveProbeUrl = "http://connectivitycheck.gstatic.com/generate_204"; const captiveProbeTimeout = Duration(seconds: 2);` — contrast the existing HTTPS ping URL at `mobile/lib/core/ping/libbox_ping_service.dart:9`: `const String generate204Url = "https://www.gstatic.com/generate_204";`. Classify as portal only when status `302` **and** `Location` starts with `"http://"`; everything else (204/200/timeouts/HTTPS redirect) fails open with no portal — never a fake 302. Follow the provider-seam pattern at `connected_stats.dart:162-174` (`Provider<TunnelIpFetcher>`) so tests inject a deterministic client. Never log the body, Location value, or portal HTML.

---

### `mobile/lib/core/vpn/connection_notifier.dart` (controller, event-driven) — MODIFY
**Analog:** itself. Add a guarded captive branch after the genuine tunnel-up transition.
Generation + debounce fields (lines 70-99):
```dart
int _generation = 0;
PoolTab? _lastTab;
String? _lastServerId;
Timer? _reconnectDebounce;
// build(): _generation = 0; ref.onDispose(() { _eventsSubscription?.cancel(); _reconnectDebounce?.cancel(); });
```
Tunnel-up transition (lines 313-322) — the probe must be launched only from this guarded generation:
```dart
if (generation != _generation) return;
_transition(ConnPhase.connected, reason: completionReason,
  serverId: serverId, connectedAt: DateTime.now());
ref.read(restartBackoffProvider).reset();
```
D-15 debounce to cancel (lines 467-480):
```dart
if (state.phase != ConnPhase.connected) return;
_reconnectDebounce?.cancel();
_reconnectDebounce = Timer(ConnectivityConfig.debounceDuration, () {
  _reconnectDebounce = null;
  unawaited(reconnect());
});
```
Real disconnect + kill-switch toast (lines 119-132):
```dart
Future<void> disconnect() async {
  if (state.phase != ConnPhase.connected) return;
  ref.read(restartBackoffProvider).cancel();
  final generation = ++_generation;
  _transition(ConnPhase.disconnecting, reason: "disconnect_requested");
  if (!await _awaitStop(generation)) return;
  if (generation != _generation) return;
  _transition(ConnPhase.idle, reason: "disconnected");
  ref.read(connectionToastProvider)(errorToastFor(ErrorCode.killSwitchNotice));
}
```
Retry-with-real-callback seam (lines 534-560) — reuse verbatim:
```dart
void _emitError(String code) {
  final errorCode = errorCodeFrom(_safeBridgeCode(code));
  ref.read(connectionErrorLogProvider)(connectionErrorFields(errorCode, state.phase.name));
  final toast = errorToastFor(errorCode);
  ref.read(connectionToastProvider)(
    toast.retry ? ErrorToast(toast.message, retry: true,
        action: () => unawaited(retryLastAction())) : toast);
}
Future<void> retryLastAction() async {
  final tab = _lastTab; if (tab == null) return;
  final serverId = _lastServerId;
  await connect(tab, auto: serverId == null, manualServerId: serverId);
}
```
Proposed captive branch (RESEARCH Pattern 2): `_probeCaptivePortal(generation)` → guard `generation != _generation || state.phase != ConnPhase.connected`; if `result.isNonHttpsRedirect`: `_reconnectDebounce?.cancel()` → `await disconnect()` → `connectionToastProvider(ErrorToast("Авторизуйтесь в Wi-Fi", retry: true, action: () => unawaited(retryLastAction())))`. **No auto-reconnect** (D-03; races the 500 ms D-15 debounce). `_transition` at lines 562-592 is the only state writer — keep `{from,to,reason}` logging and explicit safe-field construction.

---

### `mobile/lib/core/vpn/error_mapping.dart` (utility, transform) — MODIFY
**Analog:** itself. Verbatim enum (lines 12-39) and toast seam (lines 47-92):
```dart
enum ErrorCode {
  permissionDenied("permission_denied"), revoked("revoked"),
  authFailed("auth_failed"), noActiveKey("no_active_key"),
  unreachable("unreachable"), configInvalid("config_invalid"),
  coreStopped("core_stopped"), cancelled("cancelled"),
  networkChanged("network_changed"), killSwitchNotice("kill_switch_notice");
  const ErrorCode(this.wire);
  final String wire;
}
ErrorCode errorCodeFrom(String code) => ErrorCode.values.firstWhere(
  (c) => c.wire == code, orElse: () => ErrorCode.configInvalid);
```
```dart
// lines 117-134 — the ONLY SnackBarAction producer; label is locked «Повторить»
action: toast.retry ? SnackBarAction(label: "Повторить", onPressed: () {
  messenger.hideCurrentSnackBar(); toast.action?.call();
}) : null,
```
Add `captivePortal("captive_portal")` with fixed copy `"Авторизуйтесь в Wi-Fi"` and `retry: true`. Add mapped entries for the six ARTEMIDA stable codes (map to existing `authFailed`/`noActiveKey`/`unreachable`/`configInvalid`; rate-limit copy stays discretionary per RESEARCH A4 — use `checkpoint:human-verify` if exact RU wording is not supplied). Keep `connectionErrorFields` (lines 94-107) limited to `{code, state, durationMs}`.

---

### `mobile/lib/core/vpn/config_repository.dart` (service, request-response) — MODIFY
**Analog:** itself. Verbatim mapping (lines 35-72):
```dart
final error = data["error"];
if (error == "no_active_key") throw const ConfigRepositoryException("no_active_key");
if (error == "server_not_found") throw const ConfigRepositoryException("config_invalid");
...
} on DioException catch (error) {
  final status = error.response?.statusCode;
  if (status == 401) throw const ConfigRepositoryException("auth_failed");
  if (status == 403) throw const ConfigRepositoryException("no_active_key");
  throw const ConfigRepositoryException("unreachable");
}
```
Parse the **body `error` before HTTP status** (RESEARCH Pitfall 7: `/config` answers 200 with `{ok:false,error:"rate_limited",retryAfterSec:9}`). Consume body `retryAfterSec` (number only — client never parses/echoes provider text); delegate mapping to the new `api_error_map.dart`. Preserve the opaque-config rule: no inspection/logging of nested secrets (lines 43-49) and never rethrow raw exception text (lines 65-71). Server-side source of truth: `app/api/mobile/config/route.ts:37-41,71-88` (body fields + `Retry-After` header) and `lib/artemida.ts:91-125` (`mapStatus` + `parseRetryAfter`).

---

### `mobile/lib/core/api/api_error_map.dart` (NEW utility, transform)
**Analog:** `mobile/lib/core/vpn/error_mapping.dart` (single copy producer, fail-closed `errorCodeFrom`) + `lib/artemida.ts` (status vocabulary). Server-side code to mirror (lib/artemida.ts:22-43,91-113):
```ts
export type ArtemidaCode =
  | "unauthorized" | "payment_required" | "conflict" | "rate_limited"
  | "bad_gateway" | "unavailable" | "not_found" | "unknown";
export class ArtemidaError extends Error {
  constructor(readonly code: ArtemidaCode, readonly status: number,
              readonly retryAfterSec?: number, readonly requestId?: string) {
    super(`artemida:${code}`);
  }
}
// mapStatus: 401→unauthorized, 402→payment_required, 409→conflict,
// 429→rate_limited, 502→bad_gateway, 503→unavailable, else unknown.
```
`ServersSourceResult` carries `error: ArtemidaCode | null` and `retryAfterSec?` (`lib/servers-source.ts:25-44`). Dart mapper must accept the wire `error` string + optional `retryAfterSec`, return a stable `ErrorCode` + bounded retry seconds, and discard any `message`. Never surface provider `message` in logs/UI (RESEARCH §Pattern 3). Reuse `errorToastFor` for copy; render bounded `«Повторить через N с»` with a real retry action.

---

### `mobile/lib/core/crash/crash_reporter.dart` (NEW provider, event-driven)
**Analog:** `mobile/lib/core/notifications/local_notifications.dart` (narrow fakeable seam, no Firebase) + `connection_notifier.dart:26-37` (structured sink). No-Firebase header to mirror (local_notifications.dart:1-8):
```dart
// ... narrow, fakeable dispatch seam... no link, token, amount, entitlement or
// payment effect ever crosses this boundary. REQ-NOTIF-02 (FCM) is deferred by
// D-08 — there is no Firebase project, credential or backend token route, so no
// remote-push SDK and no fabricated token are introduced here.
```
Proposed interface (RESEARCH §Code Examples, no new package):
```dart
abstract class CrashReporter {
  Future<void> event(String name, {Map<String, Object?> fields = const {}});
}
```
Ship an interface + **no-op provider only**. Emit exactly two event names — `connect_success` from the guarded tunnel-up transition (`connection_notifier.dart:315-322`), `payment_complete` from `PaymentOutcome.provisioned` (`mobile/lib/core/payment/payment_flow.dart:19-31`: `enum PaymentOutcome { provisioned, failed, canceled, refunded, timeout }`, `bool get isSuccess => outcome == PaymentOutcome.provisioned;`). Fields whitelist: stable codes/durations only — never config, token, link, or raw error (RESEARCH Pitfall 8). Do not install `sentry_flutter` without DSN + `checkpoint:human-verify`.

---

### Android battery permission — `AndroidManifest.xml` + `VpnService.kt` / `MainActivity.kt`
**Analog:** the manifest permission block and the existing method channel.
Manifest (lines 1-13) — add permission additively; leave the VPN/FGS services at lines 78-100 untouched:
```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<!-- ADD: android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS -->
```
Channel registration (`VpnService.kt:184-218`) — mirror for a new additive battery method; one-line registration already in `MainActivity.kt:6-17`:
```kotlin
object VpnMethodChannel {
  private const val CHANNEL_NAME = "com.u3set.mobile/vpn"
  fun register(messenger: BinaryMessenger, context: Context) {
    appContext = context.applicationContext
    channel = MethodChannel(messenger, CHANNEL_NAME).also { methodChannel ->
      methodChannel.setMethodCallHandler { call, result -> handle(call, result) }
    }
  }
  private fun handle(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "prepare" -> prepare(result); "start" -> start(result)
      "stop" -> stop(result); "protect" -> protect(call, result)
      else -> result.notImplemented()
    }
  }
}
```
Only stable result codes cross the channel (no fd/config/token/raw platform text — see lines 180-183). No new plugin/dependency. iOS: **no** `UIBackgroundModes`; `Runner.entitlements:11-15` already declares `packet-tunnel-provider`.

---

### `mobile/lib/core/settings/battery_optimization.dart` (NEW service/provider)
**Analog:** `mobile/lib/core/settings/auto_connect_listener.dart` (provider seam + one caller) and `local_notifications.dart` (frozen RU permission copy). Patterns to copy:
```dart
// auto_connect_listener.dart:29-66 — injectable caller/store seams
typedef AutoConnectCaller = Future<void> Function(PoolTab tab);
final autoConnectCallerProvider = Provider<AutoConnectCaller>((ref) {
  return (PoolTab tab) => ref.read(connectionNotifierProvider.notifier).connect(tab, auto: true);
});
```
Build a small `BatteryOptimizationRequester` with an injectable channel caller and a fixed RU explanation (no account data). Unit/widget test asserts the request is called and the explanation is shown; actual `PowerManager` dialog + NFR-04 `<2%/h` measurement is device-only UAT (BLOCKED). Never change tunnel/kill-switch behaviour from this module.

---

### `mobile/lib/features/auth/screens/register_screen.dart` (component) — MODIFY
**Analog:** `telegram_wait_screen.dart` for `url_launcher` (already a dependency at `mobile/pubspec.yaml:36`, `url_launcher: ^6.3.3` — no new package). Stub to replace (lines 134-143):
```dart
// Terms and privacy (stub)
Text('Регистрируясь, вы соглашаетесь с условиями использования и политикой конфиденциальности.', ...)
```
`launchUrl` pattern (telegram_wait_screen.dart:11,72-80):
```dart
final uri = Uri.parse('$_botDeepLinkBase?start=nonce_${widget.nonce}');
try { await launchUrl(uri, mode: LaunchMode.externalApplication); }
catch (e) { showErrorToast(context, 'Не удалось открыть Telegram...'); }
```
Target: real `https://3set.online/privacy` link (nginx already serves it — `nginx/3set-landing.conf:15-17`: `location = /privacy { rewrite ^/privacy$ /privacy/index.html last; }`). Use an injectable launcher seam so `privacy_link_test.dart` can assert the exact URI without opening a browser.

---

### Version bump — `mobile/pubspec.yaml`, `package.json` (config)
**Analog:** themselves. Current values: `mobile/pubspec.yaml:5` → `version: 1.0.0+1`; `package.json:3` → `"version": "0.1.0"`. Target per RESEARCH §Open Q8 / A6: `2.0.0+1` and `2.0.0`, local tag `mobile/v2.0.0`. **`git push` is BLOCKED** (no credentials/owner approval; branch history is not ours to push). No fabricated tag push or release.

---

### Wave 0 test files (tests)
All use the project's Riverpod `ProviderContainer(overrides: [...])` + no-network convention:
- `mobile/test/unit/core/api/api_error_map_test.dart` — copy `error_mapping_test.dart:1-72` structure: assert exact RU copy, fail-closed default, six statuses + `retryAfterSec` passthrough, and the leaky-fragment guard (`vless://`, `Bearer eyJhbGciOi`, `SUPERSECRET-CONFIG-FRAGMENT`, `fd=42`, etc.).
- `mobile/test/unit/core/vpn/captive_portal_test.dart` — copy `reconnect_test.dart:120-185`:
```dart
ProviderContainer(
  overrides: [
    appDatabaseProvider.overrideWithValue(db),
    connectivityServiceProvider.overrideWithValue(service),
    connectControllerProvider.overrideWith(() => selection),
    configRepositoryProvider.overrideWithValue(config),
    vpnBridgeProvider.overrideWithValue(bridge),
    connectionTransitionLogProvider.overrideWithValue(logs.add),
    connectionToastProvider.overrideWithValue(toasts.add),
    connectionErrorLogProvider.overrideWithValue((_) {}),
  ],
);
```
Override the new probe provider with injected 204 / 302-http / 302-https / 200 / timeout results; assert `idle`, the fixed toast, and exactly one real retry callback invocation; assert the debounce was cancelled and there is no auto-reconnect gate violation. Network state is seeded from `reconnect_test.dart:171-185` (`startConnected`).
- `mobile/test/unit/core/vpn/connected_stats_test.dart:154-180` shows the generic injectable-seam override form (`tunnelIpFetcherProvider.overrideWithValue(...)`, `statsTickerProvider.overrideWithValue(...)`) — reuse for the probe and launcher seams.
- `mobile/test/unit/core/settings/battery_optimization_test.dart` — copy `auto_connect_test.dart` container + single-call assertions.
- `mobile/test/unit/features/auth/privacy_link_test.dart` — copy `mobile/test/widget/features/auth/register_screen_test.dart` pump pattern; assert launcher receives `https://3set.online/privacy`, no stub copy, no real browser.
- `mobile/test/unit/core/crash/crash_reporter_test.dart` — mirror `expiry_notification_listener_test.dart`: two event names only, emitted from real guarded transitions, fields contain stable codes/durations only.

---

### External/blocked tasks (23.5 publication, 23.6 legal, 23.7–23.8 store CI, 23.10 testers, 23.12 push)
**No code analog — source-only/deferred.** Planner must keep acceptance BLOCKED with human evidence:
- `.github/workflows/{android,ios}.yml`, `mobile/{android,ios}/fastlane/Fastfile`, `mobile/fastlane/metadata/...`, `mobile/LICENSES/GPL-3.0-NOTICE` — **templates with secret names only** (see `.env.example` naming convention: `ARTEMIDA_API_KEY=`, `PLATEGA_SECRET=` etc. — no values). Real uploads need Play service-account JSON, upload keystore, App Store API key/distribution cert, and Apple packet-tunnel entitlement (D-07) — none available. No inline secrets, no `gem install`, no fake upload. `ruby -e "require 'yaml'; YAML.load_file(...)"` / `ruby -c` only validate syntax.
- GPL notice/source offer text is a source artifact; legal sign-off of text, source-offer URL, Play privacy field, and data-safety answers are external. Do not fabricate screenshots or claim submission.
- Sentry DSN + `sentry_flutter` install and five testers are external; crash reporter stays no-op.

## Shared Patterns

### Stable-code → fixed copy boundary (no secret leak)
**Sources:** `mobile/lib/core/vpn/error_mapping.dart:8-107`; `lib/artemida.ts:22-43,91-113`; `app/api/mobile/config/route.ts:37-41,116-120`.
**Apply to:** all controller/service/test files above (23.1, 23.2, 23.9).
```dart
// The ONLY place user-visible error copy is produced. It never accepts an
// exception, config fragment or platform message. (error_mapping.dart:63-67)
ErrorToast errorToastFor(ErrorCode code) => switch (code) { ... };
Map<String, Object?> connectionErrorFields(ErrorCode code, String state, {int durationMs = 0}) =>
  <String, Object?>{"code": code.wire, "state": state, "durationMs": durationMs};
```

### Generation guard + debounce cancel (async safety)
**Source:** `mobile/lib/core/vpn/connection_notifier.dart:70-99,119-132,180-203,313-322,465-480`.
**Apply to:** captive probe, ARTEMIDA error/retry, crash events. Every new async step must repeat `if (generation != _generation) return;` and check `state.phase == ConnPhase.connected`.
```dart
final generation = ++_generation;
if (generation != _generation) return;
_reconnectDebounce?.cancel();
```

### Authenticated, secret-free BFF response
**Source:** `app/api/mobile/config/route.ts:37-41,71-88`; `lib/servers-source.ts:25-44`.
**Apply to:** config route and `config_repository.dart` (23.1, 23.3).
```ts
function respond(body, requestId, status = 200, retryAfterSec?) {
  const headers = { "x-request-id": requestId };
  if (retryAfterSec !== undefined) headers["Retry-After"] = String(retryAfterSec);
  return NextResponse.json(body, { status, headers });
}
// Provider failure → { ok:false, error, stale, retryAfterSec } with status 200, never 5xx/raw text.
```

### Injectable seam + deterministic test (no network, no sleep)
**Sources:** `connected_stats.dart:34-60,162-174`; `reconnect_test.dart:120-185`; `restart_backoff.dart:5-10,80-85`.
**Apply to:** every new provider (probe, battery, crash, launcher).
```dart
typedef BackoffTimerFactory = Timer Function(Duration duration, void Function() callback);
final Provider<RestartBackoff> restartBackoffProvider = Provider<RestartBackoff>((ref) {
  final backoff = RestartBackoff(); ref.onDispose(backoff.dispose); return backoff;
});
```

### No new dependency without human verify
**Sources:** `mobile/pubspec.yaml:10-50` (existing deps only); CONTEXT §Established Patterns. `url_launcher`, `dio`, `flutter_riverpod`, `http client (dart:io)` already exist — reuse them. `sentry_flutter` / `fastlane` stay uninstalled behind `checkpoint:human-verify`.

## No Analog Found

| File | Role | Data Flow | Reason |
|------|------|-----------|--------|
| `mobile/LICENSES/GPL-3.0-NOTICE` | config (legal) | batch | No `LICENSE*` file exists anywhere in repo (find returned none); draft source text only, legal sign-off external. |
| `.github/workflows/android.yml`, `.github/workflows/ios.yml` | config (CI) | batch | No `.github/` directory; Android SDK/JDK and iOS signing unavailable; source templates with secret names only. |
| `mobile/android/fastlane/`, `mobile/ios/fastlane/` (Fastfile/Appfile/Gemfile) | config (CI template) | batch | `fastlane` not installed; RubyGems outside legitimacy seam; template only, no `gem install`. |
| `mobile/fastlane/metadata/...` (store metadata, privacy manifest, data safety) | config (store artifact) | batch | No existing store artifacts; no fabricated screenshots/data — drafts blocked on owner/store access. |

**Explicitly BLOCKED external items (no file to map):** real `dnsleaktest.com`/captive-portal/battery device UAT; Play Console / App Store / TestFlight submission; five internal testers; Sentry DSN + package approval; GPL legal sign-off and privacy URL publication; Apple packet-tunnel entitlement; `git push` to origin. Record these in VERIFICATION.md human section — never mark passed.

## Metadata

**Analog search scope:** `lib/`, `app/api/mobile/`, `tests/unit/`, `mobile/lib/core/{vpn,api,ping,payment,settings,notifications}/`, `mobile/native/libbox_shim/`, `mobile/ios/`, `mobile/android/`, `mobile/test/`, `nginx/`, `landing/`, root config/docs.
**Files scanned:** ~80 candidate paths; 26 read in detail; 26 git-tracked analog paths verified.
**Pattern extraction date:** 2026-11-29
**Excluded:** generated files (`*.freezed.dart`, `*.g.dart`, `dart_tool/`), `node_modules/`, lockfiles, `.gsd/capabilities/` mirrors, build outputs.
