# MoUI Tools

This directory is reserved for MoUI framework-specific MoonBit tools.

Do not place `moui_skia` binding checks here; keep those under
`tools/moui_skia/` so the binding tools can move with the binding repository.

Current tools:

- `run_golden_skia/` pins `MOUI_GOLDEN_HOST` to the checked-in macOS or Linux
  baseline key, removes the generic Skia stub overrides from the child
  environment, and runs `moon test moui_tests/golden --target native` with
  inherited stdio. `scripts/run-golden-skia.mjs` is the compatibility wrapper.
- `bump_release_line/` validates a numeric `major.minor.patch` release line,
  updates public module manifests from `checks/release-modules.json`, rewrites
  workspace member dependency pins, and updates the three scaffold version
  constants. `--repo-root` keeps the update testable against a temporary copy.
- `validate_ecosystem_metadata/` checks compatibility, component-quality, and
  portfolio-governance metadata against the release line declared by
  `moui/moon.mod`, including evidence paths and the external consumer gate.
- `support/` is the native-only shared package for CLI parsing, JSON access,
  semver, quoted-value scanning, and generated-source check orchestration.
- `workspace_test_sweep/` enumerates `moon.work` package directories, filters
  host-mismatched packages by platform/provider/manifest tags, runs the
  remaining packages with `moon test`, and runs `moui_tests/golden` separately
  through `scripts/run-golden-skia.mjs`. `--dry-run` prints the selection
  summary and skipped package list without executing tests, and
  `--platform NAME` overrides host detection for cross-host inspection.
- `generate_core_derives/` regenerates `moui/core/derives.generated.mbt` from
  the `#derive(...)` attributes and hand-written `pub impl` trait blocks in
  `moui/core/{paint,semantics,theme}.mbt`; the generated file re-exports
  derived trait methods across package boundaries with explicit `pub extend`
  lines (MoonBit implicit method promotion is deprecated). Write mode formats
  the output with `moonfmt`; `--check` formats a temporary copy and
  byte-compares it with the committed file. The Node entrypoint
  `scripts/generate-core-derives.mjs` is a thin wrapper (pr profile).
- `generate_view_declarations/` emits one `declarations.generated.mbt` per
  `moui/views` package from the declarative manifest
  `checks/viewnode-declarations.json` (ADR 0034 Option B): every
  `ViewNode.declaration` impl in `moui/views` is generated, and the P17
  coverage gate reads the generated impls like hand-written ones. `--check`
  emits and formats a temporary tree, then byte-compares every committed file;
  the Node entrypoint `scripts/generate-view-declarations.mjs` is a thin
  wrapper (pr profile).
- `generate_icon_set/` validates `resource/icons/lucide.json` and emits
  `moui/views/icon/lucide.generated.mbt`, normalizing Lucide shape-start
  relative movetos to absolute `M` commands with explicit relative `l` pairs.
  It preserves JSON source order, and `--check` fails on drift. The Node
  entrypoint `scripts/generate-icon-set.mjs` is a thin wrapper.
- `validate_maintenance_baseline/` audits source-maintenance ratchets for
  oversized implementation/test files, source-level `pub(all)` counts, and root
  facade type-forwarding counts.
- `validate_api_surface/` audits generated `pkg.generated.mbti` files for
  package-size budgets, root facade boundaries, and app-facing view constructor
  return types.
- `validate_check_profiles/` validates `checks/profiles.json`, the source
  catalog for `scripts/check.mjs` PR, daily, platform, theme, and full gates.
- `validate_desktop_capabilities/` validates the schema-1 desktop capability
  matrix and fails closed on missing, duplicate, or malformed rows.
- `validate_portfolio_governance/` layers owner, intent, review, graduation,
  and retirement policy over the canonical route and release-module catalogs.
  It also checks synchronized release coupling, evidence files, generated
  status blocks, stale component API guidance, and HarmonyOS product-class
  drift. Run `node scripts/validate-portfolio-governance.mjs --write-docs` to
  refresh the generated blocks.
- `validate_package_manifest/` validates schema version 1 packaging manifests
  emitted by macOS app-bundle and Windows portable-folder packaging helpers.
- `validate_renderer_provider_manifests/` keeps native platform backend,
  Skia-provider, and WGPU-provider package manifests from depending on the
  wrong renderer or binding packages.
- `validate_window_dependency/` checks that `wzzc-dev/window` resolves from
  mooncakes.io by default and that all known consumers pin the same published
  version.
- `validate_skia_entrypoints/` statically checks featured native Skia
  entrypoints for executable/runtime/provider wiring, keeps platform link and
  macOS route selection owned by provider packages, and rejects repo-only smoke
  behavior in production entrypoints.
- `validate_conformance_capture_manifest/` validates schema version 1
  conformance capture manifests for golden screenshot and Web benchmark
  capture handoffs.
- `validate_web_runtime_handoff_manifest/` validates schema version 1 static
  Web runtime handoff observation manifests without broadening them into browser
  WebGPU, wasm-instantiation, canvas, or pixel smoke.
- `validate_web_runtime_presentation_manifest/` validates schema version 1
  browser-session Web runtime presentation manifests, including WebGPU, wasm
  startup, canvas, resize/input, screenshot markers, and clean target close
  boundaries for local smoke runs.
- `scripts/smoke-check.mjs` validates the checked-in `smoke/gates.json`
  catalog that maps daily, nightly, and release smoke suites to commands,
  structured result shapes, docs, workflows, and ignored `artifacts/` outputs.
- `scripts/smoke-gate.mjs` is the catalog-backed dry-run/run entrypoint for
  selected smoke suites; CI uses it to avoid duplicating suite commands in
  workflow YAML.
