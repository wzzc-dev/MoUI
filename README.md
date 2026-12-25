<div align="center">
  <img src="resource/branding/moonbud-mascot.svg" width="100" alt="MoUI Logo" />
  <h1>MoUI</h1>
  <p>Multi-platform MoonBit declarative GUI framework — build declarative UI apps with shared platform-neutral logic</p>
  <p>
    <a href="./README.zh-CN.md">简体中文</a> | English
  </p>
  <p>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-blue.svg" alt="license: Apache-2.0" /></a>
    <a href="https://github.com/wzzc-dev/MoUI"><img src="https://img.shields.io/github/stars/wzzc-dev/MoUI?style=social" alt="GitHub Stars" /></a>
  </p>
  <p>
    <a href="https://gitcode.com/wzzc/MoUI/star/new_badge.svg"><img src="https://gitcode.com/wzzc/MoUI/star/new_badge.svg" alt="G-Star Selected by AtomGit" height="32" /></a>
  </p>
  <p>
    <a href="#quick-start">Quick Start</a> ·
    <a href="#agent-cli-and-moui-dev-skill-pack">Agent CLI</a> ·
    <a href="#platform-support">Platforms</a> ·
    <a href="#examples">Examples</a> ·
    <a href="#documentation">Docs</a> ·
    <a href="#contributing">Contributing</a>
  </p>
</div>

---

MoUI is a multi-platform MoonBit GUI framework for declarative UI apps with shared
platform-neutral application logic. Native host cores own windows, events,
services, and lifecycle, then receive concrete renderers through platform
renderer provider packages.

In the current 0.11.x release, native Skia is the supported mainline/default
with the platform GPU route (`skia-hybrid` on Metal/D3D12 where available, with
explicit raster fallback), alongside the Web `wasm-gc + window/web + browser
WebGPU host imports` path. Sun is an external opt-in in
[`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun); native WGPU is an
external diagnostic in [`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu)
and not a current product route. This repository builds and ships neither
implementation. ADR 0084 does not schedule Skia retirement: independent
renderer providers compose explicitly, and a future WGPU provider remains only
a possibility, not a supported claim.

## What MoUI gives you

- **One app, shared logic.** Build the same `Model` / `Msg` / `update` / `view`
  against desktop, mobile, and Web hosts; the platform entrypoint stays thin.
- **A typed TEA surface.** `Program`, typed messages, `Effect`, and
  `Subscription` keep behaviour explicit; there is no hidden component state.
- **A runtime agents can read and drive.** Committed semantics expose stable
  identities and typed actions, so `moui agent` can inspect, validate, and replay
  user paths without screen coordinates or a second IR.

```text
View[Msg] -> ElementTree -> LayoutTree -> RenderTree -> DrawCommand -> renderer
```

## Choose your path

