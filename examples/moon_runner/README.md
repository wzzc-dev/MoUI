# Moon Runner

Moon Runner is the playable Bilibili S2 Toy demo for the MoonBit Game Kit. It is
a one-thumb endless runner on the moon: auto-run, jump, air-dash, collect
crystals, build a combo, and restart after a crash.

This directory is an independent `examples/moon_runner` workspace module:

| Path | Role |
|---|---|
| `toy_wasm/` | wasm-gc composition root and minimal Canvas2D `Surface` |
| `toy_source/` | `index.html`, CSS, Toy controller, favicon |
| `package-toy.mjs` | build + stage + zip + package validation |

The engine is the published `wzzc-dev/moui_game` addon. The Toy imports the
engine, its p5 sketch layer, and `moui_p5` only here; there is no backend,
WebGPU, server, network API, or external runtime dependency.

## Controls

| Input | Action |
|---|---|
| tap/click, `Space`, `ArrowUp`, `W` | jump; first press starts the run |
| second tap while airborne | air dash |
| hold primary for 0.16 s | hold dash |
| `D`, `Shift`, `ArrowDown` | dash |
| `P`, `Escape` | pause/resume |
| `R` | restart after a crash |

The logical canvas is `960 x 540` (16:9). The page scales to phone and desktop
viewports and caps device pixel ratio at 2.

## Build and serve

Build the wasm and stage the exact upload files:

```sh
node examples/moon_runner/package-toy.mjs
cd artifacts/moon-runner-toy
python3 -m http.server 8080
```

Open `http://127.0.0.1:8080/`. The package script also writes
`artifacts/moon-runner-toy.zip` and
`artifacts/moon-runner-toy-package.json`; generated artifacts stay out of git.

For a direct source build without the packager:

```sh
moon build examples/moon_runner/toy_wasm --target wasm-gc --release
mkdir -p /tmp/moon-runner
cp examples/moon_runner/toy_source/{index.html,style.css,toy.js,favicon.svg} /tmp/moon-runner/
cp _build/wasm-gc/release/build/examples/moon_runner/toy_wasm/toy_wasm.wasm /tmp/moon-runner/app.wasm
python3 -m http.server 8080 --directory /tmp/moon-runner
```

The page must be served over HTTP; opening `index.html` through `file://`
usually blocks the wasm fetch.

## Package validation

`node examples/moon_runner/package-toy.mjs` checks:

- `index.html` at the zip root;
- relative asset paths and existing referenced files;
- no absolute paths, external URLs, iframes, source maps, `.git`, or
  `node_modules`;
- whitelisted extensions only;
- `index.html` at most 1 MiB;
- unpacked and zipped package at most 50 MiB;
- exact five-file runtime payload: `index.html`, `style.css`, `toy.js`,
  `favicon.svg`, `app.wasm`.

Current local evidence from this build:

```text
entries: index.html, style.css, toy.js, favicon.svg, app.wasm
index: 1250 B
unpacked: 74026 B
zip: 28257 B
```

The exact hash and byte counts are recorded in
`artifacts/moon-runner-toy-package.json`.

## Browser smoke

A local headless Chromium smoke (Playwright 1.65.2, external helper not
committed) loaded the page at `1280x720` and `390x844`:

- `window.__moonRunnerState === "running"`;
- loading overlay hidden, failure overlay hidden;
- Canvas2D pixels present; CSS aspect ratio about `1.78`;
- no page errors, console errors, or warnings;
- pointer start plus air-dash, pause/resume, and restart paths exercised;
- screenshots and OCR confirmed the title/HUD and a live run.

This verifies the local browser build only. It does **not** verify a Bilibili
Toy upload. Upload and preview in the B站 activity console remain owner steps;
see `../../docs/bilibili-s2-submission.md`.

## Tests

```sh
moon check examples/moon_runner/toy_wasm --target wasm-gc
moon test moui_game --target native
moon test moui_game --target wasm-gc
moon test moui_game/sketch --target native
```

`toy_wasm` is a `foreign_library` composition package, so its testable logic is
in the engine and sketch packages; there is no separate wasm test harness.

## Submission

Use `package-toy.mjs` output for the zip, then follow
`docs/bilibili-s2-submission.md` for the title, hashtags, 1-minute storyboard,
upload steps, and exclusivity checklist. Do not claim the Toy was accepted
until the owner has uploaded it and tested the preview.
