---
phase: 23-hardening-release-7-days
reviewed: 2026-11-30T02:20:37Z
depth: standard
files_reviewed: 31
files_reviewed_list:
  - lib/mobile-config.ts
  - tests/unit/mobile-config-route.test.ts
  - mobile/native/libbox_shim/main_test.go
  - mobile/lib/core/vpn/captive_portal_probe.dart
  - mobile/lib/core/vpn/connection_notifier.dart
  - mobile/lib/core/vpn/config_repository.dart
  - mobile/lib/core/vpn/error_mapping.dart
  - mobile/lib/core/api/api_error_map.dart
  - mobile/lib/core/payment/payment_flow.dart
  - mobile/lib/core/crash/crash_reporter.dart
  - mobile/lib/core/settings/battery_optimization.dart
  - mobile/lib/features/auth/screens/register_screen.dart
  - mobile/ios/PacketTunnel/PacketTunnelProvider.swift
  - mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt
  - mobile/android/app/src/main/AndroidManifest.xml
  - .github/workflows/android.yml
  - .github/workflows/ios.yml
  - mobile/android/fastlane/Fastfile
  - mobile/android/fastlane/Appfile
  - mobile/android/fastlane/Gemfile
  - mobile/ios/fastlane/Fastfile
  - mobile/ios/fastlane/Appfile
  - mobile/ios/fastlane/Gemfile
  - mobile/ios/Runner/PrivacyInfo.xcprivacy
  - mobile/LICENSES/GPL-3.0-NOTICE
  - mobile/fastlane/metadata/android/data_safety.md
  - mobile/fastlane/metadata/android/en-US/full_description.txt
  - mobile/fastlane/metadata/android/en-US/short_description.txt
  - mobile/fastlane/metadata/ios/en-US/description.txt
  - mobile/pubspec.yaml
  - package.json
findings:
  critical: 1
  warning: 6
  info: 3
  total: 10
status: issues_found
---

# Phase 23: Code Review Report

**Reviewed:** 2026-11-30T02:20:37Z
**Depth:** standard
**Files Reviewed:** 31
**Status:** issues_found

## Narrative Findings (AI reviewer)

## Summary

Reviewed all source and artifact files touched by `feat(23-*)` / `docs(23-*)` commits across plans 23-01…23-06, cross-checking the locked decisions D-01…D-04 in `23-CONTEXT.md` and all six `23-NN-SUMMARY.md` records. The phase is disciplined about not simulating portals, leaks, crashes, DSNs or store submissions, and the no-auto-reconnect / kill-switch / no-second-issuer / no-client→ARTEMIDA constraints are largely honoured in code.

One hard constraint is violated in shipped native code: Android still configures an IPv6 DNS server even though D-01 mandates IPv4-only DNS with no IPv6 resolver. Two stated requirements (23.1 Retry-After → UI/retry, 23.4 battery request) exist only as pure modules/providers with no production call site, so they cannot affect a user. A further set of wiring/correctness gaps is recorded below (CI signing material never consumed, stale portal toast, unverified WireGuard DNS detour, and a native VPN file change outside the locked iOS-only fallback scope).

No hardcoded secrets, DSNs, tokens, config bodies or raw provider text were found in logs or responses by the changed code.

## Critical Issues

### CR-01: Android VPN builder still injects IPv6 DNS `fdfe:dcba:9876::2` — D-01 "IPv4-only, no IPv6 DNS" violated in production native code

**File:** `mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt:73-74` and `:150-151`

