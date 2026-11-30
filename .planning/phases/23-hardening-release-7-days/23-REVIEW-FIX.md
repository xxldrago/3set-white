---
phase: 23-hardening-release-7-days
fixed_at: 2026-11-30T02:41:24Z
review_path: .planning/phases/23-hardening-release-7-days/23-REVIEW.md
iteration: 1
findings_in_scope: 10
fixed: 10
skipped: 0
status: all_fixed
---

# Phase 23: Code Review Fix Report

**Fixed at:** 2026-11-30T02:41:24Z
**Source review:** `.planning/phases/23-hardening-release-7-days/23-REVIEW.md`
**Iteration:** 1

**Summary:**
- Findings in scope: 10 (1 Critical, 6 Warning, 3 Info)
- Fixed: 10
- Skipped: 0

**Verification location:** all gates ran in the **main checkout**, not an isolated
worktree. Rationale: the parent session explicitly constrained staging to files
touched by this fix (concurrent edits / 13 untracked research cache files exist)
and required gates that need the checkout's `node_modules`, Flutter SDK and Go
module cache. No `git add -A`, no temp branch, no worktree was created.

## Fixed Issues

### CR-01: Android VPN builder still injects IPv6 DNS `fdfe:dcba:9876::2`
**Files modified:** `mobile/android/app/src/main/kotlin/com/u3set/mobile/VpnService.kt`, `mobile/test/unit/core/vpn/android_dns_fallback_test.dart`
**Commit:** `59747b3`
**Applied fix:** removed `.addDnsServer(TUN_DNS_V6)` and the `TUN_DNS_V6`
constant; the single resolver is `172.18.0.2`. The IPv6 TUN address
(`fdfe:dcba:9876::1`) and `::/0` route are **unchanged** — the always-on kill
switch is not weakened. Added a source-level regression test asserting exactly
one DNS server, no `fdfe:dcba:9876::2` / `TUN_DNS_V6`, and retained IPv6
address/route. Real DNS-leak device UAT remains manual-only (not simulated).

### WR-01: Battery-optimization requester has no production call site
**Files modified:** `mobile/lib/core/settings/battery_optimization.dart`, `mobile/lib/features/profile/profile_sheet.dart`, `mobile/test/widget/features/profile/battery_optimization_row_test.dart`
**Commit:** `50ec372`
**Applied fix:** added `BatteryOptimizationRow` to the profile settings section
after `NotificationStatusRow`, modeled on that row. Title + frozen explanation
as subtitle, «Разрешить» button calling `batteryOptimizationRequesterProvider.request()`,
and a status line mapping only the four stable codes to frozen RU copy
(`batteryStatusText` fails closed on unknown values). Widget test covers
initial state, exactly-once call, single-shot guard and raw-text suppression.
**NFR-04 device UAT remains BLOCKED** — no dialog/grant/drain measurement simulated.

### WR-02: Retry-After parsed but never reaches UI
**Files modified:** `mobile/lib/core/vpn/connection_notifier.dart`, `mobile/test/unit/core/vpn/retry_after_test.dart`
**Commit:** `db77b9d`
**Applied fix:** `ConfigRepositoryException.retryAfterSec` is now threaded
through `_startTunnel → _handleStartFailure → _fail → _emitError`. A positive
bounded interval selects `retryAfterToast(seconds)` («Повторить через N с»)
with the same real `retryLastAction()` callback; zero keeps the fixed generic
copy. The structured log payload stays exactly `{code,state,durationMs}` — no
interval/raw text in logs. Deterministic test covers 9 s, 60 s clamp, zero and
zero provider-text leakage. **Status: fixed: requires human verification** —
FSM threading is a logic change; confirm the retry toast reads naturally on a
real rate-limited session.

### WR-03: Android CI signs with material Gradle never reads
**Files modified:** `.github/workflows/android.yml`
**Commit:** `c62eda4`
**Applied fix:** added a "Wire signing properties into the Gradle module" step
that copies the runner-only `$RUNNER_TEMP/key.properties` to
`mobile/android/key.properties` (chmod 600, non-empty check) before `flutter
build appbundle --release`, and documented that the owner's release
`signingConfig` must read the four properties from that path. Only `secrets.*`
names are referenced; no value is echoed. The workflow remains a BLOCKED
source-only template — no submission or tag push.

### WR-04: Captive-portal toast can fire after a newer connect starts
**Files modified:** `mobile/lib/core/vpn/connection_notifier.dart`, `mobile/test/unit/core/vpn/captive_portal_test.dart`
**Commit:** `732518f`
**Applied fix:** after `await disconnect(notifyKillSwitch: false)`, re-guard with
`generation + 1 != _generation || state.phase != ConnPhase.idle` before emitting
the one portal toast. Deterministic test uses a gated native stop and starts a
new connect during the await; no stale portal toast / retry callback appears.
**Status: fixed: requires human verification** — concurrency/logic change;
confirm on-device that rapid connect-after-portal behaves as expected. Kill
switch, no-auto-reconnect and the single-toast contract are untouched.

