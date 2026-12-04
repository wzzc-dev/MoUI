# Plan: Governance truth — docs, readiness, and validators

- **Status**: active
- **Goal**: Make every platform/status statement match the recorded evidence and add checks that prevent the next drift.
- **Non-goals**: generated prose for every page, rewriting historical release notes, changing product-class decisions.

## Sync

1. `docs/feature-status-dashboard.md` removes the stale Android/iOS/WeChat experimental paragraph and the pending-device sentence.
2. `docs/android-support.md` and `docs/ios-support.md` open with the committed class and evidence boundary.
3. `docs/release-readiness.md`, `docs/feature-proof-matrix.md`, and the zh-Hans platform pages match `checks/platforms/*.json`.
4. `checks/compatibility-policy.json` `currentReleaseLine` and `checks/portfolio-governance.json` `releaseCoupling.line` track the `moui/moon.mod` release line (currently 0.10.x); `docs/compatibility-policy.md` covers 0.10.
5. `moui/backend/android/android_backend.mbt` and `moui/backend/ios/ios_backend.mbt` readiness reports match the platform matrix.
6. `docs/plans/README.md` points at `runtime/test_support`; completed plan checkboxes are updated.

## Validators

1. `scripts/validate-platform-provenance.mjs`: every `checks/platforms/*.json` record must use the product route and owner from `checks/platform-matrix.json` and `checks/portfolio-governance.json`; a `passed` fact needs dated evidence provenance, GitHub Actions needs run id/workflow/URL/head SHA, evidence older than 45 days fails, and experimental routes such as `metal-direct` are rejected in product fields.
2. `scripts/test-platform-provenance.mjs`: current records pass; deliberate `metal-direct`, stale, missing-provenance, and owner-mismatch fixtures fail.
3. `scripts/validate-platform-claims.mjs`: live docs may not present `metal-direct`, `vulkan-wayland-direct`, or `d3d12-direct` as product routes without negation or experimental context; historical plan/release notes are skipped.
4. `scripts/test-platform-claims.mjs`: good docs and negated mentions pass; a deliberately reintroduced product-route contradiction fails.
5. `validate-ecosystem-metadata.mjs`: the compatibility policy and portfolio governance release line must equal the `moui/moon.mod` line.
6. `validate-guidance-consistency`: zh-Hans platform pages must agree with the English pages.
7. `validate-active-plan-bookkeeping.mjs`: active plans whose acceptance boxes are all unchecked produce a warning; release checklists require zero.
8. All of the above run in the `pr` profile.

## Acceptance

- [x] No committed page says Android/iOS are experimental.
- [x] Backend readiness flags agree with `checks/platforms/*.json`.
- [x] The new validators fail on a deliberately reintroduced contradiction.
- [x] `sh scripts/check.sh --profile pr` passes.

## Decision log

| Date | Decision |
|---|---|
| 2026-11-10 | Prose is checked against the matrix, not hand-maintained in isolation |
| 2026-11-10 | New validators run in `pr`, not only nightly |
| 2026-12-04 | Platform JSON is checked against product route ids/owners; `metal-direct` is experimental and may not appear as an actual macOS route |
| 2026-12-04 | Passed platform facts need dated provenance and a 45-day refresh bound; failed runs keep `passed` out of runtime fields |

## Progress

| Date | Note |
|---|---|
| 2026-11-10 | Plan created; first pass fixes the dashboard, support pages, and backend flags. |
| 2026-11-10 | English + zh-Hans platform claims, backend readiness, compatibility line, and plan bookkeeping synced; guidance/doc-maintenance/API/platform validators pass. |
| 2026-11-10 | Claims drift check landed in `validate_portfolio_governance`: live Android/iOS lines may not say `experimental`/`ready=false`, and historical release notes are skipped. The validator caught and we fixed the last zh-Hans architecture and WeChat wording drift. |
| 2026-12-04 | Corrected macOS to product `skia-hybrid` + `metal-gpu`; run 47358736941 then passed first frame plus all 8 IME markers, so `runtimeL3=passed` while the product routes remain unverified. Recorded Windows `runtimeL3=passed` from run 47298432638, refreshed Linux/Web/Mobile provenance, added provenance/claims validators plus negative tests and active-plan bookkeeping, wired all of them plus ecosystem metadata into `pr`, and regenerated `docs/repository-facts.md`. |
