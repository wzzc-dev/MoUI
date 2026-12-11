# ADR 0080: Sun Renderer Externalization

- **Date**: 2026-12-11
- **Status**: Accepted
- **Deciders**: Repo owner; agent-assisted implementation
- **Related**: ADR 0023, ADR 0026; Stage 1 PR
  [#106](https://github.com/wzzc-dev/MoUI/pull/106), Stage 2 PR
  [wzzc-dev/MoUI-Sun#1](https://github.com/wzzc-dev/MoUI-Sun/pull/1), Stage 3
  PR [#107](https://github.com/wzzc-dev/MoUI/pull/107)

## Context

The experimental Sun CPU raster renderer had grown into a full renderer,
text stack, softbuffer surface, example set, visual matrix, parity tooling,
benchmarks, and release/catalog metadata. Stage 1 isolated that work in a
tracked `sun/` lab workspace so root CI and the default release closure no
longer compiled or published it. The lab still paid repository-level
maintenance costs: a second workspace, duplicated CI policy, a local example
surface, and release-catalog ownership in MoUI.

The public compatibility surface must remain available to applications and
tooling: `RendererFamily::Sun`, `RendererBackendKind::SunRasterNative`, the
`sun` and `sun-raster-native` labels, the CLI mapping to
`wzzc-dev/moui_sun_renderer`, and the desktop target suffix `sun`.

## Decision

Move the implementation to the public
[`wzzc-dev/MoUI-Sun`](https://github.com/wzzc-dev/MoUI-Sun) repository and
remove the temporary tracked `sun/` copy and `.github/workflows/sun-lab.yml`
from MoUI.

The migration is complete in three stages:

1. **Stage 1** made the MoUI main workspace Sun-free. PR
   [#106](https://github.com/wzzc-dev/MoUI/pull/106) merged as
   `47f71a7416b986ee7f5413a82f92ee6c88c28a1b`; the implementation and lab-only
   assets stayed in a tracked `sun/` workspace while the root guard and
   Skia-only main tests landed.
2. **Stage 2** created the external repository and moved the lab there. PR
   [wzzc-dev/MoUI-Sun#1](https://github.com/wzzc-dev/MoUI-Sun/pull/1) merged
   as `b3535f41bb21ec611e3d01a58d7780cc033224e4`. The core modules were
   extracted from MoUI's pre-Stage-1 history at
   `7bfa55c263c8ef443a3020bdf8a2dab9dabd33bf`; module names and versions stayed
   `wzzc-dev/moui_sun@0.10.7` and `wzzc-dev/moui_sun_renderer@0.10.7`.
3. **Stage 3** removes the tracked lab copy and its workflow from MoUI in PR
   [#107](https://github.com/wzzc-dev/MoUI/pull/107). It does not create a new
   active plan; the completion record is
   [`docs/plans/done/sun-renderer-externalization.md`](../plans/done/sun-renderer-externalization.md).

`wzzc-dev/MoUI-Sun` is the implementation home for Sun. MoUI retains the
public enum, labels, CLI registry mapping, and target suffix so callers do not
observe an API break; `checks/api-freeze.json` is unchanged. The main
repository does not claim Sun as a product renderer, does not own its release
catalog, and does not compile, test, or publish its implementation.

No MoonBit module is published and no tag or release is created by this
migration. MoUI-Sun owns its own release metadata and CI. Headless, Xvfb, and
CI behavior evidence is evidence of behavior only; it is not physical-desktop
L3 evidence and must not be labeled as L3.

## Options Considered

### Option A: Keep the tracked `sun/` lab indefinitely

- Pros: one checkout, simple local access, and no external repository setup.
- Cons: keeps a second full renderer and workspace in the main repository,
  duplicates CI and release governance, and contradicts the Stage 1
  isolation boundary.

### Option B: Externalize the implementation and retain compatibility

- Pros: MoUI's main workspace and gates stay Sun-free; the reusable CPU raster
  work remains publicly available with its history; existing callers keep the
  API and CLI surface.
- Cons: contributors need a sibling MoUI checkout for Sun work, and the
  external lab must maintain its own CI, catalog, and compatibility notes.

### Option C: Remove Sun entirely from the public surface

- Pros: smallest advertised surface.
- Cons: breaks the existing enum values, labels, CLI mapping, and target suffix,
  and would require an API-freeze change outside this migration's scope.

## Rationale

Option B preserves the useful pure-MoonBit renderer work while enforcing the
ownership boundary established by Stage 1. The public compatibility shell is
small and explicitly tested; the implementation, pixel evidence, parity
tooling, and release catalog are larger and belong with the lab that owns them.
Keeping the old `sun/` copy in parallel would recreate the maintenance and
release ambiguity the migration exists to remove.

## Consequences

- **Easier**: MoUI root CI, workspace checks, release closures, and docs no
  longer include a second renderer implementation; Sun contributors have one
  external ownership boundary.
- **Harder**: Sun development requires the `MoUI-Sun` checkout with a sibling
  `MoUI` checkout at the pinned base; the two repositories must advance that
  pin deliberately.
- **Compatibility**: the public enum values, provider labels, CLI registry
  mapping, and target suffix remain. Main tests and scripts fail closed with a
  link to the external lab when a Sun implementation is requested.
- **Evidence**: Sun parity and headless behavior remain external-lab
  evidence, not MoUI product readiness or physical-desktop L3.

## Agent Notes

- **Session context**: completion of the three-stage Sun isolation and
  externalization migration.
- **Validation**: Stage 3 runs the root Sun isolation guard, static metadata
  validators, the repository PR gate, and the external lab's CI/parity gates.

## References

- [MoUI-Sun](https://github.com/wzzc-dev/MoUI-Sun)
- [Stage 1 PR #106](https://github.com/wzzc-dev/MoUI/pull/106)
- [Stage 2 PR #1](https://github.com/wzzc-dev/MoUI-Sun/pull/1)
- [Stage 3 PR #107](https://github.com/wzzc-dev/MoUI/pull/107)
- [ADR 0023](0023-sun-experimental-renderer.md)
- [ADR 0026](0026-release-module-dependency-closures.md)
- `checks/api-freeze.json`
- `scripts/validate-sun-isolation.mjs`
