# Testing

MoUI uses bounded validation by default. The main line is package tests, Web
`wasm-gc` builds, static/metadata guards, and explicit manual smoke runs when a
real platform, browser, or renderer must be observed. Do not commit generated
`artifacts/`; they are local or CI evidence only.

<!-- BEGIN GENERATED PLATFORM TIER MATRIX -->
| Tier | Canonical routes | Gate |
|---|---|---|
| Tier 1 | `macOS Skia`, `Web wasm-gc WebGPU (Canvas2D fallback)` | Blocking: PR build/test, daily presentation, and release evidence |
| Tier 2 | `Windows Skia`, `Linux Skia` | Blocking: L0-L2 and first frame; complete L3 may remain partial |
| Tier 3 | `Android window-hosted Skia`, `iOS window-hosted Skia`, `HarmonyOS window-hosted Skia`, `WeChat Skyline Canvas2D` | Non-blocking: scheduled/manual build, run, and evidence |

Tier, L0-L3 evidence, and `product_class`/`ready` are independent. Source: `checks/platform-matrix.json`; actual observations remain in `checks/platforms/*.json`.
<!-- END GENERATED PLATFORM TIER MATRIX -->

## Daily

Run the daily validation script for routine app or framework work:

```sh
sh scripts/check.sh --profile daily
```

The script runs local dependency guards, guidance consistency, maintenance
baseline ratchets, API surface checks, renderer provider and native Skia
entrypoint static checks, generated repository facts and source-file policy,
smoke gate catalog validation, `moon check`, generated
public-interface drift detection, core package tests, Web wasm-gc package tests,
native Skia mainline package tests, internal `moui_tests/tester` harness tests,
`moui_devtools` snapshot/debug tests, Showcase app tests,
and Web builds.

### Real-Skia assertions are fail-closed

The generic check profiles force `MOUI_SKIA_DISABLE_PREBUILD_SKIA=1`, which
links the no-Skia stub and makes `skia_available()` false. Tests in
`moui_skia_renderer`, `moui_skia/native`, and
`moui_tests/text_conformance/native` that assert against a linked Skia
provider therefore do **not** return early on the stub: they call
`require_skia_available()` / `require_skia_native_text_available()` /
`require_conformance_skia_available()`, which `fail()` when the provider is
absent. A stub-mode run of those packages reports the missing provider as
failures instead of a green "passed" that asserted nothing.

The assertions only count in a real-Skia run. The `daily` profile's
`real-Skia renderer and text conformance tests` step (and the
`linux-test-matrix` CI job) runs `node scripts/run-real-skia-tests.mjs`, which
removes the stub override, pins `MOUI_SKIA_STUB_MODE=build`, and requires the
declared (`moon test --outline`) and executed (`Total tests: N`) counts to
match for `moui_skia_renderer`, `moui_skia/native`, and
`moui_tests/text_conformance/native`. The PR `pr-native` profile runs the
Web `wasm-gc` text conformance package, which has no Skia link. The
`moui_skia` root package (`moon test moui_skia`) stays in `daily` as a
stub-safe package; its `native` subpackage is covered only by the real-Skia
runner, because `moon test <module root>` does not descend into subpackages.

The source-file policy scan covers the main repo's own roots only:
`moui_studio` is a subrepo with its own size gates (parallel CI), so its
files and ratchets are deliberately absent from
`checks/source-file-policy.json` and a studio submodule bump never
re-baselines the main repo's budgets (2026-10-16 owner decision).

The workspace test sweep follows the same split: the PR gate job runs
`moon run tools/moui/workspace_test_sweep --target native --` right after the
native profile, which derives every member from `moon.work` and skips
`moui_studio`. Generic packages run on every host; packages tagged for another
host or provider are skipped and printed with their tags, so mobile targets are
omitted from desktop-host runs. `moui_tests/golden` is removed and run serially
through `node scripts/run-golden-skia.mjs` after the remaining packages pass,
preserving its real Skia provider. Pass `--dry-run` to print the selection
without running tests. Host-specific coverage remains in the host-guarded platform profiles and iOS
host-simulator path. The job reuses `_build`; studio tests stay in `wzzc-dev/moui_studio` CI, so checkouts need no Rust toolchain.

`checks/source-file-policy.json` ceilings are quantum values, not snapshots: every `ratchets[].maxLines` must be a multiple of `logic.budgetStepLines` (25 lines).
Growing a registered file inside its quantum needs no registry edit, and shrinking
one leaves the ceiling alone instead of demanding a bookkeeping commit. New files
over `logic.hardLimitLines` (1200 lines) still require a human to classify or
register them; that friction is deliberate.

The daily gate is sourced from `checks/profiles.json` and can be inspected with
`node scripts/check.mjs --profile daily --list`. Representative command tokens
that should stay synchronized with the catalog include:

```sh
node scripts/lint-scripts.mjs --profile pr
node scripts/validate-workflow-yaml.mjs   # offline PyYAML parse of .github/workflows/*.yml
node scripts/validate-check-profiles.mjs
node scripts/validate-scaffold-version-pins.mjs   # generated projects pin the published release line
node --test scripts/moui-dev-hot-artifacts.test.mjs   # stale dev_hot diagnosis (check.mjs runs it before Moon)
node scripts/validate-portfolio-governance.mjs
node scripts/validate-guidance-consistency.mjs
node scripts/validate-api-surface.mjs
node scripts/validate-viewnode-declaration-coverage.mjs   # ViewNode struct fields are keyed or exempt (ADR 0034, P17)
moon -C tools test --target native                        # every tools/moui package in one process
node scripts/generate-repo-docs.mjs --check
node scripts/validate-window-dependency.mjs
node scripts/validate-harness-invariants.mjs
node scripts/validate-maintenance-baseline.mjs
node scripts/validate-doc-budget.mjs
node scripts/validate-tool-test-coverage.mjs
node scripts/validate-backend-renderer-boundary.mjs
node scripts/validate-renderer-provider-open-extension.mjs
node scripts/validate-backend-common-boundary.mjs
node scripts/validate-window-lifecycle-boundary.mjs
node scripts/validate-core-theme-no-control-surface.mjs
node scripts/validate-host-import-baseline.mjs
moon run tools/moui/validate_source_file_policy --target native
node scripts/check-website-docs.mjs
node scripts/validate-renderer-provider-manifests.mjs
node scripts/validate-skia-entrypoints.mjs
node scripts/validate-gpu-promotion-manifest.mjs docs/gpu-promotion-manifest.example.json
node --check scripts/test-moui-prebuild.mjs
node scripts/test-moui-prebuild.mjs
node --check scripts/generate-grapheme-break-fixtures.mjs
node scripts/generate-grapheme-break-fixtures.mjs --check
node scripts/test-web-canvas2d-lazy-fallback.mjs
node scripts/test-web-bundle-tools.mjs
node scripts/smoke-check.mjs --check
moon check
node scripts/check-generated-interfaces.mjs
moon test moui/core --target native
moon test moui/views --target native
moon test moui/runtime --target native
moon test moui_richtext --target native
moon test moui_webview --target native
moon test moui_agent --target native
moon test moui_agent/mcp --target native
moon test moui_agent/stdio --target native
moon test examples/agent_counter --target native
moon test moui/render --target native
moon test moui_skia_renderer --target native
moon test moui/backend --target native
moon test moui_tests/tester --target native
moon test moui_devtools --target native
moon test moui_skia --target native
moon test moui_web_renderer --target wasm-gc
moon test moui/backend/web --target wasm-gc
moon check moui/runtime --target wasm-gc
moon check moui_richtext --target wasm-gc
moon check moui_webview --target wasm-gc
moon test moui_agent --target wasm-gc
moon test moui_agent/mcp --target wasm-gc
moon test examples/agent_counter --target wasm-gc
moon test examples/showcase/app --target native
moon build examples/showcase/web_wasm --target wasm-gc
node scripts/validate-web-runtime-handoff.mjs
```

