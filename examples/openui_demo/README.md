# OpenUI Lang streaming demo

This example has two paths. The deterministic offline path streams a canned
OpenUI Lang response and remains the default for tests and screenshots. The live
path used by the Buildathon recording opens an editable prompt, submits a real
OpenAI-compatible chat request through the loopback SSE relay, displays the
actual streamed OpenUI Lang, and renders it incrementally through MoUI. Both
paths exercise Stack, Card, Text, Metric, Table, Tabs, Buttons, Form, Input,
Select, and BarChart. Button actions and control changes write into the shared
`OpenUiStateStore`, so the renderer adapter stays interactive rather than a
static parser display. Once the stream finishes, the app mounts an
`OpenUiInteractionRuntime` with deterministic ticket tools: queries return
visible rows and the Create button runs a real mutation through the same event
path.

The real-model recording flow, endpoint, model, and evidence are documented in
[`BUILDATHON.md`](BUILDATHON.md).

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

Add `&stream_url=http://127.0.0.1:8787/stream` to stream from the local mock
relay instead of the canned response; see "Run live in the browser" below.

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

## Live model mode

Live mode is opt-in through environment variables; when they are unset the
macOS entrypoint uses the canned offline stream above, and the Web wasm-gc
build stays offline unless its page URL supplies `stream_url`.
`OPENUI_DEMO_STREAM_URL` enables the native SSE
transport. `OPENUI_DEMO_MODEL` is optional and is included in the request
payload. `OPENUI_DEMO_HEADERS` is an optional `Name: Value; Name2: Value2`
list for relays that need authorization or routing headers.

```sh
OPENUI_DEMO_STREAM_URL="http://127.0.0.1:8787/stream" \
OPENUI_DEMO_MODEL="openui-demo" \
OPENUI_DEMO_HEADERS="Authorization: Bearer $OPENUI_DEMO_TOKEN" \
moon run examples/openui_demo/macos_skia --target native
```

The Web bridge POSTs the JSON produced by `OpenUiSession::request_json` to the
stream URL, so multi-turn history stays out of the URL. The relay must accept
that POST body as `application/json` and respond with `text/event-stream`; it
may also keep a legacy `GET` path whose `payload` query parameter is the
URL-encoded request JSON. Each `data:` field may be OpenAI-compatible delta
JSON (`choices[0].delta.content`), plain model text, or an error payload;
`[DONE]` ends the turn. Multi-line `data:`, `event:`, `retry:`, comments,
heartbeats, and chunk boundaries split mid-line are handled. The demo builds
the request from `moui_openui` session history, feeds chunks into
`OpenUiStream`, renders incrementally, and exposes **Abort stream** and
**Retry turn** controls plus connection, retry, and failure status. Transport
and protocol failures retry with deterministic exponential backoff before a
final error is shown.

Keep secrets in the environment only; never commit URLs with embedded tokens
or header values. The relay is a demo convenience, not part of `moui_openui`.

### Run live with a real model

The Buildathon recording uses an OpenAI-compatible endpoint at
`http://127.0.0.1:3425/v1/chat/completions` with model
`group/deepseek-v4.1-flash-1017-local` and `stream: true`. The local endpoint is
unauthenticated for this take. No API key or authorization header is read,
logged, written into the page, or committed.

Build and serve the Web demo:

```sh
moon build examples/openui_demo/web_wasm --target wasm-gc
python3 -m http.server 8080
```

Start the relay in another terminal:

```sh
node scripts/openui-live-relay.mjs
```

It listens on `127.0.0.1:8787` by default and forwards only the upstream
model's SSE content deltas. It adds a 10 ms presentation pause between real
deltas by default; `--stream-delay-ms` changes only that pacing and never
changes the content. Use `--endpoint` and `--model` to target another
OpenAI-compatible service or another entry from `/v1/models`. Open the live
two-pane layout with:

```text
http://localhost:8080/examples/openui_demo/web_wasm/index.html?stream_url=http://127.0.0.1:8787/stream&model=group/deepseek-v4.1-flash-1017-local&autostart=0&validation=demo&layout=recording&width=1440&height=810
```

`autostart=0` starts in editing mode so the prompt can be typed. The `Send`
control starts the model turn, the status moves through `sending`, `receiving`,
`validating`, and `complete`, and the source pane shows the model response as it
arrives. The `validation=demo` profile requires the recording's metrics, tabs,
table, form, and `Prioritize` state action; rejected output triggers a real
correction turn instead of a canned fallback. The recorder drives three real
turns: initial cockpit, command-center retitle with a `BarChart`, then a
`Reset priority` add-on, exercising tabs and both priority actions on the live
render. To build the video and its evidence, run
`node scripts/record-openui-buildathon.mjs`, then add narration with
`node scripts/openui-buildathon-voiceover.mjs` (edge-tts by default, macOS
`say` fallback); see [`BUILDATHON.md`](BUILDATHON.md) for the full recording
steps, voice metadata, and the native Skia evaluation.

### Run live with the mock relay

The demo module includes a deterministic native relay, so live mode can be
exercised without an API key or external network. It serves a real OpenUI Lang
program over SSE on `127.0.0.1`, split into paced `data:` chunks, ending with a
`]]>openui:end` envelope and `[DONE]`. Its first turn contains a ticket query
and mutation plus an `@ToAssistant("Show the forecast")` action, and a
follow-up request receives a second program, so the full multi-turn path can be
demonstrated.

Start the relay in one terminal:

