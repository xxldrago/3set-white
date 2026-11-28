# Phase 23: Hardening & Release — Research

**Researched:** 2026-11-29
**Domain:** Flutter/Go mobile VPN hardening, BFF error contracts, store release engineering
**Confidence:** MEDIUM (source-level paths HIGH where probed locally; external/credentials items LOW/BLOCKED)

<user_constraints>
## User Constraints (from CONTEXT.md)

### Locked Decisions
- **D-01:** DNS в конфиге мобильного клиента (`lib/mobile-config.ts`) переводится на **IPv4-only 1.1.1.1 / 1.0.0.1**; IPv6 DNS (`fdfe:dcba:9876::2`) убирается. Бэкенд остаётся единственным источником конфига (D-01/D-08 фазы 20), клиент не собирает DNS сам. — **Reversibility:** costly — меняется опубликованный контракт конфига и поведение реального туннеля; откат требует повторной проверки DNS-утечек на устройстве.
- **D-02:** Captive portal обнаруживается **реальным HTTP-пробом через туннель** (generate_204); при `302` на non-HTTPS → FSM `disconnect` + тост «Авторизуйтесь в Wi-Fi». Никакой симуляции портала и фейкового `302`. — **Reversibility:** costly — меняется поведение FSM/туннеля; откат требует нативной и FSM-верификации.
- **D-03:** При обнаружении портала: `disconnect` → `idle`, тост «Авторизуйтесь в Wi-Fi» и кнопка «Повторить» → обычный `connect`. **Авто-реконнект не делается** (иначе гонка с D-15 фазы 20 и циклы). Kill switch остаётся всегда включённым (D-09 фазы 20). — **Reversibility:** costly — публичное поведение безопасности и FSM.
- **D-04:** Граница проверки: автоматизируются только конфиг-юниттесты (IPv4-only, отсутствие IPv6 DNS) и FSM-юниттесты детекта/notify; реальный `dnsleaktest.com` и captive portal — **manual-only UAT** на устройстве с живым туннелем. — **Reversibility:** reversible — тестовая стратегия, без миграции.

### the agent's Discretion
- Порядок и формулировки остальных задач фазы 23 определяет research/планировщик с учётом внешних блокеров; пользователь обсудил только VPN/DNS.

### Deferred Ideas (OUT OF SCOPE)
- Авто-реконнект после captive portal — отклонён пользователем (D-03) из-за гонки с D-15 фазы 20.
- Фейковый DNS-leak/CI probe через внешний сайт — отклонён (D-04).
- Toggle kill switch — отклонён ранее (D-01 фазы 22), не пересматривается.
- Невыбранные для обсуждения зоны фазы 23 не являются новыми фичами; они остаются задачами фазы, но их реализация зависит от внешних блокеров и будет уточнена research.
</user_constraints>

## Project Constraints (from AGENTS.md)

Extracted actionable directives (authority equal to locked decisions):
- **Stack frozen:** Node 24, Next.js 16.3.7, Telegraf 4.16.3, Prisma v7 (never v8 RC), TypeScript ~5.9. AGENTS.md §"What NOT to Use" rejects NestJS/tRPC, MongoDB, serverless, `next-pwa`, TS 7. `[VERIFIED: AGENTS.md:32-108]`
- **Secrets discipline:** `ARTEMIDA_API_KEY`, Platega secrets, SSH/root passwords only in env/secrets; never commit; config/link/token never logged. `[VERIFIED: AGENTS.md:38-58; .planning/phases/20-vpn-core-connect-fsm-10-days/20-CONTEXT.md:46]`
- **Next.js agent rule:** read `node_modules/next/dist/docs/` guide before writing Next code; deprecation notices apply. `[VERIFIED: AGENTS.md:169-173]`
- **GSD workflow enforcement:** file edits only through GSD commands; do not edit repo directly outside a GSD workflow. `[VERIFIED: AGENTS.md:146-156]`
- **Single server / HTTPS:** `dash.3set.online`, Nginx TLS termination for webhooks. `[VERIFIED: AGENTS.md:40-58]`
- **API discipline:** retry 429/502/503 with `Retry-After`; trial cannot renew/upgrade; permanent delete has no refund; branch on stable codes, never provider text. `[VERIFIED: AGENTS.md:38-51; lib/artemida.ts:8-12]`
- **Config:** `.planning/config.json` has `commit_docs: true`, `workflow.nyquist_validation: true`, `workflow.security_enforcement: true`, `security_asvs_level: 1`, `human_verify_mode: "end-of-phase"`. `[VERIFIED: .planning/config.json]`
- **Git hygiene:** at research start the branch was `ahead 178` with ~44 unrelated modified files; commit **only** RESEARCH.md, never `git add -A`. During research a concurrent process committed and pushed those unrelated edits as `526a42a`; the research commit `300b1d3` contains only this file and is `ahead 1` at handoff. `[VERIFIED: git status -sb / git log -1 --stat, 2026-11-29]`

<phase_requirements>
## Phase Requirements

| ID | Description | Research Support |
|----|-------------|------------------|
| 23.1 | ARTEMIDA Error Handling — 401/402/409/429/502/503 + Retry-After → UI/retry | §Open Questions #3; `lib/artemida.ts:22-30,91-113`; `app/api/mobile/config/route.ts:37-40,77-87`; `mobile/lib/core/vpn/config_repository.dart:51-71`; `error_mapping.dart:12-92` |
| 23.2 | Captive Portal Detection — HTTP 302 → non-HTTPS → disconnect + toast | §Open Questions #2; `connected_stats.dart:38-59` (real tunnel HTTP seam); `connection_notifier.dart:119-132,541-560` |
| 23.3 | IPv6/DNS Leak Test — IPv4-only 1.1.1.1, verify on dnsleaktest.com | §Open Questions #1; `lib/mobile-config.ts:43-56,90-99`; local `libbox.CheckConfig` probe; `tests/unit/mobile-config-route.test.ts:211-217` |
| 23.4 | Battery Optimization — Android unrestricted, iOS background modes | §Open Questions #4; `mobile/android/app/src/main/AndroidManifest.xml:3-12`; `mobile/ios/Runner/Runner.entitlements` |
| 23.5 | Privacy Policy — publish at 3set.online/privacy, link in console + app | §Open Questions #5; `nginx/3set-landing.conf:15-17`; `landing/privacy/index.html`; `register_screen.dart:136` |
| 23.6 | GPL-3.0 Compliance — source offer, dynamic linking, license file | §Open Questions #5; `.planning/research/PITFALLS.md:14`; phase 19/20 threat registers |
| 23.7 | CI/CD Android — AAB → Play Internal | §Open Questions #6; no `.github/` present; Flutter CD docs |
| 23.8 | CI/CD iOS — IPA → TestFlight via fastlane | §Open Questions #6; iOS entitlement D-07 blocker; `fastlane` not installed |
| 23.9 | Crash Reporting — Sentry/Crashlytics + connect_success/payment_complete | §Open Questions #7; no Firebase (D-08), no DSN; Sentry docs |
| 23.10 | Internal Testing — 5 testers Android + iOS | §Open Questions #8; external-only blocker |
| 23.11 | App Store Metadata — screenshots, privacy manifest, data safety | §Open Questions #8; external-only blocker, source templates possible |
| 23.12 | Version Bump — pubspec + package.json sync, tag mobile/v2.0.0 | §Open Questions #8; `mobile/pubspec.yaml:7`, `package.json:3` |
</phase_requirements>