**Issue:** `connectTunnel()` calls `.addDnsServer(TUN_DNS_V4)` **and** `.addDnsServer(TUN_DNS_V6)` where `TUN_DNS_V6 = "fdfe:dcba:9876::2"`. D-01 (`23-CONTEXT.md:18`) explicitly removes this IPv6 resolver, and the commit `9de15fe` claims to "enforce IPv4-only DNS across config, tests and native fallback" — but `VpnService.kt` was never updated. The backend config now has `dns_address: ["172.18.0.2"]` only (`lib/mobile-config.ts:68`) and the iOS fallback has a single IPv4 resolver (`PacketTunnelProvider.swift:32`), so Android is the one platform that still hands the OS an IPv6 DNS server. Because sing-box hijacks only `172.18.0.2` DNS packets, IPv6 DNS traffic addressed to `fdfe:…::2` is not covered by the IPv4-only hijack path; it is routed by the tunnel's `::/0` rule and can fail or bypass the intended resolver. The store data-safety draft (`mobile/fastlane/metadata/android/data_safety.md:35`) asserts "DNS-серверы IPv4-only задаются бэкендом", which is false as shipped. Release claims of "no IPv6 DNS leak" (23.3) cannot be met with this code.

**Fix:** Remove the IPv6 DNS server from the Android builder; keep the IPv6 TUN address/route (`:70`, `:72`, `:147-149`) intact for the always-on kill switch:

```kotlin
private fun connectTunnel() {
    ...
    .addDnsServer(TUN_DNS_V4)
    // D-01: no IPv6 resolver. IPv6 TUN address/::0 route stay for kill switch.
    .setMtu(TUN_MTU)
    ...
}

companion object {
    private const val TUN_DNS_V4 = "172.18.0.2"
    // DELETE: private const val TUN_DNS_V6 = "fdfe:dcba:9876::2"
}
```

Add an assertion to the Go/TS vectors or a source-level test that scans `VpnService.kt` for `fdfe:dcba:9876::2`, so the native builder cannot drift back.

## Warnings

### WR-01: Battery-optimization requester has no production call site — requirement 23.4 cannot trigger the OS dialog

**File:** `mobile/lib/core/settings/battery_optimization.dart:55-86` (provider at `:80-86`), `mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt:280-308`

**Issue:** `batteryOptimizationRequesterProvider` and `BatteryOptimizationRequester` are defined and unit-tested, but a repository-wide search of `mobile/lib` finds no consumer: no settings screen, onboarding or connect path ever calls `request()`. The native `requestIgnoreBatteryOptimizations` method exists yet is unreachable from the user interface. The phase marks 23.4 complete, but the "request unrestricted (Android)" acceptance is not actually wired — users will never see the PowerManager exemption prompt, so the `<2%/hour` goal has no code path behind it.

**Fix:** Wire the provider into a user-initiated UI action (e.g. settings tile) and call it, handling only the four stable result codes:

```dart
// in settings screen
final result = await ref
    .read(batteryOptimizationRequesterProvider)
    .request();
// show fixed copy for batteryAlreadyRequested / batteryUnavailable
```

If the feature is intentionally deferred to an owner-gated release step, record it as BLOCKED rather than `status: complete`.

### WR-02: Retry-After is parsed and clamped but never reaches UI or retry logic — requirement 23.1 only half implemented

**File:** `mobile/lib/core/vpn/config_repository.dart:16-22,69-73`, `mobile/lib/core/vpn/error_mapping.dart:105-108`, `mobile/lib/core/vpn/connection_notifier.dart:270-276,425-442`

**Issue:** `mapApiError` produces a bounded `retryAfterSec`, `ConfigRepositoryException` carries it, and `retryAfterToast()` renders `"Повторить через N с"` — but `retryAfterToast` is referenced **only in unit tests** (`api_error_map_test.dart:48-111`). `ConnectionNotifier._handleStartFailure` reads only `error.code` and discards `error.retryAfterSec`; `_fail`/`_emitError` emit the generic `errorToastFor` copy with no interval. ROADMAP 23.1 acceptance is "map 401/402/409/429/502/503 + Retry-After to UI/retry — no unhandled errors", so a rate-limited config fetch gives the user an untimed, uninformative error and no bounded retry. The carefully tested mapper has no production effect.

**Fix:** Thread the bounded value into the failure path and use the existing copy producer:

