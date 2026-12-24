# MoUI CLI

`moui` creates and operates independent MoUI projects. Desktop and web
targets build and run directly from the project directory; mobile targets use
the matching `wzzc-dev/window` host template and `*_window_hosted` entrypoint,
so the CLI does not create a separate mobile runtime layer.

## Commands

| Command | Purpose |
|---|---|
| `moui new <target>` | Create an independent project. |
| `moui add platform <platform>` | Add a desktop, web, or mobile platform. |
| `moui doctor` | Check selected platform toolchains, CLI provenance, and Linux Vulkan linkability. |
| `moui package [platform] [app]` | Package a desktop/web app as a distributable (macOS `.app`, Windows portable folder, Linux native bundle or Debian `.deb`, web bundle); without positional arguments, print the release-planning inventory. |
| `moui dev [package]` | Build, watch, restart, and serve a project during development. |
| `moui test [package]` | Run a project's MoonBit tests (defaults to the `app` package). |
| `moui inspect` | Read the latest DevTools document published by `moui dev --inspect`. |
| `moui agent <command>` | Agent-facing stable JSON commands: `capabilities`, `inspect`, `describe`, `validate`, `test`, `drive`, `screenshot`, `init`. |
| `moui build <platform> <app>` | Build an artifact for any platform: desktop/web build the entrypoint package in place; Android / iOS / HarmonyOS produce APK / .app / .hap. |
| `moui run <platform> <app>` | Run an app: desktop builds and launches in place, web serves through the dev runner, mobile builds, installs, and launches on a device or emulator. |
| `moui screenshot [project]` | Render an app to a PNG through an offscreen renderer; no window or display is opened. |
| `moui devices` | List connected mobile devices, emulators, and the desktop host. |
| `moui verify <platform> <app>` | Verify generated embedded-runtime evidence (`android`, `ios`, `harmonyos` only). |
| `moui config <action>` | Read or update CLI configuration. |

Use `moui --help` or `moui <command> --help` for current options.

## Run Desktop And Web

```sh
moui run macos .    # build + launch the native executable
moui run windows .  # MSVC environment is configured automatically
moui run linux .
moui run web .      # serve through the dev runner (refresh + error overlay)
```

Package distributables:

```sh
moui package macos .     # dist/macos/<Name>.app
moui package windows .   # dist/windows/<Name>/ with exe + run.cmd
moui package linux .     # dist/linux/<Name>/ with binary + run.sh + .desktop
moui package linux . --linux-format=deb
                         # dist/linux/<name>_<version>_<arch>.deb
moui package web .       # static web bundle (gzip/brotli + bundle-size.json)
```

Packaging identity is resolved once and shared across platforms: explicit
`--name`, then `moui.project.json.title`, then `id`, then the product-cased
project directory. Linux/web output directories, executable and desktop names,
manifest `appName`, and JSON `app` use that identity. macOS appends `.app` to
`bundleName`; Debian packages sanitize the package/bundle name for dpkg while
keeping the app display name. The positional flow (`moui package linux .`,
`moui package web .`) matches `moui package --help`; bare `moui package` remains
the legacy release planner and `moui package --help` now routes to the packager.
`--dry-run --json` emits a schema-1 JSON object (`app`, `bundleName`, `output`,
`dryRun`, `files`, `validation`) instead of human text. JSON packaging runs emit
the CLI envelope on stdout and keep build diagnostics on stderr.

`moui package` builds a release artifact by default; pass `--debug` to inspect
a debug build. Desktop and web builds predict `moon build`'s output from the
nearest `moon.mod`: the artifact lives under `_build/<target>/<stage>/build/`
at the package path relative to that module. A `moon.work` workspace with more
than one member also prefixes the path with the module name (for example
`_build/native/release/build/<owner>/<module>/<package>/<leaf>.exe`), matching
moon's layout; standalone projects and single-module workspaces omit that
prefix. `moui build`, `moui run --no-build`, and `moui package --no-build` /
`--dry-run` share the same prediction.