## Summary

Phase 23 splits cleanly into two halves. The **source-level half is fully plannable now**: (a) change the backend-built TUN config to IPv4-only DNS and add the missing `hijack-dns` route rule; (b) add a real `generate_204` probe through the tunnel and a new FSM branch that disconnects, shows a fixed Russian toast with a real «Повторить» callback, and never auto-reconnects; (c) extend the already-present stable-code envelope to cover the ARTEMIDA 401/402/409/429/502/503 family including `Retry-After`; (d) add Android battery-optimization permission plumbing and source-level privacy/GPL artifacts; (e) create CI/CD + metadata + version-bump scaffolding. The **external half is blocked**: device-only UAT, store credentials, iOS entitlement approval, legal sign-off, Sentry DSN and package legitimacy, five testers, and git push (branch is 178 commits ahead).

The key technical discovery is that the current config declares explicit `dns_address` values but has **no `hijack-dns` route rule**, and its `dns.servers` use the `local` resolver, which can answer AAAA and leak IPv6 DNS despite an IPv6-less intent. A local `libbox.CheckConfig` probe against the real sing-box v1.14.4 module confirmed the exact replacement schema: new-format UDP servers use `server`/`server_port` (not `address`), require `detour` to force queries through the paid outbound (new UDP servers dial DIRECT by default), and accept `strategy: "ipv4_only"` plus `dns_address: ["172.18.0.2"]` with an `hijack-dns` rule. CheckConfig acceptance is schema-only — it accepted an IPv6 `dns_address`, so the "no IPv6 DNS" assertion must be a unit test, not `CheckConfig`.

**Primary recommendation:** Plan the source-level tasks as atomic commits with unit tests; mark every store/device/legal/DSN-dependent acceptance as an explicit BLOCKED external item, never as simulated completion.

## Architectural Responsibility Map

| Capability | Primary Tier | Secondary Tier | Rationale |
|------------|-------------|----------------|-----------|
| IPv4-only DNS config | API / Backend (`lib/mobile-config.ts`, `/api/mobile/config`) | Database/Storage (none); native iOS fallback mirror only | Phase 20 D-01/D-08: backend is sole config source; client never assembles config. iOS native fallback must be aligned or IPv6 DNS survives when options are absent. |
| Captive-portal probe + FSM reaction | Browser / Client (Dart `ConnectionNotifier`) | API / Backend (none) | Probe is a real HTTP request through the live TUN; FSM already owns disconnect/toast/retry. No native VPN code change needed. |
| ARTEMIDA error map / Retry-After | API / Backend (`lib/artemida.ts`, BFF routes) | Browser / Client (toast mapping) | Stable codes are produced server-side; client only maps stable wire codes to fixed RU copy. |
| Battery optimization | Browser / Client + native Android manifest/channel | iOS (NE extension process) | Android requires an OS permission request; iOS NE packet tunnel already runs as a separate background process. |
| Privacy policy / GPL source offer | CDN / Static (`3set.online/privacy`) | Browser / Client (in-app link + license notice) | Web page already served; legal sign-off and source-offer host are external. |
| CI/CD AAB → Play, IPA → TestFlight | CDN / Static (CI workflow artifacts) | External stores | No credentials in repo; workflows are source-level only. |
| Crash reporting + custom events | Browser / Client (`CrashReporter` seam) | External dashboard | DSN and package approval are external; a no-op provider keeps events honest until then. |
| Store metadata / internal testing / version + tag | External (Play/App Store/TestFlight) | Source-level metadata/version files | Real submissions and five testers cannot be produced in this environment. |

## Standard Stack

No new runtime dependency is required for the source-level tasks. Versions below are locally verified; packages proposed only for blocked tasks are marked accordingly.

### Core
| Library | Version | Purpose | Why Standard |
|---------|---------|---------|--------------|
| Flutter / Dart | `Flutter 3.50.1`, `Dart 3.14.0` (local `flutter --version`, 2026-11-29) | Mobile client + `flutter test` | Already the project toolchain; `mobile/pubspec.yaml` declares `sdk: ^3.14.0` `[VERIFIED: mobile/pubspec.yaml:5-8]` |
| sing-box / libbox shim | `v1.14.4` (pinned in `mobile/native/libbox_shim/go.mod`) | TUN config validation + tunnel | D-08 phase 20; own C-shared shim + ffigen, no community package `[VERIFIED: mobile/native/libbox_shim/go.mod:5-7]` |
| Next.js / Node | `16.3.7` / Node 24 LTS | BFF `/api/mobile/config`, stable-code responses | AGENTS.md frozen stack `[VERIFIED: AGENTS.md:32-36]` |
| vitest | `5.0.3` | Backend unit tests (`tests/unit/mobile-config-route.test.ts`) | Existing harness `[VERIFIED: package.json devDependencies; vitest.config.ts:1-10]` |
| Go toolchain | `go1.26.3 darwin/arm64` (local probe) | `libbox.CheckConfig` validation of candidate config | Used this session to verify the DNS schema `[VERIFIED: local probe, 2026-11-29]` |

### Supporting
| Library | Version | Purpose | When to Use |
|---------|---------|---------|-------------|
| `sentry_flutter` | `[ASSUMED]` — not installed, no approved version | Crash reporting + `connect_success`/`payment_complete` | Only after DSN + `checkpoint:human-verify` (pub.dev outside the legitimacy seam). No Firebase project exists (Phase 22 D-08), so Crashlytics is not viable. |
| `fastlane` (Ruby gem) | `[ASSUMED]` — not installed (`command -v fastlane` → missing) | Play Internal / TestFlight upload | CI artifacts only; execution blocked on credentials and signing material |
| `url_launcher` | `^6.3.3` (already in `mobile/pubspec.yaml`) | In-app privacy / GPL source-offer links | Use existing dependency; no new package `[VERIFIED: mobile/pubspec.yaml]` |

### Alternatives Considered
| Instead of | Could Use | Tradeoff |
|------------|-----------|----------|
| Sentry | Firebase Crashlytics | Rejected: no Firebase project/credentials (Phase 22 D-08); adding Firebase is a new external dependency. `[CITED: docs.sentry.io/platforms/dart/guides/flutter/usage]` |
| Real `generate_204` probe | Fake `302` / simulated portal | Rejected by D-02/D-04 — simulation is explicitly forbidden. |
| IPv6 DNS removal via client-side filter | Backend config only | Rejected: D-01 phase 20 says backend is sole config source; client-side filtering would diverge contract from real tunnel. |
| `address` field for UDP DNS server | `server` + `server_port` | `address` is rejected by the real parser: `decode config: dns.servers[0].address: json: unknown field "address"` `[VERIFIED: local CheckConfig probe, 2026-11-29]` |

**Installation:** None for source-level tasks. Do not run `npm install`, `flutter pub add`, or `gem install` in this phase without a `checkpoint:human-verify` task.

**Version verification:** No new npm/PyPI/crates package is proposed. Existing versions verified this session by local commands (`flutter --version`, `dart --version`, `go version`, `npm` versions from `package.json`) and by reading `mobile/pubspec.yaml` / `mobile/native/libbox_shim/go.mod`.

## Package Legitimacy Audit

