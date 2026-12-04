# Plan: API freeze and compatibility gate

- **Status**: active
- **Goal**: Make "a patch release does not break the frozen public API" an
  executable gate instead of a policy sentence. Record the current public
  surface, fail every unrecorded API change in `pr`, and require a release
  note plus a line bump for breaking approvals.
- **Non-goals**: codemods for historical removals, freezing diagnostic
  renderer surfaces, freezing every subpackage of every integration module,
  or changing any public API in this slice.

## Scope

The manifest freezes the entry package of each tier declared in
`checks/compatibility-policy.json`:

- `stable`: `moui`, `moui/views`, `moui/geometry`, `moui/graphics`,
  `moui/animation`, `moui/text`, `moui/state`;
- `integration`: `moui/backend`, `moui/render`, `moui/runtime`;
- `advanced`: `moui/core`, which owns `ViewNode` and `View::from_node`.

`checks/api-freeze.json` stores one canonical declaration per public symbol,
derived from the tracked `pkg.generated.mbti` file. It is reproducible with
`node scripts/validate-api-freeze.mjs --write`.

Validation rules:

1. Any declaration added, removed, or changed in a frozen package without a
   matching manifest refresh fails `pr`.
2. An additive-only approval needs the refreshed manifest and a release note
   that names the new API.
3. A removal or signature change needs the next minor line before `1.0.0`
   (or the next major after `1.0.0`), a release note with a migration
   example, and an ADR exception only when a security/legal removal must
   shorten the deprecation window.
4. The ledger's release line must match `checks/compatibility-policy.json`;
   every referenced release note and ADR must exist.

The public baseline is a review surface, not an auto-merge: refreshing the
manifest is the explicit approval act, and the PR diff shows the exact public
declarations that changed.

## Acceptance

- [x] A declaration edit without a manifest refresh fails the gate.
- [x] A breaking refresh without a release note and the correct line bump is
      refused.
- [x] `checks/api-freeze.json` is generated deterministically from tracked
      `pkg.generated.mbti` files.
- [x] The validator runs in `pr-static` and `sh scripts/check.sh --profile pr`
      passes.
- [x] `docs/compatibility-policy.md`, README, and the maturity program point
      at the freeze policy and distinguish `0.x` preview from `1.0` stable.

## Decision log

| Date | Decision |
|---|---|
| 2026-12-04 | Freeze the tier entry packages plus `moui/core`; subpackage APIs stay covered by generated-interface drift and module ownership gates. |
| 2026-12-04 | A frozen declaration is immutable in patches. Additive symbols may land in a patch; changes and removals need a line bump and a migration note. |
| 2026-12-04 | The manifest refresh is the approval record; no separate allowlist file can drift from the baseline. |

## Progress

| Date | Note |
|---|---|
| 2026-12-04 | Plan created; implementing the MoonBit freeze validator, generated baseline, pr-profile step, and policy docs. |
| 2026-12-04 | Landed: 11 packages / 3,082 declarations frozen, negative fixture proves unrecorded and patch-breaking changes fail, and `sh scripts/check.sh --profile pr` passes. |
