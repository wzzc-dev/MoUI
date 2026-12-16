// Browser SSE bridge for the OpenUI Web demo.
//
// index.html passes `createOpenUiStreamImports()` to
// `bootMouiWasmGcApp({ imports: { openui_stream } })`. MoonBit declares the
// matching externs in stream_ffi.mbt. Strings cross the wasm-gc boundary with
// the same create/read handle ABI that window/web uses, because wasm-gc string
// values are not raw JS strings.
//
// The bridge is transport-only: it issues the real request, keeps the
// AbortController, parses SSE frames, and queues small JSON event records.
// Polling and turning those records into LiveEvent values stays on the
// MoonBit side. Requests with an OpenUI payload use POST so multi-turn
// conversation history never lands in the URL header. The relay also keeps
// its GET query compatibility path.

const EVENT_STREAM_ACCEPT = "text/event-stream";
// Mirrors `OpenUiRetryPolicy::new()` defaults from moui_openui. The bridge is
// the single retry owner on Web; native transports keep their own loop.
const RETRY_MAX_ATTEMPTS = 3;
const RETRY_INITIAL_DELAY_MS = 500;
const RETRY_MAX_DELAY_MS = 8000;
const RETRY_MULTIPLIER = 2;

function querySearch(options) {
  if (typeof options.query === "string") {
    return options.query;
  }
  return globalThis.window?.location?.search ?? "";
}

function readQueryConfig(options) {
  const params = new URLSearchParams(querySearch(options));
  return {
    stream_url: (params.get("stream_url") ?? "").trim(),
    model: (params.get("model") ?? "").trim(),
  };
}

function parseHeaders(headersJson) {
  const headers = {};
  try {
    const parsed = JSON.parse(String(headersJson ?? ""));
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      for (const [name, value] of Object.entries(parsed)) {
        if (typeof value === "string" || typeof value === "number") {
          headers[name] = String(value);
        }
      }
    }
  } catch {
    // Query-provided headers are best-effort for local demos.
  }
  return headers;
}

function isRetryableStatus(status) {
  return status === 408 || status === 425 || status === 429 || status >= 500;
}

function statusFailureKind(status) {
  return isRetryableStatus(status) ? "transport" : "protocol";
}

// Jitter-free exponential backoff. `attempt` is zero-based and counts failed
// attempts. `Retry-After` can only lengthen the wait, and is capped at the
// policy's maximum delay.
function retryDelayMs(attempt, retryAfterMs) {
  if (attempt < 0 || attempt + 1 >= RETRY_MAX_ATTEMPTS) {
    return null;
  }
  let delay = RETRY_INITIAL_DELAY_MS * RETRY_MULTIPLIER ** attempt;
  delay = Math.min(delay, RETRY_MAX_DELAY_MS);
  if (retryAfterMs !== null && Number.isFinite(retryAfterMs)) {
    delay = Math.max(
      delay,
      Math.min(Math.max(retryAfterMs, 0), RETRY_MAX_DELAY_MS),
    );
  }
  return delay;
}

function responseHeader(response, name) {
  try {
    const headers = response?.headers;
    return typeof headers?.get === "function" ? headers.get(name) : null;
  } catch {
    return null;
  }
}

function parseRetryAfterMs(value) {
  if (value === null || value === undefined) {
    return null;
  }
  const text = String(value).trim();
  if (text === "") {
    return null;
  }
  if (/^\d+(\.\d+)?$/.test(text)) {
    const seconds = Number(text);
    return Number.isFinite(seconds) && seconds >= 0 ? seconds * 1000 : null;
  }
  const deadline = Date.parse(text);
  return Number.isFinite(deadline) ? Math.max(0, deadline - Date.now()) : null;
}

function stringChunk(value) {
  return typeof value === "string" ? { kind: "chunk", text: value } : null;
}

function choicePayload(choice) {
  if (!choice || typeof choice !== "object") {
    return null;
  }
  const delta = choice.delta;
  if (delta && typeof delta === "object") {
    const content = stringChunk(delta.content);
    if (content) {
      return content;
    }
    const text = stringChunk(delta.text);
    if (text) {
      return text;
    }
  }
  if (choice.message && typeof choice.message === "object") {
    const content = stringChunk(choice.message.content);
    if (content) {
      return content;
    }
  }
  return stringChunk(choice.text);
}

