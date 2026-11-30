# Phase 23 — UI Review

**Audited:** 2026-11-30
**Baseline:** Abstract 6-pillar standards + locked `23-CONTEXT.md` (D-01…D-04) + visual contract `.planning/seeds/prototype-mobile-client.html`. **No UI-SPEC** (`--skip-ui`), so no design-contract file to diff against.
**Screenshots:** **Not captured** — no dev server reachable on `localhost:3000`, `5173` or `8080`. **Static code audit only** (no browser MCP per orchestrator brief); visual findings are derived from class/token analysis against the prototype, not from rendered pixels.
**Registry audit:** Skipped — no `components.json` (no shadcn), and no UI-SPEC registry table exists.
**Screenshot storage:** `.planning/ui-reviews/.gitignore` verified present (binary assets ignored) before any capture step.

---

## Pillar Scores

| Pillar | Score | Key Finding |
|--------|-------|-------------|
| 1. Copywriting | 2/4 | Frozen RU copy exists for captive portal and error notices, but `retryAfterToast` is dead code, the privacy error toast shows a generic English «OK», and auth screens still interpolate raw `$e`. |
| 2. Visuals | 2/4 | Dark prototype theme and no-bottom-nav hold, but two mutually inconsistent toast surfaces ship — the captive-portal warning has no warning accent — and the new privacy link is a bare ~16 px text hit target. |
| 3. Color | 3/4 | Palette is fully tokenized and matches the prototype verbatim with no stray hardcoded colors; the solid-red error banner misuses the prototype's accent-as-a-small-status-signal rule. |
| 4. Typography | 3/4 | Three prototype typefaces wired correctly, but 11 sizes / 4 weights are unmanaged and the two toast renderers use competing type treatments. |
| 5. Spacing | 3/4 | Mostly a clean 4 px grid with prototype-matching 14 px radii; the phase's one new control (privacy link) has zero padding and no minimum target. |
| 6. Experience Design | 2/4 | Captive-portal FSM path is genuinely well guarded, but **battery explanation/requester and the ARTEMIDA retry notice are unreachable from any screen** — two shipped features with no UI. |

**Overall: 15/24**

---

## Top 3 Priority Fixes

1. **BLOCKER — Battery optimization has no UI at all.** `batteryOptimizationExplanation` (`mobile/lib/core/settings/battery_optimization.dart:16-17`) and `batteryOptimizationRequesterProvider` (`:80-86`) are referenced only by unit tests; the settings section in `profile_sheet.dart:82-91` has no battery row, so a user can never read the explanation or trigger the OS exemption. Impact: NFR-04 battery drain cannot be mitigated in the shipped product. Fix: add a `BatteryOptimizationRow` to `profile_sheet.dart` modeled on the existing `NotificationStatusRow` (`:176-229`) — title, the frozen explanation as subtitle, a «Разрешить» button wired to `batteryOptimizationRequesterProvider.request()`, and a status line for `granted`/`requested`/`unavailable`.

2. **BLOCKER — ARTEMIDA `Retry-After` never reaches the user.** `mapApiError` correctly bounds `retryAfterSec` (`api_error_map.dart:48-72`) and `ConfigRepositoryException` carries it (`config_repository.dart:16-22,69-72`), but nothing reads that field: `retryAfterToast` (`error_mapping.dart:105-108`) is referenced **only in tests**, and `_emitError` (`connection_notifier.dart:636-651`) always emits the generic fixed copy. Impact: a rate-limited user sees «Сервер недоступен» with no indication of when to retry. Fix: thread `retryAfterSec` from the repository exception into `_fail`/`_emitError` (or an additive error field on `ConnectionState`) and emit `retryAfterToast(seconds)` when `seconds > 0`, keeping the existing real `retryLastAction()` callback.

