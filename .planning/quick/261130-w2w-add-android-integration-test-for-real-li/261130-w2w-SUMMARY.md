---
phase: 19
plan: 261130-w2w
type: execute
status: complete
subsystem: UAT harness / native ping
tags: [uat, integration-test, mobile, libbox, rtt]
requires: []
provides:
  - "An honest Android integration test that drives LibboxPingService with its default LibboxCoreClient against the real libboxshim.so"
  - "Live-backend server fetch and real URLTest RTT assertion (online=true, rttMs>0, approx=false) for phase-19 UAT tests 2 and 4"
affects: []
tech-stack:
  added: []
  patterns:
    - "Service-level integration test (no app launch, no Drift) with runtime dart-define JWT and status-only error reporting"
key-files:
  created:
    - mobile/integration_test/uat19_libbox_rtt_test.dart
  modified: []
decisions:
  - "Kept LibboxPingService() default constructor — no injected client or fake clock — so the probe loads the production libboxshim.so and a TCP-fallback or fabricated sample cannot pass."
  - "Token comes only from String.fromEnvironment('UAT_TOKEN') with no literal/default; Dio failures report status code only and logs contain just server.id and rttMs."
  - "Added package:flutter/foundation.dart for debugPrint and a narrow ignore_for_file for do_not_use_environment/unnecessary_null_checks so flutter analyze is clean in the new file while keeping the plan-required dart-defines and explicit RTT null check."
metrics:
  duration: "9 min"
  completed: "2026-11-30"
  tasks: 1
  commits: 1
---

# Quick Task 261130-w2w: Android integration test for real libbox RTT/urltest Summary

Added one honest Android integration test that proves phase-19 UAT tests 2 and 4
against the real native shim: a live outbound from the running backend yields a
real, non-approximate libbox URLTest RTT. No product code was changed.

## Tasks Completed

| Task | Name | Commit | Files |
| ---- | ---- | ------ | ----- |
| 1 | Add uat19_libbox_rtt_test.dart real-native RTT probe | `5a3b1e1` | `mobile/integration_test/uat19_libbox_rtt_test.dart` |

## What Changed

`mobile/integration_test/uat19_libbox_rtt_test.dart` (new, 103 lines):

- `IntegrationTestWidgetsFlutterBinding.ensureInitialized()`; `uatApi` from
  `UAT_API` (default `http://10.0.2.2:3200`) and `uatToken` from `UAT_TOKEN`
  with no source literal or default token. Empty token fails immediately with
  a message that never echoes its value.
- `tearDownAll` guards on `LibboxPingCore.instance.isAvailable` and calls
  `LibboxPingCore.instance.stop()`, reporting only the exception type name on
  cleanup failure — releases the shim's single native command client.
- One `testWidgets` fetches `GET /api/mobile/servers` with a Bearer header,
  parses `ServerPools.fromJson`, asserts `hasActiveKey`, and picks the first
  `simple` server (falling back to `whitelist`). `DioException` fails with
  status code only; response body, headers and request options are never read
  or printed.
- Calls `LibboxPingService().ping(server.id, server.outbound, timeout: 5s)` with
  the default constructor, then asserts `result != null`, `online == true`,
  `rttMs > 0` and `approx == false`. Only `server.id` and `rttMs` are logged.

No `LibboxPingClient` fake, fake clock, mocked Dio adapter, hardcoded RTT,
`app.main()` call, subscription-link read or `load` assertion exists in the file.

## Verification

- `cd mobile && flutter analyze --no-fatal-infos --no-fatal-warnings` — exit 0,
  0 errors and 0 warnings; no diagnostics in the new file.
- `dart format --output=none integration_test/uat19_libbox_rtt_test.dart` and a
  canonical `dart format` pass — file parses and is formatter-clean; re-analysis
  after formatting stayed clean.
- Static scan: no token literal, no fake client, no logged token/outbound/link.
- `git diff --name-only HEAD~1 HEAD` — one added file, no deletions, no product
  code touched.

The live-device verify (`flutter test integration_test/uat19_libbox_rtt_test.dart
-d emulator-5554 --dart-define=UAT_API=http://10.0.2.2:3200
--dart-define=UAT_TOKEN=...`) was intentionally not run here: it needs the
runtime JWT and a running backend with an active key, and the orchestrator will
run it with the live token.

## Deviations from Plan

None - the file matches the plan's structure and assertions. Two harmless
additions: the `package:flutter/foundation.dart` import (needed for `debugPrint`)
and a file-level `// ignore_for_file` for two lint infos, both to keep the new
file analyzer-clean without changing behavior.