Packaging runs on the matching host for macOS/Windows/Linux
(use `--allow-cross` only when the build output is known to match the target).
macOS accepts `--icon PATH` to copy an `.icns` into `Contents/Resources` and
write `CFBundleIconFile` + `PkgInfo`. Windows copies `icudtl.dat` from the Skia
release cache when it is available. Web writes `moui-package.json` beside the
bundle metadata; when the repo-local `package-web-app.mjs` is absent (a
generated project), the CLI falls back to its built-in flat bundle packager.
Generated manifests are validated in-process against the schema-1 contract;
external projects do not need a repository-local validator script, and an
invalid generated manifest removes the produced artifact and fails. A
wasm-gc-only Web build does not run native stripping and no longer emits
`native strip skipped`.
macOS signing is explicit: `--signing-identity ID` first checks the identity
with `security find-identity -v -p codesigning`, then runs `codesign --force
--options runtime --timestamp --sign ID`, verifies with `codesign --verify
--deep --strict`, and requires display evidence for hardened runtime, a trusted
timestamp, and a non-ad-hoc signature. `--notarize` requires both
`--signing-identity` and `--notary-profile NAME`; it runs `xcrun notarytool
submit --wait --output-format json`, accepts only `Accepted`, then staples and
validates with `stapler`. Missing tools, credentials, identities, or any
signing/notarization failure remove the generated `.app` and return failure;
an unsigned or queued result is never reported as success. `--dry-run` prints
the plan without writing a bundle.
Linux packaging defaults to the portable native bundle and accepts
`--linux-format=deb` for a Debian archive. The deb path is deterministic:
`dist/linux/<sanitized-name>_<version>_<arch>.deb`, with the package name
lowercased into Debian's `[a-z0-9][a-z0-9+.-]*` form. `--linux-format` writes
only the selected format, so `deb` does not also leave the portable folder
behind. The archive installs the executable at `/usr/bin/<name>`, the desktop
entry at `/usr/share/applications/<name>.desktop`, and the package manifest at
`/usr/share/doc/<name>/moui-package.json`; the schema-1 manifest reports
`outputKind: "debian-package"`, `producedFiles`, and `debPath`, and is also
written beside the archive as `<archive>.moui-package.json`. Debian archives
are assembled in MoonBit with deterministic `ar`, `tar`, and gzip output, so
packaging does not require `dpkg-deb`, `tar`, `gzip`, root, or a display.
Inspect and install with:

```sh
dpkg-deb --info dist/linux/<name>_<version>_<arch>.deb
dpkg-deb --contents dist/linux/<name>_<version>_<arch>.deb
sudo apt install ./dist/linux/<name>_<version>_<arch>.deb
```

AppImage output remains open; this slice ships only the native bundle and
Debian archive.
Linux run/build also work directly (`moui run linux .`). Windows builds resolve
the MSVC toolchain through vswhere and vcvarsall in-process, so sourcing
`scripts/windows/msvc_env.ps1` first is no longer required (a preset `CC`
environment is respected).

## Capture A Screenshot

`moui screenshot` mounts the app package's `program()` in an offscreen runtime,
paints one frame through the selected renderer (Skia by default, or the
opt-in external Sun renderer), and writes a PNG. It never opens a window, so it
works over SSH and in CI on a host that can build the project.

```sh
moui screenshot . --out gallery.png
moui screenshot examples/gallery --width 1080 --height 820 --scale 2
moui screenshot . --scheme dark --renderer sun --json
```