3. **WARNING — Unify the toast surface and fix its copy.** `error_toast.dart:22-100` renders a **solid red banner with an English «OK» action**, while `connection_notifier.dart` renders theme `SnackBar`s (`error_mapping.dart:129-150`, dark `surface3`, no status accent); the prototype defines one dark translucent toast with a colored left border and an underlined action (`.planning/seeds/prototype-mobile-client.html:258-264`). Impact: the new captive-portal warning and privacy-failure notice look like generic system messages and don't read as warnings. Fix: route all three notices through one renderer using `surface3` + a 3 px status rail (amber for `captivePortal`, red for errors, teal for success), replace «OK» with frozen RU «Понятно», and use an underlined «Повторить» action for retryable notices. Expand the privacy `InkWell` hit target to ≥48 dp with `Semantics(label: 'политика конфиденциальности')`.

---

## Detailed Findings

### Pillar 1: Copywriting (2/4)

**Passing evidence**
- Captive-portal copy is exactly the locked D-03 string, and its retry action is «Повторить»: `error_mapping.dart:97` (`"Авторизуйтесь в Wi-Fi"`), `error_mapping.dart:137-145`.
- All ARTEMIDA wire codes map to fixed allowlisted RU notices with no provider text (`api_error_map.dart:61-72` → `error_mapping.dart:70-98`). Fail-closed defaults are implemented (`api_error_map.dart:27-33`, `error_mapping.dart:45-48`).
- Privacy failure copy is fixed RU and never echoes the exception: `register_screen.dart:16-17,80-92`.
- Battery explanation is fixed, account-free RU: `battery_optimization.dart:16-17`.
- Store drafts keep the RU-only voice even in fastlane's `en-US` folders; no ARTEMIDA/Platega provider name appears in UI copy (`mobile/fastlane/metadata/**`, `mobile/ios/Runner/PrivacyInfo.xcprivacy`).

**Findings**
- **[WARNING] Dead retry copy.** `retryAfterToast` (`error_mapping.dart:105-108`) produces the only bounded-interval string («Повторить через N с») but has **zero production callers** (grep: only `mobile/test/unit/core/api/api_error_map_test.dart:48,50,60,111`). The contract's `Retry-After` notice is therefore unimplemented at the UI layer despite being unit-tested.
- **[WARNING] Generic English action label.** `error_toast.dart:91` and `:180` hardcode `label: "OK"` for **every** error toast, including the new privacy-launch failure path (`register_screen.dart:85,89`). Abstract standards explicitly flag `OK`/generic labels; the product is RU-only and the prototype uses task-specific actions such as «Вернуть» and «Повторить».
- **[WARNING] Raw exception text reaches UI.** `register_screen.dart:66` (`'Ошибка регистрации: $e'`), `login_screen.dart:48,85`, and upstream `auth_notifier.dart:179,223` interpolate raw exception objects into user-visible copy. This contradicts the phase's own "only stable codes cross into copy" boundary and can surface URLs or provider/transport text. Note: this is **inherited** from phase 18/19 (git blame: `5b84348` phase-23 commit only added the privacy link), but `register_screen.dart` is a phase-23-touched file and the privacy failure route goes through the same `showErrorToast` helper.
- **[WARNING] Internal governance markers embedded in store-facing copy.** `mobile/fastlane/metadata/android/en-US/full_description.txt:1`, `short_description.txt:1`, `mobile/fastlane/metadata/ios/en-US/description.txt:1-2` begin with `DRAFT — CHERNOVIK, requires owner/store sign-off. BLOCKED.` and iOS copy includes `Phase 20 D-07` entitlement jargon in the description body. These are drafts awaiting sign-off (intentional per 23-05), but if pasted verbatim the store listing shows internal notes to users. Fix: keep markers in a sidecar/README, not in the description field body.

### Pillar 2: Visuals (2/4)

**Passing evidence**
- Dark theme is forced app-wide: `main.dart:57-61` sets both `theme:` and `darkTheme:` to `AppTheme.dark`. Tokens reproduce the prototype palette exactly (`theme.dart:9-87` vs prototype `:13-22`).
- **No bottom navigation**: `mobile/lib/app/router.dart` uses plain `GoRoute` entries only — no `StatefulShellRoute`/`NavigationBar` widget. The only `NavigationBarThemeData` in the codebase is an unused theme stub (`theme.dart:410-425`), and `server_pool_screen.dart:65` documents the router-swap decision. Matches locked D-16 / prototype (which contains no `<nav>`/tabbar markup).
- Clear focal point and hierarchy on main/shop screens: headline, connect panel, ping-colored status tokens (`theme.dart:89-126`). Settings rows pair icons with text and carry `Semantics` labels (`profile_sheet.dart:161-171`, `reset_row.dart:43-56`).

