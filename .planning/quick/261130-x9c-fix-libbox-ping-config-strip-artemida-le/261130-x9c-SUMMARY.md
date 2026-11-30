---
phase: 19
plan: 261130-x9c
type: quick
status: complete
requirements:
  - REQ-PING-01
tech-stack:
  added: []
  patterns:
    - normalize the copied outbound in _buildConfig via a one-member private legacy-field set
key-files:
  created: []
  modified:
    - mobile/lib/core/ping/libbox_ping_service.dart
    - mobile/test/unit/core/ping/libbox_ping_service_test.dart
commits:
  - efdd928: test(261130-x9c): add failing test for legacy encryption stripping
  - b830fc3: feat(261130-x9c): strip legacy encryption from ping config
---

# Quick Task 261130-x9c: Strip legacy ARTEMIDA `encryption` from libbox ping config

Real ARTEMIDA VLESS outbounds carry `encryption: "none"`, which sing-box 1.14
`CheckConfig` rejects as an unknown field. `LibboxPingService` now removes that
key from the copied node in `_buildConfig`, so the no-TUN config passes native
validation and `urltest` actually measures a real RTT instead of silently
falling back to Socket TCP.

## What changed

- `_buildConfig` still copies the outbound (`Map<String, dynamic>.from(outbound)`
  with `tag` applied), then removes each member of a private top-level constant
  set `_legacyRejectedOutboundFields = {"encryption"}` from the copy only.
- No change to the copy source, tag, `direct` outbound, WireGuard `wg`/`wireguard`
  endpoint handling, `ut-$tag` urltest group, `generate204Url`, `interval`,
  log/DNS/route blocks, `ping()` error handling, imports, packages, logging or
  secrets. The caller's outbound map is never mutated.

## TDD result

- **RED** (`efdd928`): new real-shaped VLESS test failed on
  `expect(configs.single, isNot(contains("encryption")))`; the serialized config
  still contained `"encryption":"none"`. All other assertions had valid data.
- **GREEN** (`b830fc3`): implementation added; the same test passes. All 7 tests
  in the file are green (6 pre-existing + 1 new).

## Verification

- `cd mobile && flutter test test/unit/core/ping/libbox_ping_service_test.dart`
  — 7/7 passed.
- `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings
  lib/core/ping/libbox_ping_service.dart
  test/unit/core/ping/libbox_ping_service_test.dart` — exit 0, `No issues found!`
  (0 errors, 0 warnings, 0 infos).
- `git diff --name-only HEAD~2 HEAD` — exactly the two Dart files; no deletions,
  no dependency, product-behavior, secret or logging changes.

## Deviations

None. Implemented exactly as planned (one-member legacy set, removed only from
the copied outbound). The loop in the plan was written as a `forEach` tear-off
to satisfy the `prefer_foreach` analyzer lint with identical behavior.

## Self-Check: PASSED

- New regression test present and green; RED failure confirmed key-specific.
- Two atomic commits present; only the two planned files changed.