The project's app package must expose
`pub fn program() -> @moui.Program[Model, Msg]` (the `moui new` templates do).
The renderer dependency must already be in the project module: `moui new`
desktop projects include the selected provider. Skia uses
`wzzc-dev/moui_skia_renderer`; Sun uses
`wzzc-dev/moui_sun_renderer@0.11.0` from the external
[`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun) lab.

Options: `--app PACKAGE` (default `app`), `--out PATH` (default
`moui-screenshot.png`), `--width`/`--height` (logical DIPs, default 1080x720),
`--scale` (default 2.0), `--scheme light|dark|system` (runtime environment only;
apps that pin their own theme ignore it), `--renderer skia|sun`, and
`--keep-temp` for debugging the generated render package. Renderer resolution is
`--renderer` > `MOUI_RENDERER` > `moui.project.json.renderer` > `skia`. A
manifest without the field is treated as Skia. An explicit Sun selection never
falls back: if the dependency is missing, the command exits nonzero with an
explicit error naming `wzzc-dev/moui_sun_renderer`.

The command writes a temporary `moui_screenshot_tmp` package inside the project
module, runs it with `moon`, and removes it afterwards. The PNG contains MoUI's
painted content only: native window chrome, WebViews, and platform child views
are not part of the offscreen frame.

## Use The Agent Commands

`moui agent` exposes stable, fixed-argv commands for external agent hosts.
Every command accepts `--json` and prints one envelope with `schemaVersion`,
`ok`, `tool`, `toolVersion`, `project`, and either `report`, `checks`,
`steps`, `artifact`, or `files`, plus `diagnostics`. Failure envelopes carry
`error{code,message,hint,docs}`, where `docs` points at the relevant repository
guide.

```sh
moui agent capabilities --json
moui agent inspect --project . --json
moui agent inspect --project . --only semantics --compact --json
moui agent describe --project . --json
moui agent validate --project . --checks build,test --json
moui agent test --project . --json
moui agent drive --project . --script drive.json --json
moui agent screenshot --project . --out ui.png --json
moui agent screenshot --project . --out ui.png --baseline baseline.png --json
moui agent init --here --json
```

`capabilities` is the machine-readable catalog of commands, features, schema
versions, and stable error codes. `inspect` renders one offscreen frame and
returns the committed `InspectorSnapshot` (`runtime`, `view_tree`, `layout`,
`render`, `semantics`) plus diagnostics; `--only`, `--compact`, and `--node`
keep the payload small. It never writes project source or a persistent IR.
`validate` folds doctor checks, `moon check --target native`, project tests, and
existing `verify-manifest.json` evidence; `--checks` selects the subset to run.
The default check set is all four (`doctor,build,test,verify`). A required
`verify` check that is skipped is not success: `agent validate` exits nonzero
with `error.code = runtime_evidence_missing`. Desktop and web acceptance stops
at `moui agent inspect`, `moui agent drive`, `moui agent validate`, and
packaged artifacts; `moui verify` covers embedded-runtime targets only. For a
desktop/web project that intentionally excludes runtime evidence, pass
`--checks doctor,build,test`.
`describe` is a smaller view of the same semantics snapshot: it returns node
records and suggested drive targets, preferring app-authored `semanticId` values
and falling back to unique labels. It accepts `--limit` and the same project and
render options as `inspect`. `test` runs the project tests and returns per-test
failures (`package`, `file`, `line`, `name`, `detail`) instead of raw `moon test`
output.

`drive` replays a JSON script through the committed semantics action API and
asserts on the resulting semantics; screenshot steps become PNG artifacts.
Actions are dispatched by `semanticId`, `nodeId`, or `label`, so the script uses
the same action protocol a host uses—there is no second agent IR. `screenshot`
with `--baseline PATH` decodes both PNGs, compares pixels, and writes
`<out>.diff.png` with changed pixels in red; a mismatch returns exit 1 and
`error.code = baseline_mismatch`. `--max-diff-pixels N` allows a tolerance.
`screenshot` and `init` are write operations: they reuse the existing screenshot
renderer and `moui new` scaffold transaction, and should go through the host's
ordinary approval path.

A drive script is one JSON object with a non-empty `steps` array. Each step is
exactly one of:

```json
{"steps": [
  {"action": {"target": {"semanticId": "counter.increment"}, "kind": "Activate"}},
  {"wait": {"ms": 100, "frames": 2}},
  {"assert": {"contains": "Count: 1"}},
  {"assert": {"present": {"label": "Reset"}}},
  {"screenshot": "after-increment"}
]}
```

Action kinds are `Activate`, `Focus`, `SetText`, `Submit`, `Scroll`, `Select`,
`Expand`, `Collapse`, `Dismiss`, `Increment`, `Decrement`, `SetNumericValue`,
and `ShowMenu`; assertions are `contains`, `notContains`, `present`, `absent`,
and `focused`. A failing step stops the run, and the JSON envelope includes the
steps completed so far plus `error.code = drive_failed`.

## Develop With A Watch Loop

From a generated project, run a one-shot build with `moui dev --once`. Without
`--once`, native packages are rebuilt and restarted after source changes. Web
packages use `--web` (or infer it from `web_wasm`) and serve the project at
`http://127.0.0.1:3000/`; successful rebuilds refresh the page and failed builds
appear in the injected error overlay while the watcher keeps running. Use
`--interval-ms`, `--port`, and `--state PATH` to tune the loop.
`moui dev --once --json` writes one stable schema-1 envelope to stdout and
routes Moon/build diagnostics to stderr. The generated runner emits `ok`,
`command`, `mode`, `package`, `target`, `exitCode`, `generation`, `phase`, and
`error`; if a legacy runner does not emit that once envelope, the CLI moves its
output to stderr and emits a schema-1 wrapper with `runner`, `exitCode`, and
`error`.

The `--state` path is passed to the app as `MOUI_DEV_STATE_FILE` for optional
file-based model handoff during a restart. V1 restarts processes and does not
preserve in-process runtime state.

Pass `--inspect` to publish a read-only DevTools document at
`.moui/devtools.json`; `moui inspect` prints it, and the Web dev server exposes
`/__moui/devtools` plus its JSON endpoint. On native hosts the app also opens a
loopback DevTools socket and writes its port to `.moui/devtools.port`;
`moui inspect --port <port> --method snapshot|trace|diagnostics` queries it
directly (the file remains the fallback when a socket is unavailable).

## Create A Project

```sh
moon install wzzc-dev/moui_cli/cmd/moui
moui new my_app --platform android --bundle-id dev.example.myapp
# Opt into the experimental Sun provider (desktop targets only):
moui new my_sun_app --renderer sun --platform linux
cd my_app
moon update
moon check
```

Mobile project generation creates `moui.mobile.json` and an
`android_window_hosted`, `ios_window_hosted`, or `harmonyos_window_hosted`
package. Application code remains in `app/`.

The generated `moui.project.json` may declare optional `fileAssociations` and
`urlSchemes` arrays; `handler` defaults to `bundleId`, then `id`. macOS
dev/package bundles emit `CFBundleDocumentTypes`/`CFBundleURLTypes`, while the
desktop backends provide runtime registration.

The manifest also records the native renderer as `"renderer": "skia" | "sun"`.
It defaults to `skia`, and manifests written before the field existed remain
backward compatible. `moui new --renderer sun` generates only
`wzzc-dev/moui_sun_renderer`, uses the `linux_sun`/`macos_sun`/`windows_sun`
entrypoint names, and initializes with `@render_sun.raster()`. It does not also
emit the Skia provider. Sun is currently desktop-only; mobile scaffolds must
stay on Skia. Renderer resolution is `--renderer` > `MOUI_RENDERER` >
`moui.project.json.renderer` > `skia`; an unavailable Sun dependency is a
nonzero, fail-closed error rather than a Skia fallback.

The generated scaffold wires local services by default: `app/moon.pkg` imports
`wzzc-dev/moui/services`, `app/app.mbt` exposes
`program_with_environment(environment)` and threads an `AppEnvironment` into
`update`, and the desktop, Web, and embedded host entrypoints pass the platform
environment. The Web host imports `services`, shares one `RouteSource` between
`@web.app_environment(routes~)` and `WebAppOptions`, and exports the browser
async file completion shims (`web_complete_async_file_open_text`,
`web_complete_async_text_file_read`, `web_complete_async_text_file_write`).

The generated `README.md` lists optional feature dependencies and imports for
XML, JSON, rich text/Markdown, and i18n, and documents common app contracts:

- `virtual_list`: keep `offset` in the model and feed changes through
  `on_scroll`; wrap it in `frame(..., height=viewport_height)` inside a column
  so it does not expand over a footer; pass `empty=Some(view)`; the fixed
  stride is `item_height + spacing`, and rows scrolled outside the window are
  remounted so durable state belongs in the model.
- `searchbar`: keeps a fixed 240×40 footprint in its published signature; for a
  wider header, use `text_field` with `style?`, `width~`, `height?`, and `key?`
  and an app-owned clear action.

## Build Mobile Targets

`moui.mobile.json` holds the application id, display name, shared app package,
and platform-specific identifiers. Build from the application workspace:

```sh
moui build android my_app --mobile-config "$PWD/moui.mobile.json"
moui build ios my_app --mobile-config "$PWD/moui.mobile.json"
moui build harmonyos my_app --mobile-config "$PWD/moui.mobile.json"
```

Add `--release` to select the release variant where the platform builder owns
it: Android runs `assembleRelease` (and picks `app-release.apk` or the unsigned
fallback), iOS compiles with `-O2`. Android release signing reads
`MOUI_ANDROID_KEYSTORE`, `MOUI_ANDROID_KEYSTORE_PASSWORD`,
`MOUI_ANDROID_KEY_ALIAS`, and `MOUI_ANDROID_KEY_PASSWORD` from the environment
and injects a Gradle signing config; without a keystore the build stays
unsigned. iOS device builds take `--signing-identity`,
`--provisioning-profile`, and optional `--entitlements`; the CLI embeds the
profile and runs `codesign`. Signing/notarization and store packaging remain
host-required; `--prepare-only` generates inputs without invoking Gradle,
Xcode, or hvigor. `--fallback-skia` is packaging-only evidence and does not
promote a runtime support claim. The physical-device runbook lives in
`docs/mobile-device-evidence.md`.

## Validate Hosts

```sh
moui doctor --platform android
moui doctor --json
moui devices --platform android
moui run android my_app --mobile-config "$PWD/moui.mobile.json"
```

`moui doctor --json` reports CLI provenance: the invoked command, resolved
executable path, version, SHA-256, the `moui` executable resolved through
`PATH`, and whether that PATH executable is stale relative to the active
invocation. A version mismatch or stale PATH resolution fails the `cli` check.
On Linux, the `vulkan` check verifies that `libvulkan.so.1` resolves through
`MOUI_SKIA_VULKAN_LIBRARY`, the C compiler, or standard runtime directories and
reports `sudo apt-get install -y libvulkan1` remediation when it is missing.

The platform template owns lifecycle, surface creation, and input. MoUI's
backend supplies the app runtime and renderer provider through the window event
loop.