```dart
} on ConfigRepositoryException catch (error) {
  _handleStartFailure(
    error.code, "config_failed", generation, onFailure,
    retryAfterSec: error.retryAfterSec,
  );
  return;
}

void _handleStartFailure(String code, String reason, int generation,
    void Function()? onFailure, {int retryAfterSec = 0}) {
  if (generation != _generation) return;
  ...
  _transition(ConnPhase.error, reason: reason, errorCode: code);
  _emitError(code, retryAfterSec: retryAfterSec);
}

void _emitError(String code, {int retryAfterSec = 0}) {
  ...
  final toast = retryAfterSec > 0
      ? retryAfterToast(retryAfterSec)
      : errorToastFor(errorCode);
  // attach the real retry callback for both cases
}
```

### WR-03: Android CI materialises signing material but never wires it into the Gradle build

**File:** `.github/workflows/android.yml:90-113`

**Issue:** The "Materialise signing material" step decodes the keystore to `$RUNNER_TEMP/upload-keystore.jks` and writes `$RUNNER_TEMP/key.properties` with absolute `storeFile`/passwords, but the subsequent `flutter build appbundle --release` step (`:111-113`) never copies that properties file to `mobile/android/key.properties`, never exports an `ANDROID_*` signing env var consumed by Gradle, and never passes `-Pandroid.injected.signing.*`. Gradle therefore cannot consume the material at all. The preflight (`:82-88`) currently blocks while debug signing is active, but once an owner adds a release `signingConfig` the workflow still will not supply the keystore it went to the trouble of decoding. The template cannot produce a correctly signed AAB as written.

**Fix:** Make the materialised files reachable by the build, e.g.:

```yaml
- name: Wire signing properties into the Gradle module
  run: |
    cp "$RUNNER_TEMP/key.properties" mobile/android/key.properties
    chmod 600 mobile/android/key.properties
```
and document that the owner's release `signingConfig` must read `keystorePropertiesstoreFile/storePassword/keyAlias/keyPassword` from `android/key.properties`. Do not echo any value.

### WR-04: Captive-portal toast can fire after a newer connect starts (missing post-await generation guard)

**File:** `mobile/lib/core/vpn/connection_notifier.dart:380-407` (specifically `:395-403`)

**Issue:** `_probeCaptivePortal` checks `generation` and `state.phase` at `:383`, then awaits `disconnect(notifyKillSwitch: false)` at `:395`. `disconnect()` bumps `_generation` and, if a new attempt begins during `await _awaitStop`, returns early at `:147` without reaching idle. The probe nevertheless proceeds to emit the locked «Авторизуйтесь в Wi-Fi» toast with a real retry action at `:398-403`, with no second generation/phase check. Result: a stale portal toast (and a retry callback bound to the newest attempt) can be shown while the FSM is reconnecting — violating "exactly one toast for the portal event" and D-03's clean `disconnect → idle → toast` sequence.

**Fix:** Re-guard immediately after the await:

```dart
await disconnect(notifyKillSwitch: false);
if (generation + 1 != _generation ||
    state.phase != ConnPhase.idle) {
  return; // a newer attempt owns the UI now
}
final toast = errorToastFor(ErrorCode.captivePortal);
...
```
(or capture the generation returned by `disconnect()` explicitly).

### WR-05: WireGuard DNS `detour` targets an endpoint tag that is not declared in `outbounds` — known-open assumption ships without mitigation

**File:** `lib/mobile-config.ts:93-95,119,126` (detour to `chosenTag`); evidence `23-RESEARCH.md:503` assumption A2

**Issue:** For a WireGuard server, `isWireGuard` places the outbound in `endpoints` (`:94`) and leaves `outbounds` with only `direct` (`:95`), yet both DNS servers set `detour: chosenTag` (`:119,126`). `CheckConfig` was only proven with an *outbound* tag; the research itself records A2 as open: "`detour` accepts a WireGuard endpoint tag for DNS (only tested with an outbound tag in CheckConfig) — WireGuard-pool users lose DNS; needs device UAT". The TS tests at `:265-285` only assert `route.final`/rules for WireGuard and never assert that the DNS `detour` resolves. This is a known user-facing break for the «Обход белых списков» pool, shipped with no fallback even though `direct` is declared.

