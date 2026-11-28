# API Coverage — Phase 23 external surfaces

> Full coverage by default. Opt-outs are explicit, reasoned decisions.
> Scope note: this phase does not add a new runtime API integration. It hardens an existing REST contract (ARTEMIDA stable codes via the BFF) and produces **source-only** CI/store templates. The external SDK/store surfaces below appear in scope but are all BLOCKED — no install, no credentials, no submission, no DSN. No simulated capability is recorded as integrated.

| capability | decision | reason |
|---|---|---|
| artemida-stable-code-consumption | INTEGRATE | Existing BFF envelope already emits body codes + Retry-After; 23.1 wires the client mapper to it. |
| sentry-event-capture | OPT-OUT | BLOCKED: no DSN and no human-verified pub package; only a no-op CrashReporter seam ships (23.9). |
| firebase-crashlytics | OPT-OUT | No Firebase project or credentials exist (Phase 22 D-08); adding one is out of scope. |
| play-console-internal-upload | OPT-OUT | BLOCKED: service-account JSON and upload keystore absent; workflow is a source template only (23.7). |
| testflight-upload | OPT-OUT | BLOCKED: Apple packet-tunnel entitlement unapproved (Phase 20 D-07) and no App Store credentials (23.8). |
| store-metadata-submission | OPT-OUT | BLOCKED: owner/store access absent; only draft metadata and privacy manifests are produced (23.11). |
| privacy-url-publication | OPT-OUT | Already served by the existing nginx /privacy rewrite; page publication and legal sign-off are external (23.5). |

## Assumption-delta decision

- **Noun that is primary:** `serverId` plus authenticated `userId` — unchanged from Phases 19–22.
- **Decision:** `no-change`. The phase introduces a second DNS resolver and a second external reporting target only as source-level templates; neither changes the config-selection identity model or makes a required field optional.
- **Rationale:** backend remains the sole config source; the client still sends only `serverId`, and no new source-of-truth or identity key is introduced. If a future phase promotes a real crash SDK or a multi-store publisher, re-decide each capability from the full-coverage baseline rather than carrying these opt-outs forward.
