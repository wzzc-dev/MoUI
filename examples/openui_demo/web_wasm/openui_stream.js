// Browser SSE bridge for the OpenUI Web demo.
//
// index.html passes `createOpenUiStreamImports()` to
// `bootMouiWasmGcApp({ imports: { openui_stream } })`. MoonBit declares the
// matching externs in stream_ffi.mbt. Strings cross the wasm-gc boundary with
// the same create/read handle ABI that window/web uses, because wasm-gc string
// values are not raw JS strings.
//
// The bridge is transport-only: it issues the GET, keeps the AbortController,
// parses SSE frames, and queues small JSON event records. Polling and turning
// those records into LiveEvent values stays on the MoonBit side.

const EVENT_STREAM_ACCEPT = "text/event-stream";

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

function statusFailureKind(status) {
  return status === 408 || status === 425 || status === 429 || status >= 500
    ? "transport"
    : "protocol";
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

// Decode one SSE frame. Returns "chunk", "stop", or undefined.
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
    emit({
      type: "failed",
      kind: "protocol",
      message: data === "" ? "SSE error event" : data,
    });
    return "stop";
  }
  const decoded = decodeDataPayload(data);
  if (decoded.kind === "done") {
    emit({ type: "complete" });
    return "stop";
  }
  if (decoded.kind === "error") {
    emit({ type: "failed", kind: "protocol", message: decoded.message });
    return "stop";
  }
  if (decoded.kind === "chunk") {
    emit({ type: "chunk", text: decoded.text });
    return "chunk";
  }
  return undefined;
}

export function createOpenUiStreamImports(options = {}) {
  const fetchImpl = options.fetch ?? globalThis.fetch;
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
    }
    queue.push(event);
  };

  async function run(gen, url, headersJson, payloadJson) {
    emit(gen, { type: "connecting" });
    const controller = new AbortController();
    active = { gen, controller };
    try {
      const target = new URL(url, baseHref);
      target.searchParams.set("payload", payloadJson);
      const response = await fetchImpl(target.toString(), {
        method: "GET",
        headers: {
          Accept: EVENT_STREAM_ACCEPT,
          ...parseHeaders(headersJson),
        },
        cache: "no-store",
        signal: controller.signal,
      });
      if (gen !== generation) {
        return;
      }
      if (!response.ok) {
        emit(gen, {
          type: "failed",
          kind: statusFailureKind(response.status),
          message: `SSE endpoint returned HTTP ${response.status}`,
        });
        return;
      }
      if (!response.body || typeof response.body.getReader !== "function") {
        emit(gen, {
          type: "failed",
          kind: "protocol",
          message: "SSE response body is not readable",
        });
        return;
      }
      emit(gen, { type: "connected" });
      const reader = response.body.getReader();
      const decoder = new TextDecoder("utf-8");
      let buffer = "";
      let sawChunk = false;
      let stopped = false;
      const drain = () => {
        let index = buffer.indexOf("\n\n");
        while (index >= 0) {
          const frame = buffer.slice(0, index);
          buffer = buffer.slice(index + 2);
          if (frame !== "") {
            const result = handleFrame(frame, event => emit(gen, event));
            if (result === "chunk") {
              sawChunk = true;
            }
            if (result === "stop") {
              stopped = true;
              return;
            }
          }
          index = buffer.indexOf("\n\n");
        }
      };
      while (true) {
        const chunk = await reader.read();
        if (gen !== generation) {
          try {
            await reader.cancel();
          } catch {
            // The reader is already gone after abort.
          }
          return;
        }
        if (chunk.value) {
          buffer += decoder.decode(chunk.value, { stream: true });
          buffer = normalizeNewlines(buffer);
          drain();
        }
        if (stopped) {
          try {
            await reader.cancel();
          } catch {
            // The relay may already have closed the response.
          }
          return;
        }
        if (chunk.done) {
          buffer += decoder.decode();
          buffer = normalizeNewlines(buffer);
          if (buffer.trim() !== "") {
            const result = handleFrame(buffer, event => emit(gen, event));
            if (result === "chunk") {
              sawChunk = true;
            }
            if (result === "stop") {
              stopped = true;
            }
          }
          if (!stopped) {
            if (sawChunk) {
              emit(gen, { type: "complete" });
            } else {
              emit(gen, {
                type: "failed",
                kind: "protocol",
                message: "SSE stream ended without a model chunk",
              });
            }
          }
          return;
        }
      }
    } catch (error) {
      if (gen !== generation || error?.name === "AbortError") {
        return;
      }
      emit(gen, {
        type: "failed",
        kind: "transport",
        message: `SSE connect failed: ${error?.message ?? String(error)}`,
      });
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
