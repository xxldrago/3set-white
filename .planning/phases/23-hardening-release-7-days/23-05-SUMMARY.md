---
phase: 23-hardening-release-7-days
plan: 05
subsystem: release-engineering
tags: [github-actions, fastlane, android, ios, play-internal, testflight, store-metadata, privacy-manifest, data-safety, secret-names-only, blocked]
requires:
  - phase: 23-hardening-release-7-days
    provides: "23-01 IPv4-only backend-built tunnel config and 23-03 source-only GPL/privacy artifacts — release templates inherit their source-only/BLOCKED discipline"
  - phase: 20-vpn-core-connect-fsm-10-days
    provides: "D-07: iOS packet-tunnel entitlement is source-only and unapproved — the iOS workflow records this as a hard gate"
  - phase: 19-server-pools-auto-ping-7-days
    provides: "Pinned Flutter 3.50.1 / Dart 3.14.0 toolchain and existing analyze/test commands reused by both CI templates"
provides:
  - "Source-only Android AAB → Play Internal workflow plus fastlane Fastfile/Appfile/Gemfile with secret NAMES only"
  - "Source-only iOS IPA → TestFlight workflow with an explicit Phase 20 D-07 entitlement gate, plus fastlane templates"
  - "RU-voice Play and App Store description drafts, Android data-safety draft and iOS privacy-manifest draft"
  - "Explicit record that Play Console, App Store Connect, TestFlight, signing material and entitlement approval stay BLOCKED"
affects:
  - "23-hardening-release-7-days (23-06 version bump/tag and phase verification inherit the external BLOCKED register)"
  - "Future release work: owner must supply CI secrets, release signing, Apple entitlement and store sign-off before any template runs"
actuals:
  tokens: 9725
  tasks: 3
  commits: 3
tech-stack:
  added: []
  patterns:
    - "CI secret-name indirection: workflow declares `secrets.*` env vars only; no value, keystore, certificate or DSN is committed or echoed"
    - "Pinned proposed gem version with no install: fastlane 2.242.0 verified as stable on RubyGems (prerelease=false, Ruby >= 3.2); owner legitimacy review still required"
    - "Hard external gate: iOS workflow fails unless the owner sets a repo variable confirming Apple entitlement approval — no fabricated TestFlight build"
    - "Store artifacts are source drafts with BLOCKED acceptance; no screenshots, ratings, counts, DSN or approval is invented"
key-files:
  created:
    - .github/workflows/android.yml
    - .github/workflows/ios.yml
    - mobile/android/fastlane/Fastfile
    - mobile/android/fastlane/Appfile
    - mobile/android/fastlane/Gemfile
    - mobile/ios/fastlane/Fastfile
    - mobile/ios/fastlane/Appfile
    - mobile/ios/fastlane/Gemfile
    - mobile/fastlane/metadata/android/en-US/full_description.txt
    - mobile/fastlane/metadata/android/en-US/short_description.txt
    - mobile/fastlane/metadata/android/data_safety.md
    - mobile/fastlane/metadata/ios/en-US/description.txt
    - mobile/ios/Runner/PrivacyInfo.xcprivacy
  modified: []
key-decisions:
  - "All 13 artifacts are source-only templates/drafts: this plan performed no gem install, no Flutter build, no store upload and no tag/push"
  - "Credentials are referenced exclusively through GitHub Actions secret names; no API key, certificate, keystore, password or service-account JSON value appears in any file or script output"
  - "fastlane is pinned to exactly 2.242.0 — verified stable on RubyGems (created 2026-11-16, prerelease=false, Ruby >= 3.2); the pin is proposed and owner package review is still required before install"
  - "Android release still signs with the debug key in build.gradle.kts; instead of changing native/signing config, the workflow adds a preflight that fails while debug signing remains — release signing is an owner-side external prerequisite"
  - "iOS workflow fails fast unless repository variable IOS_ENTITLEMENT_APPROVED=true; the unapproved packet-tunnel-provider entitlement (Phase 20 D-07) is recorded, with no workaround, fabricated entitlement or UIBackgroundModes addition"
  - "Store copy uses the locked RU voice even inside fastlane's en-US metadata folders; the owner must confirm final locale and field lengths before submission"
  - "iOS privacy manifest declares only the four data types the client actually processes (email, password, user ID, purchase history), all linked, non-tracking, AppFunctionality only; no tracking domains and no invented required-reason APIs"