```sh
moon run examples/openui_demo/mock_relay --target native
```

Then run the native demo in a second terminal:

```sh
OPENUI_DEMO_STREAM_URL=http://127.0.0.1:8787/stream \
  moon run examples/openui_demo/macos_skia --target native
```

The relay listens on port 8787 by default. `--port` or
`OPENUI_DEMO_RELAY_PORT` changes the port; `--chunk-ms` and `--chunk-chars`
control pacing and chunk size. `--fail-after 1` returns HTTP 503 for the first
`/stream` request, which exercises the transport's retry/backoff path before
the next attempt succeeds. The demo's **Abort stream** control closes the
connection mid-stream, and **Retry turn** starts the last turn again. The same
relay also drives the Web live demo below.

### Run live in the browser

The Web entry reads `stream_url`, `model`, and `headers` from
`window.location.search`. `stream_url` opts into live mode; without it the
page keeps the canned offline stream. `headers` uses the same
`Name: Value; Name2: Value2` format as `OPENUI_DEMO_HEADERS`. Keep secrets out
of shared URLs; this query-string path is for local demos only.

From the repository root, start the relay in one terminal:

```sh
moon run examples/openui_demo/mock_relay --target native
```

Serve the repository in a second terminal:

```sh
python3 -m http.server 8080
```

Open the live page:

```text
http://localhost:8080/examples/openui_demo/web_wasm/index.html?debug=1&stream_url=http://127.0.0.1:8787/stream
```

The page fetches the relay cross-origin on `127.0.0.1:8787`, reads the SSE body
incrementally, and feeds chunks into the same `OpenUiStream` and
`OpenUiSession` path as native.

The Web bridge retries retryable failures automatically: network/read errors
and HTTP 408, 425, 429, and 5xx. It mirrors the native retry budget and
deterministic, jitter-free backoff: at most three attempts with 500 ms and then
1000 ms delays, capped at 8 s. A `Retry-After` header can raise the wait up to
the same cap. The status line shows `retrying #2 in 500 ms`; after the final
attempt it shows `failed`. HTTP 400/401/403 and protocol errors fail
immediately. **Abort stream** cancels the active fetch and any pending backoff
timer, and late chunks from the aborted attempt are dropped. Retry stays in the
bridge on Web so the native worker keeps its own retry loop.

To exercise the retry path, start the relay with `--fail-after 1`; the first
`/stream` request returns HTTP 503, the page logs one retry, and the second
attempt completes the turn. The bridge retry loop is also covered offline:

```sh
node --test examples/openui_demo/web_wasm/openui_stream.test.mjs
```

**Retry turn** and **Replay prompt** start a new request through the same
transport callbacks. Add `&model=openui-demo` to include a model name in the
request payload. The relay answers CORS preflight and streams with
`Cache-Control: no-cache`; it exposes `Retry-After` so browser code can honor
it.

The same query parameter works when hosting `index.html` elsewhere, including
GitHub Pages, but Pages cannot run the MoonBit relay. Use an external,
CORS-enabled relay and supply credentials through runtime headers rather than
committed URLs.

For a headless Linux-compatible check, run the relay as above and then:

```sh
moon run examples/openui_demo/live_smoke --target native -- \
  --url http://127.0.0.1:8787/stream
```

The smoke prints connection, chunk, and retry counts plus the extracted
program summary, and exits non-zero if the stream fails or the turn does not
complete. The real-socket transport tests start an ephemeral relay in-process:

```sh
moon test examples/openui_demo/transport_native --target native
```

## What to show

1. The progress line and status advance as `OpenUiStream::feed` receives one
   chunk at a time.
2. Watch the **Ticket desk** fill from the streamed `tickets` query; the metric
   and table show two open tickets.
3. Click **Create** to run the `newTicket` mutation, refresh `tickets`, and send
   `Created` to the assistant. The ticket count advances to three and the
   runtime card records `createTicket`.
4. Select **Closed** to rerun `listTickets` with `status: "closed"` and show the
   one closed ticket.
5. Click **Prioritize** to dispatch `@Set($priority, "high")`; the footer
   updates from `Priority: all` to `Priority: high`.
6. Switch between **Overview** and **Forecast** tabs; the bound `$tab` state
   changes and the selected tab's table renders.
7. Use the note input to write a form field plus binding, and try **Copy
   status** or **Open docs** to record custom and open-url runtime events.
8. In **Validation demo**, submit the empty email to see the status card
   change to `Validation email: required` and
   `Submit signup: blocked: required`. Entering `nope` changes the rule to
   `email`; a valid address such as `a@b.co` lets the same button emit
   `continue_conversation`. The live path follows the same gate, so a blocked
   submit does not start a new model turn.

The status card above the rendered response shows the last host event, the
latest tool call, the ticket query result, the mutation result, and the most
recent runtime event. Every host event is forwarded to both
`OpenUiRenderer::apply_event` and `OpenUiInteractionRuntime::dispatch`.

`Finish now` drains the remaining chunks immediately. `Replay stream` resets
the renderer and state store.

## Deterministic mode and tests

`app::program_static()` feeds every chunk and finishes the stream before the
first frame, making screenshots and tests independent of timers. Run the app
tests from the repository root:

```sh
moon test examples/openui_demo/app --target native
```

The query and mutation execute through a demo-local `OpenUiToolRegistry`;
`listTickets` returns deterministic rows and `createTicket` increments an
in-memory counter. The offline demo path does not perform network I/O. Live
mode performs only the configured model relay GET described above.