**Findings**
- **[WARNING] Two conflicting toast languages.** `error_toast.dart:22-100` uses `AppTheme.red` full-bleed background + `AppTheme.bg` foreground + a bordered rounded rectangle; `error_mapping.dart:129-150` uses a bare `SnackBar` inheriting theme `snackBarTheme` (`theme.dart:370-385`, `surface3` background, `lime2` action). The prototype specifies a single dark translucent surface with a **3 px left status rail** and a distinct `.act` underlined action (prototype `:258-264`). The captive-portal toast (a warning) renders with no amber rail or icon, so its visual severity is indistinguishable from an info toast.
- **[WARNING] Privacy link hit target.** `register_screen.dart:183-192` places an `InkWell` around a 12 px `bodySmall` `Text` with **no padding, no `Semantics`, no `Tooltip`**. Effective target is roughly the text line height (~16 px), well under the 48×48 dp guideline. It is also the only phase-23-new interactive control.
- **[WARNING] No leading affordance on the privacy row** — the prototype's auth screen uses a dedicated `.auth-switch` button with generous height (`:334`, `.btn` height 54 px) for its equivalent secondary action; the new link is visually subordinate `bodySmall` dim text with only an underline, making a legally relevant action easy to miss.
- Informational: `AppTheme.dim` was intentionally changed from prototype `#6f8272` to `#829486` for WCAG AA (`theme.dart:57-63`). Justified deviation; noted for completeness.

### Pillar 3: Color (3/4)

**Passing evidence**
- All UI colors are named tokens on `AppTheme` (`theme.dart:9-87`, 32 distinct `Color(0x…)` literals, all centralized); **zero hardcoded colors in UI files outside `theme.dart`** (grep over screens/widgets/error_toast/register returned none). Palette hexes match the prototype token-for-token.
- Accent usage is restrained (counts over audited UI files): `AppTheme.lime` 4, `AppTheme.lime2` 1, `AppTheme.teal` 5, `AppTheme.red` 6, `AppTheme.surface3` 3, `AppTheme.dim` 2. No >10-element accent overuse; dark neutral surfaces dominate (consistent with a 60/30/10-like distribution).

**Findings**
- **[WARNING] Red used as a full background fill.** `error_toast.dart:29-33,113-117` paints the entire snackbar `AppTheme.red` with dark foreground. In the prototype, red is a **status accent** applied as a 3 px left border on a dark surface (`.toast.err{border-left-color:var(--red)}`, prototype `:260`), never a large fill. The full-bleed banner overpowers the dark UI and breaks the established accent hierarchy.
- **[WARNING] Warning token unused where it matters most.** `AppTheme.amber` (`theme.dart:42-43`) is defined as the warning/ping color but has **0 usages** in the new captive-portal UI — the one new warning state renders with a neutral `surface3` background. The prototype reserves amber for `.toast.warn`.
- Informational: `error_toast.dart` error foreground `AppTheme.bg` on `AppTheme.red` is approximately 6:1 for bold text (passes AA), so the issue is hierarchy, not contrast.

### Pillar 4: Typography (3/4)

**Passing evidence**
- All three prototype faces are wired: `fontBody` Manrope, `fontDisplay` Unbounded, `fontMono` JetBrains Mono (`theme.dart:80-87`), applied through a coherent `TextTheme` (`:273-364`). Headline/body/label roles are used consistently in the audited screens.