Documentation is budgeted separately: `node scripts/validate-doc-budget.mjs` counts
Markdown lines under the roots declared in `checks/doc-budget.json` (`docs/` only)
and fails above `maxLines`. The generated `website/web_wasm/docs/` mirror and
`memories/repo` are outside the roots, so the number a contributor has to cut is
the number they actually maintain. The ceiling is a ratchet: session logs and
retired plans get folded or deleted instead of raising it.

Design Systems is addon diagnostic coverage. Use
`sh scripts/check.sh --profile theme` when changing `moui_theme` or
`examples/design_systems`.

Native WGPU is an out-of-tree Tier 3 diagnostic in
[`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu); it is never
default or `auto` and is not in this repository's check profiles. Use
`sh scripts/check.sh --profile full` for route changes or the workspace hotspot
guard; it runs the daily maintenance baseline plus the full-scope hotspot scan without expanding the daily gate.

The generated-interface step snapshots tracked `pkg.generated.mbti` files, runs
one workspace-wide `moon info`, and fails only when generation creates new
differences. This keeps the check useful in a dirty working tree while a clean
CI checkout still rejects uncommitted public-interface drift.

### Declared vs executed test matrix

`moon test <module path>` runs only that module's root package. For example,
`moon test moui/views --target native` does not execute
`moui/views/button`, `moui/views/text`, or any other subpackage. Pass every
package explicitly when the goal is to prove the tree ran:

```sh
moon test moui/views moui/views/button moui/views/text --target native
```

`node scripts/run-skia-test-matrix.mjs` owns the explicit package list for the
key native and Web groups and reports two different numbers per group:

- **declared**: test entries printed by `moon test ... --outline`;
- **executed**: the `Total tests: N` line from the actual `moon test` run.

The matrix fails when those numbers differ, when the run has any failure, or
when MoonBit omits the `Total tests` line. It writes
`artifacts/test-matrix/report.json` plus per-group logs under
`artifacts/test-matrix/logs/`; both are local/CI evidence and stay out of git.

The native groups cover `moui/core`, `moui/runtime`, `moui/views` and every
views subpackage, the host-independent `moui/backend` tree and `accesskit`,
`moui/render`, `moui/services`, `moui/apphost`, `moui_skia_renderer`,
`moui_richtext`, and `moui_tui_renderer`. The Web groups cover
`moui_web_renderer`, `moui/backend/web`, and the Showcase wasm-gc build.
Host-specific backend packages such as `moui/backend/linux` stay in the
`platform` profile, where their portal/runtime environment is part of the
contract.

On Linux, Skia resolves and links the versioned runtime loader soname
`libvulkan.so.1` (`-l:libvulkan.so.1`) instead of requiring unversioned
`-lvulkan` or `LIBRARY_PATH`; `libvulkan1` is the only required package
(`scripts/set_linux_deps.sh` installs it). `moui_skia/build.mbtx` finds it via
the C compiler, `MOUI_SKIA_VULKAN_LIBRARY` (directory or file), or standard
runtime directories. `moui doctor` checks the same resolution and reports
`sudo apt-get install -y libvulkan1`; `node scripts/run-skia-test-matrix.mjs`
exits before running if the loader is unavailable.

The matrix forces `MOUI_SKIA_STUB_MODE=build` by default so native stub C++
changes are compiled from the checkout instead of being hidden by a stale
published stub archive. Pass `--stub-mode auto` only when explicitly testing
the published asset path. The same run is available through the profile
facade:

```sh
sh scripts/check.sh --profile matrix
```

### Accessibility evidence

Accessibility has three evidence levels. L1 package tests validate the committed semantics contract, generation checks, focus/modal behavior, and Agent wire shape. L2 queries and operates the real platform tree through AX,
UIA, AT-SPI, Chrome CDP, or Safari `AXWebArea`; L3 records matching
screen-reader navigation and spoken output, which an L2 client cannot substitute.

Windows has matching-host UIA L2 via `scripts/windows-accessibility-evidence.ps1`; a separate NVDA L3 run (11/11 navigable speech plus structural separator at `cbb0d1ca594`) passes `node scripts/validate-windows-screenreader-evidence.mjs --require-passed --check-artifacts`; Narrator has a partial L3 (10/11 navigable speech at `9681eb134`; `a11y.grid` blocked) validated by `node scripts/validate-windows-narrator-evidence.mjs --require-observed --check-artifacts`. Linux passes L2 AT-SPI on `ubunutu2404` (Ubuntu 24.04.5 LTS, kernel 6.8.0-147-generic, x86_64; Weston 13.0.0 headless, isolated `dbus-run-session`, libatspi 2.52.0) at commit `0931366ad9ced42a21785333a68e58dcc6e587c5` using `dbus-run-session -- node scripts/record-linux-accessibility-evidence.mjs --require-passed --skip-build` and `node scripts/validate-linux-accessibility-evidence.mjs`: 12/12 Probe IDs, 14/14 actions, dialog open/dismiss, focus/live signals, generation-tracked receipts, clean lifecycle, and hash/provenance checks; the L2 manifest sha256 is `dac6a40c2e41acf14f0b095ec51dc7b905d313036a12932af30831132fd5f228`. Linux screen-reader L3 is separate and never promotes this L2 record. A matching-commit owner-authorized assisted GNOME X11 session on the same host/OS/architecture passed L3 with system Orca 46.1, speech-dispatcher 0.12.0~rc2, a live PulseAudio/PipeWire sink, 11/11 navigable-control navigation, and actual Orca speech-log output; `a11y.separator` remained structural evidence. The L3 manifest sha256 is `8f1d7048b3e88f2bc1dc110e66ba8cb1a124e14f51c356c1dc34f78e89761ef4`, the speech log sha256 is `902bb47309f0ed3974ee00420187c97369ed62ba81aea222b58cb77e9a6babf7`, and `node scripts/validate-linux-orca-evidence.mjs --require-passed` passes. The Showcase binary built from the same commit is `43b36f168a39a6d77cfcc469e98e757acf0c769b3d7866efc9512a5d757096e7`; its separately kept build log is `2640ec1d93c0aa3bc7afcf86ba996e77a0798df9814915b9dcfc7da6edf8183c`. Missing prerequisites still produce blocked evidence; the validator rejects headless, SSH-tty, L2-only, log-only, partial, or placeholder records (see `scripts/linux-orca-evidence.md`). Physical desktop, exhaustive control/state parity, keyboard-only parity, libatspi cache, future desktop versions, and Vulkan/GPU remain unverified.

On macOS, grant Accessibility permission to the shell or Agent host that runs
the probe, then use:

```sh
scripts/macos-accessibility-probe.sh --require-passed
node scripts/validate-accessibility-foundation.mjs \
  --evidence artifacts/accessibility/macos/manifest.json \
  --require-native-client
```

The producer queries the external AX tree by stable `a11y.*` identifiers,
performs actions, and matches each action to its bridge request and
exact-generation receipt. Missing TCC permission or incomplete evidence yields
a failed manifest and never promotes capability.

VoiceOver L3 is separate: after authorization, ordinary `VO` shortcuts and
VoiceOver's own OCR captions are recorded; blocked evidence fails
`--require-screen-reader`. On 2026-12-05 operator `zc` recorded all 11 navigable
Probe controls plus `a11y.separator` at head `352b2c2cb`; see the runbook. Web VoiceOver L3 uses the same fail-closed rule: `node scripts/capture-web-voiceover-session.mjs` records an owner-authorized session, and `node scripts/validate-web-screen-reader-l3.mjs --require-passed --require-artifacts --verify-captions --family chrome` rejects AX/DOM/typed-text substitutes or missing captions; on 2026-12-06 Chrome 157.0.8103.38 passed, while Safari and Edge L3 remain unverified.

The five-scenario matrix covers menu, modal dialog, text/IME, dynamic live
region, and multi-window. `scripts/macos-accessibility-scenarios.sh` records AX
L2, captures owner-authorized VoiceOver caption OCR, and fails validation when
any scenario, hash, host, or commit is missing or unverified.

```sh
node scripts/record-macos-voiceover-evidence.mjs --status
node scripts/record-macos-voiceover-evidence.mjs --write-blocked
node scripts/validate-accessibility-foundation.mjs --evidence artifacts/accessibility/macos/voiceover-full/manifest.json --require-screen-reader
```

Mobile screen-reader evidence is separate from native accessibility-tree evidence: schema v2 in `checks/accessibility-mobile-screen-reader.json` records physical inventory, device identity, OS/build, TalkBack/VoiceOver service, navigation, spoken output, and provenance; semantics/provider publishes stay under `semanticsEvidence` with `level=L2`.
```sh
node scripts/capture-mobile-screen-reader-inventory.mjs
node scripts/validate-mobile-screen-reader-evidence.mjs --verify-artifacts
node scripts/validate-mobile-screen-reader-evidence.mjs --require-passed
node --test scripts/test-mobile-screen-reader-evidence.mjs
```
`--require-passed` fails closed unless each platform has a passed physical session with linked navigation and spoken output, printing exact prerequisites; emulator/simulator records stay `physicalDeviceClaim=false`. The producer (`--help`) hashes inventory/session artifacts and snapshots beside them without overwriting cited evidence.

### Linux RISC-V64 Experimental Route

The RISC-V64 route is a non-blocking scheduled/manual architecture variant of
`linux/skia`; it does not change the generated 14-route canonical matrix. Its
locked Ubuntu sysroot and Zig toolchain are described in
`checks/toolchains/linux-riscv64.json`.

```sh
bash scripts/prepare-linux-riscv64-sysroot.sh \
  --output .cache/moui/riscv64/sysroot/ubuntu-24.04.4-riscv64
bash scripts/linux-riscv64-cross-build.sh \
  --sysroot .cache/moui/riscv64/sysroot/ubuntu-24.04.4-riscv64 \
  --target-dir _build/riscv64-linux-gnu \
  --log-dir artifacts/linux-riscv64 \
  --run-qemu
```

The helper's L0 evidence is the Showcase ELF architecture report. L2 requires
QEMU markers from both real-Skia offscreen smokes, including the async image
second frame and SkParagraph text/emoji output. QEMU evidence is
renderer-only; it must not be folded into Linux Wayland L3 status. Validate
metadata and helper failure contracts without a sysroot with:

```sh
node scripts/validate-platform-matrix.mjs
moon test tools/moui/validate_platform_matrix --target native
bash scripts/test-linux-riscv64-cross-build.sh
```

`.github/workflows/moui-linux-riscv64-cross-build.yml` is the non-blocking
scheduled/manual producer. It uploads the sysroot package/checksum manifests,
Release build log, ELF reports and checksums, renderer smoke log, and
SkParagraph text/emoji smoke log. L3 remains a separate matching-device gate.

The `external-consumer.yml` workflow copies the selected base, Skia, or Web
fixture outside the checkout. Registry mode validates the stable
`wzzc-dev/moui@0.3.2` base artifact; package mode validates the current head
archives for base-only, Skia, and Web consumers. The registry probe moves with
the minimum compiler line because registry artifacts are immutable: 0.3.2 is
the first release compatible with MoonBit 0.10.20's `Json(value)` interface.
Package-mode `moon tree` checks also reject concrete renderers and
diagnostic/test dependencies from the base closure. Every resolved
`.mooncakes` path must report `monorepoSource=false`:

```sh
node scripts/external-consumer-ci.mjs --source registry --profile base
node scripts/external-consumer-ci.mjs --source package --profile base
node scripts/external-consumer-ci.mjs --source package --profile skia
node scripts/external-consumer-ci.mjs --source package --profile web
```

## Focused

Application package tests build a runtime from the app program and assert on
drawn output through the shared `wzzc-dev/moui/runtime/test_support` widget
harness (`WidgetHarness::from_program`, `tap_text`, `has_text`, plus the
`widget_*` free functions). Import it `for "test"` only — it is test support,
not an app-facing facade. `examples/counter/app`, `examples/settings/app`,
`examples/file_importer/app`, `examples/mo_desktop/app`, and
`examples/harmonyos_demo/app` are the reference users. The harness lives in
the `moui` module rather than the unpublished `moui_tests` module because
`moui_tests` depends on example modules and the reverse app-test import would
be a module cycle.

Run app tests through the CLI wrapper when you want the project defaults:
`moui test` (app package, native target), `moui test --target wasm-gc`, or
`moui test --json` for a machine-readable envelope.

### Golden image regression (`moui_tests/golden`)

```sh
moon test moui_tests/golden --target native
```

The golden suite renders small deterministic scenes (solid/rounded rects,
linear gradient, clip+transform+opacity, path fill) through the real Skia
raster provider in-process and gates the RGBA pixels three ways: a perceptual
gate (two presentations through independent renderer instances diff at zero
through `pixelmatch`), a cache gate (a second render through the same renderer
stays pixel-identical), and the golden gate itself (each scene's FNV-1a hash of
its RGBA bytes equals a checked-in, host-keyed constant in
`moui_tests/golden/baselines.mbt`). A content probe verifies known scene pixels
directly so an opaque hash cannot hide a silently dropped command.

The wrapper `node scripts/run-golden-skia.mjs` removes the generic stub override
and sets `MOUI_GOLDEN_HOST` from the real host. Baselines are separate for macOS
and Linux; the test fails closed when that variable is missing or names an
unknown host instead of falling back to another renderer. The profile step is
gated to macOS in `pr-native`; the `visual` profile does not run this
macOS-only pixel baseline. When an intentional renderer or draw-command change
moves a hash, read the actual value from the failing test's diff, paste it over
the matching host constant in `baselines.mbt`, and record the reason in the
commit message — the same ratchet flow the maintenance
baselines
use.

### Control-state matrix (`moui_tests/visual_matrix`)

```sh
node scripts/visual-control-matrix.mjs
```

Renders every interactive control (`button`, `text_field`, `checkbox`,
`radio`, `toggle`, `slider`) at `default / hover / pressed / focused /
disabled` in both the Desktop light and dark schemes through the offscreen
raster path, and writes one PNG per cell plus `report.json` under
`artifacts/visual-matrix/`.

The gate fails on three conditions:

- `missing_states`: an expected state paints a command list identical to the
  resting state, i.e. the control has no visual response for a state its token
  model claims to support;
- `blank`: a control paints no commands at all;
- `missing_transitions`: a control that declares a hover/press transition does
  not blend at half duration (compared with both the resting and terminal
  commands), or the same paint under reduced motion does not equal the
  terminal commands.

State detection compares draw commands, not pixels, so a color-only change
counts even though the bare test host has no glyphs (the matrix PNGs use the
matrix renderer's fallback face). Expected states and transitions live in the tool's
`matrix_controls()` manifest next to each control's design intent. The script
runs in the `visual` profile.

Per-control doc sheets are generated from the same cells:

```sh
node scripts/generate-control-previews.mjs         # write docs/assets/controls/*.png
node scripts/generate-control-previews.mjs --check # fail on drift
```

One sheet per control: top row light, bottom row dark; left to right
default/hover/pressed/focused/disabled. The sheets are Skia-rendered (real
glyphs) and committed; `docs/view-catalog.md` links them and the website sync
copies `docs/assets/**` into the generated docs tree. `--check` decodes the
checked-in PNG and compares pixels, so it is robust to encoder/zlib
differences. Hosts without a Skia build (the `visual` profile disables the
immutable prebuild) print `control previews: skipped` and keep the matrix gate
as the hard check; a Skia-capable developer machine verifies the sheets.

### External Sun lab

```sh
git clone https://github.com/moui-mbt/moui_sun
```

Sun implementation tests, Showcase entrypoints, control matrices, and the
Sun/Skia visual-parity gate live in
[`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun), including its
sibling-MoUI setup and CI instructions. They are not gates or dependencies of
this repository. Headless/Xvfb/CI results there are behavior evidence, not
physical-desktop L3 evidence.

### Gallery screenshots (`moui_tests/gallery_screenshots`)

The README and homepage screenshots are renders, not manual captures. The tool
mounts `examples/gallery/app` at its published window size (1080×820), paints
it through Skia at 2×, and replaces the runtime's leading white clear with the
theme background so both schemes stay honest:

```sh
node scripts/generate-gallery-screenshots.mjs         # resource/screenshots/gallery-{light,dark}.png
node scripts/generate-gallery-screenshots.mjs --check # fail on drift (visual profile)
node scripts/generate-gallery-screenshots.mjs --website # also refresh the WebP copies
```

`--check` compares decoded pixels against the committed PNGs and prints
`gallery screenshots: skipped` on hosts without Skia, matching the control
previews. `--website` writes `resource/screenshots/website/gallery-*.webp` with
`cwebp`; run `node scripts/gen-website-showcase-assets.mjs` afterwards to copy
them into `website/web_wasm/assets/screenshots` and refresh the generated asset
map.

The same offscreen path is exposed to projects as `moui screenshot [project]`
(see [development.md](development.md#headless-screenshots)); it renders the app
package's `program()` once and encodes the PNG in the CLI.

Provider composition and backend common boundary edits use the following minimum loop
before broader profiles:

```sh
moon test moui/render --target native
moon test moui_skia_renderer --target native
moon test moui_web_renderer --target wasm-gc
moon check moui_web_renderer/canvas2d --target wasm-gc
moon test moui/backend/wechat --target wasm-gc
node scripts/test-web-canvas2d-lazy-fallback.mjs
moon test moui/backend/common --target native
node scripts/validate-renderer-provider-open-extension.mjs
node scripts/validate-backend-common-boundary.mjs
node scripts/validate-window-lifecycle-boundary.mjs
```

The backend common boundary validator is a required PR-profile failure gate. It checks
direct bridge use by desktop/Web backends, shared embedded-runtime use by the
three mobile backends, forbidden bridge-helper redefinitions, and the fixed
WeChat `direct-canvas-callback` boundary. It has no similarity score, threshold,
budget, allowlist, or expiry date. Rendering-composition changes also require
the path-triggered macOS Skia and Web presentation smokes before a runtime claim.

### Architecture convergence validators (ADR 0017–0024)

The four architecture validators from the convergence plan are enforced gates
(PR profile per `checks/profiles.json`; also in the daily token list above)
and map to invariants P3/P5/P6/M6:

```sh
node scripts/validate-core-theme-no-control-surface.mjs  # core keeps no control-only theme/API surface (ADR 0017, P3)
node scripts/validate-host-import-baseline.mjs           # backend default imports stay contracts-only (ADR 0018, P5)
node scripts/validate-renderer-provider-open-extension.mjs  # render providers stay open-extension; no central matrix (ADR 0019, P6)
node scripts/validate-backend-common-boundary.mjs       # platform adapters use the single backend/common owner (ADR 0025, P10)
node scripts/validate-window-lifecycle-boundary.mjs     # seven backends share lifecycle/frame ownership; window dispatch is physical-only (skips the window-package half with a printed note when the optional `window` submodule is not checked out)
```

Run them when touching their change surface: core/theme layering, host
contracts, renderer provider composition, or platform adapters — the same
surfaces the PR profile gates. Platform duplication is resolved in code when
found; it is not recorded as an accepted similarity budget. Renderer-provider
manifest budgets remain a separate ADR 0019 policy.

**Platform profile expectation.** `sh scripts/check.sh --profile platform`
runs shared platform service checks for host/Web contracts and opportunistic
Linux protocol/cache sanity, then `checks/profiles.json` owns the
host-specific backend/provider package steps. The four validators above are
PR/daily gates; the platform profile adds the matching backend/provider
package tests, and path-triggered platform smokes remain required before a
runtime claim.

Playground-focused checks should cover both MoonBit editor behavior and the
static browser bundle:

```sh
moon test moui_richtext/code_editor --target native
moon check moui_richtext/code_editor --target wasm-gc
moon test website/playground/app --target native
moon build website/playground/web_wasm --target wasm-gc
node scripts/generate-playground-assets.mjs --out dist/playground
node --check website/playground/host/compiler-worker.js
node --check website/playground/host/playground-bridge.js
node --check website/playground/host/preview-host.js
node scripts/test-playground-assets.mjs --root dist/playground
```

Use smaller package checks while editing implementation code:

```sh
moon test moui/core --target native
moon test moui/views --target native
moon test moui/runtime --target native
moon test moui_richtext --target native
moon test moui_webview --target native
moon test moui_agent --target native
moon test moui_agent/mcp --target native
moon test moui_agent/stdio --target native
moon test examples/agent_counter --target native
moon test moui/render --target native
moon test moui_skia_renderer --target native
moon test moui_web_renderer --target wasm-gc
moon test moui/backend --target native
moon test moui/backend/common --target native
moon test moui/backend/common/lifecycle --target native
moon test moui/backend/common/frame --target native
moon test moui/backend/common/image --target native
moon test moui/backend/common/input --target native
moon test moui/backend/common/services --target native
moon test moui/backend/common/services/desktop --target native
moon test moui/backend/common/services/embedded --target native
moon test moui/backend/common/services/native --target native
moon test moui/backend/common/image/native --target native
moon test moui/backend/common/embedded --target native
moon test moui/backend/android --target native
moon check examples/showcase/android_window_hosted --target native
moon test moui/backend/ios --target native
moon check examples/showcase/ios_window_hosted --target native
moon test moui/backend/harmonyos --target native
moon check examples/showcase/harmonyos_window_hosted --target native
moon test moui/backend/web --target wasm-gc
moon test moui_tests/renderer_contract --target native
moon test moui_tests/tester --target native
moon test moui_devtools --target native
moon test moui_skia --target native
moon test examples/counter/app --target native
moon test examples/showcase/app --target native
moon test examples/pdf_workbench/app --target native
moon test examples/pdf_workbench/pdflite_adapter --target native
moon test examples/pdf_workbench/pdflite_service_protocol --target native
moon test examples/pdf_workbench/pdflite_service_native_transport --target native
moon test examples/pdf_workbench/pdfium_adapter --target native
moon check examples/showcase/android_window_hosted --target native
moon check examples/showcase/ios_window_hosted --target native
MOUI_SKIA_DISABLE_PREBUILD_SKIA=1 moon test examples/harmonyos_demo/app --target native
MOUI_SKIA_DISABLE_PREBUILD_SKIA=1 moon check examples/showcase/harmonyos_window_hosted --target native
sh scripts/window-hosted-hostsim-smoke.sh
```

Native WGPU diagnostic tests live in
[`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu). Use `moon fmt`
before handoff. Run `moon info` and review
`pkg.generated.mbti` diffs after public API changes, then run
`node scripts/validate-api-freeze.mjs`; refreshing `checks/api-freeze.json` is
the approval record and needs a release note (and the next line for removals or
signature changes).

When splitting oversized implementation or test files, reducing source-level
`pub(all)`, shrinking the root facade, or changing MoonBit-backed validator
wrapper scripts, run the maintenance baseline guard and ratchet the relevant
budget downward in the same change. MoonBit-backed JS validators should stay
thin compatibility shims over `scripts/lib/moonbit-tool-runner.mjs`; avoid
reintroducing local process runners, direct filesystem parsing, or hard-coded
native `_build` executable paths there.

## Script Tooling Policy

Script changes follow the same clarity-first rule as framework code. Prefer a
MoonBit `tools/...` package when the work is repository validation, source or
manifest scanning, deterministic generation, or smoke catalog planning that can
be covered by `moon check` and `moon test`. Keep existing `node scripts/*.mjs`
commands as stable wrappers when CI or users already depend on them.

Keep Node for browser/CDP, Web smoke, HTTP/GitHub artifacts, npm ecosystem
work, and the `scripts/smoke-gate.mjs` execution layer. Keep sh/PowerShell thin
for environment setup and platform dispatch; Windows MSVC, vcpkg, and zlib
setup remains PowerShell-owned. Use `.mbtx` for short standalone scripts only,
then graduate maintained CI behavior to `tools/...`.

`scripts/check.mjs` and `scripts/lib/check-runner.mjs` remain Node: as the profile
execution layer (flags, `dev_hot` scan, bootstrap, ordering/stdio/exit), they must run before MoonBit boots.

`rule`/`dev_build` only performs deterministic pre-build generation, never installs dependencies or runs smoke, networking, or environment mutation.

## Check Profiles

`scripts/check.mjs` is the checked profile runner:

```sh
node scripts/check.mjs --profile pr --list
sh scripts/check.sh --profile daily
sh scripts/check.sh --profile platform
sh scripts/check.sh --profile theme
sh scripts/check.sh --profile full
sh scripts/check.sh --profile matrix
```

CI profile jobs use the shell wrapper. `pr` is composite: `pr-static` (script lint,
policy validators, MoonBit tool tests) then `pr-native` (format, `moon check`,
generated-interface drift, package test matrix, Web wasm-gc builds). Locally
`sh scripts/check.sh --profile pr` runs both; `ci.yml` puts `pr-static` on
`ubuntu-24.04` and `pr-native` plus the workspace sweep on macOS, so a pull request
pays for one compile graph on the only runner that resolves mainline Skia and
ships ObjC++. A composite may declare `steps: []` when `includes` delegates every
step; `validate-check-profiles` enforces that.

Three cost rules in `ci.yml` are easy to undo by accident:

- `pr-static` is Linux-host only: run `bash scripts/set_linux_deps.sh --wayland`
  first, and keep anything needing a real Skia link (including the renderer
  capability consistency tool) in `pr-native`; that step's
  `"host": "darwin"` makes a local Linux/Windows `pr` run print it as skipped.
- docs-only pull requests (`docs/`, `memories/`, `website/web_wasm/docs/`, `*.md`)
  skip compile jobs; the static guards still run because they validate docs.
- `macos-packaging` and `benchmark-scaffold` are push/dispatch-only landing
  checks whose failure modes (bundle layout, structural build counters) do not
  change in a review.

The release onboarding smoke `node scripts/scaffold-smoke.mjs` creates a project
with `moui new`, checks its `moon.mod` pins against `moui --version`, runs
`moon check --target native`, `moui agent inspect`, and `moui agent validate`
with `--checks build,test`; desktop/Web acceptance stops at
inspect/drive/validate/package, while `--full-validate` adds doctor and verify,
which fails `runtime_evidence_missing` without embedded-runtime evidence. It
repeats the pin check for `moui agent init --here`. Install the CLI first with
`moon install ./moui_cli/cmd/moui`; dispatch `MoUI CI` with
`run_scaffold_smoke=true` after publishing (matrix: Ubuntu, macOS, Windows).

`ci.yml` also runs `sh scripts/check.sh --profile platform` for Linux platform
contracts, and a separate Linux `linux-test-matrix` job installs
`libvulkan1`, runs `node scripts/run-skia-test-matrix.mjs`, and uploads the
counted report/log artifact. The Windows MSVC job keeps its MSVC/build/package
steps explicit and only verifies the PowerShell wrapper parses the PR profile:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\windows\check.ps1 -Profile Pr -DryRun -Json -SkipSubmoduleInit
```

Use focused `moon test ...` package commands while editing. The `platform`
profile starts with shared platform service checks for host/Web contracts and
opportunistic Linux protocol/cache sanity, then `checks/profiles.json` owns the
host-specific backend/provider package steps. `theme` covers Design Systems
addon diagnostics, and `full` adds full-workspace hotspot scanning, text
diagnostics, capture scaffolds, theme checks, platform checks, and current-host
native example builds. `matrix` is the explicit native-Skia plus Web wasm-gc
execution matrix described in "Declared vs executed test matrix".

The PR profile validates the checked-in performance budget catalog and its
MoonBit validator without downloading a renderer. The macOS `benchmark-scaffold`
job is the canonical measured producer: it runs the native Skia Raster workloads
for Showcase, a 100k-row virtual list, and four runtime
windows, then uploads `artifacts/performance/result.json`. Structural update and
scroll-cache counters block that job. The Showcase scroll budget pairs cache
hit-rate floors with absolute layout/render misses per frame, so a change that
removes root rebuilds cannot lower the hit rate while increasing missed work.
Wall-clock budgets remain report-only:
shared GitHub-hosted macOS runs drift 1.3-1.5x on p50 for identical code, so a timing
line that goes red is reviewed by hand instead of blocking the PR. The
renderer-free `moui/runtime` structural regression runs in the `pr` profile and
blocks a whole-tree builder regression even when the macOS benchmark is
unavailable. Run the same gates locally when the locked real Skia provider is
available:

```sh
node scripts/validate-performance-budgets.mjs
moon test tools/moui/validate_performance_budgets --target native
node scripts/run-performance-budgets.mjs --structural-only
node scripts/run-performance-budgets.mjs
```

The runner records build/layout/paint/present/frame samples plus peak RSS, live
allocation blocks, cache hit rate, startup time, and executable size. The
validator's p99 excludes the single worst sample when a run has fewer than 100
samples: nearest-rank p99 would otherwise equal the maximum frame and let one
scheduler hiccup on a shared runner fail the tail gate. Timing values remain
reviewed guardrails rather than machine-portable claims.

`structural` in `checks/performance-budgets.json` is enforced whenever a result
is validated: the 1k/10k builder-cache workloads must build only the changed
leaf plus container, retain at least a 0.99 builder-cache hit rate with one
miss per frame, and keep the leaf render cache above 0.99. The Showcase scroll
workload has provisional structural cache floors. `--structural-only` applies
those checks without making shared-runner timing a gate.

For a timing ratchet, preserve at least two artifacts from the same
`native-skia-raster` runner with distinct output paths, for example:

```sh
node scripts/run-performance-budgets.mjs --structural-only --output artifacts/performance/update-run1.json
node scripts/run-performance-budgets.mjs --structural-only --output artifacts/performance/update-run2.json
```

Record the runner identity, commands, artifact paths, and review note. Ratchet
timing only when a named dedicated benchmark runner exists and is the job that
enforces the gate, and two artifacts from that same runner show at most 15%
same-code p50 spread. Two shared-host or local artifacts remain report-only
even when their spread is at most 15%; multiple output paths do not substitute
for runner identity. Structural counters must match exactly. The
approval/reason requirements live in `checks/performance-budgets.json`.

`--provider skia-neutral` re-runs the same five scenarios through the
renderer-neutral `RendererProvider` contract instead of the concrete Skia
renderer, and emits its own runner identity
(`native-skia-raster-via-provider`). Those are control runs: the script writes
`artifacts/performance/result-<provider>-<route>.json` and skips budget
validation, because only `--provider skia --surface-route raster` produces the
runner the committed budgets were reviewed against. Never quote a control-run
number as a budget result. A `sun` request is rejected with a pointer to the
external [`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun) lab; the
main repository has no Sun performance provider.

Capture scaffolds write local manifests under ignored `artifacts/` paths for
screenshot or benchmark handoff. They are not checked-in capability
declarations:

```sh
node scripts/conformance-capture-scaffold.mjs --mode golden
node scripts/conformance-capture-scaffold.mjs --mode benchmark
```

## Feature Proof Matrix

Every MoUI feature maps to a CI job that proves it. See
[feature-proof-matrix.md](feature-proof-matrix.md) for the full mapping and
[feature-status-dashboard.md](feature-status-dashboard.md) for the current
proof status. The `feature-proof-summary.yml` workflow generates a proof
report after every `ci.yml` run.

Proof levels:

- **L1** (every PR, `ci.yml`): API/algorithm/protocol correctness via package
  tests.
- **L2** (every PR and push-to-main, `moui-renderer-real-skia-ci.yml`): real Skia runtime
  behavior on macOS/Linux/Windows matching hosts.
- **L3** (`feature-proof-summary.yml`): all required L1 and L2 passed.

`macos-packaging` and `benchmark-scaffold` are push/dispatch-only, so on a pull
request their L1 entries are recorded as by-design skips instead of gaps; the
same applies to the compile jobs on a docs-only change. The generator receives
`--event` and `--docs-only` from the summary workflow for exactly that
distinction, so a real failure still fails the summary.

## Smoke

### GPU promotion scaffolds (Wave A)

Pending manifests and gap reports (does **not** flip `gpu_promoted`):

```sh
node scripts/record-gpu-promotion-smoke.mjs --platform macos
node scripts/validate-gpu-promotion-manifest.mjs docs/gpu-promotion-manifest.example.json
```

See [gpu-promotion-runbook.md](gpu-promotion-runbook.md).

Use smoke runs when behavior depends on a real renderer, browser, or platform host; Chrome is the required Web CI leg, while `sh scripts/ci-web-browser-support.sh --browser <edge|safari|firefox>` records separate matching-host legs (Safari first-frame only; Firefox blocked on its missing WebGPU adapter) and `node scripts/validate-web-browser-support-matrix.mjs` checks the family boundary. Accessibility-tree evidence is separate and L2-only: `sh scripts/web-accessibility-probe.sh`, `sh scripts/web-edge-accessibility-probe.sh`, and `sh scripts/web-safari-accessibility-probe.sh` require matching Chrome/Edge/Safari trees and button-activated dialog evidence, while `node scripts/validate-web-browser-support-matrix.mjs --require-artifacts` verifies the Chrome 157.0.8103.38 CDP, Edge 158.0.4370.61 Edge CDP, and Safari 26.3 `AXWebArea` snapshots under `artifacts/accessibility/web/`; Firefox is blocked on `No WebGPU adapter available.` Screen-reader L3 is separate from those trees: `node scripts/capture-web-voiceover-session.mjs` records an authorized VoiceOver session, and `node scripts/validate-web-screen-reader-l3.mjs --require-passed --require-artifacts --verify-captions --family chrome` fails closed on AX/DOM substitutes, missing captions, or an unpassed family; Chrome 157 passed on the matching host while Safari and Edge L3 remain unverified.

```sh
scripts/macos-skia-renderer-smoke.sh
scripts/macos-skia-renderer-smoke.sh --run-showcase-smoke
scripts/macos-skia-renderer-smoke.sh --run-ime-smoke
sh scripts/ci-web-runtime-presentation.sh
```

### Agent protocol smoke

`smoke/gates.json` carries the `agent.mcp-counter-protocol` daily-tier suite,
which drives the headless `examples/agent_counter` MCP server over stdio:
read the committed semantics, activate a button the agent locates by walking
the emitted hierarchy, and read the delta back. Package tests call the router
in-process, so this is the only gate that covers the real process boundary —
request framing, response ordering, and process exit.

```sh
python3 scripts/render-agent-counter-frames.py
node scripts/smoke-gate.mjs --suite agent.mcp-counter-protocol --run
```

It fails on any non-exit-zero path: an unknown tool name, an unresolvable
target, or a delta that disagrees with the action receipt. The smoke catalog
validator runs in the `pr` profile, so a stale entry or a renamed artifact path
fails the pull request rather than the gate quietly telling nobody.

The `Agent MCP protocol smoke` job of `.github/workflows/ci.yml` runs the suite
on every push, pull request, and manual dispatch, and uploads the two frames
as the `moui-agent-mcp-protocol-smoke` artifact.

### TUI output stack (external)

The TUI renderer, POSIX host, acceptance apps, and real-PTY gate live in
[`moui-mbt/moui_tui`](https://github.com/moui-mbt/moui_tui) under ADR 0081.
`moui_terminal` and `examples/terminal` remain main-repository code and keep
their own PTY helper and tests.

The external Linux/macOS CI runs the sibling pin check, formatting, workspace
check, renderer/host tests, the compatibility contract test, and the moved
[tui-pty-smoke.sh](https://github.com/moui-mbt/moui_tui/blob/main/scripts/tui-pty-smoke.sh)
against the moved acceptance apps. That gate is real-POSIX-PTY behavior
evidence, not physical-device L3 or pixel-fidelity evidence. Windows is outside
the host boundary.

The main `pr` profile runs `node scripts/validate-tui-isolation.mjs` and
`node --test scripts/validate-tui-isolation.test.mjs` to reject a local copy,
workspace member, implementation import, stale PTY path, or release-catalog
re-registration.

### Native hot reload smokes (Linux and macOS)

`smoke/gates.json` carries `linux.native-hot-reload` and
`macos.native-hot-reload` (nightly tier, `mode: manual`, host `matching-host`).
Both drive the real bridge host with `examples/hot_reload_probe`, whose shared
widget package lives outside the app module. They assert: generation 1 paints
image/divider/shadow/clip/text/brush with `unsupported=0` and advancing timer
ticks; a synthetic `MOUI_HOT_INJECT_FILE` click changes `Count: 0` to
`Count: 1`; an app edit loads generation 2 into the same host PID with that
`Count: 1` preserved; an `examples/hot_reload_widgets` edit loads generation 3
with the new shared label; a compile error keeps generation 3 live; fixing it
recovers as generation 4 with state intact (Linux also asserts
`reload-old ... images=1`).

Run `scripts/linux-hot-reload-smoke.sh --run` or `scripts/macos-hot-reload-smoke.sh
--run`; the macOS hosted path is `gh workflow run moui-macos-platform-evidence.yml
-f run_hot_reload_smoke=true`. Linux falls back to Xvfb when `DISPLAY` is unset.
Logs land under `artifacts/{linux,macos}-hot-reload/`, both scripts use an `EXIT`
trap, the macOS four swaps stay inside the 32-swap re-exec budget, and the
macOS workflow times preflight, showcase, IME, and hot reload as separate steps.

The platform-state bridge is covered without a live display: `moon test
moui_devhost/protocol moui_devhost/host moui_devhost/plugin` covers codec
round-trips, malformed rejection, frame augmentation, swap semantics cleanup,
fake-plugin native-view disposal, CJK composition/commit and an accessibility
action; `moon test moui/apphost moui/runtime moui/backend` covers the driver
hooks. The Xvfb smoke exercises image swap/recovery only. A live macOS AX query,
a live Linux AT-SPI client and native platform-view presentation remain
unverified and need a matching-host run.

### Web state-preserving hot reload smoke

`smoke/gates.json` carries `web.hot-reload` (nightly tier, `mode: manual`,
host `any`). It starts `moui dev --web --hot` for `moui_tests/web_hot_fixture`,
drives headless Chromium over CDP, commits three increments and moves focus and
scroll, then edits the app source and asserts the refreshed page keeps count 3,
the focus path and the scroll slot. It refreshes once more to check snapshot
stability, then edits `--runs` times (default 10) and reports edit-to-paint
p50/p95 in `artifacts/web-hot-reload/report.json` with the logs beside it.

```sh
scripts/web-hot-reload-smoke.sh --run
```

The script restores the fixture source through an `EXIT` trap and needs `node`
(22+, for the global WebSocket), `moon`, and a Chrome/Chromium binary
(`WEB_HOT_CHROME_BIN` overrides discovery).

### Windows native hot reload smoke

`smoke/gates.json` carries `windows.native-hot-reload` (nightly tier,
`mode: manual`, host `matching-host`). The default invocation runs the real
windowed bridge host from a Developer Command Prompt, edits
`examples/counter/app`, asserts a new generation loads into the same host PID
with `reload-old FreeLibrary=1 rc=0 images=1`, keeps the previous generation
live through a compile error, then fixes it.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/windows-hot-reload-smoke.ps1 -Run
```

Hosted `windows-latest` runners are Session 0 and cannot create an interactive
HWND, so CI uses the dev-only offscreen entry instead:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/windows-hot-reload-smoke.ps1 -Run -Offscreen
```

`-Offscreen` exports `MOUI_HOT_OFFSCREEN=1` to the `moui dev --hot` runner and
drives `examples/hot_reload_probe` plus its imported
`examples/hot_reload_widgets` package through seven legs headless: offscreen
surface and host startup (and no `moui windowing backend:` marker); generation 1
frame vocabulary with `unsupported=0` and advancing `Ticks:`; a synthetic
`MOUI_HOT_INJECT_FILE` click that reaches `Count: 1`; generation 2 after an app
edit with `Count: 1` preserved, `reload-old FreeLibrary=1 rc=0 images=1`, and a
cache-reset marker; generation 3 after editing the shared widget package; a
compile error that keeps generation 3 live; and generation 4 recovery with state
intact. Generation polling, synthetic input and host frame ticks run directly on
the offscreen loop, so no window message loop is involved. Failures print the
leg name and the last matching frame/log line, and missing offscreen support
fails loudly instead of silently falling back to a windowed entry.

The script restores the app and widget sources in `finally`, writes
`artifacts/windows-hot-reload/smoke.log` (+ `smoke.err.log`, and
`events.jsonl` for offscreen), and needs `node`, `moon`, `cl.exe`, `lib.exe`,
`link.exe` (vcvarsall x64) plus real Skia. The `windows-hot-reload-offscreen`
job of `.github/workflows/ci.yml` runs the offscreen smoke on `windows-latest`
for pull requests to `main` and for `workflow_dispatch` runs with
`run_windows_hot_reload_offscreen` true (default true), and uploads the evidence
directory. The windowed invocation stays a manual matching-host gate;
`moui-windows-platform-evidence.yml` does not execute an interactive HWND/Skia
hot smoke, matching Linux. Hosted offscreen evidence does not establish
windowed presentation claims (ADR 0075).

### Windows GPU resize smoke

`smoke/gates.json` carries `windows.gpu-resize` as a matching-host release gate:
`scripts/windows-gpu-resize-smoke.ps1 -Run` fails on unchanged width, process
exit, CPU-presenter fallback, or `DXGI_ERROR_INVALID_CALL`; hosted `windows-2022`
is Session 0. Log: `artifacts/platform-evidence/windows/gpu-resize-status.log`.

### Embedded runtime backends

Android, iOS, and HarmonyOS all use `wzzc-dev/window` `HostCmd` → `EventLoop`
→ `ApplicationHandler` → MoUI `*EmbeddedRuntimeBackend`. Run the host-sim gate
after changing an embedded-runtime template, entrypoint, or backend:

```sh
sh scripts/window-hosted-hostsim-smoke.sh
```

It covers the three window host simulators, the MoUI backend packages, and the
Counter entrypoints. The nightly `window-hosted-hostsim` job runs on macOS
because the iOS/HarmonyOS native stubs need its C++/ObjC++ toolchain; dev mode
is enabled and removed around the run. `--fallback-skia` remains packaging-only
diagnostics.

For a connected matching target, build and run one platform at a time, then
record the generated window-hosted verification manifest:

```sh
moui run android showcase \
  --mobile-config "$PWD/examples/showcase/moui.mobile.json" --device <adb-serial>
moui verify android showcase --device <adb-serial> --require-passed
```

Use the equivalent `ios` or `harmonyos` commands for those targets.
`moui verify ios` dispatches `simctl` versus `devicectl` from observed
inventory; explicit ids must exist, offline-only inventories fail closed, and
`node scripts/validate-platform-provenance.mjs` requires a complete physical
record for `passed`. A passed claim requires observed presentation, input,
surface detach/recreate, IME, clipboard, accessibility, async image, and
separate physical routes; GPU seven-gate quality claims remain separate.
Platform provenance keeps 45 days for CI/desktop levels and 180 days for
`matching-device L3`/`matching-client L3` because device access is periodic;
missing or unknown levels fail closed, with no per-record waiver.

The VM facade always runs host-sim first. Enable only one optional device leg:

```sh
WINDOW_HOSTED_ANDROID_AVD=1 sh scripts/window-hosted-vm-smoke.sh
WINDOW_HOSTED_IOS_SIM=1 sh scripts/window-hosted-vm-smoke.sh
WINDOW_HOSTED_HARMONYOS_HVD=1 sh scripts/window-hosted-vm-smoke.sh
```

`smoke/gates.json` is the checked-in smoke gate catalog. It describes the daily,
nightly, and release smoke tiers, each suite command, the structured result
shape, the owning workflow, and the docs that explain the gate. Validate it
without running platform smoke:

```sh
node --check scripts/smoke-check.mjs
node scripts/smoke-check.mjs --check
node scripts/smoke-check.mjs --tier nightly --list
node scripts/smoke-check.mjs --tier release --json
node scripts/smoke-gate.mjs --suite web.runtime-presentation --run
```

The catalog check is part of the daily profile; real browser/platform
smoke remains opt-in. `scripts/smoke-gate.mjs` is the unified runner for suites
selected from the catalog; it defaults to dry-run and requires `--allow-manual`
before running commands marked manual. The scheduled/manual
`.github/workflows/moui-runtime-gates.yml` is the CI entrypoint: Catalog, Web,
and TUI run on `ubuntu-24.04`; host-sim and real Skia use macOS. Jobs carry
`timeout-minutes`, non-cancelling concurrency, and report `cancelled` runners.

The Web script builds Showcase, serves the repository, records a Chrome/CDP
browser-session manifest under `artifacts/smoke/web-runtime-presentation/`, and
validates it with `validate-web-runtime-presentation-manifest.mjs`. Treat the
result as a manual smoke log for that browser session.

Native Skia smoke logs can show renderer pixels, async image second-frame
behavior, optional SkParagraph text behavior, and tester-owned first-frame or
IME observations. They are direct pass/fail runtime logs, not a repository
manifest gate.

For Linux Skia first-frame evidence, use the matching Wayland host and keep
Showcase and window-package smoke logs separate:

```sh
MOUI_FIRST_FRAME_EXIT=1 MOUI_SKIA_RENDERER=auto \
  moon run examples/showcase/linux_skia --target native
scripts/run-window-package-smoke.sh linux --run
```

## Release Notes

Release readiness should cite the relevant CI run, uploaded artifact, or smoke
log. Do not commit generated `artifacts/` JSON as the long-term source of truth.

## Agent And Skill Checks

When changing repository guidance, update the synchronized surfaces together:

- `docs/`
- `AGENTS.md`
- `skills/moui-app-development/SKILL.md`
- `skills/moui-framework-development-skill/SKILL.md`
- `tools/moui/validate_guidance_consistency/*`

Then run:

```sh
node scripts/check-website-docs.mjs
```
