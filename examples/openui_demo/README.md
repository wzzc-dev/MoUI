# OpenUI Lang streaming demo

This example streams a canned OpenUI Lang response into `moui_openui` and
renders it through MoUI. The response exercises Stack, Card, Text, Metric,
Table, Tabs, Buttons, Form, Input, Select, and BarChart. Button actions and
control changes write into the shared `OpenUiStateStore`, so the demo proves
the renderer adapter is interactive rather than a static parser display.

## Build and run

From the repository root:

```sh
moon build examples/openui_demo/web_wasm --target wasm-gc
python3 -m http.server 8080
```

Open:

```text
http://localhost:8080/examples/openui_demo/web_wasm/index.html?debug=1
```

The page loads the generated `_build/wasm-gc/debug/build/examples/openui_demo/web_wasm/web_wasm.wasm`
build output and `moui_web_renderer/runtime.js`. If the build output is
missing, rebuild with the command above.

## Native macOS Skia

On macOS, build and run the Skia entrypoint from the repository root:

```sh
moon build examples/openui_demo/macos_skia --target native
moon run examples/openui_demo/macos_skia --target native
```

The generated executable is
`_build/native/debug/build/examples/openui_demo/macos_skia/macos_skia.exe`.
This host installs `@macos_backend.app_environment()` before constructing the
program, so the app's 180 ms timer subscription drives the visible stream.
Linux cannot compile or link this entrypoint because it requires the macOS
Objective-C/AppKit toolchain.

## What to show

1. The progress line and status advance as `OpenUiStream::feed` receives one
   chunk at a time.
2. Click **Prioritize** to dispatch `@Set($priority, "high")`; the footer
   updates from `Priority: all` to `Priority: high`.
3. Switch between **Overview** and **Forecast** tabs; the bound `$tab` state
   changes and the selected tab's table renders.
4. Use the select and note input to show input/select events flowing through
   `OpenUiRenderer::apply_event`.

`Finish now` drains the remaining chunks immediately. `Replay stream` resets
the renderer and state store.

## Deterministic mode and tests

`app::program_static()` feeds every chunk and finishes the stream before the
first frame, making screenshots and tests independent of timers. Run the app
tests from the repository root:

```sh
moon test examples/openui_demo/app --target native
```

Queries and mutations in the canned response remain host-owned descriptors;
the demo does not perform network I/O.