| Goal | Start here |
|---|---|
| Build a new app | [Quick start](#quick-start) |
| Connect an agent host | [Agent CLI and skill pack](#agent-cli-and-moui-dev-skill-pack) |
| Work on MoUI itself | [For framework contributors](#for-framework-contributors) |

## Quick start

### Install the CLI

Requires the MoonBit toolchain. Install the standalone CLI, then verify the
version and your host toolchain:

```sh
moon install wzzc-dev/moui_cli/cmd/moui
moui --version --json
moui doctor
```

`moui --version --json` should report `0.11.3`. `moui doctor` checks the
selected platform toolchain. On Windows, `moui build|run|package windows`
configures MSVC automatically; only a direct `moon run ... --target native`
needs `scripts/windows/msvc_env.ps1` first.

### Create and run an app

```sh
moui new my_app
cd my_app
moon update
moui run macos .       # or: moui run windows . / moui run linux . / moui run web .
```

`moui new` writes shared app logic plus Web and the current host desktop
entrypoint. The generated `moon.mod` pins `moui`, `moui_web_renderer`, and the
selected native provider: `moui_skia_renderer` by default, or
`moui_sun_renderer@0.11.0` when `--renderer sun` is passed. The scaffold is
shared with `moui agent init --here`. `moui.project.json` records
`"renderer": "skia" | "sun"`; a missing field means Skia for older projects.
Renderer precedence is `--renderer` > `MOUI_RENDERER` >
`moui.project.json.renderer` > `skia`. Explicit Sun selection with a missing
dependency fails nonzero and never falls back to Skia; Sun is desktop-only for
now. Skia remains supported/default while Sun matures as an external opt-in
(ADR 0084).

Use `--template hello` for a smaller skeleton. Mobile targets are opt-in:

```sh
moui new my_app --platform android --bundle-id dev.example.myapp
```

### Develop and package

```sh
moui dev .             # rebuild/restart; Web serves at http://127.0.0.1:3000/
moui test              # run the project's tests
moui package macos .   # dist/macos/<Name>.app; windows/linux/web supported too
```

Mobile projects use `moui build <platform>` and `moui verify`; see
[Getting started](docs/getting-started.md) and the
[MoUI CLI guide](moui_cli/README.md) for platform setup, signing, and packaging.

| Generated path | Role |
|---|---|
| `app/` | Shared TEA model, update, and view |
| `web_wasm/` | Thin browser entrypoint |
| `macos_<renderer>/`, `windows_<renderer>/`, `linux_<renderer>/` | Thin native entrypoints (`skia` default, `sun` opt-in) |

## Agent CLI and `moui-dev` skill pack

`moui agent` is the stable, fixed-argv JSON surface for external agent hosts.
The host integrates through the CLI; it does not import MoUI packages, invent a
project IR, or pass arbitrary shell arguments.

### CLI commands

| Command | Purpose |
|---|---|
| `moui agent capabilities --json` | Read the command, feature, schema, and error-code catalog |
| `moui agent inspect --project . --json` | Render one offscreen frame and return runtime, view, layout, render, and semantics |
| `moui agent describe --project . --json` | Compact semantics catalog with drive-ready targets |
| `moui agent validate --project . --json` | Fold doctor, build, test, and existing evidence checks into one report |
| `moui agent test --project . --json` | Run project tests and return structured failures |
| `moui agent drive --project . --script <path> --json` | Replay semantic actions with assertions (write) |
| `moui agent screenshot --project . --out <path> --json` | Render a PNG, optionally with a baseline diff (write) |
| `moui agent init --here --json` | Create a project in an empty current directory (write) |

Minimal host flow in an empty directory:

```sh
moui agent init --here --json
moui agent inspect --project . --json
moui agent validate --project . --json
```

`inspect`, `describe`, `validate`, and `test` are read-only. `init`,
`screenshot`, and `drive` write files and should go through the host's normal
approval path.

### Skill pack

The `moui-dev` skill pack declares only fixed-argv commands and a version range
of `>=0.11.3 <0.12.0`. Import it through the host's existing
import → allow → enable flow; verify `SHA256SUMS` before enabling, then invoke a
fixed command such as `skill.invoke("moui.validate")`. A missing binary,
out-of-range version, hash mismatch, or missing allowlist entry must fail closed.
See [skills/moui-dev](skills/moui-dev/README.md) for the pack layout and
`node scripts/package-agent-skill.mjs --version 0.11.3 --check` for integrity
verification.

### In-app MCP router

For an app that hosts its own MCP endpoint, `wzzc-dev/moui_agent/mcp` exposes
`read_semantics` and `perform_action` by default. Diagnostics are an explicit
opt-in profile. `wzzc-dev/moui_agent/stdio` provides the native NDJSON transport;
the router core stays transport-free and wasm-gc capable. See
[Agent semantics](docs/agent-semantics.md) for the committed semantics and
addressing model.

## Platform support

| Platform | Product class | Route |
|---|---|---|
| macOS | **committed** | Native Skia (`skia-hybrid` / `metal-gpu`, raster fallback) |
| Web | **committed** | `wasm-gc` + browser WebGPU host imports (Canvas2D fallback) |
| Windows | **committed** | Native Skia (D3D12 GPU with raster fallback) |
| Linux | **committed** | Native Skia (Wayland; `sourceBuild`/`rendererL2` partial, `runtimeL3` failed, actual presenter/surface routes unverified) |
| Android | **committed** | Window-hosted Skia (matching emulator) |
| iOS | **committed** | Window-hosted Skia (matching simulator) |
| HarmonyOS | **committed** | Window-hosted Skia (matching device) |
| WeChat Mini Program | **experimental** | Skyline Canvas 2D; no product commitment |

Native WGPU (`moui-mbt/moui_wgpu`) is an external diagnostic; Sun
(`moui-mbt/moui_sun`) is an external opt-in; the terminal output route is
external. They are not product defaults. ADR 0084 keeps Skia supported/default
and allows only possible future independent-provider composition, not a current
WGPU product claim. Tier, L0–L3 evidence, and `product_class` are separate
dimensions; the canonical definitions and evidence live in the
[platform readiness declaration](docs/platform-readiness-declaration.md) and
[platform notes](docs/platform-notes.md). The Linux platform-evidence gate
fails closed without a `/dev/dri/renderD*` node, a live Wayland socket, and a
non-CPU Vulkan device; see [Linux platform notes](docs/platform-notes-linux.md).

## Examples

<div align="center">
  <img src="resource/screenshots/gallery-light.png" width="48%" alt="Gallery — Desktop preset, light"/>
  <img src="resource/screenshots/showcase.png" width="48%" alt="Showcase"/>
  <br/><br/>
  <img src="resource/screenshots/mo_workbench.png" width="48%" alt="Mo Workbench"/>
  <img src="resource/screenshots/ios-componentgallery.png" width="25%" alt="iOS Component Gallery"/>
</div>

The gallery is rendered from `examples/gallery` with stock controls. Regenerate
it with `node scripts/generate-gallery-screenshots.mjs` (add `--website` for the
homepage WebP copies).

- **Showcase** is the primary scanning and interaction example across desktop,
  mobile, and Web. Source lives in `examples/showcase/app`; platform entrypoints
  are thin.

```sh
# Web (wasm-gc)
moon build examples/showcase/web_wasm --target wasm-gc

# macOS Skia
moon run examples/showcase/macos_skia --target native

# Windows Skia (run msvc_env.ps1 first in PowerShell)
.\scripts\windows\msvc_env.ps1
moon run examples/showcase/windows_skia --target native

# Linux Skia
moon run examples/showcase/linux_skia --target native
```

- **Mo Workbench** is the native-Skia desktop agent dogfood app; `macos_skia` is
  the wired entrypoint. See [Mo Workbench](docs/mo-workbench.md).

For all example commands, package shapes, and platform coverage, see
[Examples](docs/examples.md) and [Showcases](docs/showcases.md).

**Built with MoUI:** [MoMark](https://github.com/wzzc-dev/MoMark), a Typora-style
WYSIWYG Markdown editor, and [MoUI Studio](https://github.com/wzzc-dev/moui_studio).

## Architecture at a glance

- `moui/core`, `moui/views`, and `moui/runtime` own platform-neutral contracts,
  public constructors, the render tree, event dispatch, and TEA lifecycle.
- `moui/backend` normalizes host events; applications choose a concrete renderer
  provider such as `moui_skia_renderer` or `moui_web_renderer`.
- `moui_cli` and `moui_agent` provide the standalone CLI, agent JSON surface, MCP
  router, and NDJSON transport; `moui_theme` and other addons stay modular.
- `examples/*/app` holds shared app logic, while platform subpackages and
  `website/` are thin entrypoints and demo surfaces.

See [Architecture map](docs/architecture-map.md) for the package layer map and
[Architecture](docs/architecture.md) for the full narrative.

## Related repositories

Experimental renderers, the TUI stack, and sibling creative-coding work live
outside this repository in the [`moui-mbt`](https://github.com/moui-mbt)
organization. `wzzc-dev/moui` keeps only their compatibility surfaces and does
not build or publish them:

| Repository | Owns |
|---|---|
| [`moui-mbt/moui_tui`](https://github.com/moui-mbt/moui_tui) | TUI renderer, host, acceptance apps, and the PTY gate behind the `moui_terminal` and `TerminalAnsiNative` surface kept here (ADR 0081) |
| [`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu) | Native WGPU renderer and native examples — external diagnostic today, and only a possible future independent provider; never a current product default or claim (ADR 0084) |
| [`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun) | Sun CPU raster lab behind the public Sun labels and CLI mapping kept here (ADR 0080); external opt-in that can mature into an evidence-qualified provider without retiring Skia (ADR 0084) |
| [`moui-mbt/mo_creative`](https://github.com/moui-mbt/mo_creative) | p5 creative-coding layer and its Toys, renderer-neutral and draw-only (ADR 0082) |

Each keeps its own CI and release catalog. A composition root that needs one
declares it explicitly; the boundary rules are in
[Architecture](docs/architecture.md). ADR 0084 makes that multi-repository
composition explicit while preserving Skia's current support and default.

## For framework contributors

Use this path only when changing MoUI itself or running the full monorepo
examples:

```sh
git clone --recurse-submodules https://github.com/wzzc-dev/MoUI.git
cd MoUI
sh scripts/ci-moon-update.sh
sh scripts/check.sh --profile pr
moon test examples/showcase/app --target native
```

Public API changes also run through the freeze gate
(`node scripts/validate-api-freeze.mjs`); additions need a refreshed manifest
and release note, and removals or signature changes need the next line and a
migration note. See the [compatibility policy](docs/compatibility-policy.md).

China mirror: `git clone https://gitcode.com/wzzc/MoUI.git`.
Setup details, optional submodules, the `window/` workflow, and the full gate
catalog live in [Development](docs/development.md) and
[Testing](docs/testing.md). See [CONTRIBUTING.md](CONTRIBUTING.md) for package
boundaries and PR requirements.

## Documentation

The full catalog is [the docs index](docs/INDEX.md).

**Start here**

- [Getting started](docs/getting-started.md)
- [MoUI CLI](moui_cli/README.md)
- [App templates](docs/app-templates.md)
- [Agent semantics](docs/agent-semantics.md)
- [`moui-dev` skill pack](skills/moui-dev/README.md)

**Platform and release**

- [Platform readiness](docs/platform-readiness-declaration.md)
- [Compatibility policy](docs/compatibility-policy.md)
- [0.11.3 release note](docs/releases/0.11.3.md)
- [Testing](docs/testing.md)

**Framework internals**

- [Architecture map](docs/architecture-map.md)
- [API surface](docs/api-surface.md)
- [View catalog](docs/view-catalog.md)

## Contributing

MoUI is maintained by a single maintainer with AI assistance and is open to
external contributions. Pull requests are the primary entry point for changes.

- [Contributing guide](CONTRIBUTING.md) — setup, package boundaries, PR requirements, DCO
- [Governance](GOVERNANCE.md) — decision mechanism, RFC process, maintainer roles, project handover
- [Security policy](SECURITY.md) — vulnerability reporting and support scope
- [Code of conduct](CODE_OF_CONDUCT.md)

## License

Apache-2.0. See [LICENSE](LICENSE).

Third-party dependency and attribution notes are collected in [THIRD_PARTY.md](THIRD_PARTY.md).
