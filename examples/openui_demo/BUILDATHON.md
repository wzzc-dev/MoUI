# OpenUI Buildathon submission notes

## Entry

- Track: Renderer
- Repository: <https://github.com/wzzc-dev/MoUI>
- Package: `moui_openui`
- Demo: `examples/openui_demo`
- Model in the recorded take: `group/deepseek-v4.1-flash-1017-local`
- Endpoint in the recorded take: `http://127.0.0.1:3425/v1/chat/completions`
  (OpenAI-compatible chat completions with `stream: true`)
- Video: `artifacts/openui-buildathon/openui-buildathon-live-demo.mp4`
  (local, gitignored artifact)
- Request evidence: `artifacts/openui-buildathon/live-request-evidence.json`
  and `artifacts/openui-buildathon/live-recording-evidence.json`
- Voiceover evidence: `artifacts/openui-buildathon/live-voiceover-evidence.json`

The local endpoint is unauthenticated for this take. The relay sends no
authorization header, and no API key, bearer token, or secret is read by the
recording flow, written to the repository, or shown in the video.

## What is live in the recording

The recorder starts a real loopback relay in-process, opens the Web wasm-gc
demo, and types the prompts into the app's editable `text_area` at record time
with trusted keyboard events. The visible `Send` action submits each turn. The
Web bridge POSTs the OpenUiSession request JSON to `/stream` as the request
body; the relay retains `GET /stream?payload=...` compatibility for older
clients and caps request bodies at 2 MiB.

The relay makes a real `stream: true` POST to the configured
OpenAI-compatible endpoint and forwards only upstream
`choices[0].delta.content` as SSE. It does not read `response_chunks()`, reuse
cached output, or substitute a canned fallback. The recorder applies a 10 ms
presentation delay between actual deltas so the text is readable; the content
itself is never changed. The left pane shows `OpenUiSession::content()`
extracted from the live chunks, and the right pane is the existing MoUI/OpenUI
`OpenUiStream` -> evaluator -> renderer path.

The system prompt constrains the model to the supported OpenUI Lang syntax and
the demo's required components. If parsing, evaluation, or the demo validation
profile rejects a response, the app requests a real correction turn (up to
two) with the rejection reason. The recorder refuses to publish a final MP4
unless every submitted turn reaches `complete` with `validation = valid`.

The recorded take has three genuine model turns:

1. Build a Q4 revenue cockpit with metrics, Overview/Forecast tabs, a ticket
   table, email signup, and a `Prioritize` action.
2. Retitle it `Q4 Revenue Command Center`, add a quarterly `BarChart`, and keep
   the existing components.
3. Add a `Reset priority` button and emit the complete replacement program.

After turn 1, the recorder clicks `Prioritize` (state `priority=high`) and
`Forecast` (state `tab=forecast`). After turn 2, it switches between `Overview`
and `Forecast` on the newly rendered chart layout. After turn 3, it clicks
`Reset priority` and verifies `priority=normal`, then reviews the rendered pane.

## Recorded take evidence

| Turn | Request ID | HTTP | Deltas | Content chars | Extracted chars | Latency | Validation |
| --- | --- | --- | ---: | ---: | ---: | ---: | --- |
| 1 | `487b62e6-331b-4c74-9ffe-6613dbc5c873` | 200 | 388 | 1305 | 1273 | 5086 ms | valid |
| 2 | `ba48e293-d79c-41d2-a8d1-6fec322a5a86` | 200 | 472 | 1558 | 1526 | 8377 ms | valid |
| 3 | `89ac95a9-a5db-43d1-9be3-f5115f93e5ef` | 200 | 472 | 1558 | 1526 | 6574 ms | valid |

The three requests streamed 1332 deltas in total, with no retries and no failed
HTTP responses. Turn 2 and turn 3 returned the same final program hash through
distinct requests; turn 3's newly streamed result was still used for the
`Reset priority` interaction. The final extracted source is 1526 characters,
validates, and ends with `$tab = "forecast"` and `$priority = "normal"` after
the reset action.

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
model above; use `--endpoint` / `--model` to select another available model.
`--stream-delay-ms` changes only the presentation pause between real deltas
(default 10 ms, maximum 50 ms):

```sh
node scripts/openui-live-relay.mjs
```

Open the editable recording layout:

```text
http://localhost:8080/examples/openui_demo/web_wasm/index.html?stream_url=http://127.0.0.1:8787/stream&model=group/deepseek-v4.1-flash-1017-local&autostart=0&validation=demo&layout=recording&width=1440&height=810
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

Useful options are `--model`, `--endpoint`, `--prompt`, `--prompt2`,
`--prompt3`, `--out`, `--evidence`, `--trim-start`, and `--trim-end`.
Playwright is resolved from `NODE_PATH`, `node_modules`, or
`PLAYWRIGHT_MODULE`. The script records headed Chromium because the macOS
headless WebGPU surface is not stable for this renderer.

The recorder types each prompt, submits it, waits for the real stream, checks
that the relay saw an HTTP 200 response for the expected model, verifies the
request hash and streamed chunk counts, and proves the rendered source is
contained in the relayed response. It also rejects authorization data in
evidence, checks the requested title/chart/reset text, and verifies the tab and
priority interactions through the live observation bridge. It refuses to
produce a final MP4 unless the model response reaches `complete` with valid
OpenUI Lang. The final video, source WebM, screenshots, and evidence stay under
gitignored `artifacts/` and must not be uploaded, published, or submitted
automatically.

The voiceover pass reads the recorder's actual event trace and places local
macOS `say` narration on the typing, sending, streaming, interaction, and
end-card beats. The take uses `Samantha` at 205 words per minute. It uses no
network TTS service and no credentials. The generated WAV and
`live-voiceover-evidence.json` stay beside the MP4 under gitignored
`artifacts/`.

## Video description

The 125.233-second recording opens with a three-second title card and is
narrated throughout. It then shows the actual editable prompts being typed and
submitted, each real request moving through `sending`, `receiving`,
`validating`, and `complete`, and the OpenUI Lang source appearing chunk by
chunk on the left. On the right, the same model responses are parsed,
evaluated, and rendered by MoUI, including the title/chart replacement and the
reset action. The recording closes on a six-second repository and run-path card
showing the model, three live turns, total streamed chunks, and validation
status.

The current local take is 125.233 seconds, 1440x810, 30 fps H.264 with AAC
stereo 48 kHz audio (4,685,692 bytes, 299,326 bit/s). Inspect it with:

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

Those tests cover POST-body forwarding without a URL payload, legacy GET
compatibility, real retry behavior, failure without invented content, and
bridge retry/abort handling. Relay evidence records the request id, payload
hash, model, endpoint, attempt status and latency, streamed chunk count,
content length, SHA-256, and the actual response text. It deliberately records
no authorization headers or credentials. `live-recording-evidence.json`
records the app phase trace, typed prompts, extracted source hash, per-turn
request summaries, console errors, and failed HTTP responses from the recorded
browser session. `live-voiceover-evidence.json` records the local TTS voice,
speech rate, narration segment timing, audio hash, and final video hash.