**Findings**
- **[WARNING] Unmanaged type scale.** `theme.dart` declares 11 distinct sizes (10, 12, 14, 16, 17, 18, 20, 22, 24, 28, 32 px) and 4 weights (w400, w600, w700, w800) — abstract standards flag >4 sizes / >2 weights. This is **inherited from the prototype verbatim** (prototype uses the same range and weights), so it is not a phase-23 regression; recorded because no UI-SPEC exists to freeze a smaller scale.
- **[WARNING] Competing toast typography.** `error_toast.dart:74-81,163-169` overrides with explicit `fontFamily: AppTheme.fontBody, fontWeight: FontWeight.w700` and no size (Material default 14), while the theme's `snackBarTheme.contentTextStyle` (`theme.dart:374-379`) also specifies 14 w700 and connection toasts use that. Two duplicate builders (`_show` and `_buildSnackBar`) produce the same widget from different code paths — same visible type today, but no single source of truth.
- Minor: privacy link uses `bodySmall` (12 px / `dim`), the lowest-emphasis style, for a consent action — see Visuals.

### Pillar 5: Spacing (3/4)

**Passing evidence**
- Spacing is on a clean 4 px grid in the audited files: `SizedBox(height:)` uses 2, 8, 12, 16, 24, 32; `EdgeInsets.all` uses 16, 20, 24. No arbitrary `[Npx]`/`[Nrem]` values.
- Button/input radii (14 px) match the prototype `.btn`/`.input` radius exactly; card radius 18 matches `--r`.

**Findings**
- **[WARNING] New control has no spacing treatment.** The privacy `InkWell` (`register_screen.dart:183-192`) wraps text directly — no vertical/horizontal padding, so both its tap target and its optical spacing against the preceding card (`SizedBox(height: 24)` at `:168`) are weaker than every other interactive row. Fix: `Padding(padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4))` plus a min-size constraint.
- **[WARNING] Mixed undocumented scale.** Radii 12/14/16/18/999 and paddings 14/16/20/24 coexist without a documented spacing contract; e.g. `profile_sheet.dart:67` uses `fromLTRB(20,16,20,24)` while `register_screen.dart:105` uses `EdgeInsets.all(24)`. Consistent enough to read as intentional, but not verifiable without a UI-SPEC.
- Minor: prototype toast padding is `11px 13px` (`:259`); Material `SnackBar` defaults are used instead, so toast inset/padding is not contract-matched.

### Pillar 6: Experience Design (2/4)

**Passing evidence**
- Captive-portal flow is genuinely well engineered: real `generate_204` probe with redirects disabled (`captive_portal_probe.dart:49-66`), strict `302`→`http://` classification with fail-open (`:68-98`), generation + connected-phase guards, D-15 debounce cancellation, awaited real `disconnect()`, exactly one toast with a real `retryLastAction()` callback and no auto-reconnect (`connection_notifier.dart:367-407`). Kill switch is never toggled.
- Error mapping is fail-closed and leak-free (`api_error_map.dart:27-72`; `connectionErrorFields` restricted to `code`/`state`/`durationMs` at `error_mapping.dart:114-123`).
- AuthForm has explicit loading/disabled states (`auth_form.dart:128,159,200,252,269-273,300,313`). Destructive actions get confirmation dialogs (`reset_row.dart:71-86`, `logout_row.dart:71-83`); device removal offers an undo action (`devices_sheet.dart:102-105`). Empty state «Нет устройств» exists (`devices_sheet.dart:189`).
- Crash reporter is a deliberate no-op per the owner's blocking-human gate (`crash_reporter.dart:38-56`, 23-04 summary): no SDK/DSN, two-name whitelist, emit only from guarded transitions. Correct by contract; no UI is expected for it.