patterns-established:
  - "Source-only CI template with a runtime BLOCKED gate: syntax is verifiable locally, execution requires owner credentials and approval"
  - "Fastlane lane fail-fast validation of secret-backed env vars and artifact presence before any store action; no upload result is fabricated"
  - "Privacy-manifest minimalism: declare real data practices only, defer third-party plugin manifests to their own SDK bundles"
requirements-completed: [23.7, 23.8, 23.11]
coverage:
  - id: D1
    description: "Android workflow parses as YAML, pins Flutter 3.50.1 / JDK 17 / fastlane 2.242.0 and declares an AAB build plus internal-track upload lane using secret names only"
    requirement: "23.7"
    verification:
      - kind: other
        ref: "ruby -e \"require 'yaml'; YAML.load_file('.github/workflows/android.yml')\" -> YAML OK"
        status: pass
      - kind: other
        ref: "grep -q 'secrets\\.' .github/workflows/android.yml -> PASS; grep 'flutter build appbundle --release' / 'fastlane internal' present"
        status: pass
    human_judgment: false
  - id: D2
    description: "Android fastlane Fastfile/Appfile/Gemfile are syntactically valid Ruby with an exact stable fastlane pin and no credential values"
    requirement: "23.7"
    verification:
      - kind: other
        ref: "ruby -c on all three files -> Syntax OK; secret-value scan -> NO SECRET VALUES FOUND"
        status: pass
    human_judgment: false
  - id: D3
    description: "iOS workflow parses as YAML, runs on a macOS runner, declares an IPA build plus TestFlight lane and hard-gates on the unapproved packet-tunnel entitlement"
    requirement: "23.8"
    verification:
      - kind: other
        ref: "ruby -e \"require 'yaml'; YAML.load_file('.github/workflows/ios.yml')\" -> YAML OK"
        status: pass
      - kind: other
        ref: "grep 'D-07' / 'IOS_ENTITLEMENT_APPROVED' / 'flutter build ipa --release' / 'fastlane testflight' -> all present"
        status: pass
    human_judgment: false
  - id: D4
    description: "iOS fastlane Fastfile/Appfile/Gemfile are syntactically valid Ruby, use secret-backed env vars only and add no entitlement or background-mode declaration"
    requirement: "23.8"
    verification:
      - kind: other
        ref: "ruby -c on all three files -> Syntax OK; entitlement/background-mode scan -> NONE ADDED"
        status: pass
    human_judgment: false
  - id: D5
    description: "RU-voice Play and App Store description drafts exist with no fabricated screenshots, ratings, download counts or approvals"
    requirement: "23.11"
    verification:
      - kind: other
        ref: "test -f on full_description.txt / short_description.txt / description.txt -> FOUND; fabricated-store-state scan -> NO FABRICATED STORE STATE"
        status: pass
    human_judgment: false
  - id: D6
    description: "Android data-safety draft states the real no-traffic-logging and no-unconsented-analytics behavior"
    requirement: "23.11"
    verification:
      - kind: other
        ref: "test -f mobile/fastlane/metadata/android/data_safety.md -> FOUND; statements match NFR-08 and privacy page"
        status: pass
    human_judgment: false
  - id: D7
    description: "iOS privacy-manifest draft is a valid plist declaring only data practices the client really performs"
    requirement: "23.11"
    verification:
      - kind: other
        ref: "plutil -lint mobile/ios/Runner/PrivacyInfo.xcprivacy -> OK; NSPrivacyTracking=false, four AppFunctionality data types"
        status: pass
    human_judgment: false
  - id: D8
    description: "Real Play Internal / TestFlight upload, store acceptance, screenshots, sign-off and Apple entitlement approval"
    requirement: "23.7"
    verification: []
    human_judgment: true
    rationale: "External blocker: requires owner credentials, signing material, a released signing config and Apple approval (Phase 20 D-07). Templates are source-only by design; no build or upload was executed and no store evidence exists."
  - id: D9
    description: "Final store data-safety answers and App Store privacy nutrition label match legal review and the published privacy page"
    requirement: "23.11"
    verification: []
    human_judgment: true
    rationale: "External blocker: owner/legal sign-off and store-form completion are required; drafts intentionally carry no approval claims."
