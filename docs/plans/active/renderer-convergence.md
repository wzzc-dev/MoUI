# Plan: Renderer convergence — Skia mainline, non-Skia routes opt-in

- **Status**: active (phase 1 delivered 2026-12-04; phase 2 pending)
- **Goal**: Keep native Skia as the only default native renderer and make the
  WGPU, Sun, and direct Metal routes experimental in practice, not only in
  prose: their suites leave the default check profiles now, and their modules
  leave the default workspace build in phase 2.
- **Non-goals**: no renderer capability work, no API/version change, no
  deletion of the experimental routes, and no change to R1's WGPU
  `diagnostic` classification. The routes stay published and runnable.

## Route treatment

| Route | Platform reach | Position | Default composition root | Default gate | Build switch |
|---|---|---|---|---|---|
| Skia (`moui_skia_renderer` + `moui_skia`) | macOS / Linux / Windows / mobile host | Mainline | yes | `pr`, `daily`, `platform`, `visual` | none; always built |
| Native WGPU (`moui_wgpu_renderer`) | macOS / Linux / Windows | Experimental diagnostic | no | none | `--profile experimental` + focused package commands |
| Sun CPU raster (`moui_sun_renderer` + `moui_sun`) | macOS / Linux / Windows | Experimental, capability-frozen | no | none | `--profile experimental`; capabilities need an ADR note |
| Direct Metal (`moui_metal_renderer`) | macOS only | Experimental L1 frame | no | none | `--profile experimental`; Apple frameworks only, no Skia/wgpu |

## Phase 1 — profile gate (delivered 2026-12-04)

Changes:

- `checks/profiles.json`: new `experimental` profile; Sun tests and golden
  regression removed from `daily` / `pr-native` / `visual`; Metal tests, text
  smoke, and first-frame presentation removed from `platform`; Sun/Skia parity
  removed from `visual`.
- `tools/moui/validate_check_profiles`: R9 guard that requires `experimental`
  and rejects experimental renderer tokens in `pr`, `pr-native`, `daily`,
  `platform`, `visual`, and `full`, plus white-box tests.
- `tools/moui/validate_renderer_provider_manifests`: the `metal` manifest rule
  was dead code (a match arm with no table entry); add the R8 rule
  (no backend, no Skia, no wgpu) and a regression test.
- `docs/invariants.md` R9; `docs/testing.md`, `docs/maintenance.md`,
  `docs/architecture-map.md`, `AGENTS.md` route/profile wording.

Verification:

```sh
moon test tools/moui/validate_check_profiles \
  tools/moui/validate_renderer_provider_manifests --target native
node scripts/validate-check-profiles.mjs
node scripts/validate-renderer-provider-manifests.mjs
node scripts/check.mjs --profile pr-native --list
node scripts/check.mjs --profile daily --list
node scripts/check.mjs --profile platform --list
node scripts/check.mjs --profile visual --list
node scripts/check.mjs --profile experimental --list
```

Acceptance: the four default listings contain no WGPU/Sun/Metal golden or
parity step; `experimental` lists them with host filters; both validators pass.

## Phase 2 — workspace gate

The default workspace build is the remaining burden. `moon check` and
`scripts/run-workspace-tests.mjs` read every `moon.work` member and descend
into sub-packages, so the following dependencies must leave the default
members before the members themselves can leave:

- `examples/showcase/moon.mod` declares `moui_{wgpu,metal,sun}_renderer`;
- `moui_tests/moon.mod` declares the Sun renderer for `golden`,
  `visual_matrix`, and the tester smokes;
- `benchmarks/performance_budget` imports Skia and Sun in its `native` leg;
- `examples/chrome_demo` has a `linux_sun` sub-package;
- `tools_product/.../validate_renderer_capability_consistency` imports Skia,
  WGPU, Sun, Metal, and TUI at once.

### 2A. Decouple the capability-consistency validator

Replace the renderer imports with a checked-in capability catalog (one JSON
file under `checks/`) parsed by the tool, then remove
`moui_{skia,wgpu,sun,metal,tui}_renderer` from its `moon.pkg`. This removes
ObjC++/WGPU/Metal compilation from every macOS `pr-native` run while keeping
the report comparison. Files: `checks/renderer-capabilities.json` (new),
`tools_product/moui/validate_renderer_capability_consistency/{main.mbt,moon.pkg,main_wbtest.mbt}`,
`docs/renderer-capability-report.md` if the catalog shape needs a pointer.

### 2B. Split the renderer lab into modules

- Create `examples/showcase/lab` (module `examples/showcase/lab`) and move
  `macos_wgpu`, `macos_metal`, `macos_sun`, `linux_wgpu`, `linux_sun`,
  `windows_wgpu`, `windows_sun` there. Move their renderer pins out of
  `examples/showcase/moon.mod`.
- Create `moui_tests/lab` (module `moui_tests/lab`) and move `golden`,
  `visual_matrix`, `metal_renderer_smoke`, `wgpu_renderer_smoke`, and the
  `tester/macos_sun_*` smokes there; move the Sun/Metal/WGPU pins out of
  `moui_tests/moon.mod`.
- Move the Sun leg of `benchmarks/performance_budget/native` into a lab
  benchmark module, and move `examples/chrome_demo/linux_sun` into the lab
  showcase module.
- Update `checks/platform-matrix.json` `showcasePackage` paths, the scripts
  that launch them (`capture-showcase-sun.sh`, `macos-metal-presentation-smoke.sh`,
  Windows packaging defaults), and the doc links that name the old paths.

### 2C. Default/lab workspace switch

- Keep `moon.work` Skia-only and add `moon.work.experimental` as the full
  workspace (default members + lab modules).
- Add `scripts/renderer-lab-mode.sh on|off|status` mirroring
  `scripts/window-dev-mode.sh`, plus `tools/moui/validate_renderer_lab_mode`
  and invariant R10: default `moon.work` must not list lab members; the lab
  file must be a strict superset.
- Make `scripts/run-workspace-tests.mjs` operate on the active `moon.work`
  (it already reads that file), so the default PR sweep skips lab packages.
- Add a scheduled/manual `renderer-lab` CI job that switches the workspace on
  and runs `sh scripts/check.sh --profile experimental`.

### Phase 2 verification

```sh
moon --dry-run check --target native   # record compile-target count before/after
node scripts/run-workspace-tests.mjs   # record package/member count before/after
moon check                              # wall time and _build size before/after
sh scripts/renderer-lab-mode.sh status
node scripts/validate-renderer-lab-mode.mjs
sh scripts/check.sh --profile experimental
```

Acceptance: default `moon check` and the PR sweep have no lab member and no
experimental renderer dependency; `renderer-lab-mode.sh on` restores the full
workspace; the `experimental` profile passes on the full workspace.
