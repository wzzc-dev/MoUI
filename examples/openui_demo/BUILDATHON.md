# OpenUI Buildathon submission notes

## Entry

- Track: Renderer
- Repository: <https://github.com/wzzc-dev/MoUI>
- Package: `moui_openui`
- Demo: `examples/openui_demo`
- Demo video: `artifacts/openui-buildathon/openui-buildathon-demo.mp4` (local artifact, not committed)

## Install and run

Install the addon:

```sh
moon add wzzc-dev/moui_openui
```

Build and serve the Web wasm-gc demo from the repository root:

```sh
moon build examples/openui_demo/web_wasm --target wasm-gc
python3 -m http.server 8080
```

Open `http://localhost:8080/examples/openui_demo/web_wasm/index.html?debug=1`.

The native macOS Skia path is:

```sh
moon build examples/openui_demo/macos_skia --target native
moon run examples/openui_demo/macos_skia --target native
```

## Video description

The roughly one-minute recording shows a split-screen deterministic Web wasm
run: the left prompt and progressively streamed OpenUI Lang source are driven
by the renderer's own chunk metadata, while the right side renders the same
chunks live in MoUI. It demonstrates the interactive Prioritize action,
Overview/Forecast tabs, a Closed ticket select, live note input, Finish now,
and Replay stream, then ends with the repository URL and run commands.

Regenerate the local MP4 from a built wasm demo:

```sh
node scripts/record-openui-buildathon.mjs
```

The recorder uses headed Chromium because the macOS headless WebGPU surface is
not stable for this renderer. Playwright is resolved from `NODE_PATH`,
`node_modules`, or `PLAYWRIGHT_MODULE`. The final video must stay under
`artifacts/` and must not be uploaded or submitted automatically.