No npm/pypi/crates package is installed by this phase, so the Package Legitimacy Gate is **not applicable** to a registry install. The seam does not cover pub.dev or RubyGems; per CONTEXT established pattern, any pub package install requires a human-verify checkpoint.

| Package | Registry | Age | Downloads | Source Repo | Verdict | Disposition |
|---------|----------|-----|-----------|-------------|---------|-------------|
| `sentry_flutter` | pub.dev | unknown | unknown | unknown | UNVERIFIED (`[ASSUMED]`, pub.dev outside seam) | BLOCKED — no DSN; planner must add `checkpoint:human-verify` before any install |
| `fastlane` | RubyGems | unknown | unknown | unknown | UNVERIFIED (RubyGems outside seam) | Source-level Gemfile only; no `gem install` in this phase |

**Packages removed due to SLOP verdict:** none (no registry install proposed).
**Packages flagged as suspicious [SUS]:** none.
**Packages requiring human verification:** `sentry_flutter` (only when the DSN blocker is lifted).

## Architecture Patterns

### System Architecture Diagram

```
[User device: Flutter app]
        |
        | tap Connect
        v
[ConnectionNotifier FSM] --(1) ping/select--> [Server pool / Drift cache]
        |                                          |
        | (2) GET /api/mobile/config?serverId      |
        v                                          v
[BFF config route] --JWT + active key--> [ARTEMIDA subscription links]
        |                                          |
        | (3) complete sing-box TUN JSON            | stable codes + Retry-After
        v                                          v
[libbox C-shared shim / sing-box 1.14.4]     [Dart error map -> fixed RU toasts]
        |
        | (4) TUN up, all traffic through paid outbound, IPv4-only DNS
        v
[Real HTTP generate_204 probe] --302 to http://--> [Captive-portal branch]
        | 204 / no portal                              |
        |                                              v
        v                                    [FSM disconnect -> idle
[Connected panel: IP, traffic]               toast «Авторизуйтесь в Wi-Fi»
                                             + real «Повторить» callback]
                                                       |
                                                       +--> manual connect (NO auto-reconnect)

[External release boundary]
[GitHub Actions] --AAB--> Play Internal   [GitHub Actions/macOS] --IPA+fastlane--> TestFlight
        ^ credentials/secrets outside repo        ^ iOS packet-tunnel entitlement (BLOCKED)
[CrashReporter seam] --connect_success/payment_complete--> Sentry DSN (BLOCKED)
[3set.online/privacy] + GPL source offer -- legal sign-off (BLOCKED)
```

### Recommended Project Structure

```
lib/mobile-config.ts                    # MODIFY: IPv4-only DNS + hijack-dns route rule
app/api/mobile/config/route.ts          # UNCHANGED contract (stable codes + Retry-After already present)
tests/unit/mobile-config-route.test.ts  # MODIFY: assert IPv4-only, no IPv6 DNS
mobile/native/libbox_shim/main_test.go  # MODIFY: update fullTUNConfig DNS vector
mobile/ios/PacketTunnel/PacketTunnelProvider.swift  # MODIFY: fallback DNS mirrors IPv4-only
mobile/lib/core/vpn/captive_portal_probe.dart      # NEW: real HTTP probe + injectable client
mobile/lib/core/vpn/connection_notifier.dart       # MODIFY: captive branch + debounce cancel
mobile/lib/core/vpn/error_mapping.dart             # MODIFY: captivePortal code + fixed toast
mobile/lib/core/vpn/config_repository.dart         # MODIFY: body codes + Retry-After
mobile/lib/core/api/api_error_map.dart             # NEW: shared stable-code mapping for 401/402/409/429/502/503
mobile/lib/core/crash/crash_reporter.dart          # NEW: interface + no-op provider + two events
mobile/android/app/src/main/AndroidManifest.xml    # MODIFY: REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
mobile/android/app/src/main/kotlin/.../             # MODIFY: battery permission channel (additive)
mobile/lib/core/settings/battery_optimization.dart # NEW: Dart wrapper + user explanation
mobile/lib/features/auth/screens/register_screen.dart # MODIFY: real privacy link
mobile/LICENSES/                                    # NEW: GPL notice + source offer text
.github/workflows/android.yml, ios.yml               # NEW: source-level CI (blocked at runtime)
mobile/android/fastlane/, mobile/ios/fastlane/      # NEW: Fastfile/Appfile/Gemfile templates
```

### Pattern 1: Backend-owned IPv4-only TUN config (D-01 preserved)

**What:** Replace `dns.servers` local resolver with two UDP Cloudflare servers, force them through the selected outbound with `detour`, add `ipv4_only` strategy, keep a single IPv4 hijack address, and insert `hijack-dns` before the outbound route rule.
**When to use:** Every config build; the client remains opaque.
**Example** (schema values verified by real `libbox.CheckConfig`, 2026-11-29; current values quoted verbatim below):

Current, to be replaced `[VERIFIED: lib/mobile-config.ts:48-55,90-99]`:
```
    address: ["172.18.0.1/30", "fdfe:dcba:9876::1/126"],
    dns_mode: "hijack",
    dns_address: ["172.18.0.2", "fdfe:dcba:9876::2"],
    dns: { servers: [{ type: "local", tag: "local" }], final: "local" },
    route: chosenTag
      ? { rules: [{ outbound: chosenTag }], final: chosenTag }
      : { final: "direct" },
```

Target shape (proposed):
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
- `dns_address: ["172.18.0.2"]` — IPv6 `fdfe:dcba:9876::2` removed; TUN `address` keeps its IPv6 entry so the always-on kill switch still routes `::/0`.
- `detour` is required: new UDP DNS servers dial DIRECT by default; without it queries bypass the paid outbound. `[CITED: https://sing-box.sagernet.org/configuration/dns/server/udp/]`
- `hijack-dns` is required when `dns_address` is explicit. `[CITED: https://sing-box.sagernet.org/configuration/inbound/tun/]`
- `strategy: "ipv4_only"` is a `dns` field in 1.14. `[CITED: https://sing-box.sagernet.org/configuration/dns/]`

**Verification evidence** — real `libbox.CheckConfig` on sing-box v1.14.4 (temp Go probe, 2026-11-29, module cache, no repo edit):
```
current-local-dns (control): <nil>
ipv4-udp-cf-detour: <nil>
ipv4-udp-cf-no-detour: <nil>
ipv4-udp-cf-wrong-address-key: decode config: dns.servers[0].address: json: unknown field "address"
ipv4-dns + hijack rule: <nil>
ipv4-dns + NO hijack rule: <nil>
ipv4-dns + hijack rule + IPv6 dns_address: <nil>
local dns + ipv4-only dns_address: <nil>
```
Schema-only: `CheckConfig` accepted the IPv6 `dns_address` case and the no-hijack case, so assertions must be explicit unit tests (D-04).

### Pattern 2: Real captive-portal probe wired into the existing FSM

**What:** After a genuine tunnel-up transition, run a real HTTP GET to `http://connectivitycheck.gstatic.com/generate_204` with redirects disabled. A `302` whose `Location` is non-HTTPS triggers the existing disconnect path; the toast carries a real retry callback.
**When to use:** Only while `connected` and only from the FSM generation that owns the live tunnel.
**Example skeleton** (all enum/copy values quoted verbatim from source below):

