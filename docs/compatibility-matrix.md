# Compatibility Matrix

> Release line: `0.11.x`. Source: `checks/release-modules.json`,
> `checks/portfolio-governance.json`, and the module manifests. This matrix is
> a documentation aid; the machine gate is
> `node scripts/validate-release-module-closures.mjs` with exact workspace pins.

## Base

| Module | Intent | Base pin | Stage |
|---|---|---|---|
| `wzzc-dev/moui` | product | self | base-bindings |

`moui/apphost` is a package inside the base module, not a separate release
module.

## Bindings

| Module | Intent | Base pin | Stage |
|---|---|---|---|
| `wzzc-dev/moui_skia` | product | `wzzc-dev/moui@0.11.3` | base-bindings |
| `wzzc-dev/moui_terminal` | lab | `wzzc-dev/moui@0.11.3` | base-bindings |
| `wzzc-dev/moui_text_providers` | product | `wzzc-dev/moui@0.11.3` | base-bindings |
| `wzzc-dev/moui_renderer_testkit` | tests | `wzzc-dev/moui@0.11.3` | base-bindings |

## Renderers

| Module | Intent | Base pin | Stage |
|---|---|---|---|
| `wzzc-dev/moui_skia_renderer` | product | `wzzc-dev/moui@0.11.3` | renderers |
| `wzzc-dev/moui_web_renderer` | product | `wzzc-dev/moui@0.11.3` | renderers |

`wzzc-dev/moui_wgpu_renderer` and `wzzc-dev/moui_3d_wgpu_renderer` are maintained
in [`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu) and are not in
this release catalog.

`wzzc-dev/moui_sun` and `wzzc-dev/moui_sun_renderer` are maintained in
[`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun) and are not part of
this repository's release catalog. MoUI keeps only the public enum, label,
CLI-registry, and target-suffix compatibility surface (ADR 0080).

`wzzc-dev/moui_tui_renderer` and `wzzc-dev/moui_tui_host` are maintained in
[`moui-mbt/moui_tui`](https://github.com/moui-mbt/moui_tui) and are not part of
this repository's release catalog (ADR 0081). MoUI keeps only the public
`TerminalAnsiNative` enum/label surface; `moui_terminal` remains a main-repository
release module.

## Addons

| Module | Intent | Base pin | Stage |
|---|---|---|---|
| `wzzc-dev/moui_agent` | product | `wzzc-dev/moui@0.11.3` | addons |
| `wzzc-dev/moui_devtools` | product | `wzzc-dev/moui@0.11.3` | addons |
| `wzzc-dev/moui_i18n` | product | `wzzc-dev/moui@0.11.3` | addons |
| `wzzc-dev/moui_richtext` | product | `wzzc-dev/moui@0.11.3` | addons |
| `wzzc-dev/moui_markdown` | product | `wzzc-dev/moui@0.11.3` | addons |
| `wzzc-dev/moui_openui` | lab | `wzzc-dev/moui@0.11.3` | addons |
| `wzzc-dev/moui_theme` | product | `wzzc-dev/moui@0.11.3` | addons |
| `wzzc-dev/moui_webview` | product | `wzzc-dev/moui@0.11.3` | addons |
The 3D addon modules (`wzzc-dev/moui_3d`, `wzzc-dev/moui_3d_web_renderer`,
`wzzc-dev/moui_3d_physics`, `wzzc-dev/moui_3d_physics_rapier`, and
`wzzc-dev/moui_3d_xr`) are maintained in
[`moui-mbt/moui_3d`](https://github.com/moui-mbt/moui_3d) and are not in this
release catalog.

## Entrypoints

| Module | Intent | Base pin | Stage |
|---|---|---|---|
| `wzzc-dev/moui_cli` | product | `wzzc-dev/moui@0.11.3` | entrypoints |

## Policy

- A base-only patch path is not offered.
- A module keeps its version unless its own contract changes or the
  coordinated release requires a new artifact.
- Lab/diagnostic modules are not product commitments. Their inclusion here
  means the closure compiles and passes its own gates, not that the route is
  product-ready.