**Fix:** Either verify the endpoint-tag detour on a real device before release and record the evidence, or make the DNS detour target an outbound that always exists for WireGuard selections, e.g. route DNS through a declared outbound and keep the paid endpoint as the route target:

```ts
const dnsDetour = isWireGuard ? "direct" : (chosenTag ?? "direct");
...
detour: dnsDetour,
```
Do not silently claim IPv4-only DNS works for WireGuard until one of the two is done.

### WR-06: Native VPN service modified outside the locked "iOS fallback only" scope

**File:** `mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt:280-308` (battery method), `:193-197`

**Issue:** The review constraints for this phase allow native VPN changes only for the research-backed iOS DNS fallback. Plan 23-03 added a new method (with `Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` and `FLAG_ACTIVITY_NEW_TASK`) to the Android VPN bridge file. The change is additive and requirement-driven (23.4), and it does not touch the tunnel, FSM or kill switch, but it is an unacknowledged deviation from the stated "no native VPN change" boundary and it introduces a Play-policy-sensitive permission request that has no reachable caller (see WR-01). It also widens the native attack surface of a money/tunnel-critical bridge.

**Fix:** Confirm explicitly in the phase record that 23.4 authorises this additive native method, and either wire it (WR-01) or move it to a separate non-VPN method channel so the VPN bridge stays byte-identical. Verify Play policy acceptance of `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` before submission.

## Info

### IN-01: GPL notice's "dynamic linking" claim conflicts with the c-shared Go build

**File:** `mobile/LICENSES/GPL-3.0-NOTICE:22-30`, `mobile/native/libbox_shim/build.sh:29`

**Issue:** The notice states the GPL code is "linked DYNAMICALLY", "NOT statically embedded", and that the app "loads that library at runtime through FFI". `build.sh` uses `go build -buildmode=c-shared`, which compiles all Go dependencies (including sing-box/libbox) into the shared object itself. The Dart↔`.so` boundary is dynamic, but the GPL code inside the `.so` is statically compiled in; the legal characterisation is questionable. The file already marks legal sign-off as BLOCKED, so this is not a ship blocker for the code, but the wording should not be presented as a verified conclusion.

**Fix:** Replace the absolute "dynamic, not static" claim with a factual description: "GPL-licensed Go code is compiled into a separate `libboxshim` shared library loaded via FFI; no upstream source is vendored; complete corresponding source is offered under section 6." Leave the legal conclusion to the owner's counsel.

### IN-02: `package.json` bumped to 2.0.0 but `package-lock.json` root version remains 0.1.0

**File:** `package.json:3`, `package-lock.json:3,9` (evidence; lockfile not in review scope)

**Issue:** The 23-06 version sync deliberately touched only `package.json` and `pubspec.yaml`. The lockfile's root version fields still say `0.1.0`, so `npm` tooling sees an inconsistent package identity. `npm ci` usually still works because dependencies are unchanged, but release metadata/audits can report the old version.

**Fix:** Regenerate the lockfile version fields without changing dependencies:
```bash
npm install --package-lock-only --ignore-scripts
```
and include it in the version-sync commit next time.

### IN-03: Store description drafts start with their own "DRAFT / CHERNOVIK / BLOCKED" header

**File:** `mobile/fastlane/metadata/android/en-US/full_description.txt:1-2`, `.../short_description.txt:1-2`, `mobile/fastlane/metadata/ios/en-US/description.txt:1-2`

**Issue:** The first line of each metadata file is `DRAFT — CHERNOVIK, requires owner/store sign-off. BLOCKED.` followed by a Russian explanation of the draft status. These are the literal strings fastlane would upload as the public store description if metadata upload is enabled. Current lanes skip metadata upload, so there is no immediate effect, but an owner flipping `skip_upload_metadata` would publish the draft notice.

**Fix:** Move draft/BLOCKED status into a companion README or a leading `#` comment that fastlane strips, and keep the description files clean of status prose; confirm field lengths/locales before any upload.

---

_Reviewed: 2026-11-30T02:20:37Z_
_Reviewer: the agent (gsd-code-reviewer)_
_Depth: standard_