Verbatim stable vocabulary `[VERIFIED: mobile/lib/core/vpn/error_mapping.dart:12-32]`:
```
enum ErrorCode {
  permissionDenied("permission_denied"),
  revoked("revoked"),
  authFailed("auth_failed"),
  noActiveKey("no_active_key"),
  unreachable("unreachable"),
  configInvalid("config_invalid"),
  coreStopped("core_stopped"),
  cancelled("cancelled"),
  networkChanged("network_changed"),
  killSwitchNotice("kill_switch_notice");
```

Verbatim toast seam `[VERIFIED: mobile/lib/core/vpn/error_mapping.dart:121-129]`:
```
      action: toast.retry
          ? SnackBarAction(
              label: "Повторить",
```

Verbatim FSM retry seam `[VERIFIED: mobile/lib/core/vpn/connection_notifier.dart:555-560]`:
```
  Future<void> retryLastAction() async {
    final tab = _lastTab;
    if (tab == null) return;
    final serverId = _lastServerId;
    await connect(tab, auto: serverId == null, manualServerId: serverId);
  }
```

Verbatim FSM phases `[VERIFIED: mobile/lib/core/vpn/connection_state.dart:11-28]` (code examples below use `ConnPhase.connected`, `idle`):
```
enum ConnPhase {
  /// No tunnel. Button: «Подключить».
  idle,

  /// Phase-19 server selection (ping) in flight.
  pinging,

  /// Backend `/config` fetch + native tunnel start in flight. Button: «Подключение…».
  connecting,

  /// Native bridge reported the tunnel is up. Button: «Отключить».
  connected,

  /// Native `stop()` is awaited before returning to [idle].
  disconnecting,

  /// A stable error code was mapped; no raw provider/config text is carried.
  error;
}
```

Verbatim payment success gate `[VERIFIED: mobile/lib/core/payment/payment_flow.dart:19-21,29]` (used by the `payment_complete` event seam):
```
/// Terminal outcome of one purchase attempt. [provisioned] is the ONLY success:
/// `paid`/`provisioning` are not terminal — the key is not issued yet.
enum PaymentOutcome { provisioned, failed, canceled, refunded, timeout }
  bool get isSuccess => outcome == PaymentOutcome.provisioned;
```

Proposed additions (concrete, no new native VPN code):
```dart
// mobile/lib/core/vpn/captive_portal_probe.dart
const captiveProbeUrl = "http://connectivitycheck.gstatic.com/generate_204";
const captiveProbeTimeout = Duration(seconds: 2);
// real HttpClient with followRedirects = false; injectable for unit tests

// in ConnectionNotifier, after the tunnel is genuinely up:
Future<void> _probeCaptivePortal(int generation) async {
  final result = await ref.read(captiveProbeProvider)(...);
  if (generation != _generation || state.phase != ConnPhase.connected) return;
  if (!result.isNonHttpsRedirect) return;          // 302 -> http:// only
  _reconnectDebounce?.cancel();                    // never race D-15
  await disconnect();                              // real native stop -> idle
  ref.read(connectionToastProvider)(ErrorToast(
    "Авторизуйтесь в Wi-Fi", retry: true,
    action: () => unawaited(retryLastAction()),
  ));
}
```
- Reuse the already-proven `dartIoGet` pattern `[VERIFIED: mobile/lib/core/vpn/connected_stats.dart:38-59]`; extend it with `followRedirects = false` and a `Location` field rather than creating a second network stack.
- The real `generate_204` URL convention already exists in the repo `[VERIFIED: mobile/lib/core/ping/libbox_ping_service.dart:9]`: `const String generate204Url = "https://www.gstatic.com/generate_204";` — captives require the **HTTP** variant so a portal can redirect.
- AOSP detection scheme: 204 expected; intercepted networks answer 3xx (or 200 with portal HTML). `[CITED: https://android.googlesource.com/platform/external/libwebsockets.git/+/refs/heads/main/READMEs/README.captive-portal-detection.md]`
- `302 && location startsWith("http://")` implements D-02's "302 на non-HTTPS" literally; no simulated 302 in production.

### Pattern 3: Stable-code ARTEMIDA error envelope (already built server-side)

Verbatim code vocabulary `[VERIFIED: lib/artemida.ts:22-30]`:
```
export type ArtemidaCode =
  | "unauthorized"
  | "payment_required"
  | "conflict"
  | "rate_limited"
  | "bad_gateway"
  | "unavailable"
  | "not_found"
  | "unknown";
```
Verbatim status map `[VERIFIED: lib/artemida.ts:91-113]`: `401→unauthorized`, `402→payment_required`, `409→conflict`, `429→rate_limited`, `502→bad_gateway`, `503→unavailable`, default `unknown`; `invalid_api_key`/`missing_api_key` → `unauthorized`.
Verbatim client gaps `[VERIFIED: mobile/lib/core/vpn/config_repository.dart:51-64]`:
```
        if (error == "no_active_key") {
          throw const ConfigRepositoryException("no_active_key");
        }
        if (error == "server_not_found") {
          throw const ConfigRepositoryException("config_invalid");
        }
      if (status == 401) throw const ConfigRepositoryException("auth_failed");
      if (status == 403) throw const ConfigRepositoryException("no_active_key");
      throw const ConfigRepositoryException("unreachable");
```
The BFF already emits stable body codes plus `Retry-After` `[VERIFIED: app/api/mobile/config/route.ts:37-40,77-87]`:
```
  if (retryAfterSec !== undefined) headers["Retry-After"] = String(retryAfterSec);
```
(summarised body fields, verbatim from `app/api/mobile/config/route.ts:80-82`:)
```
          stale: source.stale,
          ...(source.retryAfterSec !== undefined ? { retryAfterSec: source.retryAfterSec } : {}),
```
Plan: add `mobile/lib/core/api/api_error_map.dart` mapping those wire codes to `ErrorCode` values + `retryAfterSec`, reuse `errorToastFor`, and render a bounded «Повторить через N с» with a real retry action. Never surface provider `message` (the envelope carries one but it is discarded by `ArtemidaError`).

### Anti-Patterns to Avoid
- **Fake portal / fake DNS leak:** no synthetic `302`, no CI call to dnsleaktest.com. Explicitly rejected in D-02/D-04.
- **Client-side config assembly:** never move DNS/server selection into Dart; backend remains the sole source (phase 20 D-01).
- **Auto-reconnect after captive:** rejected by D-03; would race the 500 ms D-15 debounce `[VERIFIED: mobile/lib/core/vpn/connection_notifier.dart:475-479]`.
- **Provider text in UI/logs:** never pass `ArtemidaError.message`, raw `DioException`, or raw HTTP body into toasts; the stable-code map is the only producer of copy.
- **Silent fake success:** crash events must be emitted only from real observed transitions (`connected`, `provisioned`), never from timers or demo flags.
- **Committing store secrets:** Play JSON key, signing keystore, App Store API key, Sentry DSN stay in CI encrypted vars / env. `[CITED: https://docs.flutter.dev/deployment/cd]`

## Don't Hand-Roll

