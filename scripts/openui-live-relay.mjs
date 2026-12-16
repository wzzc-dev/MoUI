#!/usr/bin/env node

/**
 * Loopback SSE relay for the OpenUI Buildathon recording.
 *
 * The browser demo speaks the existing `examples/openui_demo` live transport
 * protocol. The Web bridge POSTs the OpenUiSession request JSON as the body so
 * multi-turn history does not exceed URL header limits; the relay also keeps
 * GET /stream?payload=<JSON> compatibility. It turns either form into a real
 * streaming POST to an OpenAI-compatible endpoint and forwards only the
 * model's content deltas back as SSE. It never substitutes a canned response.
 * If the upstream fails before the first token, the relay retries the real
 * request; after any token has reached the browser, an upstream failure closes
 * the stream so the app's OpenUI validation can decide whether to request a
 * real correction turn.
 *
 * Evidence is written under the gitignored artifacts tree. It records request
 * metadata, timings, HTTP status, content hash, and the model output, but no
 * credentials or authorization headers.
 */

import { createHash, randomUUID } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { dirname, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(SCRIPT_DIR, "..");
const DEFAULT_ENDPOINT = "http://127.0.0.1:3425/v1/chat/completions";
const DEFAULT_MODEL = "group/deepseek-v4.1-flash-1017-local";
const DEFAULT_EVIDENCE = resolve(
  ROOT,
  "artifacts",
  "openui-buildathon",
  "live-request-evidence.json",
);
const MAX_UPSTREAM_ATTEMPTS = 3;
const RETRY_DELAY_MS = 350;
const MAX_REQUEST_BODY_BYTES = 2 * 1024 * 1024;
const DEFAULT_STREAM_DELAY_MS = 10;

const sleep = milliseconds =>
  new Promise(resolveSleep => setTimeout(resolveSleep, milliseconds));

const sha256 = value =>
  createHash("sha256").update(value, "utf8").digest("hex");

const now = () => new Date().toISOString();

const isRetryableStatus = status =>
  status === 408 || status === 425 || status === 429 || status >= 500;

const corsHeaders = {
  "access-control-allow-origin": "*",
  "access-control-allow-methods": "GET, POST, OPTIONS",
  "access-control-allow-headers": "Content-Type, Accept",
  "access-control-expose-headers": "Retry-After, X-OpenUI-Request-Id",
  "cache-control": "no-store",
};

const parseModel = value =>
  typeof value === "string" && value.trim() !== "" ? value.trim() : DEFAULT_MODEL;

const stringContent = value =>
  typeof value === "string" ? value : null;

const decodeUpstreamData = data => {
  const trimmed = data.trim();
  if (trimmed === "") {
    return { kind: "ignore" };
  }
  if (trimmed === "[DONE]") {
    return { kind: "done" };
  }
  let parsed;
  try {
    parsed = JSON.parse(trimmed);
  } catch {
    return { kind: "ignore" };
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
    const choice = parsed.choices[0];
    const delta = choice?.delta;
    const content =
      stringContent(delta?.content) ??
      stringContent(delta?.text) ??
      stringContent(choice?.message?.content) ??
      stringContent(choice?.text);
    if (content !== null) {
      return { kind: "content", content, model: parsed.model };
    }
  }
  const content =
    stringContent(parsed.delta?.content) ??
    stringContent(parsed.delta?.text) ??
    stringContent(parsed.content) ??
    stringContent(parsed.text);
  if (content !== null) {
    return { kind: "content", content, model: parsed.model };
  }
  return { kind: "ignore", model: parsed.model };
};

// Upstream models sometimes prepend newlines or a single space before the
// opening envelope marker. That whitespace is framing, not OpenUI source, and
// the app's message parser requires the marker at column zero. Buffer only the
// leading whitespace, then pass every following token through untouched.
class LeadingWhitespaceFilter {
  constructor() {
    this.pending = "";
    this.started = false;
  }

  reset() {
    this.pending = "";
    this.started = false;
  }

  push(text) {
    if (this.started) {
      return text === "" ? [] : [text];
    }
    this.pending += text;
    const trimmed = this.pending.trimStart();
    if (trimmed === "") {
      return [];
    }
    this.started = true;
    const output = this.pending.slice(this.pending.length - trimmed.length);
    this.pending = "";
    return output === "" ? [] : [output];
  }

  flush() {
    if (this.started || this.pending === "") {
      return [];
    }
    this.started = true;
    const output = this.pending;
    this.pending = "";
    return [output];
  }
}

const sseFrame = payload => `data: ${JSON.stringify(payload)}\n\n`;

const contentFrame = content =>
  sseFrame({ choices: [{ delta: { content } }] });

const writeJson = (response, status, value) => {
  const body = JSON.stringify(value, null, 2) + "\n";
  response.writeHead(status, {
    ...corsHeaders,
    "content-type": "application/json; charset=utf-8",
    "content-length": Buffer.byteLength(body),
  });
  response.end(body);
};

const writeEvidence = (path, record) => {
  if (!path) {
    return;
  }
  mkdirSync(dirname(path), { recursive: true });
  let records = [];
  if (existsSync(path)) {
    try {
      const parsed = JSON.parse(readFileSync(path, "utf8"));
      if (Array.isArray(parsed)) {
        records = parsed;
      }
    } catch {
      records = [];
    }
  }
  records.push(record);
  writeFileSync(path, JSON.stringify(records, null, 2) + "\n");
};

const readRequestBody = async request => {
  const chunks = [];
  let total = 0;
  for await (const chunk of request) {
    total += chunk.length;
    if (total > MAX_REQUEST_BODY_BYTES) {
      const error = new Error("request body is too large");
      error.statusCode = 413;
      throw error;
    }
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString("utf8");
};

const drainFrames = (buffer, onFrame) => {
  let rest = buffer;
  while (true) {
    const index = rest.indexOf("\n\n");
    if (index < 0) {
      return rest;
    }
    const frame = rest.slice(0, index);
    rest = rest.slice(index + 2);
    if (frame !== "") {
      onFrame(frame);
    }
  }
};

const parseFrame = frame => {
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
    return null;
  }
  return { eventName, data: dataLines.join("\n") };
};

export async function startOpenUiLiveRelay(options = {}) {
  const endpoint = options.endpoint ?? process.env.OPENUI_DEMO_MODEL_ENDPOINT ??
    DEFAULT_ENDPOINT;
  const defaultModel = options.model ?? process.env.OPENUI_DEMO_MODEL ??
    DEFAULT_MODEL;
  const evidencePath = options.evidencePath === null
    ? null
    : resolve(options.evidencePath ?? DEFAULT_EVIDENCE);
  const maxAttempts = Math.max(1, options.maxAttempts ?? MAX_UPSTREAM_ATTEMPTS);
  const retryDelayMs = Math.max(0, options.retryDelayMs ?? RETRY_DELAY_MS);
  const requestedStreamDelay = Number(
    options.streamDelayMs ??
      process.env.OPENUI_DEMO_STREAM_DELAY_MS ??
      DEFAULT_STREAM_DELAY_MS,
  );
  const streamDelayMs = Number.isFinite(requestedStreamDelay)
    ? Math.min(50, Math.max(0, requestedStreamDelay))
    : DEFAULT_STREAM_DELAY_MS;
  const records = [];
  let server = null;
  let port = 0;

  const handleStream = async (request, response, payloadText) => {
    const requestId = randomUUID();
    const startedAt = now();
    const started = Date.now();
    let payload;
    try {
      payload = JSON.parse(payloadText);
    } catch {
      writeJson(response, 400, {
        error: "payload must be OpenUiSession request JSON",
      });
      return;
    }
    if (!payload || typeof payload !== "object" ||
      !Array.isArray(payload.messages)) {
      writeJson(response, 400, {
        error: "payload.messages must be an array",
      });
      return;
    }
    const model = parseModel(payload.model ?? defaultModel);
    const messages = payload.messages;
    const systemMessage = messages.find(message => message?.role === "system");
    const userMessages = messages.filter(message => message?.role === "user");
    const lastUser = userMessages[userMessages.length - 1]?.content ?? "";
    const record = {
      schemaVersion: 1,
      requestId,
      model,
      endpoint,
      streamDelayMs,
      startedAt,
      finishedAt: null,
      latencyMs: null,
      payloadSha256: sha256(payloadText),
      messageCount: messages.length,
      systemPromptChars:
        typeof systemMessage?.content === "string"
          ? systemMessage.content.length
          : 0,
      userMessageChars: typeof lastUser === "string" ? lastUser.length : 0,
      userMessage: typeof lastUser === "string" ? lastUser : "",
      attempts: [],
      upstreamModel: null,
      streamedChunks: 0,
      contentChars: 0,
      contentSha256: null,
      responseText: "",
      terminal: "pending",
      clientClosed: false,
      error: null,
    };

    response.setHeader("X-OpenUI-Request-Id", requestId);
    const controller = new AbortController();
    let clientClosed = false;
    response.on("close", () => {
      if (!response.writableEnded) {
        clientClosed = true;
        record.clientClosed = true;
        controller.abort();
      }
    });

    const body = JSON.stringify({
      ...payload,
      model,
      stream: true,
    });
    const contentParts = [];
    const filter = new LeadingWhitespaceFilter();
    let headersStarted = false;
    let streamedChunks = 0;
    let contentChars = 0;
    let terminal = "pending";
    let contentQueue = Promise.resolve();

    const ensureHeaders = () => {
      if (headersStarted || response.destroyed) {
        return;
      }
      headersStarted = true;
      response.writeHead(200, {
        ...corsHeaders,
        "content-type": "text/event-stream",
        "x-openui-live-relay": "real-model",
        "x-openui-request-id": requestId,
      });
      response.flushHeaders?.();
    };

    const emitContent = async piece => {
      for (const filtered of filter.push(piece)) {
        if (filtered === "") {
          continue;
        }
        contentParts.push(filtered);
        contentChars += filtered.length;
        streamedChunks += 1;
        record.streamedChunks = streamedChunks;
        record.contentChars = contentChars;
        ensureHeaders();
        if (!clientClosed && !response.destroyed) {
          response.write(contentFrame(filtered));
          if (streamDelayMs > 0) {
            await sleep(streamDelayMs);
          }
        }
      }
    };
    const enqueueContent = piece => {
      contentQueue = contentQueue.then(() => emitContent(piece));
      return contentQueue;
    };

    const attemptUpstream = async attempt => {
      filter.reset();
      const attemptStarted = now();
      const attemptStartedMs = Date.now();
      const attemptRecord = {
        attempt,
        startedAt: attemptStarted,
        finishedAt: null,
        latencyMs: null,
        status: null,
        chunks: 0,
        chars: 0,
        error: null,
      };
      record.attempts.push(attemptRecord);
      let upstream;
      try {
        upstream = await fetch(endpoint, {
          method: "POST",
          headers: {
            "content-type": "application/json",
            accept: "text/event-stream",
          },
          body,
          signal: controller.signal,
        });
      } catch (error) {
        attemptRecord.error = `connect failed: ${error?.message ?? error}`;
        attemptRecord.finishedAt = now();
        attemptRecord.latencyMs = Date.now() - attemptStartedMs;
        if (clientClosed) {
          return { kind: "client_closed" };
        }
        throw Object.assign(
          new Error(attemptRecord.error),
          { retryable: true },
        );
      }
      attemptRecord.status = upstream.status;
      if (!upstream.ok) {
        const text = await upstream.text().catch(() => "");
        attemptRecord.error =
          `upstream HTTP ${upstream.status}${text ? `: ${text.slice(0, 240)}` : ""}`;
        attemptRecord.finishedAt = now();
        attemptRecord.latencyMs = Date.now() - attemptStartedMs;
        throw Object.assign(
          new Error(attemptRecord.error),
          { retryable: isRetryableStatus(upstream.status) },
        );
      }
      if (!upstream.body || typeof upstream.body.getReader !== "function") {
        attemptRecord.error = "upstream response has no readable body";
        attemptRecord.finishedAt = now();
        attemptRecord.latencyMs = Date.now() - attemptStartedMs;
        throw Object.assign(
          new Error(attemptRecord.error),
          { retryable: true },
        );
      }
      const reader = upstream.body.getReader();
      const decoder = new TextDecoder("utf-8");
      let buffer = "";
      let sawDone = false;
      let attemptError = null;
      const onFrame = frame => {
        const parsed = parseFrame(frame);
        if (!parsed) {
          return;
        }
        if (parsed.eventName === "error") {
          attemptError = parsed.data || "upstream SSE error event";
          return;
        }
        const decoded = decodeUpstreamData(parsed.data);
        if (decoded.kind === "done") {
          sawDone = true;
          return;
        }
        if (decoded.kind === "error") {
          attemptError = decoded.message;
          return;
        }
        if (decoded.kind === "content" && decoded.content !== "") {
          attemptRecord.chunks += 1;
          attemptRecord.chars += decoded.content.length;
          record.upstreamModel = decoded.model ?? record.upstreamModel;
          void enqueueContent(decoded.content);
        }
      };
      try {
        while (true) {
          const chunk = await reader.read();
          if (chunk.value) {
            buffer += decoder.decode(chunk.value, { stream: true });
            buffer = buffer.replace(/\r\n|\r/g, "\n");
            buffer = drainFrames(buffer, onFrame);
            if (attemptError) {
              break;
            }
          }
          if (chunk.done) {
            buffer += decoder.decode();
            buffer = buffer.replace(/\r\n|\r/g, "\n");
            if (buffer.trim() !== "") {
              const parsed = parseFrame(buffer);
              if (parsed) {
                if (parsed.eventName === "error") {
                  attemptError = parsed.data || "upstream SSE error event";
                } else {
                  const decoded = decodeUpstreamData(parsed.data);
                  if (decoded.kind === "done") {
                    sawDone = true;
                  } else if (decoded.kind === "error") {
                    attemptError = decoded.message;
                  } else if (decoded.kind === "content" &&
                    decoded.content !== "") {
                    attemptRecord.chunks += 1;
                    attemptRecord.chars += decoded.content.length;
                    record.upstreamModel =
                      decoded.model ?? record.upstreamModel;
                    await enqueueContent(decoded.content);
                  }
                }
              }
            }
            break;
          }
        }
        await contentQueue;
      } catch (error) {
        if (clientClosed) {
          return { kind: "client_closed" };
        }
        attemptError = `stream read failed: ${error?.message ?? error}`;
      } finally {
        try {
          await reader.cancel();
        } catch {
          // The reader may already be gone after an upstream error.
        }
      }
      attemptRecord.finishedAt = now();
      attemptRecord.latencyMs = Date.now() - attemptStartedMs;
      if (attemptError) {
        attemptRecord.error = attemptError;
        if (contentChars === 0) {
          throw Object.assign(
            new Error(attemptError),
            { retryable: true },
          );
        }
        return { kind: "truncated", error: attemptError };
      }
      if (sawDone && contentChars > 0) {
        return { kind: "complete" };
      }
      if (contentChars > 0) {
        return { kind: "truncated", error: "upstream ended without [DONE]" };
      }
      throw Object.assign(
        new Error("upstream ended without model content"),
        { retryable: true },
      );
    };

    try {
      let lastError = null;
      for (let attempt = 1; attempt <= maxAttempts; attempt += 1) {
        if (clientClosed) {
          terminal = "client_closed";
          break;
        }
        try {
          const result = await attemptUpstream(attempt);
          if (result.kind === "client_closed") {
            terminal = "client_closed";
          } else if (result.kind === "complete") {
            terminal = "complete";
            ensureHeaders();
            if (!clientClosed && !response.destroyed) {
              response.write("data: [DONE]\n\n");
            }
          } else {
            terminal = "truncated";
            ensureHeaders();
          }
          break;
        } catch (error) {
          lastError = error;
          record.error = error?.message ?? String(error);
          const retryable = error?.retryable !== false;
          if (attempt >= maxAttempts || !retryable) {
            break;
          }
          await sleep(retryDelayMs * attempt);
        }
      }
      if (terminal === "pending") {
        terminal = "failed";
        if (!headersStarted && !response.headersSent) {
          writeJson(response, 502, {
            error: lastError?.message ?? "upstream model request failed",
            requestId,
          });
          record.terminal = terminal;
          return;
        }
      }
      if (!clientClosed && !response.destroyed) {
        await contentQueue;
        for (const tail of filter.flush()) {
          contentParts.push(tail);
          contentChars += tail.length;
          streamedChunks += 1;
          record.streamedChunks = streamedChunks;
          record.contentChars = contentChars;
          ensureHeaders();
          response.write(contentFrame(tail));
        }
        response.end();
      }
    } finally {
      record.terminal = terminal;
      record.finishedAt = now();
      record.latencyMs = Date.now() - started;
      record.contentChars = contentChars;
      record.streamedChunks = streamedChunks;
      const responseText = contentParts.join("");
      record.responseText = responseText;
      record.contentSha256 = sha256(responseText);
      records.push(record);
      try {
        writeEvidence(evidencePath, record);
      } catch (error) {
        console.error(
          `openui relay: could not write evidence: ${error?.message ?? error}`,
        );
      }
    }
  };

  server = createServer((request, response) => {
    const requestUrl = new URL(request.url ?? "/", "http://127.0.0.1");
    if (request.method === "OPTIONS") {
      response.writeHead(204, corsHeaders);
      response.end();
      return;
    }
    if (request.method === "GET" && requestUrl.pathname === "/health") {
      writeJson(response, 200, {
        ok: true,
        model: defaultModel,
        endpoint,
        evidencePath,
        streamDelayMs,
      });
      return;
    }
    if (
      (request.method === "GET" || request.method === "POST") &&
      requestUrl.pathname === "/stream"
    ) {
      const serve = payloadText => {
        void handleStream(request, response, payloadText).catch(error => {
          if (!response.headersSent) {
            writeJson(response, 500, {
              error: error?.message ?? String(error),
            });
          } else if (!response.destroyed) {
            response.end();
          }
        });
      };
      if (request.method === "POST") {
        void readRequestBody(request).then(serve).catch(error => {
          if (!response.headersSent) {
            writeJson(response, error.statusCode ?? 400, {
              error: error?.message ?? String(error),
            });
          } else if (!response.destroyed) {
            response.end();
          }
        });
      } else {
        serve(requestUrl.searchParams.get("payload") ?? "");
      }
      return;
    }
    writeJson(response, 404, {
      error: "use POST /stream, GET /stream?payload=..., or GET /health",
    });
  });

  await new Promise((resolveListen, rejectListen) => {
    server.once("error", rejectListen);
    server.listen(0, "127.0.0.1", resolveListen);
  });
  port = server.address().port;

  return {
    port,
    url: `http://127.0.0.1:${port}/stream`,
    healthUrl: `http://127.0.0.1:${port}/health`,
    evidencePath,
    streamDelayMs,
    evidence: () => [...records],
    async close() {
      await new Promise(resolveClose => server.close(resolveClose));
    },
  };
}

const parseArgs = argv => {
  const options = {
    endpoint: DEFAULT_ENDPOINT,
    model: DEFAULT_MODEL,
    evidencePath: DEFAULT_EVIDENCE,
    port: 8787,
    streamDelayMs: DEFAULT_STREAM_DELAY_MS,
  };
  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    if (arg === "--endpoint") {
      options.endpoint = argv[index + 1] ?? options.endpoint;
      index += 1;
    } else if (arg === "--model") {
      options.model = argv[index + 1] ?? options.model;
      index += 1;
    } else if (arg === "--evidence") {
      options.evidencePath = resolve(argv[index + 1] ?? options.evidencePath);
      index += 1;
    } else if (arg === "--port") {
      options.port = Number(argv[index + 1] ?? "");
      index += 1;
    } else if (arg === "--stream-delay-ms") {
      options.streamDelayMs = Number(argv[index + 1] ?? "");
      index += 1;
    } else if (arg === "--help" || arg === "-h") {
      console.log(`Usage: node scripts/openui-live-relay.mjs [options]

Options:
  --endpoint URL       OpenAI-compatible chat completion endpoint
  --model NAME         model used when the request payload omits one
  --evidence PATH      request evidence JSON path
  --port N             fixed port (default: 8787)
  --stream-delay-ms N  presentation pace between real deltas (default: 10)

The recording script starts this relay in-process; standalone mode is for
manual debugging. No API key is read or logged.
`);
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  return options;
};

const isMain = () => {
  const entry = process.argv[1];
  if (!entry) {
    return false;
  }
  return import.meta.url === pathToFileURL(resolve(entry)).href;
};

if (isMain()) {
  const options = parseArgs(process.argv.slice(2));
  const relay = await startOpenUiLiveRelay({
    endpoint: options.endpoint,
    model: options.model,
    evidencePath: options.evidencePath,
    streamDelayMs: options.streamDelayMs,
  });
  console.log(JSON.stringify({
    streamUrl: relay.url,
    healthUrl: relay.healthUrl,
    evidencePath: relay.evidencePath,
  }, null, 2));
  process.on("SIGINT", () => {
    void relay.close().finally(() => process.exit(0));
  });
}