// Mirrors transport_native::sse_data_payload so both hosts understand the same
// relay payloads: [DONE], OpenAI-compatible deltas, plain text, and errors.
function decodeDataPayload(data) {
  const trimmed = data.trim();
  if (trimmed === "") {
    return { kind: "ignore" };
  }
  if (trimmed === "[DONE]") {
    return { kind: "done" };
  }
  if (!trimmed.startsWith("{") && !trimmed.startsWith("[")) {
    return { kind: "chunk", text: data };
  }
  let parsed;
  try {
    parsed = JSON.parse(trimmed);
  } catch {
    return { kind: "error", message: "malformed JSON in SSE data" };
  }
  if (typeof parsed === "string") {
    return { kind: "chunk", text: parsed };
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { kind: "ignore" };
  }
  if (Object.prototype.hasOwnProperty.call(parsed, "error")) {
    const message =
      typeof parsed.error === "string"
        ? parsed.error
        : JSON.stringify(parsed.error);
    return { kind: "error", message };
  }
  if (Array.isArray(parsed.choices) && parsed.choices.length > 0) {
    const payload = choicePayload(parsed.choices[0]);
    if (payload) {
      return payload;
    }
  }
  if (parsed.delta && typeof parsed.delta === "object") {
    const content = stringChunk(parsed.delta.content);
    if (content) {
      return content;
    }
    const text = stringChunk(parsed.delta.text);
    if (text) {
      return text;
    }
  }
  const content = stringChunk(parsed.content);
  if (content) {
    return content;
  }
  const text = stringChunk(parsed.text);
  if (text) {
    return text;
  }
  return { kind: "ignore" };
}

function normalizeNewlines(text) {
  return text.replace(/\r\n|\r/g, "\n");
}

// Decode one SSE frame. Returns a chunk marker, a terminal marker, or
// undefined when the frame carries no actionable payload.
function handleFrame(frame, emit) {
  let eventName = "";
  const dataLines = [];
  for (const rawLine of frame.split("\n")) {
    if (rawLine === "" || rawLine.startsWith(":")) {
      continue;
    }
    const colon = rawLine.indexOf(":");
    let field = rawLine;
    let value = "";
    if (colon >= 0) {
      field = rawLine.slice(0, colon);
      value = rawLine.slice(colon + 1);
      if (value.startsWith(" ")) {
        value = value.slice(1);
      }
    }
    if (field === "data") {
      dataLines.push(value);
    } else if (field === "event") {
      eventName = value;
    }
  }
  if (dataLines.length === 0) {
    return undefined;
  }
  const data = dataLines.join("\n");
  if (eventName === "error") {
    return {
      kind: "failure",
      failure: {
        kind: "protocol",
        message: data === "" ? "SSE error event" : data,
        retryable: false,
        retryAfterMs: null,
      },
    };
  }
  const decoded = decodeDataPayload(data);
  if (decoded.kind === "done") {
    return { kind: "complete" };
  }
  if (decoded.kind === "error") {
    return {
      kind: "failure",
      failure: {
        kind: "protocol",
        message: decoded.message,
        retryable: false,
        retryAfterMs: null,
      },
    };
  }
  if (decoded.kind === "chunk") {
    emit({ type: "chunk", text: decoded.text });
    return { kind: "chunk" };
  }
  return undefined;
}

