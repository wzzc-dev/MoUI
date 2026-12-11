# Plan: MoonBit Game Kit and Bilibili S2 Toy

- **Status**: active
- **Last reviewed**: 2026-12-11
- **Goal**: Ship a small, renderer-neutral 2D game kit and a playable wasm-gc
  Moon Runner Toy that can be recorded as a one-minute Bilibili S2 submission.
- **Non-goals**: a general ECS, editor, audio pipeline, backend, LLM feature,
  WebGPU dependency, or changes to the Sun isolation work.

## Delivery

1. Add the independent `wzzc-dev/moui_game` addon with fixed-step simulation,
   input mapping, collision, seeded levels, score/combo, particles, and camera.
2. Add `moui_game/sketch` for the reusable p5 paint layer and `Runner`.
3. Add `examples/moon_runner/toy_wasm` as the wasm-gc composition root with a
   minimal Canvas2D `Surface`.
4. Add the responsive `toy_source` page and a deterministic packaging script.
5. Validate native/wasm tests, package constraints, and a real browser smoke.
6. Document the API, local serve/upload steps, and Bilibili submission rules.

## Boundaries

- Simulation and seeded rules stay in `moui_game`; no backend, renderer, or
  platform import.
- p5 is the renderer-neutral presentation adapter.
- The Toy imports engine packages only at `examples/moon_runner/toy_wasm`.
- The page has no external runtime dependency, iframe, UGC, chat, backend, or
  WebGPU path.

## Acceptance

- [x] Native `moui_game` tests and wasm-gc tests pass.
- [x] `moui_game/sketch` native paint/Runner tests pass.
- [x] `examples/moon_runner/toy_wasm` checks and release wasm build pass.
- [x] Focused tests cover collision, transitions, input, score/combo, seeding,
  and headless multi-frame runs.
- [x] Toy zip has root `index.html`, relative assets, whitelisted extensions,
  no forbidden files, and is below 1 MiB/50 MiB limits.
- [x] Local Chromium smoke passes at desktop and mobile sizes without console
  errors.
- [ ] Owner uploads the zip to Bilibili Toy and verifies the live preview.
- [ ] Owner records and first-publishes the one-minute B站 video.

## Evidence

- engine: `moon test moui_game --target native`, `moon test moui_game --target wasm-gc`
- sketch: `moon test moui_game/sketch --target native`
- Toy: `node examples/moon_runner/package-toy.mjs`
- submission: `docs/bilibili-s2-submission.md`
- generated package report: `artifacts/moon-runner-toy-package.json`
