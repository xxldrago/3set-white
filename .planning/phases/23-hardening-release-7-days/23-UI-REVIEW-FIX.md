---
phase: 23-hardening-release-7-days
fixed_at: 2026-11-30T02:41:24Z
review_path: .planning/phases/23-hardening-release-7-days/23-UI-REVIEW.md
iteration: 1
findings_in_scope: 12
fixed: 6
skipped: 6
status: partial
---

# Phase 23: UI Review Fix Report

**Fixed at:** 2026-11-30T02:41:24Z
**Source review:** `.planning/phases/23-hardening-release-7-days/23-UI-REVIEW.md`
**Iteration:** 1
**Audit type:** static code audit only — no screenshots, no rendered-pixel or
browser verification was available or simulated.

**Summary:**
- Findings in scope: 12 (2 blockers + 10 warnings across the 6 pillars)
- Fixed: 6 (both blockers + 4 key warnings)
- Skipped / deferred: 6 (documented below; mostly cross-cutting or inherited)

**Verification location:** main checkout (same as `23-REVIEW-FIX.md`). Full
`flutter test` = 454 passing; `flutter analyze --no-fatal-infos --no-fatal-warnings`
exit 0 with only pre-existing infos. New/changed widget and unit tests passed
in focused runs before commit.

## Fixed Issues

### BLOCKER 1 — Battery explanation and requester unreachable
**Files modified:** `mobile/lib/core/settings/battery_optimization.dart`, `mobile/lib/features/profile/profile_sheet.dart`, `mobile/test/widget/features/profile/battery_optimization_row_test.dart`
**Commit:** `50ec372` (shared with code-review WR-01)
**Applied fix:** added `BatteryOptimizationRow` to the profile settings column
after `NotificationStatusRow`: title, frozen explanation subtitle, «Разрешить»
button wired to `batteryOptimizationRequesterProvider.request()`, and status
copy for all four stable result codes. Unknown results fail closed. Widget test
asserts the call site, exactly-once request and zero raw-text reachability.
NFR-04 device measurement remains BLOCKED — no dialog or drain value simulated.

### BLOCKER 2 — ARTEMIDA Retry-After never surfaces
**Files modified:** `mobile/lib/core/vpn/connection_notifier.dart`, `mobile/test/unit/core/vpn/retry_after_test.dart`
**Commit:** `db77b9d` (shared with code-review WR-02)
**Applied fix:** bounded `retryAfterSec` now flows from the repository exception
to `_emitError`, which emits the frozen «Повторить через N с» toast while
keeping the real `retryLastAction()` callback. No provider text reaches the
copy or the `{code,state,durationMs}` log. Deterministic test asserted.

### WARNING — Raw exception text in auth error copy (Pillar 1)
**Files modified:** `mobile/lib/core/auth/auth_notifier.dart`, `mobile/lib/features/auth/screens/login_screen.dart`, `mobile/lib/features/auth/screens/register_screen.dart`, `mobile/test/unit/core/auth/auth_notice_test.dart`
**Commit:** `35dbc75`
**Applied fix:** introduced `authNotices` / `authNotice(code)` allowlist.
Every auth branch selects a frozen RU notice from the status code; Dio
`e.message` and `catch (e)` values are discarded from both state and the two
changed log lines. Screens no longer interpolate `'$e'`. Source-level test
guards all three files against reintroducing the fragments. Locked 401/429/409
strings are preserved (existing tests pass).

### WARNING — Privacy link hit target / no Semantics (Pillars 2, 5)
**Files modified:** `mobile/lib/features/auth/screens/register_screen.dart`, `mobile/test/unit/features/auth/privacy_link_test.dart`
**Commit:** `5eb971c`
**Applied fix:** wrapped the link in `Semantics(label: 'политика конфиденциальности')`
and a `ConstrainedBox(minHeight: 48, minWidth: 48)` with vertical/horizontal
padding. Test asserts the label and ≥48×48 dp target. The leading-affordance
sub-point is only partially addressed (larger target + accessible label; visual
weight unchanged).