| Problem | Don't Build | Use Instead | Why |
|---------|-------------|-------------|-----|
| sing-box config schema validation | Custom JSON checks for DNS fields | `libbox.CheckConfig` via existing shim (`mobile/native/libbox_shim/main_test.go`) | Real parser catches `address` vs `server` and 1.14 field changes |
| HTTP through tunnel | New socket/proxy stack | Existing `dartIoGet` seam in `connected_stats.dart:47-60` | Already injectable, secret-free, proven with `api.ipify.org` |
| Error copy / toasts | Ad-hoc strings at call sites | `error_mapping.dart::errorToastFor` + fixed copy | Single RU-copy producer; no provider text leakage |
| Retry/backoff | `Timer` loops in UI | `restartBackoffProvider` + FSM generation token | Bounded 1/2/4 s, terminal-code handling already implemented |
| Retry-After parsing | Regex on raw header in Dart | Server-side `parseRetryAfter` in `lib/artemida.ts:115-125` + `retryAfterSec` body field | Already handles seconds and HTTP-date; client only consumes a number |
| Crash SDK init | Firebase project | `CrashReporter` interface with no-op provider | No Firebase (D-08) and no DSN; keeps events honest until approved |
| CI upload scripts | Custom curl to store APIs | fastlane `upload_to_play_store` / `upload_to_testflight` per Flutter CD guide | Credential handling and signing are solved there |
| Privacy page | New web app | Existing `landing/privacy/index.html` + nginx rewrite | Already served at `/privacy` `[VERIFIED: nginx/3set-landing.conf:15-17]` |

**Key insight:** almost every seam Phase 23 needs already exists (stable codes, toasts with real retry, tunnel HTTP probe, CheckConfig, nginx privacy route). The phase is wiring and hardening, not new architecture.

## Common Pitfalls

### Pitfall 1: `address` instead of `server` in UDP DNS server
**What goes wrong:** sing-box 1.12+ UDP DNS server rejects the field. **Why:** new format uses `server`/`server_port`. **How to avoid:** use the verified shape above; add a `CheckConfig` test. **Warning signs:** `decode config: dns.servers[0].address: json: unknown field "address"` (observed this session).

### Pitfall 2: New UDP DNS server dials DIRECT
**What goes wrong:** DNS queries bypass the paid outbound even though `route.final` points at it. **Why:** new UDP server uses a dialer "equivalent to an empty direct outbound by default". **How to avoid:** set `detour: chosenTag`. **Warning signs:** tunnel "connected" but dnsleaktest shows ISP/Cloudflare-from-device rather than exit IP. `[CITED: https://sing-box.sagernet.org/configuration/dns/server/udp/]`

### Pitfall 3: `dns_address` without `hijack-dns` route rule
**What goes wrong:** DNS to `172.18.0.2` is matched by the ordinary outbound rule instead of the DNS module. **Why:** explicit `dns_address` requires a `hijack-dns` rule. **How to avoid:** put `{action:"hijack-dns"}` first in `route.rules`. **Warning signs:** no DNS resolution inside tunnel; CheckConfig still returns `<nil>`, so schema tests alone won't catch it. `[CITED: https://sing-box.sagernet.org/configuration/inbound/tun/]`

### Pitfall 4: iOS native fallback keeps IPv6 DNS
**What goes wrong:** backend config fixed but iOS uses hardcoded `dnsServers: ["172.18.0.2", "fdfe:dcba:9876::2"]` when options are absent. **How to avoid:** update the Swift fallback (or always pass options). **Warning signs:** IPv6 DNS on TestFlight device while Android is clean. `[VERIFIED: mobile/ios/PacketTunnel/PacketTunnelProvider.swift:30]`

### Pitfall 5: `HttpClient` follows the captive redirect
**What goes wrong:** the probe lands on the portal's 200 page and the `302` is never observed. **How to avoid:** `client.followRedirects = false` and inspect status + `Location`. **Warning signs:** probe always reports "no portal".

### Pitfall 6: Captive probe races D-15 reconnect
**What goes wrong:** a queued 500 ms network-change reconnect starts a new tunnel after the captive disconnect. **How to avoid:** cancel `_reconnectDebounce`, bump generation, gate on `state.phase == connected`. **Warning signs:** flapping connect/disconnect loops on portal Wi-Fi.

### Pitfall 7: Treating provider body codes as HTTP statuses
**What goes wrong:** `/api/mobile/config` answers 200 with `{ok:false,error:"rate_limited",retryAfterSec:9}`; a client that only checks HTTP status reports success. **How to avoid:** parse body `error` first, then status. **Warning signs:** connect FSM enters `connected` with no config. `[VERIFIED: app/api/mobile/config/route.ts:77-87]`

### Pitfall 8: Leaking provider text via crash reporting
**What goes wrong:** Sentry breadcrumbs capture config/link/token text. **How to avoid:** emit only event names and stable codes; never attach config, share links, tokens, or raw errors. **Warning signs:** privacy review (NFR-08) fails.

### Pitfall 9: Adding `UIBackgroundModes` to iOS for the packet tunnel
**What goes wrong:** unnecessary entitlement-like declaration; Apple may reject. **Why:** NE packet tunnel runs in its own process and stays active while connected. **How to avoid:** noplist change for background modes; only the existing packet-tunnel entitlement matters. `[CITED: https://developer.apple.com/forums/thread/28010]`

### Pitfall 10: Marking blocked tasks "done" with scaffolding
**What goes wrong:** a workflow file counts as "AAB on Play Console". **How to avoid:** keep acceptance columns explicitly BLOCKED and require human evidence (screenshot/dashboard link).

## Code Examples

Verified patterns from official sources and local code:

### CheckConfig validation (real sing-box v1.14.4)
```go
// Source: local probe /private/var/folders/.../dnsprobe/main.go, run with
// CGO_ENABLED=0 GOPROXY=off go run . on 2026-11-29.
import "github.com/sagernet/sing-box/experimental/libbox"
err := libbox.CheckConfig(string(configJSON)) // <nil> on schema-valid config
```
Official schema references: `[CITED: https://sing-box.sagernet.org/configuration/dns/server/udp/]`, `[CITED: https://sing-box.sagernet.org/configuration/shared/dial/]`, `[CITED: https://sing-box.sagernet.org/configuration/inbound/tun/]`.

### Real tunnel HTTP GET (existing production seam)
```dart
// Source: mobile/lib/core/vpn/connected_stats.dart:47-60 (verbatim pattern)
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
For captive detection set `client.followRedirects = false` and capture `response.headers.value("location")`.

### FSM generation guard (existing production pattern)
```dart
// Source: mobile/lib/core/vpn/connection_notifier.dart:185,203,213
    final generation = ++_generation;
    if (generation != _generation) return;
```
Every new async step in the captive/error paths must repeat these guards.

### Stable-code toast with real retry (existing production pattern)
```dart
// Source: mobile/lib/core/vpn/error_mapping.dart:541-550
    ref.read(connectionToastProvider)(
      toast.retry
          ? ErrorToast(
              toast.message,
              retry: true,
              // IN-01: the snack-bar action re-runs the failed connect.
              action: () => unawaited(retryLastAction()),
            )
          : toast,
    );