**Findings**
- **[BLOCKER] Battery explanation and requester are unreachable.** Repo-wide grep shows `batteryOptimizationExplanation` only in `battery_optimization.dart:16-17` and its unit test; `batteryOptimizationRequesterProvider` only in the module and test. No screen calls `request()`. The settings column `profile_sheet.dart:82-91` contains AutoConnect, Referral, NotificationStatus, NetworkStatus, Reset and Logout rows — no battery row. A user cannot act on the battery feature at all. (The adjacent `NotificationStatusRow` at `:176-229` is the exact pattern to copy.)
- **[BLOCKER] ARTEMIDA retry interval never surfaces.** `ConfigRepositoryException.retryAfterSec` (`config_repository.dart:22`) has no reader outside its own constructor/assignment; `retryAfterToast` has no production caller. Rate-limited users get no wait-time guidance and no way to distinguish a temporary 429 from a terminal failure.
- **[WARNING] No global Flutter error boundary.** No `FlutterError.onError`, `ErrorWidget.builder` or `runZonedGuarded` anywhere in `mobile/lib` (grep: 0 hits). Framework/render errors still fall back to Flutter's red error screen — notable because phase 23 invested in a crash-reporting seam that is intentionally silent.
- **[WARNING] Privacy failure has no recovery affordance** beyond the dismiss-only «OK» action (`register_screen.dart:84-90` → `error_toast.dart:180-186`). A transient launcher failure offers no «Повторить».
- Informational: external/manual items (real captive WiFi, dnsleaktest, Play/TestFlight submission, DSN, NFR-04 measurement) are correctly recorded as BLOCKED in the summaries/checklist and are not simulated — no fabricated UI state was found.

---

## Registry Safety

Not applicable: `components.json` absent (no shadcn initialization) and no UI-SPEC registry table. No third-party blocks checked.

---

## Files Audited

**Implementation (UI-bearing):**
- `mobile/lib/app/theme.dart` — tokens, dark theme, snackBar/navigationBar themes
- `mobile/lib/main.dart` — `MaterialApp.router` theme wiring
- `mobile/lib/app/router.dart` — route/navigation structure (bottom-nav check)
- `mobile/lib/core/vpn/error_mapping.dart` — locked RU copy, toast renderer, retry copy
- `mobile/lib/core/vpn/connection_notifier.dart` — captive-portal FSM path, error emit path
- `mobile/lib/core/vpn/captive_portal_probe.dart` — real generate_204 probe
- `mobile/lib/core/vpn/config_repository.dart` — body-error-first parsing, retry field
- `mobile/lib/core/api/api_error_map.dart` — ARTEMIDA wire-code mapper
- `mobile/lib/core/settings/battery_optimization.dart` — explanation + requester seam
- `mobile/lib/core/crash/crash_reporter.dart` — no-op seam (no UI, confirmed)
- `mobile/lib/features/auth/screens/register_screen.dart` — privacy link row
- `mobile/lib/features/auth/screens/login_screen.dart` — raw exception copy check
- `mobile/lib/features/auth/widgets/auth_form.dart` — loading/disabled states
- `mobile/lib/features/auth/widgets/error_toast.dart` — toast surfaces, «OK» labels
- `mobile/lib/features/profile/profile_sheet.dart` — settings row inventory
- `mobile/lib/features/profile/settings/reset_row.dart`, `logout_row.dart` — confirmation patterns
- `mobile/lib/features/profile/devices/devices_sheet.dart` — empty/undo states
- `mobile/lib/features/servers/server_pool_screen.dart` — no-bottom-nav contract note
- `mobile/lib/features/shop/shop_screen.dart`, `mobile/lib/features/subscription/providers.dart` — stable notice allowlist
- `mobile/lib/core/auth/auth_notifier.dart` — raw exception copy origin

**Context / contract:**
- `23-CONTEXT.md`, all six `23-NN-SUMMARY.md`, `23-TESTERS-CHECKLIST.md`
- `.planning/seeds/prototype-mobile-client.html` (tokens `:13-22`, toast `:258-264`, auth screen, screens inventory)
- `mobile/fastlane/metadata/**`, `mobile/ios/Runner/PrivacyInfo.xcprivacy`, `mobile/LICENSES/GPL-3.0-NOTICE`

**Explicitly not audited as UI:** `.github/workflows/*`, fastlane Ruby templates, libbox Go/Swift shims (no rendered surface; source-only by 23-01/23-05 design).

---

*Phase: 23-Hardening & Release*
*Audit type: static code only — no screenshots, no browser interaction, no rendered-pixel verification.*
