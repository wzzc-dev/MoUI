# OpenUI Buildathon submission notes

## Entry

- Track: Renderer
- Repository: <https://github.com/wzzc-dev/MoUI>
- Package: `moui_openui`
- Demo: `examples/openui_demo`
- Model in the recorded take: `nx/gpt-6.2-sol`
- Endpoint in the recorded take: `http://127.0.0.1:3425/v1/chat/completions`
  (OpenAI-compatible chat completions with `stream: true`)
- Video: `artifacts/openui-buildathon/openui-buildathon-live-demo.mp4`
  (local, gitignored artifact)
- Request evidence: `artifacts/openui-buildathon/live-request-evidence.json`
  and `artifacts/openui-buildathon/live-recording-evidence.json`
- Voiceover evidence: `artifacts/openui-buildathon/live-voiceover-evidence.json`

The local endpoint is unauthenticated for this take. No API key, bearer token,
or authorization header is read by the relay, embedded in the page, written to
the repository, or shown in the video.

## What is live in the recording

The recorder starts a real loopback relay in-process, opens the Web wasm-gc
demo, and types this prompt into the app's editable `text_area` at record time:

```text
Build a Q4 revenue cockpit with three metrics, Overview/Forecast tabs, a ticket table, email signup, and a Prioritize action.
```

The `Send` action starts a real OpenAI-compatible request. The relay forwards
only the upstream model's `choices[0].delta.content` chunks as SSE; it does not
read `response_chunks()`, cached output, or a canned fallback. The left pane
shows `OpenUiSession::content()` extracted from those live chunks, and the right
pane is the existing MoUI/OpenUI `OpenUiStream` → evaluator → renderer path.
The status line advances through `sending`, `receiving`, `validating`, and
`complete` (or surfaces a real failure).

The system prompt constrains the model to the supported OpenUI Lang syntax and
requires the tabs, table, form, metrics, and `Prioritize` action. Every
streamed character remains model output. If parsing, evaluation, or the demo
validation profile rejects a response, the app sends a real correction turn
(up to two) with the rejection reason; it never substitutes a canned program.
The recorder fails unless the live session reaches `complete` with
`validation = valid`.

The recording also demonstrates two real state interactions on the rendered
response: `Prioritize` dispatches `@Set($priority, "high")`, and the `Forecast`
tab updates `$tab`. Both are verified through the live observation bridge.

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

Start the real-model relay in another terminal. It defaults to the endpoint and
model above; use `--endpoint` / `--model` to select another available model:

```sh
node scripts/openui-live-relay.mjs
```

Open the editable recording layout:

```text
http://localhost:8080/examples/openui_demo/web_wasm/index.html?stream_url=http://127.0.0.1:8787/stream&model=nx/gpt-6.2-sol&autostart=0&validation=demo&layout=recording&width=1440&height=810
```

Without `stream_url`, the page keeps the deterministic offline stream used by
tests and screenshots. The native macOS Skia entrypoint remains available:

```sh
moon build examples/openui_demo/macos_skia --target native
moon run examples/openui_demo/macos_skia --target native
```

## Record the video

The recorder starts its own relay and static server, so it does not depend on
the manual relay above. It requires a built wasm bundle, Playwright, `ffmpeg`,
and `ffprobe`. On macOS, the optional voiceover pass also uses `say`:

```sh
moon build examples/openui_demo/web_wasm --target wasm-gc
node scripts/record-openui-buildathon.mjs --keep-source
node scripts/openui-buildathon-voiceover.mjs --keep-audio
```

Useful options are `--model`, `--endpoint`, `--prompt`, `--out`, `--evidence`,
`--trim-start`, and `--trim-end`. Playwright is resolved from `NODE_PATH`,
`node_modules`, or `PLAYWRIGHT_MODULE`. The script records headed Chromium
because the macOS headless WebGPU surface is not stable for this renderer.

The recorder types the prompt, submits it, waits for the real stream, checks
the relay's response hash and HTTP 200 evidence, and verifies the rendered
`Prioritize` and `Forecast` interactions. It refuses to produce a final MP4 if
the model request did not complete with valid OpenUI Lang. The final video,
source WebM, screenshots, and evidence remain under gitignored `artifacts/` and
must not be uploaded or submitted automatically.

The voiceover pass reads the recorder's actual event trace and places local
macOS `say` narration on the typing, sending, streaming, validation,
`Prioritize`, `Forecast`, and end-card beats. The take uses `Samantha` at 205
words per minute. It uses no network TTS service and no credentials. The
generated WAV and `live-voiceover-evidence.json` stay beside the MP4 under
gitignored `artifacts/`.

## Video description

The 38.1-second recording opens with a compact three-second title card and is
narrated throughout. It then shows the actual App editable prompt being typed
and submitted, the real request moving from `sending` to `receiving`, and the
OpenUI Lang source appearing chunk by chunk on the left. On the right, the same
model response is parsed, evaluated, and rendered by MoUI. The recording clicks
`Prioritize` and switches to `Forecast` to prove the result remains
interactive, then closes on a six-second repository and run-path card with the
model, endpoint, streamed chunk count, and validation status.

The current local take is 38.1 seconds, 1440×810, 30 fps H.264 with AAC stereo
audio. Inspect it with:

```sh
ffprobe -v error \
  -show_entries format=duration,size,bit_rate:stream=codec_type,codec_name,width,height,r_frame_rate,channels,sample_rate \
  -of json artifacts/openui-buildathon/openui-buildathon-live-demo.mp4
```

## Validation and evidence

Deterministic app tests remain the offline gate. They cover the recording
layout, prompt submission, SSE chunk handling, parser/renderer output, live
validation, real correction turns, tabs, and state actions:

```sh
moon test examples/openui_demo/app --target native
```

The live relay and browser bridge have deterministic tests:

```sh
node --test examples/openui_demo/web_wasm/openui_stream.test.mjs \
  scripts/openui-live-relay.test.mjs
```

Relay evidence records the request id, model, endpoint, attempt status and
latency, streamed chunk count, content length, SHA-256, and the actual response
text. It deliberately records no authorization headers or credentials.
`live-recording-evidence.json` records the app phase trace, typed prompt,
extracted source hash, request summaries, console errors, and failed HTTP
responses from the recorded browser session.
`live-voiceover-evidence.json` records the local TTS voice, speech rate,
narration segment timing, audio hash, and final video hash.