duration: 11 min
completed: 2026-11-29
status: complete
---

# Phase 23: Hardening & Release — Plan 05 Summary

**Source-only Android AAB → Play Internal and iOS IPA → TestFlight templates with secret-name-only CI, a hard packet-tunnel-entitlement gate, and RU-voice store/privacy drafts — all real submissions recorded BLOCKED**

## Performance

- **Duration:** ~11 min
- **Started:** 2026-11-28T22:05:00Z
- **Completed:** 2026-11-28T22:16:00Z
- **Tasks:** 3 (all `type="auto"`, fully autonomous — no checkpoint in this plan)
- **Files created:** 13 (8 CI/fastlane templates + 5 store metadata/privacy drafts)

## Accomplishments

- `.github/workflows/android.yml` sets up Flutter 3.50.1 / JDK 17 / Ruby 3.3, runs the project's analyze + test commands, builds a release AAB and invokes a fastlane `internal` lane that uploads to the Play Internal track. It references only `secrets.ANDROID_*` and `secrets.PLAY_STORE_SERVICE_ACCOUNT_JSON` names, materialises credentials on the runner only, and never echoes them.
- `mobile/android/fastlane/{Fastfile,Appfile,Gemfile}` pin fastlane 2.242.0 and validate secret-backed inputs and artifact presence before any store action. No value, key material or upload result is stored.
- `.github/workflows/ios.yml` runs on a macOS runner with the same pinned toolchain, builds an IPA and invokes a `testflight` lane. It fails fast unless the owner sets `IOS_ENTITLEMENT_APPROVED=true` after Apple approves the packet-tunnel-provider entitlement (Phase 20 D-07); no workaround, fake entitlement or `UIBackgroundModes` change was added.
- `mobile/ios/fastlane/{Fastfile,Appfile,Gemfile}` use App Store API-key env names only, declare bundle id `com.3set.mobile`, and add no signing material.
- Store drafts: RU-voice Play short/full descriptions, App Store description, an Android data-safety draft matching real no-logging / no-unconsented-analytics behavior, and a valid iOS privacy manifest declaring only email, password, user ID and purchase history — all marked DRAFT and BLOCKED on owner/store sign-off.
- Plan-level verification all passed: both YAML files load, all six Ruby files pass `ruby -c`, `secrets.` is present in both workflows, all five metadata/privacy files exist, `plutil -lint` accepts the privacy manifest, and no secret value or fabricated store state was found.

## Task Commits

Each task was committed atomically on `main` with normal hooks (no `--no-verify`):

1. **Task 1: Android CI template — AAB to Play Internal (23.7)** — `591bea6` (feat)
2. **Task 2: iOS CI template — IPA to TestFlight (23.8)** — `4baf062` (feat)
3. **Task 3: Store metadata and privacy drafts (23.11)** — `1e77bc4` (docs)

**Plan metadata:** committed together with this SUMMARY in `docs(23-05)`.

## Files Created/Modified

- `.github/workflows/android.yml` — source-only AAB build + Play Internal upload; secret names and release-signing preflight
- `.github/workflows/ios.yml` — source-only IPA build + TestFlight upload; D-07 entitlement hard gate
- `mobile/android/fastlane/Fastfile` — `internal` lane with fail-fast input checks and `upload_to_play_store`
- `mobile/android/fastlane/Appfile` — public application id, no credentials
- `mobile/android/fastlane/Gemfile` — exact fastlane 2.242.0 pin, Ruby >= 3.2
- `mobile/ios/fastlane/Fastfile` — `testflight` lane with `api_key` + `upload_to_testflight`
- `mobile/ios/fastlane/Appfile` — public bundle id, no credentials or entitlement change
- `mobile/ios/fastlane/Gemfile` — exact fastlane 2.242.0 pin, Ruby >= 3.2
- `mobile/fastlane/metadata/android/en-US/full_description.txt` — RU-voice full Play description draft
- `mobile/fastlane/metadata/android/en-US/short_description.txt` — RU-voice short Play description draft
- `mobile/fastlane/metadata/android/data_safety.md` — real-behavior data-safety draft
- `mobile/fastlane/metadata/ios/en-US/description.txt` — RU-voice App Store description draft
- `mobile/ios/Runner/PrivacyInfo.xcprivacy` — source-level privacy-manifest draft