```

### Crash event seam (proposed, no new package)
```dart
// connect_success emitted ONLY from the guarded tunnel-up transition;
// payment_complete emitted ONLY from PaymentOutcome.provisioned
// (mobile/lib/core/payment/payment_flow.dart:19-29).
abstract class CrashReporter {
  Future<void> event(String name, {Map<String, Object?> fields = const {}});
}
```
Fields limited to stable codes/durations — no config, token, link, or raw error.

## State of the Art

| Old Approach | Current Approach | When Changed | Impact |
|--------------|------------------|--------------|--------|
| `dns: {servers:[{type:"local"}], final:"local"}` with explicit IPv6 `dns_address` | UDP 1.1.1.1/1.0.0.1 with `detour`, `strategy:"ipv4_only"`, `hijack-dns` rule | sing-box 1.12–1.14 (verified against 1.14.4 this session) | Removes IPv6 DNS leaks; requires new field names |
| Provider message strings in UI | Stable-code envelope + fixed RU copy | Phases 19–22 (AGENTS.md D-19) | No secret/provider leakage; testable |
| Client-side polling of provider status | Webhook-first + idempotent handler | Phase 21 | Phase 23 must not reintroduce polling |
| Firebase Crashlytics as default | Sentry (no Firebase dependency) | Phase 22 D-08 | Requires DSN + human-verify before install |
| Manual store uploads | GitHub Actions + fastlane (Play Internal, TestFlight) | Flutter CD guide (current) | Requires CI encrypted secrets and signing material |

**Deprecated/outdated:**
- `dns.server.address` for UDP servers — use `server`/`server_port`.
- `domain_strategy` in sing-box 1.14 — use `domain_resolver` when outbound servers are domains.
- `next-pwa` / `@ducanh2912/next-pwa` / Prisma v8 RC / TS 7 — frozen out by AGENTS.md.

## Assumptions Log

| # | Claim | Section | Risk if Wrong |
|---|-------|---------|---------------|
| A1 | Cloudflare secondary is `1.0.0.1` (CONTEXT verbatim); `1.0.1.1` in the orchestrator brief is a typo | Open Q1 | Wrong DNS IP → no resolution; planner must use CONTEXT text |
| A2 | `detour` accepts a WireGuard **endpoint** tag for DNS (only tested with an outbound tag in `CheckConfig`) | Open Q1 | WireGuard-pool users lose DNS; needs device UAT |
| A3 | HTTP probe host `connectivitycheck.gstatic.com` is reachable on the target networks | Open Q2 | Probe times out; no portal detection (fails open, no false toast) |
| A4 | Fixed RU copy for rate-limit/payment/conflict errors (`«Повторите через N с»`, etc.) | Open Q3 | Copy mismatch with product voice; confirm at planning checkpoint |
| A5 | Android battery exemption is acceptable under Play policy with a transparent explanation | Open Q4 | Play listing rejection; legal/store sign-off needed |
| A6 | Version sync target is `2.0.0` (pubspec `2.0.0+1`, package.json `2.0.0`) | Open Q8 | Wrong release number/tag; confirm with user |
| A7 | `sentry_flutter` is the crash SDK of choice once unblocked | Open Q7 | Wrong SDK; no Firebase exists so Crashlytics would need a new project |
| A8 | "Dynamic linking + source offer" is sufficient for GPL-3.0 store compliance | Open Q5 | Legal rejection; sign-off is explicitly external |

## Open Questions (RESOLVED/BLOCKED)

### 1. DNS config change — **RESOLVED (source-level), BLOCKED (device UAT)**
- **Evidence:** current values `[VERIFIED: lib/mobile-config.ts:48-55,90-99]` quoted in Pattern 1; iOS fallback `[VERIFIED: mobile/ios/PacketTunnel/PacketTunnelProvider.swift:30]`; Go shim test vector `[VERIFIED: mobile/native/libbox_shim/main_test.go:20-45]` still asserts `dns_address: ["172.18.0.2", "fdfe:dcba:9876::2"]`; current test assertions `[VERIFIED: tests/unit/mobile-config-route.test.ts:211-217]`.
- **Decision:** edit `lib/mobile-config.ts` only for config construction (D-01 preserved): UDP servers `1.1.1.1`/`1.0.0.1` with `detour: chosenTag`, `strategy: "ipv4_only"`, `dns_address: ["172.18.0.2"]`, `hijack-dns` route rule first. Update the iOS Swift fallback and the Go shim test vector to match. Add unit tests asserting no IPv6 DNS string and the exact server addresses.
- **Verification:** local `libbox.CheckConfig` output pasted in Pattern 1. Real `dnsleaktest.com` check and WireGuard `detour` behaviour = **BLOCKED** manual-only UAT (D-04).
- **Note:** use CONTEXT's `1.0.0.1`, not the brief's `1.0.1.1` (A1).

### 2. Captive-portal probe + FSM — **RESOLVED (source-level), BLOCKED (device UAT)**
- **Evidence:** real tunnel HTTP seam `[VERIFIED: mobile/lib/core/vpn/connected_stats.dart:38-59]`; FSM disconnect + toast + retry `[VERIFIED: mobile/lib/core/vpn/connection_notifier.dart:119-132,541-560]`; D-15 debounce `[VERIFIED: mobile/lib/core/vpn/connection_notifier.dart:475-479]`; toast action label `[VERIFIED: mobile/lib/core/vpn/error_mapping.dart:121-129]`.
- **Decision:** add `captive_portal_probe.dart` with injectable GET, `followRedirects = false`, 2 s timeout; detect `302` + non-HTTPS `Location`; call a new FSM method that cancels the debounce, awaits the real native stop, goes `idle`, emits `ErrorToast("Авторизуйтесь в Wi-Fi", retry: true, action: retryLastAction)`. No auto-reconnect, no native VPN changes. Add a new `ErrorCode.captivePortal` wire code.
- **Unit tests:** probe classification (injected 204/302-http/302-https/200/timeout) + FSM transition/toast/action invocation. Real portal: **BLOCKED** manual UAT on captive Wi-Fi.

### 3. ARTEMIDA error map + Retry-After — **RESOLVED (backend seam), PARTIAL (client copy)**
- **Evidence:** `[VERIFIED: lib/artemida.ts:22-30,59-63,91-125]`; `[VERIFIED: lib/servers-source.ts:25-43]`; `[VERIFIED: app/api/mobile/config/route.ts:37-40,66-87]`; client gap `[VERIFIED: mobile/lib/core/vpn/config_repository.dart:51-71]`; stable vocabulary `[VERIFIED: mobile/lib/core/vpn/error_mapping.dart:12-92]`.
- **Decision:** extend Dart with a shared stable-code mapper consuming body `error` and `retryAfterSec` (and `Retry-After` header where available) for `unauthorized`/`payment_required`/`conflict`/`rate_limited`/`bad_gateway`/`unavailable`; map to existing `ErrorCode` values plus bounded retry copy. No provider text in logs/UI. Add unit tests for all six statuses + Retry-After passthrough.
- **BLOCKED:** exact RU strings for `payment_required`/`conflict`/`rate_limited` (A4) — user discussed only VPN/DNS; planner should use a `checkpoint:human-verify` or treat as discretion.

### 4. Battery optimization — **RESOLVED (source-level), BLOCKED (device/policy)**
- **Evidence:** manifest permissions today `[VERIFIED: mobile/android/app/src/main/AndroidManifest.xml:3-12]` (no `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`); iOS entitlement `[VERIFIED: mobile/ios/Runner/Runner.entitlements]` (packet-tunnel-provider present); compile-only NE note `[VERIFIED: mobile/ios/PacketTunnel/PacketTunnelProvider.swift:1-4]`.
- **Decision:** add Android permission + method-channel/Kotlin request with an in-app explanation; do **not** add iOS `UIBackgroundModes` (NE extension already backgrounds). Add unit/widget tests for the explanation + call site; `PowerManager` + NFR-04 (<2%/h) measurement = device-only UAT.
- **BLOCKED:** Play policy justification and physical-device measurement.

### 5. Privacy policy + GPL — **PARTIAL (source possible), BLOCKED (legal/deploy)**
- **Evidence:** page exists `[VERIFIED: landing/privacy/index.html]`, nginx rewrite `[VERIFIED: nginx/3set-landing.conf:15-17]`; stub UI copy `[VERIFIED: mobile/lib/features/auth/screens/register_screen.dart:136]`; GPL risk `[VERIFIED: .planning/research/PITFALLS.md:14]` and recorded blocker `[VERIFIED: .planning/phases/20-vpn-core-connect-fsm-10-days/20-VERIFICATION.md:12-14]`; no root `LICENSE*` file found (`find . -maxdepth 3 -iname 'LICENSE*'` → none).
- **Decision:** source-level — add real `https://3set.online/privacy` link via existing `url_launcher`, add `mobile/LICENSES/` GPL notice + source-offer copy, document dynamic linking. Legal sign-off of text, source-offer URL, Play Console privacy field and store compliance = **BLOCKED**.

