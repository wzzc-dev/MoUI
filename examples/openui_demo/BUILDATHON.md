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
- Voiceover: edge-tts `7.4.2`, `en-US-AndrewNeural`, `-5%` rate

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

### Native Skia evaluation

The native macOS Skia entrypoint was built and run against the same local
OpenAI-compatible model and first prompt. Its editable prompt, `Send`,
`Stop stream`, `Retry turn`, and `Replay prompt` controls rendered correctly.
That live attempt did not reach the model: the native path places the request
JSON in the SSE URL (through `live_request`), and the relay rejected the
oversized request header with HTTP 431 before streaming. The app showed
`stream failed: SSE endpoint returned HTTP 431`, with zero chunks and zero
characters, so native had no model output to render or validate. Its live
layout is also a single rendering column rather than the Web take's
source/render split, so it cannot show the streamed OpenUI Lang source beside
the render.

The final video therefore keeps the Web wasm-gc path: it submits a POST body,
shows the editable input and streamed source, and completes the three genuine
requests and interactions. The native capture was used only for evaluation
and was not concatenated into the Web recording.

## Record the video

The recorder starts its own relay and static server, so it does not depend on
the manual relay above. It requires a built wasm bundle, Playwright, `ffmpeg`,
and `ffprobe`. The default voiceover provider also requires `edge-tts` on
`PATH` or `EDGE_TTS_BIN`; macOS `say` remains an offline fallback:

```sh
moon build examples/openui_demo/web_wasm --target wasm-gc
node scripts/record-openui-buildathon.mjs --keep-source
node scripts/openui-buildathon-voiceover.mjs --keep-audio

# Optional offline fallback if edge-tts is unavailable:
node scripts/openui-buildathon-voiceover.mjs --provider say --keep-audio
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

The voiceover pass reads the recorder's actual event trace and places narration
on the typing, sending, streaming, interaction, and end-card beats. The final
take uses edge-tts `7.4.2` with the `en-US-AndrewNeural` neural voice at a
`-5%` rate. Both Andrew and Ava were synthesized at `-5%` on the same 16-word
sample; Andrew was selected for its warm/confident profile and slightly tighter
delivery (6.648 s versus 6.840 s). The script keeps a 0.12 s minimum gap,
delays a later segment only when the previous real trace beat is still
speaking, and fails closed if any speech would run past the video. The final
speech ends at 123.039 s in the 125.167 s take.

edge-tts is a network TTS service and receives only the narration text; it is
not given model or API credentials. The macOS `say` fallback stays local. The
generated WAV and `live-voiceover-evidence.json` stay beside the MP4 under
gitignored `artifacts/`. The evidence records the provider, actual voice,
provider version, rate, trace starts, alignment delay, narration hash, and
final video hash.

## Video description

The 125.167-second recording opens with a three-second title card and is
narrated throughout. It then shows the actual editable prompts being typed and
submitted, each real request moving through `sending`, `receiving`,
`validating`, and `complete`, and the OpenUI Lang source appearing chunk by
chunk on the left. On the right, the same model responses are parsed,
evaluated, and rendered by MoUI, including the title/chart replacement and the
reset action. The recording closes on a six-second repository and run-path card
showing the model, three live turns, total streamed chunks, and validation
status.

The current local take is 125.167 seconds, 1440x810, 30 fps H.264 with AAC
stereo 48 kHz audio (4,938,604 bytes, 315,649 bit/s). The video stream is
unchanged from the three-turn source; only the audio track was replaced. The
final MP4 SHA-256 is
`2b728200bf04ff9365486da450ee1786ab076585f83071135d068b8b53e713b8`.
The narration WAV is 125.167 seconds with SHA-256
`e55a0a499bbd6cf6746e48ebc150f263b2eccbd4c1744432c855cbef9882e02e`.
Inspect the video with:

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
  scripts/openui-live-relay.test.mjs \
  scripts/openui-buildathon-voiceover.test.mjs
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
speech rate, narration segment timing and alignment delay, audio hash, and
final video hash. The voiceover tests are deterministic and do not call TTS;
they cover provider rate defaults, invalid rates, trace-anchored starts, and
the no-overlap alignment rule.