## Decisions Made

- No gem install, Flutter build, store upload, tag or push was performed; every artifact is source-only and reviewable.
- fastlane 2.242.0 was verified as a stable RubyGems release before pinning; the pin remains proposed and needs owner legitimacy review before any CI install.
- The repo signs Android release builds with the debug key, so the workflow includes a preflight guard rather than changing `build.gradle.kts` — signing configuration is an owner-side external prerequisite.
- The iOS entitlement blocker is enforced by a repository variable rather than a fake build; Apple approval cannot be asserted in source.
- RU copy was written into fastlane's `en-US` folders deliberately: the product is RU-only and the folder name is only a fastlane convention pending owner locale confirmation.
- The privacy manifest declares no tracking and no fabricated required-reason APIs; plugin privacy manifests come from their own SDK bundles.

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 2 - Missing Critical] Android release-signing preflight guard**
- **Found during:** Task 1
- **Issue:** `mobile/android/app/build.gradle.kts` signs release builds with `signingConfigs.getByName("debug")`, so a plain `flutter build appbundle --release` would produce a debug-signed AAB that Play rejects. Uploading it would contradict the plan's "no fabricated upload result" rule.
- **Fix:** Added a workflow preflight step that fails with a clear BLOCKED error while debug signing remains; no native/signing config was modified.
- **Files modified:** `.github/workflows/android.yml`
- **Verification:** YAML parse + grep of preflight step passed; no build executed.
- **Committed in:** `591bea6`

**Total deviations:** 1 auto-fixed (1 missing-critical guard). **Impact on plan:** Strengthens the BLOCKED discipline; no scope creep into native signing config.

## Issues Encountered

- Local Ruby is 2.6.10 while fastlane 2.242.0 requires Ruby >= 3.2. No install or execution was attempted — CI templates pin Ruby 3.3 and only `ruby -c` / YAML loading were verified locally, as planned.
- BSD `grep` on macOS does not support `-P`; the stray-token scan was performed with Ruby instead. No artifact changed because of this.
- `requirements` in this plan are task-style IDs (23.7 / 23.8 / 23.11) from 23-CONTEXT, not REQ-ID checkbox rows; as in plan 23-03, `requirements.mark-complete` may return `not_found`. The canonical record is `requirements-completed: [23.7, 23.8, 23.11]` in this frontmatter.
- No phase-level `23-VERIFICATION.md` was created by this plan; the external BLOCKED register is recorded here for the phase verification owner.

## Known Stubs

| File | Line | Reason |
|------|------|--------|
| `.github/workflows/android.yml` | 1 | Intentional source-only template; Play Internal stays BLOCKED on owner service-account JSON, upload keystore and release signing. |
| `.github/workflows/ios.yml` | 1 | Intentional source-only template; TestFlight stays BLOCKED on unapproved packet-tunnel entitlement (D-07) and App Store credentials. |
| `mobile/fastlane/metadata/android/data_safety.md` | 1 | Draft awaiting owner/legal sign-off and Play Console form completion; no store approval asserted. |
| `mobile/ios/Runner/PrivacyInfo.xcprivacy` | 3 | Draft awaiting owner verification of the final App Store privacy nutrition label. |

## User Setup Required

None created by this plan. External owner actions remain: configure the listed GitHub Actions secrets and the `IOS_ENTITLEMENT_APPROVED` variable, obtain Apple entitlement approval, add Android release signing, and complete store forms/sign-off.

## Next Phase Readiness

- All 23-05 source artifacts exist and pass syntax/file/plist assertions; no secret value, install, build, upload, tag push or fabricated store state.
- Carried-forward BLOCKED items (never marked passed): Play Console upload and Internal track availability; App Store Connect / TestFlight upload; Apple packet-tunnel entitlement approval (Phase 20 D-07); store screenshots, metadata approval and privacy/data-safety sign-off.
- Threat mitigations delivered: T-23-14 (secret names only, no echo), T-23-15 (BLOCKED templates, no build/upload), T-23-16 (drafts describe real behavior only), T-23-SC (no gem install; pin is proposed).

## Self-Check: PASSED

---
*Phase: 23-hardening-release-7-days*
*Completed: 2026-11-29*