### 6. CI/CD Android + iOS — **BLOCKED (credentials/entitlement), source-level scaffolding possible**
- **Evidence:** no `.github/` directory; `fastlane` missing (`command -v fastlane`); Android SDK/JDK unavailable here (`/usr/bin/java` → "Unable to locate a Java Runtime"); iOS entitlement D-07 not approved `[VERIFIED: .planning/phases/20-vpn-core-connect-fsm-10-days/20-CONTEXT.md:45]`.
- **Decision:** plan only source-level workflow/Fastfile/Gemfile/metadata templates with secret **names** (no values). Real `flutter build appbundle` → Play Internal and `flutter build ipa` → TestFlight are **BLOCKED** on Play service-account JSON, upload keystore, App Store API key/distribution cert, and Apple entitlement. `[CITED: https://docs.flutter.dev/deployment/cd]`

### 7. Crash reporting — **BLOCKED (DSN + package), source-level seam RESOLVED**
- **Evidence:** no Firebase `[VERIFIED: mobile/lib/core/notifications/local_notifications.dart:7]`, Phase 22 D-08; no Sentry DSN in `.env.example` (grep); `sentry_flutter` not in `mobile/pubspec.yaml`; Sentry SDK sends nothing without DSN `[CITED: https://docs.sentry.io/platforms/dart/guides/flutter/configuration/options]`.
- **Decision:** add `CrashReporter` interface + no-op provider, emit `connect_success` at guarded tunnel-up and `payment_complete` at `PaymentOutcome.provisioned` `[VERIFIED: mobile/lib/core/payment/payment_flow.dart:19-29,304-305]`. Actual SDK install + init = **BLOCKED** behind DSN and `checkpoint:human-verify`. No Crashlytics without a new Firebase project.

### 8. Internal testing / metadata / version bump — **PARTIAL (source), BLOCKED (external)**
- **Evidence:** `mobile/pubspec.yaml:7` → `version: 1.0.0+1`; `package.json:3` → `"version": "0.1.0"`; ROADMAP `[VERIFIED: .planning/ROADMAP.md:307-311]`; git at handoff `[VERIFIED: git status -sb]` → `main...origin/main [ahead 1]` (research commit `300b1d3`, not yet pushed).
- **Decision:** source-level — bump both to `2.0.0` (`2.0.0+1` for pubspec) and create local tag `mobile/v2.0.0`; add store metadata templates/privacy-manifest/data-safety drafts (no fabricated screenshots). **BLOCKED:** push to origin, five testers, real screenshots, Play/App Store submissions, privacy-manifest/data-safety sign-off, TestFlight build.

## Environment Availability

| Dependency | Required By | Available | Version | Fallback |
|------------|------------|-----------|---------|----------|
| Flutter / Dart | All mobile builds + `flutter test` | ✓ | 3.50.1 / 3.14.0 | — |
| Go + sing-box module cache | CheckConfig validation / shim | ✓ | go1.26.3, sing-box v1.14.4 | — |
| xcodebuild | iOS compile (source-level only) | ✓ | — | — |
| CocoaPods (`pod`) | iOS plugin install | ✗ | — | No iOS build here; source-level only |
| Java / Android SDK | `flutter build appbundle` | ✗ | `/usr/bin/java` stub ("Unable to locate a Java Runtime") | CI runner (blocked on credentials) |
| fastlane | Play/TestFlight upload | ✗ | — | Source-level Fastfile templates only |
| Play service account + upload keystore | 23.7 | ✗ | — | BLOCKED |
| App Store API key + distribution cert | 23.8 | ✗ | — | BLOCKED |
| Apple packet-tunnel entitlement | iOS VPN/TestFlight | ✗ (not approved) | — | BLOCKED (D-07) |
| Sentry DSN | 23.9 | ✗ | — | No-op `CrashReporter` provider |
| `git push` to origin | 23.12 tag push | ✗ (research commit `300b1d3` ahead 1, not pushed) | — | Local tag only |

**Missing dependencies with no fallback:** store credentials, Apple entitlement, Sentry DSN, legal sign-off, live captive Wi-Fi / device UAT.
**Missing dependencies with fallback:** crash reporting (no-op seam), CI (templates), Android build (CI runner after credentials).

## Validation Architecture

`workflow.nyquist_validation` is `true` in `.planning/config.json` → section included.

### Test Framework
| Property | Value |
|----------|-------|
| Framework | vitest 5.0.3 (backend) + `flutter test` (Dart unit) + `go test ./...` (shim) |
| Config file | `vitest.config.ts`; mobile: `mobile/pubspec.yaml` + `flutter_test`; shim: `mobile/native/libbox_shim/main_test.go` |
| Quick run command | `npm test -- tests/unit/mobile-config-route.test.ts` |
| Full suite command | `npm test && (cd mobile && flutter test test/unit) && (cd mobile/native/libbox_shim && go test ./...)` |

### Phase Requirements → Test Map
| Task ID | Behavior | Test Type | Automated Command | File Exists? |
|---------|----------|-----------|-------------------|--------------|
| 23.1 | Body codes 401/402/409/429/502/503 + Retry-After → stable code + toast | unit (Dart) | `cd mobile && flutter test test/unit/core/api/api_error_map_test.dart` | ❌ Wave 0 |
| 23.2 | 302→http triggers disconnect/idle + toast + real retry callback | unit (Dart FSM) | `cd mobile && flutter test test/unit/core/vpn/captive_portal_test.dart` | ❌ Wave 0 |
| 23.3 | No IPv6 DNS, exact 1.1.1.1/1.0.0.1, hijack-dns rule, CheckConfig | unit (TS + Go) | `npm test -- tests/unit/mobile-config-route.test.ts`; `cd mobile/native/libbox_shim && go test ./...` | ✅ exists, needs updated vectors |
| 23.4 | Battery permission request call + user explanation | widget/unit | `cd mobile && flutter test test/unit/core/settings/battery_optimization_test.dart` | ❌ Wave 0 |
| 23.5 | Privacy link target + no stub copy | widget | `cd mobile && flutter test test/unit/features/auth/privacy_link_test.dart` | ❌ Wave 0 |
| 23.6 | GPL license file + source-offer text present | file assertion | `test -f mobile/LICENSES/GPL-3.0-NOTICE && grep -q 'source' ...` | ❌ Wave 0 |
| 23.7 | Android workflow file syntactically valid, no inline secrets | YAML/grep | `ruby -e "require 'yaml'; YAML.load_file('.github/workflows/android.yml')"` | ❌ Wave 0 |
| 23.8 | iOS fastlane lane syntax + no entitlement fabrication | Ruby/YAML | `ruby -c mobile/ios/fastlane/Fastfile` | ❌ Wave 0 |
| 23.9 | No-op reporter emits exactly two event names from real transitions | unit (Dart) | `cd mobile && flutter test test/unit/core/crash/crash_reporter_test.dart` | ❌ Wave 0 |
| 23.10 | Manual tester checklist artifact | manual-only | — (external BLOCKED) | ❌ |
| 23.11 | Metadata/privacy-manifest templates present, no fabricated data | file assertion | `test -f mobile/fastlane/metadata/...` | ❌ Wave 0 |
| 23.12 | Version sync + local tag | shell assertion | `grep -q '2.0.0' mobile/pubspec.yaml package.json && git tag -l 'mobile/v2.0.0'` | ❌ Wave 0 (tag not created) |

