# Getting Started

Choose the path that matches what you are trying to do.

## A. Browser Playground (no install)

Open the [browser Playground](https://wzzc-dev.github.io/MoUI/playground/) or
the website tutorial at `?section=tutorial`. Edit `main.mbt` and a controlled
`moon.pkg` without installing a native toolchain. Choose a lesson with
`/playground/?example=03-state-events`.

The visible editor is implemented with MoUI and `moui_richtext`. The browser
host only provides the Worker, Wasm load, and preview iframe bridge.

### Local website + Playground (one shot)

Package the same layout as GitHub Pages (`dist/pages` + nested playground):

```sh
sh scripts/package-website-site.sh
cd dist/pages && python3 -m http.server 8080 --bind 127.0.0.1
```

Then open `http://127.0.0.1:8080/` (home) and
`http://127.0.0.1:8080/playground/` (Playground).

### Local Playground-only preview

```sh
moon build website/playground/web_wasm --target wasm-gc
node scripts/generate-playground-assets.mjs --out dist/playground
```

Serve `dist/` and open `dist/playground/`.

Playground user code is compiled for `wasm-gc` against an app-safe allowlist
(`moui` facades + `views`). Runtime, renderer, and arbitrary registry imports
are rejected before compilation.

## B. Local multiplatform project (recommended, ~10 minutes)

Create a real project **outside** this monorepo with the standalone CLI:

```sh
moon install wzzc-dev/moui_cli/cmd/moui
# Or from a MoUI checkout: moon install ./moui_cli/cmd/moui

moui new my_app
# Optional smaller skeleton:
# moui new my_app --template hello
# Optional experimental Sun native renderer (desktop only):
# moui new my_app --renderer sun --platform linux

cd my_app
moon update
moon check
```

`moui new` writes shared app logic plus Web and the **current host desktop**
entrypoint (macOS / Windows / Linux, named `<platform>_skia` by default). Mobile
platforms are opt-in with `--platform android|ios|harmonyos` and `--bundle-id`.

Native Skia remains the default and mainline renderer. The experimental Sun
provider is opt-in with `--renderer sun`; it generates
`<platform>_sun` entrypoints and the `wzzc-dev/moui_sun_renderer@0.11.0`
dependency without importing Skia. The generated `moui.project.json` records
`"renderer": "skia" | "sun"` (missing means Skia for older projects). Renderer
precedence is `--renderer` > `MOUI_RENDERER` >
`moui.project.json.renderer` > `skia`. If Sun is explicitly selected but its
dependency is unavailable, the command fails nonzero with an explicit error;
it never falls back to Skia. Sun scaffolding is desktop-only for now.

### Run desktop (host-dependent)

```sh
# Any desktop platform: moui run <platform> .
moui run macos .
moui run windows .
moui run linux .

# Or package the app as a distributable (release build by default):
moui package macos .     # -> dist/macos/<Name>.app
moui package windows .   # -> dist/windows/<Name>/ (exe + run.cmd)
moui package linux .     # -> dist/linux/<Name>/ (binary + run.sh + .desktop)
moui package linux . --linux-format=deb
                         # -> dist/linux/<name>_<version>_<arch>.deb

# Direct moon invocation still works:
# moon run macos_skia --target native
# (use macos_sun for a project generated with --renderer sun)
```

The Linux Debian archive is opt-in and replaces the bundle output for that
invocation. It installs the binary, desktop entry, and package manifest under
`/usr`, and can be inspected or installed without building a repository:

```sh
dpkg-deb --info dist/linux/<name>_<version>_<arch>.deb
sudo apt install ./dist/linux/<name>_<version>_<arch>.deb
```

On Windows, `moui build|run|package windows` configures the MSVC environment
automatically (vswhere + vcvarsall), so sourcing `msvc_env.ps1` first is no
longer required.

### Run Web

```sh
moui run web .
# Serve the built wasm with the dev runner (refresh + error overlay).

# Or build only and serve statically:
moui build web .
# Open index.html in a WebGPU-capable browser.
```

### Run mobile (Android / iOS / HarmonyOS)

`moui run` orchestrates build → install → launch on a connected device or
emulator. Set the SDK paths once via `moui config` (XDG-backed), then drive the
loop with `moui run` / `moui devices` / `moui verify`.

```sh
# Configure SDK paths (one-time)
moui config set harmonyos.sdkHome /path/to/commandline-tools
moui config set android.sdkHome /opt/android-sdk
moui config set android.ndkHome /opt/android-ndk

# List connected devices
moui devices

# Build, install, and launch on the first matching device
moui run harmonyos showcase
moui run android showcase
moui run ios showcase

# Run the runtime probe and write verify-manifest.json
moui verify android showcase --require-passed
```

### What you get

| Path | Role |
| --- | --- |
| `app/` | Shared TEA model / update / view (`Program::simple`) |
| `web_wasm/` | Thin browser entrypoint |
| `*_skia/` | Thin native Skia entrypoint for the host OS |

Do **not** start by cloning the full MoUI monorepo unless you are changing the
framework. For monorepo examples, see [Examples](examples.md): `counter` is the
minimal multiplatform app, while Showcase's Platform workspace contains the
Effect/Subscription and host-service recipes.

More detail: [App templates](app-templates.md), [CLI README](../moui_cli/README.md),
[Non-render cookbook](non-render-component-cookbook.md).

## C. This repository (framework contributors)

```sh
git clone --recurse-submodules https://github.com/wzzc-dev/MoUI.git
cd MoUI
sh scripts/ci-moon-update.sh
sh scripts/check.sh --profile daily
moon run examples/counter/macos_skia --target native
```

See [Development](development.md) and `AGENTS.md` for package boundaries and
validation gates.

## Beyond apps

Building a reusable control or service library instead of an app? See [addon-package-guide.md](addon-package-guide.md) — `moui new --template addon` scaffolds the module.