export function createOpenUiStreamImports(options = {}) {
  const fetchImpl = options.fetch ?? globalThis.fetch;
  const sleepImpl = options.sleep;
  const baseHref = globalThis.location?.href ?? "http://localhost/";
  let generation = 0;
  let queue = [];
  let active = null;
  const debug = {
    chunks: 0,
    events: 0,
    polls: 0,
    popped: 0,
    lastError: "",
    attempts: 0,
    retries: 0,
    retryDelays: [],
    config: readQueryConfig(options),
  };
  try {
    globalThis.__openuiStreamBridgeDebug = debug;
  } catch {
    // Debug visibility is best-effort.
  }

  const emit = (gen, event) => {
    if (gen !== generation) {
      return;
    }
    debug.events += 1;
    if (event.type === "chunk") {
      debug.chunks += 1;
    } else if (event.type === "failed") {
      debug.lastError = event.message;
    } else if (event.type === "retrying") {
      debug.retries += 1;
      debug.retryDelays.push(event.delay_ms);
    }
    queue.push(event);
  };

  async function attemptStream(gen, controller, url, headersJson, payloadJson) {
    debug.attempts += 1;
    let target;
    try {
      target = new URL(url, baseHref);
      target.searchParams.delete("payload");
    } catch (error) {
      return {
        outcome: "failure",
        failure: {
          kind: "protocol",
          message: `invalid stream_url: ${error?.message ?? String(error)}`,
          retryable: false,
          retryAfterMs: null,
        },
      };
    }
    let response;
    try {
      const body = typeof payloadJson === "string" ? payloadJson : "";
      const usePost = body !== "";
      const headers = {
        Accept: EVENT_STREAM_ACCEPT,
        ...parseHeaders(headersJson),
      };
      const request = {
        method: usePost ? "POST" : "GET",
        headers,
        cache: "no-store",
        signal: controller.signal,
      };
      if (usePost) {
        headers["Content-Type"] = "application/json";
        request.body = body;
      } else {
        target.searchParams.set("payload", body);
      }
      response = await fetchImpl(target.toString(), request);
    } catch (error) {
      if (gen !== generation || error?.name === "AbortError") {
        return { outcome: "abort" };
      }
      return {
        outcome: "failure",
        failure: {
          kind: "transport",
          message: `SSE connect failed: ${error?.message ?? String(error)}`,
          retryable: true,
          retryAfterMs: null,
        },
      };
    }
    if (gen !== generation) {
      return { outcome: "abort" };
    }
    if (!response.ok) {
      const retryable = isRetryableStatus(response.status);
      return {
        outcome: "failure",
        failure: {
          kind: statusFailureKind(response.status),
          message: `SSE endpoint returned HTTP ${response.status}`,
          retryable,
          retryAfterMs: retryable
            ? parseRetryAfterMs(responseHeader(response, "retry-after"))
            : null,
        },
      };
    }
    if (!response.body || typeof response.body.getReader !== "function") {
      return {
        outcome: "failure",
        failure: {
          kind: "protocol",
          message: "SSE response body is not readable",
          retryable: false,
          retryAfterMs: null,
        },
      };
    }
    emit(gen, { type: "connected" });
    const reader = response.body.getReader();
    const cancelReader = async () => {
      try {
        await reader.cancel();
      } catch {
        // The reader may already be gone after abort or relay close.
      }
    };
    const decoder = new TextDecoder("utf-8");
    let buffer = "";
    let sawChunk = false;
    const drain = () => {
      let index = buffer.indexOf("\n\n");
      while (index >= 0) {
        const frame = buffer.slice(0, index);
        buffer = buffer.slice(index + 2);
        if (frame !== "") {
          const result = handleFrame(frame, event => emit(gen, event));
          if (result?.kind === "chunk") {
            sawChunk = true;
          }
          if (result?.kind === "complete" || result?.kind === "failure") {
            return result;
          }
        }
        index = buffer.indexOf("\n\n");
      }
      return undefined;
    };
    while (true) {
      let chunk;
      try {
        chunk = await reader.read();
      } catch (error) {
        await cancelReader();
        if (gen !== generation || error?.name === "AbortError") {
          return { outcome: "abort" };
        }
        return {
          outcome: "failure",
          failure: {
            kind: "transport",
            message: `SSE read failed: ${error?.message ?? String(error)}`,
            retryable: true,
            retryAfterMs: null,
          },
        };
      }
      if (gen !== generation) {
        await cancelReader();
        return { outcome: "abort" };
      }
      if (chunk.value) {
        buffer += decoder.decode(chunk.value, { stream: true });
        buffer = normalizeNewlines(buffer);
        const terminal = drain();
        if (terminal) {
          await cancelReader();
          return terminal.kind === "complete"
            ? { outcome: "complete" }
            : { outcome: "failure", failure: terminal.failure };
        }
      }
      if (chunk.done) {
        buffer += decoder.decode();
        buffer = normalizeNewlines(buffer);
        if (buffer.trim() !== "") {
          const terminal = handleFrame(buffer, event => emit(gen, event));
          if (terminal?.kind === "chunk") {
            sawChunk = true;
          } else if (
            terminal?.kind === "complete" ||
            terminal?.kind === "failure"
          ) {
            return terminal.kind === "complete"
              ? { outcome: "complete" }
              : { outcome: "failure", failure: terminal.failure };
          }
        }
        if (sawChunk) {
          return { outcome: "complete" };
        }
        return {
          outcome: "failure",
          failure: {
            kind: "protocol",
            message: "SSE stream ended without a model chunk",
            retryable: false,
            retryAfterMs: null,
          },
        };
      }
    }
  }

  function sleep(ms, signal) {
    if (sleepImpl) {
      return Promise.resolve(sleepImpl(ms, signal));
    }
    return new Promise(resolve => {
      if (signal?.aborted) {
        resolve();
        return;
      }
      let settled = false;
      const finish = () => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        if (signal) {
          signal.removeEventListener("abort", finish);
        }
        resolve();
      };
      const timer = setTimeout(finish, ms);
      if (signal) {
        signal.addEventListener("abort", finish, { once: true });
      }
    });
  }

  async function run(gen, url, headersJson, payloadJson) {
    emit(gen, { type: "connecting" });
    const controller = new AbortController();
    active = { gen, controller };
    try {
      let attempt = 0;
      while (true) {
        if (gen !== generation) {
          return;
        }
        const result = await attemptStream(
          gen,
          controller,
          url,
          headersJson,
          payloadJson,
        );
        if (gen !== generation) {
          return;
        }
        if (result.outcome === "complete") {
          emit(gen, { type: "complete" });
          return;
        }
        if (result.outcome === "abort") {
          return;
        }
        const failure = result.failure;
        if (!failure.retryable) {
          emit(gen, {
            type: "failed",
            kind: failure.kind,
            message: failure.message,
          });
          return;
        }
        const delay = retryDelayMs(attempt, failure.retryAfterMs);
        if (delay === null) {
          emit(gen, {
            type: "failed",
            kind: failure.kind,
            message: failure.message,
          });
          return;
        }
        emit(gen, { type: "retrying", attempt: attempt + 2, delay_ms: delay });
        await sleep(delay, controller.signal);
        if (gen !== generation) {
          return;
        }
        attempt += 1;
      }
    } finally {
      if (active && active.gen === gen) {
        active = null;
      }
    }
  }

  return {
    // --- string handle ABI (wasm-gc externref bridge) ---
    begin_create_string() {
      return { value: "" };
    },
    string_append_char(handle, ch) {
      handle.value += String.fromCharCode(ch);
    },
    finish_create_string(handle) {
      return handle.value;
    },
    begin_read_string(value) {
      return { value: String(value ?? ""), offset: 0 };
    },
    string_read_char(handle) {
      if (handle.offset >= handle.value.length) {
        return -1;
      }
      return handle.value.charCodeAt(handle.offset++);
    },
    finish_read_string() {},
    // --- live demo host surface ---
    observe(json) {
      try {
        const observation = JSON.parse(String(json ?? "{}"));
        globalThis.__mouiOpenUiLiveObservation = observation;
        const history = globalThis.__mouiOpenUiLiveObservationHistory ?? [];
        history.push(observation);
        if (history.length > 5000) {
          history.splice(0, history.length - 5000);
        }
        globalThis.__mouiOpenUiLiveObservationHistory = history;
      } catch {
        globalThis.__mouiOpenUiLiveObservation = {
          parseError: true,
          raw: String(json ?? ""),
        };
      }
    },
    query() {
      return querySearch(options);
    },
    start(url, headersJson, payloadJson) {
      generation += 1;
      const gen = generation;
      queue = [];
      debug.config = readQueryConfig(options);
      if (active) {
        try {
          active.controller.abort();
        } catch {
          // Abort is idempotent.
        }
        active = null;
      }
      const explicitUrl = String(url ?? "").trim();
      const target = explicitUrl === "" ? debug.config.stream_url : explicitUrl;
      if (target === "") {
        emit(gen, {
          type: "failed",
          kind: "protocol",
          message: "missing stream_url",
        });
        return;
      }
      void run(gen, target, String(headersJson ?? ""), String(payloadJson ?? ""));
    },
    poll() {
      debug.polls += 1;
      if (queue.length === 0) {
        return "";
      }
      const events = queue.splice(0);
      debug.popped += events.length;
      return JSON.stringify(events);
    },
    cancel() {
      generation += 1;
      queue = [];
      if (active) {
        try {
          active.controller.abort();
        } catch {
          // Abort is idempotent.
        }
        active = null;
      }
    },
  };
}
