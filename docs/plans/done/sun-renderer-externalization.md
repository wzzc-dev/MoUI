# Sun Renderer Externalization

- **Status**: done (Stage 3 PR open, pending owner merge)
- **Program**: Item 105, Sun renderer isolation and externalization
- **Base**: MoUI `origin/main`
  `47f71a7416b986ee7f5413a82f92ee6c88c28a1b`
- **External home**: [wzzc-dev/MoUI-Sun](https://github.com/wzzc-dev/MoUI-Sun)
- **Current MoUI-Sun main**:
  `b3535f41bb21ec611e3d01a58d7780cc033224e4`

## Outcome

The experimental Sun CPU raster renderer now lives in `wzzc-dev/MoUI-Sun`.
MoUI no longer contains the renderer implementation, Sun-only examples,
golden and visual-matrix tests, parity tooling, performance provider, or
Sun-specific release/catalog ownership. MoUI retains the public compatibility
surface: `RendererFamily::Sun`, `RendererBackendKind::SunRasterNative`, the
`sun`/`sun-raster-native` labels, the CLI mapping to
`wzzc-dev/moui_sun_renderer`, and the desktop `sun` target suffix.

## Stages

| Stage | Result | Commit / PR |
|---|---|---|
| 1: isolation | Main workspace became Sun-free; Sun-only assets moved under the tracked `sun/` lab; main golden and visual tests became Skia-only; root dependency guard landed. | [PR #106](https://github.com/wzzc-dev/MoUI/pull/106) merged as `47f71a7416b986ee7f5413a82f92ee6c88c28a1b` |
| 2: external repository | Public `wzzc-dev/MoUI-Sun` created, core history extracted from pre-Stage-1 MoUI, lab bootstrapped with its own CI and release catalog. | [PR #1](https://github.com/wzzc-dev/MoUI-Sun/pull/1) merged as `b3535f41bb21ec611e3d01a58d7780cc033224e4` |
| 3: remove local lab | Tracked `sun/` and `.github/workflows/sun-lab.yml` removed; compatibility kept; ADR and documentation updated; unmerged PR opened. | [PR #107](https://github.com/wzzc-dev/MoUI/pull/107), branch `wzzc-dev/moui-sun-remove-lab`; migration commit `cf63351f0e7ad6d663c0178059fb97f86b884bc4` |

## History and Bootstrap

Stage 2 extracted nine commits of core-module history from MoUI at
`7bfa55c263c8ef443a3020bdf8a2dab9dabd33bf` with
`git filter-repo --path moui_sun --path moui_sun_renderer`. The extracted
history ends with `moui_sun/` and `moui_sun_renderer/` at the repository root;
it does not contain a delete-only Stage 1 commit. Stage 2 then bootstrapped the
remaining lab examples, tests, benchmarks, tools, scripts, checks, docs, and
workflows around those modules. Module names and versions stayed unchanged.

## Validation and Evidence

Stage 1 evidence:

- Root workspace was Sun-free; `moui` and main test/tool modules did not import
  or depend on `wzzc-dev/moui_sun` or `wzzc-dev/moui_sun_renderer`.
- Golden baselines were re-recorded from real Skia runs and became host-keyed;
  visual matrix and parity tooling were Skia-only or externalized.
- Main PR gate passed, including the root Sun isolation guard.

Stage 2 evidence:

- MoUI-Sun CI run
  [48792012679](https://github.com/wzzc-dev/MoUI-Sun/actions/runs/48792012679)
  passed Linux, macOS, and Windows jobs.
- Linux: 60-cell Sun/Skia parity average `2.4596%` (limit `3`), worst
  `4.7438%` (limit `10`); Xvfb Showcase capture produced
  `showcase-sun.png` at 1100x680.
- macOS: 976 core tests and 127 provider tests passed; drag and IME smokes
  passed with behavior-evidence markers.
- Windows: 976 core tests and 127 provider tests passed; the Windows Showcase
  Sun entrypoint built.
- The Sun lab records headless/Xvfb/CI results as behavior evidence, not
  physical-desktop L3.

Stage 3 evidence:

- Root Sun isolation guard and its tests pass; a reintroduced `sun/` path or
  Sun module dependency fails closed.
- Documentation/static validators, `moon fmt --check`, workspace checks, and
  the repository PR profile are run on the Stage 3 branch.
- Stage 3 PR [#107](https://github.com/wzzc-dev/MoUI/pull/107) is intentionally
  opened unmerged for owner approval.

## Ownership Boundary

`wzzc-dev/MoUI-Sun` owns the Sun implementation, examples, tests, benchmarks,
parity reports, screenshots, CI, and release catalog. MoUI owns the stable
public compatibility shell and its guards. MoUI does not compile, test,
publish, or release Sun modules, and no MoonBit publish or tag occurs as part
of these three stages. Advancing the pinned MoUI base is a deliberate
MoUI-Sun maintenance action, not an automatic MoUI release dependency.