### WR-05: WireGuard DNS `detour` targets an endpoint tag absent from `outbounds`
**Files modified:** `lib/mobile-config.ts`, `tests/unit/mobile-config-route.test.ts`
**Commit:** `f7847e1`
**Applied fix:** added `dnsDetour = isWireGuard ? "direct" : (chosenTag ?? "direct")`
and used it for both IPv4 UDP DNS servers. WireGuard DNS falls back to the
always-declared `direct` outbound (research A2); normal servers keep the paid
outbound detour, and route.final still targets the paid endpoint. Two vector
tests assert both branches. **Status: fixed: requires human verification** —
real WireGuard-pool DNS resolution / device UAT remains manual-only; no
DNS-leak result is simulated.

### WR-06: Native VPN service modified outside locked scope
**Files modified:** `.planning/phases/23-hardening-release-7-days/23-03-SUMMARY.md`, `.planning/WINDOWS.md`
**Commit:** `b07020e`
**Applied fix:** recorded the additive Android battery method as a **known,
open deviation** (ledger id 48, status open) with a factual post-review note in
23-03-SUMMARY.md. It is explicitly not a forbidden tunnel/FSM/kill-switch
change, but also **not owner-approved**. Play policy acceptance and real-device
NFR-04 UAT stay BLOCKED; no approval, submission or sign-off was fabricated.

### IN-01: GPL notice "dynamic linking" claim conflicts with `c-shared` build
**Files modified:** `mobile/LICENSES/GPL-3.0-NOTICE`
**Commit:** `81bee67`
**Applied fix:** replaced the absolute "dynamic, not static" statement with a
factual description of `-buildmode=c-shared`: FFI boundary is dynamic, Go
dependencies are compiled into the `.so`, no upstream source is vendored, and
the complete corresponding source is offered under section 6. Legal conclusion
explicitly left to owner's counsel; original BLOCKED stub unchanged.

### IN-02: lockfile root version 0.1.0 vs package.json 2.0.0
**Files modified:** `package-lock.json`
**Commit:** `0a2fd3e`
**Applied fix:** changed only the two root identity fields (`version` at top and
under `packages[""]`) to `2.0.0`; dependencies unchanged and the unrelated
`node_modules/yocto-queue` `0.1.0` was deliberately left alone. Local tag stays
unpushed — no push performed.

### IN-03: DRAFT/BLOCKED headers in uploadable store descriptions
**Files modified:** `mobile/fastlane/metadata/android/en-US/full_description.txt`, `mobile/fastlane/metadata/android/en-US/short_description.txt`, `mobile/fastlane/metadata/ios/en-US/description.txt`, `mobile/fastlane/metadata/STATUS.md`
**Commit:** `0e2978f`
**Applied fix:** removed the `DRAFT — CHERNOVIK … BLOCKED` header, its Russian
explanation and the iOS `Phase 20 D-07` jargon from all three description
bodies; moved that text verbatim into a new non-uploadable sidecar
`mobile/fastlane/metadata/STATUS.md` with an explicit owner gate. Bodies now
start with real product copy (short 65 chars ≤ 80, full 1898 chars ≤ 4000).
No metadata upload / sign-off is claimed.

## Verification (all run in the main checkout)

| Gate | Result |
|------|--------|
| `npx vitest run tests/unit/mobile-config-route.test.ts` | PASS — 23 tests |
| `npx tsc --noEmit` | PASS — exit 0, 0 errors |
| `npx prisma validate` | PASS — schema valid (7.10.0 pinned) |
| `dart run build_runner build --delete-conflicting-outputs` | PASS — exit 0 |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | PASS — exit 0; 2085 pre-existing infos, 0 errors (no new errors in changed files) |
| `flutter test` | PASS — 454 tests |
| `go test ./...` (libbox_shim) | PASS with `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`; default SDKROOT fails on a pre-existing tapi/architecture link error |
| YAML parse (both workflows) + `ruby -c` (6 Fastlane files) | PASS |

Per-fix targeted `flutter test` runs for every new/changed Dart test also passed.
No full test suite was run between individual fixes; only the final gate above.

## Still BLOCKED (never simulated or fabricated)

- Real captive-WiFi portal, DNS-leak and battery-drain device UAT.
- Play policy acceptance of `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, Play/TestFlight
  submission, entitlement approval, store sign-off, GPL legal review, DSN, tag
  push. Local tag remains unpushed.
- No auto-reconnect, kill-switch, second issuer, client→ARTEMIDA, new package or
  pin change was introduced by any fix.

---

_Fixed: 2026-11-30T02:41:24Z_
_Fixer: the agent (gsd-code-fixer)_
_Iteration: 1_
