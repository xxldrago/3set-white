---
phase: 23-hardening-release-7-days
finding: WR-05 / research A2 (T-23-02 DNS detour re-verification)
fixed_at: 2026-11-30
commit: 8ab788e
status: resolved
---

# Phase 23: WireGuard DNS detour — security fix & re-verification

**Finding:** WR-05 (`23-REVIEW.md:179-192`) — commit `f7847e1` set
`dnsDetour = isWireGuard ? "direct" : (chosenTag ?? "direct")`, so WireGuard
servers (`endpoints:[WG]`, `outbounds:[direct]`, `route.final = WG tag`) sent
DNS out via `direct` — outside the paid tunnel (DNS leak).

**Decision:** CheckConfig **ACCEPTED** the WireGuard endpoint tag as a DNS
`detour`. The `isWireGuard` special case was removed; `dnsDetour = chosenTag ?? "direct"`
for all servers. This closes T-23-02.

## Probe evidence (real `libbox.CheckConfig`, sing-box v1.14.4)

Probes were temporary Go test files in `mobile/native/libbox_shim/`, run with:

```
SDKROOT=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk
go test -tags "with_gvisor,with_quic,with_wireguard,with_utls,with_naive_outbound,with_clash_api" -run 'TestProbe' -v ./...
```

The probe config matched `buildMobileConfig`'s WireGuard shape exactly: WG
endpoint tag `srv-wg` in `endpoints`, only `direct` in `outbounds`,
`route.final = "srv-wg"`, `hijack-dns` first, IPv4 resolvers
`1.1.1.1`/`1.0.0.1` with `detour` varied; valid base64 32-byte keys.

### CheckConfig result

```
=== RUN   TestProbeWGDetour
    probe_wg_detour_test.go:91: PROBE endpoint_tag_is_detour: CheckConfig ACCEPTED
    probe_wg_detour_test.go:91: PROBE direct_is_detour: CheckConfig ACCEPTED
    probe_wg_detour_test.go:91: PROBE unknown_tag_is_detour: CheckConfig ACCEPTED
--- PASS: TestProbeWGDetour (0.01s)
=== RUN   TestProbeWGConfigValidDirect
--- PASS: TestProbeWGConfigValidDirect (0.00s)
PASS
ok  	github.com/3set-white/mobile/native/libbox_shim	0.705s
```

**Important caveat:** CheckConfig also accepted a nonsense tag, so config-check
alone does **not** validate detour targets (deferred to Start). Acceptance is
necessary but not sufficient — hence probe 2.

### Runtime detour-resolution result (decisive)

Probe 2 constructed the box via `box.New` (same registries libbox uses) and
called `OutboundManager.Outbound(tag)` — the exact lookup `DetourDialer.init()`
performs for a DNS detour:

```
=== RUN   TestProbeWGEndpointTagResolvesAsDetour
    probe_wg_resolve_test.go:45: RESOLVE "srv-wg": found=true type=wireguard
    probe_wg_resolve_test.go:45: RESOLVE "direct": found=true type=direct
    probe_wg_resolve_test.go:45: RESOLVE "no-such-tag": found=false type=<nil>
--- PASS: TestProbeWGEndpointTagResolvesAsDetour (0.00s)
PASS
ok  	github.com/3set-white/mobile/native/libbox_shim	0.917s
```

The WireGuard endpoint tag resolves to a `wireguard` outbound; the unknown tag
does not. DNS with `detour: <WG endpoint tag>` therefore reaches the paid WG
tunnel rather than `direct`.

### Source corroboration (sing-box v1.14.4 module cache)

- `adapter/outbound/manager.go`: `Manager.Outbound(tag)` falls back to
  `m.endpoint.Get(tag)` when the tag is not in `outboundByTag`.
- `common/dialer/detour.go`: `DetourDialer.init()` calls
  `d.outboundManager.Outbound(d.detour)` → error `outbound detour not found`
  when unresolvable.
- `dns/transport/udp.go:87`: DNS UDP transport calls `InitializeDetour(t.dialer)`.

### Build-tag failures (not config rejections, recorded for reproducibility)

- No `with_wireguard` tag → `initialize endpoint[0]: WireGuard is not included
  in this build, rebuild with -tags with_wireguard`.
- Adding `badlinkname,tfogo_checklinkname0` to `go test` →
  `link: ... invalid reference to runtime.fwdSig` (these tags are for the
  c-shared build with `-checklinkname=0`, not for `go test`).

Temporary probe files were deleted after the decision; they are not committed.

## Fix applied (commit `8ab788e`)

- `lib/mobile-config.ts`: removed the `isWireGuard` DNS special case;
  `const dnsDetour = chosenTag ?? "direct"`. Rewrote the stale WR-05/A2 comment
  and the D-01 DNS comment at former line 116 to reflect the verified behaviour.
- `tests/unit/mobile-config-route.test.ts:396`: WireGuard DNS test now asserts
  both resolvers detour to the paid WG tag (was `['direct','direct']`).
- `mobile/.gitignore`: ignore `/android/key.properties` (WR-03 signing-secret
  hardening, non-blocking).

Invariants preserved: IPv4-only `1.1.1.1`/`1.0.0.1`, no IPv6 resolver,
`hijack-dns` first rule, IPv6 TUN address `fdfe:dcba:9876::1/126` + `auto_route`
(`::/0` kill switch), `route.final = WG tag`, no client→ARTEMIDA call, no second
issuer, no new package.

## Verification

Gates ran inside the isolated review-fix worktree (via a `node_modules` symlink
to the main checkout); the tree was fast-forwarded to `main` after cleanup.

- `npx vitest run tests/unit/mobile-config-route.test.ts` → **1 file passed, 23 tests passed**.
- `cd mobile/native/libbox_shim && SDKROOT=... go test ./...` → **ok** (benign duplicate `-lobjc` linker warning only).
- `npx tsc --noEmit` → 239 errors, **all pre-existing in other files**; zero errors in `lib/mobile-config.ts` or `tests/unit/mobile-config-route.test.ts`.
- `flutter test` → skipped, no Dart files touched.

---

_Probe run and report authored by the gsd-code-fixer subagent. Report intentionally not committed._