### WARNING — Captive-portal warning style (Pillars 2, 3, 4)
**Files modified:** `mobile/lib/core/vpn/error_mapping.dart`, `mobile/lib/core/vpn/connection_notifier.dart`, `mobile/test/unit/core/vpn/error_mapping_test.dart`, `mobile/test/unit/core/vpn/captive_portal_test.dart`
**Commit:** `08e5668`
**Applied fix:** added an additive `ErrorToast.warning` flag, set only for
`ErrorCode.captivePortal`, propagated through both FSM toast rebuild paths, and
rendered as the prototype's 3 px `AppTheme.amber` rail on the existing dark
surface. Locked D-03 copy and retry action unchanged. Kept deliberately narrow
rather than replacing both toast renderers at once (see deferred item 1).

### WARNING — Generic English «OK» action label (Pillar 1)
**Files modified:** `mobile/lib/features/auth/widgets/error_toast.dart`
**Commit:** `1fcb900`
**Applied fix:** both `SnackBarAction` renderers now use frozen RU «Понятно»
instead of `OK`. No tests assert the old label; auth/privacy widget tests pass.

## Skipped / Deferred Issues

### 1. Full toast-surface unification (Pillars 2, 3, 4)
**Files:** `mobile/lib/features/auth/widgets/error_toast.dart`, `mobile/lib/core/vpn/error_mapping.dart`
**Reason:** replacing both snackbar builders with one shared renderer would be a
cross-cutting visual change to every phase-18/19 flow. The specific warning
needed by this phase (captive portal, amber rail) is now frozen via
`ErrorToast.warning`; full unification is deferred to a UI-SPEC-bearing phase
with rendered-pixel verification. Not a ship blocker for phase 23.

### 2. Global Flutter error boundary (Pillar 6)
**File:** `mobile/lib/main.dart`
**Reason:** adding `FlutterError.onError` / `ErrorWidget.builder` / `runZonedGuarded`
would create a new runtime crash-reporting seam. The phase deliberately ships a
no-op crash reporter under an owner gate; extending that boundary here would
risk emitting events outside the two-name whitelist. Recorded as a follow-up,
not implemented (no fake crash or DSN).

### 3. Privacy failure «Повторить» affordance (Pillar 6)
**File:** `mobile/lib/features/auth/screens/register_screen.dart`
**Reason:** the failure path correctly uses fixed copy and no raw exception, but
adding a retry callback to a platform launcher failure is a behavior change
outside the parent session's explicit warning list. Deferred; «Понятно» now
replaces «OK».

### 4. Unmanaged type scale (Pillar 4)
**File:** `mobile/lib/app/theme.dart`
**Reason:** 11 sizes / 4 weights are inherited verbatim from the locked
prototype, not a phase-23 regression. Freezing a smaller scale needs a UI-SPEC
decision from the owner.

### 5. Mixed spacing scale (Pillar 5)
**Files:** `mobile/lib/app/theme.dart`, profile/auth screens
**Reason:** radii 12/14/16/18/999 and paddings 14/16/20/24 are consistent but
undocumented without a UI-SPEC. The one phase-23-new control (privacy link) now
has explicit 4 px/12 px padding and a 48 dp minimum, resolving the actionable
part.

### 6. Store governance markers / no-recovery «OK» in description drafts
**Files:** `mobile/fastlane/metadata/**`
**Reason:** the DRAFT/BLOCKED headers were moved to a sidecar under code-review
IN-03 (commit `0e2978f`); field lengths were checked, but locale/length sign-off
and any metadata upload remain owner-gated BLOCKED. No store submission is
claimed.

## Commit map (phase-23 fix series)

`59747b3` CR-01 · `50ec372` WR-01/B1 · `db77b9d` WR-02/B2 · `732518f` WR-04 ·
`c62eda4` WR-03 · `f7847e1` WR-05 · `b07020e` WR-06 · `81bee67` IN-01 ·
`0a2fd3e` IN-02 · `0e2978f` IN-03 · `35dbc75` UI-01 · `5eb971c` UI-02 ·
`08e5668` UI-03 · `1fcb900` UI-04.

No lockfile dependency pins, packages, kill-switch behavior, auto-reconnect
rules, issuer boundaries or simulated UAT were changed by any fix.

---

_Fixed: 2026-11-30T02:41:24Z_
_Fixer: the agent (gsd-code-fixer)_
_Iteration: 1_