### Sampling Rate
- **Per task commit:** quick run command for the touched layer (`npm test -- ...` or `flutter test test/unit/...`).
- **Per wave merge:** full suite command.
- **Phase gate:** full suite green before `/gsd-verify-work`; blocked manual UAT recorded in VERIFICATION.md human section, never marked passed.

### Wave 0 Gaps
- [ ] `mobile/test/unit/core/vpn/captive_portal_test.dart` — covers 23.2 (D-04 boundary: FSM only)
- [ ] `mobile/test/unit/core/api/api_error_map_test.dart` — covers 23.1
- [ ] `mobile/test/unit/core/settings/battery_optimization_test.dart` — covers 23.4
- [ ] `mobile/test/unit/core/crash/crash_reporter_test.dart` — covers 23.9
- [ ] Update `tests/unit/mobile-config-route.test.ts` + `mobile/native/libbox_shim/main_test.go` DNS vectors — covers 23.3
- [ ] Store/CI templates — covers 23.5/23.6/23.7/23.8/23.11 (source-only; execution still BLOCKED)

## Security Domain

`workflow.security_enforcement: true`, ASVS level 1 `[VERIFIED: .planning/config.json]`.

### Applicable ASVS Categories
| ASVS Category | Applies | Standard Control |
|---------------|---------|-----------------|
| V2 Authentication | yes | JWT verification + active-key gate re-evaluated per `/config` request `[VERIFIED: app/api/mobile/config/route.ts:47-61]` |
| V3 Session Management | yes | Existing jose-signed session / refresh interceptor `[VERIFIED: AGENTS.md:49; mobile/lib/core/api/auth_interceptor.dart:50-52]` |
| V4 Access Control | yes | Ownership-joined key lookup; `serverId`-only selector; no client-side config authority |
| V5 Input Validation | yes | Zod schemas server-side (`serverIdSchema`, `errorEnvelope`); stable-code enum client-side |
| V6 Cryptography | yes | `jose`, TLS-only provider calls; never hand-roll HMAC/hashing |
| V7 Error Handling & Logging | yes (phase focus) | Stable-code toasts + `{code,state,durationMs}` log only; no raw provider text, config, link, token, fd |
| V8 Data Protection | yes (NFR-08) | Zero traffic logging; crash events carry names/stable codes only |

### Known Threat Patterns for This Stack
| Pattern | STRIDE | Standard Mitigation |
|---------|--------|---------------------|
| DNS leak via IPv6 resolver | Information disclosure | IPv4-only DNS servers + `ipv4_only` strategy + IPv4 `dns_address`; device UAT |
| DNS query bypass via direct dial | Tampering / disclosure | `detour: chosenTag` on UDP DNS servers; never omit |
| Provider `message` echoed in toast/log | Information disclosure | Stable-code envelope only; `ArtemidaError.message` discarded |
| Captive-portal spoofed redirect | Spoofing | Require `302` + non-HTTPS `Location`; disconnect and manual retry; no auto-reconnect |
| Crash telemetry capturing secrets | Information disclosure | Whitelisted event names and stable-code fields; no breadcrumb bodies |
| CI secret exfiltration via PR | Elevation of privilege | Encrypted CI vars, no values in repo, no echo in scripts `[CITED: https://docs.flutter.dev/deployment/cd]` |
| GPL non-compliance | Legal (not STRIDE) | License notice + source offer + legal sign-off (external BLOCKED) |

## Sources

### Primary (HIGH confidence)
- Local `libbox.CheckConfig` probe against real sing-box v1.14.4 (`CGO_ENABLED=0 GOPROXY=off go run .`, 2026-11-29) — DNS schema values and rejection of `address`.
- In-repo source reads with line ranges cited inline (`lib/mobile-config.ts`, `app/api/mobile/config/route.ts`, `lib/artemida.ts`, `mobile/lib/core/vpn/*`, `mobile/lib/core/ping/*`, `mobile/native/libbox_shim/main_test.go`, `mobile/ios/PacketTunnel/PacketTunnelProvider.swift`, `mobile/android/app/src/main/AndroidManifest.xml`, `nginx/3set-landing.conf`, `package.json`, `mobile/pubspec.yaml`, `.planning/config.json`).
- Official sing-box docs fetched: `https://sing-box.sagernet.org/configuration/dns/server/udp/`, `/configuration/shared/dial/`, `/configuration/dns/`, `/configuration/inbound/tun/`.

### Secondary (MEDIUM confidence)
- `https://docs.sentry.io/platforms/dart/guides/flutter/usage/` — manual events/DSN behaviour.
- `https://docs.flutter.dev/deployment/cd` — fastlane/GitHub Actions pattern and secret handling.
- AOSP captive-portal detection README — 204-vs-3xx scheme.
- Android `VpnService` and battery-optimization developer docs — FGS + `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.

### Tertiary (LOW confidence — seam classified websearch/webfetch as LOW without --verified)
- Community comparisons of Sentry vs Crashlytics and fastlane CI recipes; used only to confirm official guidance, never as the source of a locked value.
- `[ASSUMED]` items in the Assumptions Log need user confirmation before becoming decisions.

**Research-plan seam:** `query research-plan` returned `context7` for the two docs questions; Context7 MCP and `ctx7` CLI were both unavailable, so built-in WebSearch/WebFetch were used per the seam fallback, and all six digests were cached via `query research-store put` with seam confidence LOW.

## Metadata

**Confidence breakdown:**
- Standard stack: HIGH — versions read from local toolchain and pinned files; no new runtime dependency.
- Architecture: HIGH — seams read from source this session; config shape validated with real parser.
- Pitfalls: MEDIUM/HIGH — pitfalls 1–8 grounded in cited sources and local probe; 9–10 from official docs/assumption.
- External blockers: LOW — credentials, legal and device access unavailable; all marked BLOCKED, never simulated.

**Research date:** 2026-11-29
**Valid until:** 2026-12-29 (30 days; store/CLI tooling moves faster — re-check fastlane/Sentry before install)
**Runtime state inventory:** omitted — this is a hardening/release phase, not a rename/refactor/migration.
