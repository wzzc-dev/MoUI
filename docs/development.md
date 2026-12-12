# Development

This page is the root maintainer guide for local setup, workspace shape,
documentation sync, app iteration, and validation. Product-facing website docs
are generated from this `docs/` directory by `scripts/sync-website-docs.mjs`.

## Local Setup

The MoonBit package ecosystem moves quickly. If a dependency-related build
fails, first run `moon update`, inspect the resolved package version, and check
whether the failure is a registry/cache/dependency issue before changing MoUI
code.

For native Skia work on Debian/Ubuntu, install the documented Linux dependency
set before testing:

```sh
sh scripts/set_linux_deps.sh
```

That includes `libvulkan-dev`. Native Skia tests link `-lvulkan`, so a
runtime-only `libvulkan.so.1` is not sufficient; verify the development symlink
exists at `/usr/lib/$(uname -m)-linux-gnu/libvulkan.so`. For a no-root session,
point `LIBRARY_PATH` at a temporary directory containing a `libvulkan.so`
symlink, as documented in [Testing](testing.md#declared-vs-executed-test-matrix).
Run the explicit Skia/Web matrix with:

```sh
node scripts/run-skia-test-matrix.mjs
sh scripts/check.sh --profile matrix
```

## Workspace Members

`moon.work` is the source of truth for workspace membership. The generated
[Repository facts](repository-facts.md#workspace-members) page lists every
member and combines workspace examples with `examples/catalog.json`. When
adding or removing an example, update the catalog and its descriptive entry in
`docs/examples.md`; do not copy the full workspace list into hand-written docs.

## App Iteration

The MoonBit-native Playground under `website/playground` has a `moui_richtext` editor
and a JS host limited to Worker, iframe, and Wasm APIs. Build and stage it with:

```sh
curl -fsSL https://cli.moonbitlang.com/install/unix.sh |
  MOON_HOME="$HOME/.moon-playground" bash -s '0.10.22+124d61d05'
moon test website/playground/app --target native
moon build website/playground/web_wasm --target wasm-gc
node scripts/generate-playground-assets.mjs --out dist/playground
node scripts/test-playground-compile.mjs --root dist/playground
```

Keep course sources under `website/tutorial/lessons` compile-checkable; the asset
generator copies them, the app-safe dependency manifest, and the pinned Worker asset.

Shared app logic belongs in `examples/<name>/app`. Platform entrypoints should
stay thin and live under names such as `web_wasm`, `macos_skia`,
`windows_skia`, or `linux_skia`. Showcase follows the same convention for
native-host and embedded-runtime (`android_window_hosted`, `ios_window_hosted`,
`harmonyos_window_hosted`), while its WGPU directories remain explicit
diagnostic renderer routes. Sun entrypoints are maintained in the external
[`wzzc-dev/MoUI-Sun`](https://github.com/wzzc-dev/MoUI-Sun) lab.

Use the smallest useful loop:

```sh
moon test examples/counter/app --target native
moon test examples/showcase/app --target native
moon build examples/showcase/web_wasm --target wasm-gc
node scripts/web-bundle-size.mjs examples/counter/web_wasm --json
```

Android, iOS, and HarmonyOS use the embedded runtime backend route. The matching
`wzzc-dev/window` template owns native lifecycle, surface creation, and input;
the MoUI `*_window_hosted` entrypoint composes the program, `moui_skia_renderer`
    providers, and the platform `entry()` through `@apphost.run_app`.
There is no app-specific native export table or second lifecycle bridge.

Use host-sim checks before invoking platform toolchains:

```sh
moon check examples/showcase/android_window_hosted --target native
moon check examples/showcase/ios_window_hosted --target native
moon check examples/showcase/harmonyos_window_hosted --target native
sh scripts/window-hosted-hostsim-smoke.sh
```

Build from application metadata with `moui_cli`:

```sh
moui build android showcase \
  --mobile-config "$PWD/examples/showcase/moui.mobile.json"
moui build ios showcase \
  --mobile-config "$PWD/examples/showcase/moui.mobile.json"
moui build harmonyos showcase \
  --mobile-config "$PWD/examples/showcase/moui.mobile.json"
```

Use `--fallback-skia` only for packaging diagnostics; matching device or
simulator evidence is still required for a runtime claim. Platform-specific
SDK setup and evidence boundaries are documented in [Android](android-support.md),
[iOS](ios-support.md), and [HarmonyOS](harmonyos-support.md).

`moon update` refreshes registry packages, including the `window` fork package.
The default `sh scripts/check.sh --profile daily` path guards dependency shape and the
repo-local `moui_skia` acceptance surface. The Skia binding is part of the main
checkout at `moui_skia`.

This keeps `wzzc-dev/window` in the base `moui/moon.mod`, while
`moui_skia_renderer/moon.mod` declares both `wzzc-dev/moui` and the
`wzzc-dev/moui_skia` binding. `wzzc-dev/moui_theme` remains an addon module,
and local workspace members resolve from `moon.work`. The exact list is generated into
[Repository facts](repository-facts.md#workspace-members).

```moonbit
import {
  "wzzc-dev/window@0.5.4-0.2.13",
  "wzzc-dev/moui@0.2.2",
  "wzzc-dev/moui_skia@0.2.1",
}
```

The MoonBit package ecosystem is still not as mature as older language
ecosystems. A failing build can come from registry cache state, package
publication mistakes, or dependency regressions as well as from MoUI code. When
dependency-related failures appear, first run `moon update`, inspect the
resolved package versions, and check whether `wzzc-dev/window@0.5.4-0.2.13` or
another package changed behavior.

The `window` package still carries MoUI smoke helpers and evidence docs. Use
`scripts/run-window-package-smoke.sh <platform>` to extract the resolved
registry package into a temporary directory and run those helpers without
creating a local checkout. For example, on macOS:

```sh
WINDOW_MOUI_MACOS_SMOKE_LOG_PATH=artifacts/platform-evidence/macos/window-macos-runtime-smoke.log \
  scripts/run-window-package-smoke.sh macos --run
```

The Skia binding is editable in the main repository at `moui_skia`. The default
daily check validates fallback-safe Skia package tests (`moon test moui_skia
--target native`) and the binding workspace's platform status contract. The
binding workspace itself ships
`moui_skia/scripts/verify-platform-status.sh` and
`moui_skia/scripts/verify-native-capability-contract.sh`, which require
`skia-platform-status.json`, `skia-provider-lock.json`,
`SKIA_PLATFORM_STATUS.md`, `native/capabilities.json`, and `native/ownership.json`
to prove the editable binding workspace still has a pinned real Skia
artifact/status contract, CI evidence wiring, fallback parity, FFI
ownership/borrow coverage, and native smoke marker coverage. That does not prove
a MoUI platform entrypoint has rendered with real Skia; use
`scripts/macos-skia-renderer-smoke.sh` after configuring real Skia native link
flags for that renderer-level proof.
The binding/provider GitHub Actions workflows are maintained at the repository
root as `.github/workflows/moui-skia-*.yml`; these are the workflows expected
to move with `moui_skia` if it becomes its own repository. The root
`.github/workflows/moui-renderer-real-skia-ci.yml` workflow stays
MoUI-owned because it proves framework renderer integration against the Skia
binding, and `.github/workflows/copilot-setup-steps.yml` sets up MoonBit from
the `moui_skia` workspace for GitHub Copilot coding agent runs. Keep workflow
files in the root `.github/workflows` directory so GitHub discovers them in
this monorepo layout.

GitHub Actions installs MoonBit through the repository-local
`.github/actions/setup-moonbit` action. The pinned compiler version lives in
the root `.moonbit-toolchain` file; update that file when moving CI to a new
MoonBit toolchain version instead of hard-coding installer arguments in each
workflow.

When updating this repository, update all Git checkouts that participate in the
workspace, not just the root checkout. That includes the main MoUI repository
and the remaining submodules `.agents/skills/moonbit-skills` and `window`.
MoMark and MoUI Studio are external repositories now; see
[vendor-workflow.md](vendor-workflow.md) when a change in either app needs a
MoUI change. Then run `moon update` so registry dependencies are refreshed.
`moui_skia` updates with the main MoUI checkout.

For a fresh clone, fetch submodules in the initial checkout:

```sh
git clone --recurse-submodules https://github.com/wzzc-dev/MoUI.git
```

If the repository was cloned without submodules, initialize them once:

```sh
git submodule update --init --recursive
```

### Window Submodule And Local Source Mode

The root README intentionally keeps this workflow out of the quick start.
Ordinary MoUI builds do not need a local `window/` checkout.

The `window` submodule's two modules are **not** `moon.work` workspace members by default.
MoonBit resolves `wzzc-dev/window` from mooncakes.io (the published version
pinned in each consumer's `moon.mod`). The `window/` submodule checkout exists
only so developers can switch to local-source dev mode when they need to edit
window source and validate changes inside MoUI before publishing.

To edit window source locally:

```sh
sh scripts/window-dev-mode.sh on      # add both nested window modules (local override)
# edit window/ source; moon test/run picks up changes immediately
sh scripts/window-dev-mode.sh off     # remove ./window; resolve from mooncakes.io
```

`scripts/validate-window-dependency.mjs` (run by `check.sh --profile daily` and
CI) fails if `moon.work` lists either nested window module. Use dev mode only
while editing window source, then turn it off before normal checks. After
publishing a new window version,
update the pinned version in `moui/moon.mod`, `moui_skia/moon.mod`,
and `moui_webview/moon.mod`, then run
`moon update` to refresh the registry cache.

On Windows, use the repository update helper:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\windows\update_repositories.ps1
```

The `moui_skia` workspace member is updated by the root repository pull; the
window dependency resolves from mooncakes.io (or from the `window` submodule
checkout when dev mode is on).

Mo Workbench depends on `bobzhang/openseek`, which now resolves from
mooncakes.io (pinned in `examples/mo_workbench/moon.mod`, e.g.
`bobzhang/openseek@0.2.2`). No git submodule or `./openseek` workspace member is
required. Run `moon update` to refresh the resolved registry version when a new
openseek release ships. If you need a local `bobzhang/openseek` checkout during
development, use mooncakes' own local override mechanism rather than adding
`./openseek` to `moon.work`. Run Mo Workbench native:

```sh
export OPENAI_API_KEY=...   # or DEEPSEEK=...
export OPENAI_BASE_URL=...  # optional OpenAI-compatible API URL
moon run examples/mo_workbench/macos_skia --target native
```

## Mobile Development Workflow

`moui_cli` is the canonical entry point for mobile build / run / verify. The
CLI stages the matching `wzzc-dev/window` template and uses the
`*_window_hosted` entrypoint; it does not create a separate mobile runtime
layer.

### One-time SDK configuration

`moui config` writes to `$XDG_CONFIG_HOME/moui/config.json` (or
`%APPDATA%\moui\config.json` on Windows). Missing fields degrade gracefully
into `default_cli_config()`, so configure only what your environment needs:

```sh
moui config show-path
moui config set harmonyos.sdkHome /path/to/commandline-tools
moui config set android.sdkHome /opt/android-sdk
moui config set android.ndkHome /opt/android-ndk
moui config set ios.sdk iphoneos
moui config list
```

### List connected devices

```sh
moui devices                  # all platforms, human-readable
moui devices --json           # machine-readable
moui devices --platform android
```

### `moui dev`

Use the development loop for incremental builds and local feedback:

```sh
moui dev --once                         # build once
moui dev --package web_wasm --web       # watch and serve Web
moui dev --interval-ms 250 --port 4173  # tune polling and Web port
```

Inside the MoUI monorepo, run from any example directory (`--package web_wasm`)
or from the repository root (`--package examples/<name>/web_wasm`). The Web
server serves `<package>/index.html` at `/` and resolves shared assets such as
`moui_web_renderer/runtime.js` and `_build/.../*.wasm` against the workspace
root when they are not under the current directory.

Native targets restart after a successful rebuild. Web targets expose a status
endpoint, reload the page after a successful build, and display compiler
diagnostics in an injected overlay while continuing to watch for the fix. The
optional `--state PATH` value (default `.moui/dev-state.json`) is exported as
`MOUI_DEV_STATE_FILE`. Applications that opt in through
`Program::with_state_persistence` plus a `ProgramStateTransport` at the
composition root get a state-preserving restart: the runtime restores the last
model at startup and rewrites the state file after every committed update.

A second opt-in transport (`MOUI_DEV_TRANSIENT_FILE`, default
`.moui/dev-transient.json`) carries framework-owned transient state: scroll
offsets, keyboard focus, and the focused text input's caret/selection/
composition. The runtime flushes a debounced snapshot at frame boundaries and
restores it without dispatching `on_scroll`/`on_change`. Navigation stays
app-owned in the model. See [TEA program model](tea-program-model.md) and ADR
0068.

On native macOS and Linux, `--hot` replaces restart with a same-window plugin
swap: a generated host keeps the window, renderer and platform services, while
the app package is rebuilt as a `foreign_library` and linked into a uniquely
named `plugin.dylib` (macOS) or PIC-rewritten `plugin.so` (Linux) the host
loads. Both transports apply unchanged, so an opted-in model survives the
swap; a compiler error keeps the old UI interactive.

Hot mode works for any **repository** app package without editing
`moui_devhost/moon.mod`. The generator writes a standalone
`wzzc-dev/moui_dev_hot` module under gitignored `moui_devhost/dev_hot/`, with
its own nested `moon.work` mirroring the repository workspace and an app-module
dependency; the plugin imports `<app-module>/app` directly and picks
`program_with_dev_environment` (host-owned time), then
`program_with_dev_state`, then `program`; external workspace apps are rejected.

The generated tree is disposable and Git-ignored, so an upgraded checkout can
keep a `dev_hot/` written by an older generator. `scripts/check.mjs` and
`moui dev` inspect it with plain Node before any Moon step, without compiling:
a tree without its own `moon.mod`/`moon.work`, without the app dependency, with
the wrong module name, or without the current `generatorFormat` marker fails
with its concrete paths and the recovery command
`node scripts/moui-dev-hot-generate.mjs --root . --app <app> --platform <platform>`.
That command replaces the whole directory, so stop `moui dev --hot` first;
without native hot reload, remove or move `moui_devhost/dev_hot/` aside
instead. `node scripts/moui-dev-hot-check.mjs` runs the same diagnosis
standalone.

The ABI v1 bridge carries the complete vocabulary: all 28 `DrawCommand` variants
with their brush/spec fields, the clear color, all 10 `AppEvent` and all 8
`TextInputEvent` variants. The host decodes and paints
image/divider/shadow/clips/text/brush fills and strokes with no unsupported
commands.

The host also owns time: `FrameTick` every 16 ms (`--frame-interval-ms`),
polling injected events and new generations every 250 ms.
`program_with_dev_environment` gets a hot `AppEnvironment` whose subscriptions
fire from those frames and whose clock reads host time, so app timers and the
runtime animation clock advance. `MOUI_HOT_INJECT_FILE` appends complete JSON
`AppEvent` lines for smoke input; `MOUI_HOT_DEBUG=1` traces sampled frames.

The watcher covers the app module plus local workspace packages reached through
its `moon.pkg` imports, so shared-package edits rebuild the plugin; it compares
mtimes/sizes, while registry deps and dependency-declaration edits stay out.

Platform-owned state crosses the same bridge. The plugin publishes focused
`TextInputState` every frame, so the host IME session follows its caret,
selection and composition; committed semantics feed the existing accessibility
bridge; and platform-view placements, overlay bounds and clear color are layered
onto the host frame. A swap disposes the previous generation's native views and
serves an empty full semantics snapshot until the new generation publishes. Live
macOS AX, Linux AT-SPI and native view presentation still need matching-host
evidence; portable paths are tested. See ADR 0076.
macOS re-execs the host after 32 swaps because dyld retains dylib images; Linux
`dlclose` unmaps the image, so the runner disables that budget
(`MOUI_HOT_RELOAD_LIMIT=0`) and measured ~0.26 MB RSS growth per 20 swaps. Warm
app edits measured about 0.6 s on macOS (ADR 0072), p50 8.4 s for counter on
Linux (ADR 0073), and ~11.3–12.0 s for the richer probe in the Phase 2A smoke
(initial ~16.5 s; dominated by compiling generated plugin C). The host renderer
caches images, fonts, shaping and layers across generations, so an in-place
asset change can stay stale; cache invalidation on swap is explicit debt in ADR
0074. IME, semantics and platform views are implemented for native macOS/Linux
in Phase 2B, Web hot reload is implemented (ADR 0078), and Windows uses the
same bridge host under ADR 0075. See ADR 0072–0078.

On Web, `--hot` makes the dev reload state-preserving. It generates a
gitignored `moui_devhost/dev_web/` composition root from the app's `web_wasm`
entrypoint, rebuilds it for wasm-gc, and serves the result at
`/__moui/app.wasm`; the injected client reloads when the served generation
advances. The generated root wires the two transports above to `localStorage`,
and the shared renderer flushes the transient snapshot on `pagehide`, so an
opted-in model, focus, caret and scroll survive. The app provides
`program_with_dev_state()` and must be listed in `moui_devhost/moon.mod` (the
fixture is). Run it from the repo root as `moui dev --package <app>/web_wasm
--web --hot`. Core, renderer and backend edits still need a dev-loop restart;
the watcher follows the app project. See ADR 0078.

On Windows the host uses `@windows_backend.entry()` and
`@render_skia.from_env(platform=Windows)`. The plugin is a `foreign_library`
archive (`plugin.lib`); the runner links it with
`link.exe /DLL /WHOLEARCHIVE:... /EXPORT:dev_*` plus moon's `/MT` default
libraries, because generated C does not `dllexport` `#export_name` functions.
`LoadLibraryW` / `FreeLibrary` replace `dlopen` / `dlclose`. Run the dev loop
from a Developer Command Prompt (`vcvarsall.bat x64`) so `moon`, `cl.exe`,
`lib.exe` and `link.exe` share the MSVC environment; a plain shell fails at
plugin link. Windows `FreeLibrary` image retention is not yet measured, so the
runner keeps the conservative 32-swap budget. The matching-host PowerShell
smoke is manual and has not been run in CI; see ADR 0075.

Pass `--inspect` to publish a read-only DevTools document to
`.moui/devtools.json`; `moui inspect` prints the latest report, and the Web dev
server exposes `/__moui/devtools` plus its JSON endpoint. Native hosts also
open a loopback DevTools socket (port in `.moui/devtools.port`) and answer
`snapshot`/`trace`/`diagnostics`/`ping` NDJSON requests; `moui inspect --port`
uses it directly. The app must install
`@devtools_socket.install_devtools_socket(runtime, port_file~)` (or the file
publisher) at the composition root; counter and Showcase macOS do.

### Headless screenshots

`moui screenshot [project]` renders one frame of the app package's `program()`
through the offscreen Skia renderer and writes a PNG without opening a window or
requiring a display:

```sh
moui screenshot . --out gallery.png
moui screenshot examples/gallery --width 1080 --height 820 --scale 2
moui screenshot . --scheme dark --renderer sun --json
```

The app package must expose `pub fn program() -> @moui.Program[Model, Msg]`
(generated projects and Gallery do) and the project module must already depend
on the selected renderer (`moui new` desktop projects include
`wzzc-dev/moui_skia_renderer`; `--renderer sun` also needs
the external lab provider `wzzc-dev/moui_sun_renderer`). `--width`/`--height` are logical DIPs,
`--scale` controls pixel density, and `--scheme` only changes the runtime
environment for apps that read it — an app that pins its own theme ignores it.

The command writes a temporary `moui_screenshot_tmp` package inside the project
module, runs it with `moon`, then removes it (`--keep-temp` keeps it). The PNG
contains MoUI's painted content only: window chrome, WebViews, and platform
child views are outside the offscreen frame. Repository-level screenshot gates
(control matrix, gallery freshness) still live in `docs/testing.md`.

### Build, install, and launch

`moui run` orchestrates `moui build-*` → install (`adb` / `xcrun simctl` /
`hdc`) → launch (`am start` / `simctl launch` / `aa start`) → optional log
follow (`logcat` / `log stream` / `hilog`). Build artifacts land under
`artifacts/<platform>/<app>/`:

```sh
moui run android showcase --mobile-config "$PWD/examples/showcase/moui.mobile.json"
moui run ios showcase --mobile-config "$PWD/examples/showcase/moui.mobile.json"
moui run harmonyos showcase --mobile-config "$PWD/examples/showcase/moui.mobile.json"

# Build only (no install / launch)
moui run harmonyos showcase --mobile-config "$PWD/examples/showcase/moui.mobile.json" --build-only

# Prepare only (no build / install / launch) — useful for inspecting generated C
moui run android showcase --mobile-config "$PWD/examples/showcase/moui.mobile.json" --prepare-only

# Pin a specific device and follow logs
moui run ios showcase --mobile-config "$PWD/examples/showcase/moui.mobile.json" --device UUID-DEAD --debug

# Pass through extra args after `--` to the launched app
moui run android showcase --mobile-config "$PWD/examples/showcase/moui.mobile.json" -- --user-flag value
```

### Verify runtime evidence

`moui verify` records a window-hosted matching-device probe and writes
`artifacts/<platform>/<app>/verify-manifest.json`; it resolves `--device` from
observed inventory. With `--require-passed`, it exits non-zero on failure:

```sh
moui verify android showcase
moui verify android showcase --require-passed
moui verify ios showcase --device <device-id>
```

`moui doctor` reports `Runtime evidence:` per platform by scanning
`artifacts/<platform>/*/verify-manifest.json`, so a failed `moui verify` shows
up in the next doctor run.

### Platform setup

The platform setup, simulator/emulator installation, SDK environment
variables, and runtime-evidence requirements still live on the dedicated
platform pages:

- [android-support.md](android-support.md) — Activity/Surface ownership, SDK/NDK setup
- [ios-support.md](ios-support.md) — SwiftUI/UIKit ownership, Xcode CLI, simulator install
- [harmonyos-support.md](harmonyos-support.md) — Stage Ability/XComponent, DevEco SDK

## Validation

For routine local development, prefer the bounded daily check:

```sh
sh scripts/check.sh --profile daily
```

The detailed daily gate membership, focused package checks, maintenance
ratchets, and addon diagnostic variants live in [testing.md](testing.md). Use
[release-readiness.md](release-readiness.md) for release gate evidence,
provenance, and smoke catalog policy.

## Script Tooling Policy

Keep scripts simple, clear, and maintainable first. When two approaches are
similarly clear, prefer MoonBit for repository rules, static validation,
structure scans, deterministic generators, and any logic that benefits from
`moon check`/`moon test` coverage.

Use `tools/...` MoonBit packages for long-lived CI tools. Keep the checked-in
Node entrypoints as compatibility wrappers over
`scripts/lib/moonbit-tool-runner.mjs` when users or CI already call
`node scripts/*.mjs`. Use `.mbtx` only for short standalone developer scripts;
promote it to a `tools/...` package once it becomes a maintained gate.

Keep Node for browser/CDP, Web smoke capture, HTTP/GitHub artifact work, npm
ecosystem tools, and command execution that is clearer in JavaScript. Keep
sh/PowerShell as thin orchestration for environment variables, shell syntax,
platform setup, and OS-specific command dispatch. Windows MSVC, vcpkg, and zlib
setup stay in PowerShell helpers such as `scripts/windows/setup_msvc_deps.ps1`
and `scripts/windows/msvc_env.ps1`; MoonBit may validate manifests or guidance
around those flows, but it should not install machine tools.

Use `rule`/`dev_build` only for deterministic package build inputs: a declared
input creates a declared output before package build. Do not use
`rule`/`dev_build` to install MSVC, vcpkg, zlib, Chrome, CI runners, or other
machine environment dependencies; do not use it to run smoke tests, access the
network, or mutate global/user state.

Run the real Skia native smoke only after configuring local Skia link flags:

```sh
scripts/macos-skia-renderer-smoke.sh
```

That opt-in check runs both the `moui_skia` native binding smoke and MoUI's
renderer-level smoke at `moui_tests/skia_renderer_smoke/native`, which renders a
small `DrawCommand` frame through `moui_skia_renderer` and verifies presenter pixels.
The renderer smoke includes bounded `TextRun.frame` text clipping alongside the
general glyph-run text pixel check.
The script builds those smoke packages and runs the produced native executables
directly so failures propagate through the process exit status.

On macOS, use the dedicated helper when you want the script to resolve Skia and
wire the temporary package link flags for you. By default it uses the pinned
JetBrains Skia binary provider from `moui_skia`:

```sh
scripts/macos-skia-renderer-smoke.sh
```

The repository default package files intentionally avoid machine-local Skia
paths. Direct local commands use the `moui_skia` prebuild hook to resolve the
pinned release provider and link mode at build time:

```sh
export MOUI_SKIA_LINK_MODE=dynamic
moon run examples/showcase/macos_skia --target native
moon run examples/mo_workbench/macos_skia --target native
```

Use `MOUI_SKIA_LINK_MODE=dynamic|static|auto` for direct `moon run`/`moon build`
commands. The `--link-mode dynamic|static|auto` script option remains available
for helper-driven smoke runs and overrides the environment for that invocation.
In `auto`, the helper uses the shared provider artifact when it builds an app
entrypoint, because split static Skia archives are order-sensitive at the
transitive app link boundary; renderer-only smoke with
`--skip-showcase-build` keeps using the static artifact.
Skia/Metal link flags are injected by the `moui_skia` prebuild
(`${build.MOUI_SKIA_CC_LINK_FLAGS}`); do not write machine-local absolute
paths into example `moon.pkg` files.

Skia downloads are observable and steerable. `moui_skia/scripts/fetch-release-skia.sh`
and its PowerShell twin report live throughput through
`MOUI_SKIA_PROGRESS=auto|off|stderr|tty` (flags `--progress MODE` / `--no-progress`,
`-Progress MODE` / `-NoProgress`), because a prebuild hook's stderr can be captured
by `moon`. `--list-mirrors` prints every recorded source without downloading,
`--probe` measures the first 256 KiB of each release-asset candidate and suggests
a faster one, and `--mirror NAME` / `MOUI_SKIA_MIRROR=NAME` prefers that mirror
(`auto` tries the primary host then every mirror, `off` keeps the primary host
only). Every candidate is still verified against the locked SHA256 and size.

The same 256 KiB probe runs by default (`MOUI_SKIA_PROBE=auto`) before an asset
of at least 4 MiB is downloaded in `auto` mirror mode: once per invocation, its
report goes to the progress channel (never stdout, so `--print-env` stays
machine-readable), and it only reorders candidates — the fastest measured source
is tried first, while the locked SHA256 and size still gate every download.
`--no-probe` / `MOUI_SKIA_PROBE=off` keeps the plain order (primary host, then
the mirrors); an explicit `--mirror NAME` / `--no-mirror` already fixes the order
and skips the probe. On a fresh cache the default probe costs roughly 5–25 s, and
CI without a TTY only sees it as stderr lines, so build jobs may set
`MOUI_SKIA_PROBE=off`.

Every `--moonbit-unstable-prebuild` hook in this repository is a `build.mbtx`
MoonBit script (`moui`, `moui_webview`, `moui_text_providers`,
`moui_metal_renderer`, `moui_tests`, `moui_skia`, `moui_skia_renderer`, and
`examples/pdf_workbench`); there is no Node `build.js` hook left. The hooks read
`MOON_*`/`MOUI_*` from the process environment (the legacy stdin JSON is no
longer read) and print one JSON object with `vars` and `link_configs`, so they
run without Node on every host; the toolchain still prints its unconditional
legacy-stdin migration notice for each module that declares a hook, which is not
a compiler warning. `scripts/test-moui-prebuild.mjs`
runs all of them and asserts their flag contracts.

Pass `--enable-skshaper` when the selected Skia library directory includes the
SkShaper module libraries. The helper then configures `moui_skia/native` with
the SkShaper define, links `libskshaper`, `libskunicode_core`,
`libskunicode_icu`, `libharfbuzz`, and `libicu`, and verifies the MoUI renderer
smoke log proves the optional shaped-run path was available.

Add `--run-showcase-smoke` when you want the helper to launch the built
`examples/showcase/macos_skia` executable, wait for the first Skia-presented
frame, and then exit automatically:

```sh
scripts/macos-skia-renderer-smoke.sh --run-showcase-smoke
```

The renderer smoke and normal macOS Skia app entrypoints use the default
system-FontMgr text path, including optional SkShaper when enabled. The
first-frame Showcase smoke sets the entrypoint's
exit-after-first-present flag, and that entrypoint explicitly selects
`EmptyTypeface` only for the smoke run. This keeps first-frame AppKit
presentation evidence on the safer default-font retry path while preserving the
normal app default that exercises platform font lookup, emoji retry, and
optional SkShaper when linked.

Use `--skia-provider existing` when you already have a Skia checkout or binary
package:

```sh
scripts/macos-skia-renderer-smoke.sh \
  --skia-provider existing \
  --skia-include /path/to/skia \
  --skia-lib-dir /path/to/skia/out/Static
```

Use `--skia-provider source` to build the small CPU Skia library through
`moui_skia/scripts/macos-build-skia.sh` before running the same
MoUI renderer smoke:

```sh
scripts/macos-skia-renderer-smoke.sh \
  --skia-provider source \
  --work-dir .skia-cache/macos
```

It temporarily configures `moui_skia/native`,
`moui_tests/skia_renderer_smoke/native`, `examples/showcase/macos_skia`,
and `examples/mo_workbench/macos_skia`, runs the MoUI renderer pixel smoke, builds
the macOS Skia Showcase entrypoint, and restores all touched `moon.pkg` files
before exiting.

## Preview Loop

Use the lightweight preview loop when iterating on Showcase or another Web
wasm-gc example:

```sh
sh scripts/preview-loop.sh
sh scripts/preview-loop.sh --watch
sh scripts/preview-loop.sh --package examples/counter/web_wasm --watch
sh scripts/preview-loop.sh --package website/web_wasm --watch
```

When previewing the website, run `node scripts/sync-website-docs.mjs` first or
use the preview loop for `website/web_wasm`; the website fetches same-origin
Markdown files from `website/web_wasm/docs/`.

For release-style Web output, use the package helper instead of serving the
debug `_build` tree directly:

```sh
node scripts/package-web-app.mjs examples/counter/web_wasm --out artifacts/web/counter
```

The helper builds with `--release --strip`, copies `index.html`, the app wasm,
MoUI Web runtime JS, and package-local `assets/`, then writes `.gz`/`.br`
siblings plus `bundle-size.json`. Keep large images, long Markdown, large JSON,
and fixtures under the Web entrypoint's `assets/` directory and reference them
with relative URLs such as `assets/story/buttons.json`. Text/Markdown/JSON
resources should load through the Web host's same-origin text-file service;
image sources should stay as URL strings so the renderer can load them outside
the wasm module.

## Framework Iteration

Use focused package tests while editing internals:

```sh
moon test moui/core --target native
moon test moui/views --target native
moon test moui/runtime --target native
moon test moui/backend --target native
moon test moui/render --target native
moon test moui_skia_renderer --target native
moon test moui_web_renderer --target wasm-gc
moon test moui/backend/web --target wasm-gc
moon test moui_skia --target native
```

Use `moon ide doc`, `moon ide outline`, `moon ide peek-def`, and
`moon ide find-references` before introducing new public names. Keep edits
package-local where possible. If public API changes, run `moon info` and review
the `pkg.generated.mbti` diff.

## Documentation Sync

Root `docs/` is the source for maintainer and website Markdown pages.
`website/web_wasm/docs/` is the local preview copy consumed by the website app.

After editing docs:

```sh
node scripts/sync-website-docs.mjs
node scripts/check-website-docs.mjs
```

The sync command refreshes the ignored local preview copy. The check command
generates and validates an isolated temporary copy, so it does not require
`website/web_wasm/docs/` to exist in a clean checkout.

GitHub Pages packages `website/web_wasm` at the site root, packages the
Showcase Web entrypoint at `/showcase/` with `scripts/package-web-app.mjs`, and nests the
Playground with
`node scripts/package-website-playground.mjs --out dist/pages/playground`,
then stages docs with
`node scripts/sync-website-docs.mjs --out dist/pages/docs`. Locally, the same
layout is one command:

```sh
sh scripts/package-website-site.sh
# optional: --out dist/pages --skip-docs --skip-playground --no-verify
cd dist/pages && python3 -m http.server 8080 --bind 127.0.0.1
```

Keep root docs free of machine-local paths and generated `artifacts/` evidence.

## Daily Validation

Run the daily validation script for routine handoff:

```sh
sh scripts/check.sh --profile daily
```

Keep this section as an entrypoint only. The full daily command inventory,
focused checks, addon diagnostics, WGPU diagnostic route, and current-host
backend variants are maintained in [testing.md](testing.md).

## Real Renderer And Platform Smoke

Real browser, renderer, and platform smoke runs are opt-in because they require
matching hosts, configured renderer dependencies, or browser/runtime evidence.
Use [testing.md](testing.md#smoke) for the smoke command catalog and
[release-readiness.md](release-readiness.md) for release evidence and
provenance policy. Smoke commands write logs and manifests under `artifacts/`;
do not commit artifacts, and cite the CI run, uploaded artifact, or local smoke
log in release notes.

## CI And Toolchain

GitHub Actions installs MoonBit through `.github/actions/setup-moonbit`. The
pinned compiler version lives in `.moonbit-toolchain`; update that file when
moving CI to a new MoonBit toolchain version. The current pin is MoonBit
`1.0.0-rc1` (`moonc v1.0.0-rc1+3c0520448`, `moon 0.1.20261126`,
`moonrun 0.1.20261126`, `@moonbit/moonc-worker@0.1.202611201` for the
Playground).

The 1.0.0-rc1 syntax migration is complete; these deprecation diagnostics are
gone from `moon check`:

- `Map`/`Set` mutation uses `insert` instead of the deprecated `add`.
- `Buffer::write_bytesview` replaces the deprecated `write_bytes` call sites.
- `#cfg` conditions use `target="native"` instead of the deprecated
  `target="llvm"`.
- Prebuild `build.mbtx` hooks read `MOON_*` and `MOUI_*` from the process
  environment and no longer read the legacy stdin JSON. The toolchain still
  prints its unconditional legacy-stdin migration notice for every module that
  declares a prebuild script; that notice is not a compiler warning.
- Wasm entrypoints are `pkgtype(kind: "foreign_library")` packages that mark
  callbacks with `#export_name(...)`, replacing deprecated
  `link.wasm(-gc).exports`; library packages no longer declare link exports.
- Executable entrypoints with `async fn main` keep their direct
  `"moonbitlang/async"` import. `1.0.0-rc1` flags it as `unused_package`, but
  dropping it detaches the compiler's async-main lowering from the async I/O
  runtime: the MCP stdio smoke panics on `current_coroutine` and the native
  link hits a duplicate `thread_pool` symbol. Treat it as a runtime
  requirement, not dead code, until the toolchain changes the lowering.

The 0.10.21 migration touched three things:

- `Show` implementations no longer expose `to_string` as a method, so
  `StringBuilder`/`Buffer` build-up code and the `mizchi/image@0.5.0` bump
  (renderer image decoding) keep compiling.
- `StringBuilder(size_hint=...)` and `Buffer(size_hint=...)` are deprecated in
  favour of `capacity=`, and `Int64::from_int`/`Double::from_int` are deprecated
  in favour of `.to_int64()`/`.to_double()`.
- `build.mbtx` scripts declare imports in a `---` frontmatter block; imports
  after the first declaration warn as `unfenced_import`.

The 0.10.19+ syntax migration is now the repository baseline:

- Trait derivation uses `#derive(...)` above the type declaration. The old
  `} derive(...)` suffix is deprecated; `moon fmt` performs the migration.
- `Int` and `UInt` remain aliases for `Int32` and `UInt32`. Prefer the explicit
  width names in new binary, FFI, and wire-facing code rather than mechanically
  rewriting stable generated snippets.
- `Json` and `ToJson` live in `moonbitlang/core/json`. Generated interfaces
  spell the type as `@json.Json`; prefer `Json(value)` when converting a
  `ToJson` value.
- Use `!expr`, `assert_true(...)`, and `debug_inspect(...)` where the older
  `not(expr)`, boolean `inspect`, or `Show`-based helpers would be ambiguous.
- `moon check` updates `pkg.generated.mbti` for checked local packages by
  default. Commit reviewed interface changes, or pass `--no-mbti` for a
  type-check-only loop.
- Source embedded in strings or code generators is outside `moon fmt`;
  migrate `#derive(...)` there explicitly and cover it with a generation test.

The 0.10.4 bare-brace caution also remains useful style guidance: prefer
`Map([])`, `Json::empty_object()`, or `{ () }` at sites where `{}` is ambiguous.

`ci.yml` expresses routine gates through the checked wrappers: the PR profile
gate runs `sh scripts/check.sh --profile pr`, and Linux platform contracts run
`sh scripts/check.sh --profile platform`. The Windows MSVC job intentionally
keeps setup, backend/provider tests, and packaging as explicit PowerShell steps;
it adds only a wrapper contract check:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\windows\check.ps1 -Profile Pr -DryRun -Json -SkipSubmoduleInit
```

The binding workflows for `moui_skia` live in root `.github/workflows/` with
the `moui-skia-*` prefix so GitHub discovers them in this monorepo layout. Do
not move workflow files into sub-workspace `.github/workflows` directories.
MoUI-owned renderer/platform workflows, such as
`moui-renderer-real-skia-ci.yml` and `moui-macos-app-real-skia-manual.yml`,
keep the `moui-*` prefix instead of the package-owned `moui-skia-*` prefix.

On Windows, use the repository update helper when refreshing local checkouts:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\windows\update_repositories.ps1
```

On Windows, use the native PowerShell entry point for daily checks (no MSYS
required). It initializes the `window` submodule on first run and runs the
same bounded mainline package checks as `scripts/check.sh --profile daily`:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\windows\check.ps1 -Profile Daily
powershell -ExecutionPolicy Bypass -File .\scripts\windows\check.ps1 -Profile Platform
```

Alternatively, run the shell version under Git Bash:

```sh
sh scripts/check.sh --profile platform
```

Native platform example builds such as
`moon build examples/showcase/macos_skia --target native` or
`moon build examples/showcase/linux_skia --target native` link platform stubs
and native renderer libraries, so cold builds can be slow. Include them only
when validating the current host platform's executable examples:

```sh
sh scripts/check.sh --profile full
```

## Native Packaging Helpers

The packaging helpers wrap already-supported native example packages into
platform-shaped output directories. They are intentionally thin wrappers around
`moon build` and do not replace release signing, notarization, installers, or
store packaging.

macOS `.app` bundle:

```sh
sh scripts/package-macos-app.sh \
  --package examples/showcase/macos_skia \
  --name "MoUI Showcase" \
  --bundle-id dev.wzzc.moui.showcase \
  --version 0.1.0 \
  --build-version 1
```

The bundle is written under `dist/macos/<name>.app` by default. Pass
`--no-build` to package an already-built executable from `_build/native`. The
bundle includes `Contents/Resources/moui-package.json` using schema version 1
with platform, output kind, app name, source MoonBit package, bundle id,
version, build number, executable, bundle name, and runtime file metadata. The
helper validates that manifest before reporting success.

Windows native uses Visual Studio C++ build tools and vcpkg `zlib:x64-windows`.
The build/package helpers are renderer-aware: native Skia packages stay on the
Skia route and do not download or bundle `wgpu_native.dll`, while explicit WGPU
diagnostic packages keep the MSVC dynamic WGPU setup. Build the entrypoint once,
then package the portable folder:

```powershell
winget install --id Microsoft.VisualStudio.2022.BuildTools -e
powershell -ExecutionPolicy Bypass -File .\scripts\windows\setup_msvc_deps.ps1 -InstallZlib
powershell -ExecutionPolicy Bypass -File .\scripts\windows\build_windows_msvc.ps1 `
  -Package examples/showcase/windows_skia `
  -BuildOnly
powershell -ExecutionPolicy Bypass -File .\scripts\windows\package_windows_app_msvc.ps1 `
  -Package examples/showcase/windows_skia `
  -AppName MoUIShowcase `
  -Version 0.1.0 `
  -BuildNumber 1
```

The helper imports `vcvarsall.bat`, sets `CC` and `CXX` to `cl.exe`, applies
shared MSVC `CL`/`LINK` flags for native stubs, and uses vcpkg
`zlib:x64-windows`. When the package imports WGPU, it also sets
`MBT_WGPU_LINK_MODE=dynamic` and extracts the official
`wgpu-windows-x86_64-msvc-release.zip` release when no `-WgpuNativeRoot` is
supplied. Its folder is written under `dist\windows-msvc\<AppName>` and
includes `run.cmd`, the schema manifest, and the runtime DLLs needed by the
selected renderer. Skia packages omit `wgpu_native.dll`; WGPU packages include
the WGPU release metadata and set `MBT_WGPU_NATIVE_ROOT` through `run.cmd`.
If Visual Studio's bundled vcpkg reports that classic mode is unavailable,
use `setup_msvc_deps.ps1 -InstallZlib` from the repository root; the script
creates a small ignored manifest workspace under `.tools\vcpkg-msvc` and uses
manifest mode to install `zlib:x64-windows`.

To run the Showcase Skia mainline directly after setup, dot-source the MSVC
environment in the same PowerShell process:

```powershell
powershell -ExecutionPolicy Bypass -Command "& { . .\scripts\windows\msvc_env.ps1; moon run examples/showcase/windows_skia --target native }"
```

Use the `windows_wgpu` entrypoint only for explicit native WGPU diagnostics:

```powershell
powershell -ExecutionPolicy Bypass -Command "& { . .\scripts\windows\msvc_env.ps1; moon run examples/showcase/windows_wgpu --target native }"
```

Manual manifest validation:

```sh
node scripts/validate-package-manifest.mjs \
  "dist/macos/MoUI Showcase.app/Contents/Resources/moui-package.json" \
  --platform macos
```

Useful focused commands:

```sh
moon test moui_wgpu_renderer --target native
moon test moui_skia_renderer --target native
moon test moui_metal_renderer --target native   # macOS host only
moon test moui_skia --target native
sh scripts/check.sh --profile theme
moon build moui_tests/skia_renderer_smoke/native --target native
moon test moui_web_renderer --target wasm-gc
moon test moui_tests/tooling --target native
moon test moui/backend/web --target wasm-gc
node scripts/validate-renderer-provider-manifests.mjs
sh scripts/check.sh --profile platform
moon test examples/counter/app --target native
moon test examples/showcase/app --target native
moon test examples/pdf_workbench/app --target native
moon test examples/pdf_workbench/pdflite_adapter --target native
moon test examples/pdf_workbench/pdflite_service_protocol --target native
moon test examples/pdf_workbench/pdflite_service_native_transport --target native
moon test examples/pdf_workbench/pdfium_adapter --target native
moon build examples/counter/web_wasm --target wasm-gc
moon build examples/showcase/web_wasm --target wasm-gc
node scripts/package-web-app.mjs examples/counter/web_wasm --out artifacts/web/counter
sh scripts/check.sh --profile full
moon build examples/showcase/macos_skia --target native
moon build examples/design_systems/macos_skia --target native
moon build examples/showcase/windows_skia --target native
moon build examples/pdf_workbench/macos_skia --target native
moon build examples/showcase/linux_skia --target native
# Sun entrypoints, after cloning wzzc-dev/MoUI-Sun as ../MoUI-Sun:
(cd ../MoUI-Sun && moon build examples/showcase/macos_sun --target native)
(cd ../MoUI-Sun && moon build examples/showcase/windows_sun --target native)
(cd ../MoUI-Sun && moon build examples/showcase/linux_sun --target native)
```

PDF Workbench app-only and `pdflite_adapter` checks no longer download PDFium by
default. Set `MOUI_PDFIUM_ENABLE_PREBUILD_PDFIUM=1` only when validating the
native PDFium raster adapter, or provide `MOUI_PDFIUM_INCLUDE` plus
`MOUI_PDFIUM_LIB_DIR` to use a local PDFium install without downloading the
locked prebuild.

Use the direct native example builds only on a matching configured host. The
check profiles keep shared platform service checks, current-host
backend/provider checks, and slow native example builds separate. Run native
WGPU and Cosmic text-provider entrypoint builds only when explicitly validating
the experimental WGPU diagnostic route.

## Mooncakes Integration Notes

MoUI keeps production runtime boundaries explicit when using Mooncakes
frontends and tooling:

- Layout stays platform-neutral, but concrete flex/grid/list/stack placement now
  lives in concrete `ViewNode` implementations in `moui/views`, constructed via
  `View::from_node`; `core/` should not grow layout-engine dependencies for
  individual controls.
- `Milky2018/moon_accesskit` is the native accessibility tree representation
  used by `backend`; `@core.SemanticsNode` remains platform-neutral, and
  Web continues to use its ARIA adapter.
- `Milky2018/moon_zeno` powers renderer path tessellation from MoUI
  `DrawPath` / `PathSpec` values into triangle meshes. SVG parsing remains the
  importer frontend's job.
- `mizchi/markdown` powers the editor parser adapter and rich text mapping
  in MoMark ([wzzc-dev/MoMark](https://github.com/wzzc-dev/MoMark)). See
  [Markdown Editor](markdown-editor.md) for the pointer.
- `mizchi/svg` powers `render.import_svg(String) -> SvgImportResult`, lowering
  parsed SVG scene graph nodes into MoUI `DrawCommand` values.
- `moonbitlang/quickcheck` and `mizchi/pixelmatch` are exercised from
  `moui_tests/tooling/` for property and pixel-diff coverage.

The text stack has its own maintenance page because it spans `core`,
native Skia, diagnostic `moui_wgpu_renderer` providers, and browser host assets. See
[Text system](text-system.md) before changing `TextSystem`, native text
providers, embedded font registration, or Web text measurement.

## Guidance Maintenance

When a development change affects package layout, docs placement, validation
commands, platform setup, renderer capability status, example structure, or the
text system, also check `AGENTS.md` and the repo-local skills under `skills/`.
Update them in the same change when their instructions would otherwise become
stale.
