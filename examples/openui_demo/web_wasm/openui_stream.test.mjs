import assert from "node:assert/strict";
import test from "node:test";

import { createOpenUiStreamImports } from "./openui_stream.js";

const STREAM_URL = "http://127.0.0.1:8787/stream";

function statusResponse(status, headers = {}) {
  return {
    ok: status >= 200 && status < 300,
    status,
    headers: new Headers(headers),
    body: null,
  };
}

function sseResponse(frames) {
  const encoder = new TextEncoder();
  let index = 0;
  return {
    ok: true,
    status: 200,
    headers: new Headers({ "Content-Type": "text/event-stream" }),
    body: {
      getReader() {
        return {
          async read() {
            if (index >= frames.length) {
              return { value: undefined, done: true };
            }
            return { value: encoder.encode(frames[index++]), done: false };
          },
          async cancel() {},
        };
      },
    },
  };
}

function queueFetch(responses) {
  const calls = [];
  const fetch = async (url, init) => {
    calls.push({ url, init });
    if (responses.length === 0) {
      throw new Error("unexpected fetch");
    }
    const next = responses.shift();
    if (next instanceof Error) {
      throw next;
    }
    return next;
  };
  return { fetch, calls };
}

function takeEvents(bridge) {
  const raw = bridge.poll();
  return raw === "" ? [] : JSON.parse(raw);
}

async function waitFor(bridge, predicate, timeoutMs = 2000) {
  const events = [];
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    events.push(...takeEvents(bridge));
    if (predicate(events)) {
      return events;
    }
    await new Promise(resolve => setTimeout(resolve, 1));
  }
  throw new Error(`timed out; events=${JSON.stringify(events)}`);
}

function retryEvents(events) {
  return events.filter(event => event.type === "retrying");
}

function terminalEvent(events) {
  return events.find(
    event => event.type === "complete" || event.type === "failed",
  );
}

function immediateSleep(delays) {
  return async ms => {
    delays.push(ms);
  };
}

test("retries HTTP 503 with deterministic backoff and completes", async () => {
  const delays = [];
  const { fetch, calls } = queueFetch([
    statusResponse(503),
    statusResponse(503),
    sseResponse([
      "data: first chunk\n\n",
      "data: second chunk\n\n",
      "data: [DONE]\n\n",
    ]),
  ]);
  const bridge = createOpenUiStreamImports({
    fetch,
    sleep: immediateSleep(delays),
  });

  bridge.start(STREAM_URL, "{}", "{}");
  const events = await waitFor(
    bridge,
    queued => terminalEvent(queued) !== undefined,
  );

  assert.equal(calls.length, 3);
  assert.deepEqual(delays, [500, 1000]);
  assert.deepEqual(
    retryEvents(events).map(event => [event.attempt, event.delay_ms]),
    [
      [2, 500],
      [3, 1000],
    ],
  );
  assert.equal(events.filter(event => event.type === "chunk").length, 2);
  assert.equal(terminalEvent(events).type, "complete");
  assert.equal(globalThis.__openuiStreamBridgeDebug.attempts, 3);
  assert.deepEqual(globalThis.__openuiStreamBridgeDebug.retryDelays, [
    500, 1000,
  ]);
  assert.equal(takeEvents(bridge).length, 0);
});

test("OpenUI request payload is POSTed as JSON without a URL payload", async () => {
  const payload = JSON.stringify({
    messages: [{ role: "user", content: "Build live" }],
  });
  const { fetch, calls } = queueFetch([
    sseResponse(["data: real chunk\n\n", "data: [DONE]\n\n"]),
  ]);
  const bridge = createOpenUiStreamImports({
    fetch,
    sleep: immediateSleep([]),
  });

  bridge.start(STREAM_URL, "{}", payload);
  await waitFor(bridge, queued => terminalEvent(queued) !== undefined);

  assert.equal(calls.length, 1);
  assert.equal(calls[0].init.method, "POST");
  assert.equal(calls[0].init.body, payload);
  assert.equal(calls[0].init.headers["Content-Type"], "application/json");
  assert.equal(new URL(calls[0].url).searchParams.has("payload"), false);
});

test("Retry-After raises the wait and is capped at the policy maximum", async () => {
  const delays = [];
  const { fetch } = queueFetch([
    statusResponse(503, { "Retry-After": "1" }),
    sseResponse(["data: [DONE]\n\n"]),
  ]);
  const bridge = createOpenUiStreamImports({
    fetch,
    sleep: immediateSleep(delays),
  });

  bridge.start(STREAM_URL, "{}", "{}");
  await waitFor(bridge, queued => terminalEvent(queued) !== undefined);
  assert.deepEqual(delays, [1000]);

  const cappedDelays = [];
  const capped = queueFetch([
    statusResponse(503, { "Retry-After": "30" }),
    sseResponse(["data: [DONE]\n\n"]),
  ]);
  const cappedBridge = createOpenUiStreamImports({
    fetch: capped.fetch,
    sleep: immediateSleep(cappedDelays),
  });
  cappedBridge.start(STREAM_URL, "{}", "{}");
  await waitFor(cappedBridge, queued => terminalEvent(queued) !== undefined);
  assert.deepEqual(cappedDelays, [8000]);
});

test("non-retryable HTTP 400 fails immediately", async () => {
  const delays = [];
  const { fetch, calls } = queueFetch([
    statusResponse(400, { "Retry-After": "10" }),
  ]);
  const bridge = createOpenUiStreamImports({
    fetch,
    sleep: immediateSleep(delays),
  });

  bridge.start(STREAM_URL, "{}", "{}");
  const events = await waitFor(
    bridge,
    queued => terminalEvent(queued) !== undefined,
  );

  assert.equal(calls.length, 1);
  assert.deepEqual(delays, []);
  assert.deepEqual(retryEvents(events), []);
  const failed = terminalEvent(events);
  assert.equal(failed.type, "failed");
  assert.equal(failed.kind, "protocol");
  assert.match(failed.message, /HTTP 400/);
});

test("SSE protocol errors fail immediately without retry", async () => {
  const delays = [];
  const { fetch, calls } = queueFetch([
    sseResponse(["event: error\ndata: relay exploded\n\n"]),
  ]);
  const bridge = createOpenUiStreamImports({
    fetch,
    sleep: immediateSleep(delays),
  });

  bridge.start(STREAM_URL, "{}", "{}");
  const events = await waitFor(
    bridge,
    queued => terminalEvent(queued) !== undefined,
  );

  assert.equal(calls.length, 1);
  assert.deepEqual(delays, []);
  assert.deepEqual(retryEvents(events), []);
  const failed = terminalEvent(events);
  assert.equal(failed.type, "failed");
  assert.equal(failed.kind, "protocol");
  assert.equal(failed.message, "relay exploded");
});

test("network failures are retried", async () => {
  const delays = [];
  const { fetch, calls } = queueFetch([
    new TypeError("socket reset"),
    sseResponse(["data: recovered\n\n", "data: [DONE]\n\n"]),
  ]);
  const bridge = createOpenUiStreamImports({
    fetch,
    sleep: immediateSleep(delays),
  });

  bridge.start(STREAM_URL, "{}", "{}");
  const events = await waitFor(
    bridge,
    queued => terminalEvent(queued) !== undefined,
  );

  assert.equal(calls.length, 2);
  assert.deepEqual(delays, [500]);
  assert.deepEqual(
    retryEvents(events).map(event => [event.attempt, event.delay_ms]),
    [[2, 500]],
  );
  assert.equal(terminalEvent(events).type, "complete");
});

test("exhausts the attempt budget and emits a final failed event", async () => {
  const delays = [];
  const { fetch, calls } = queueFetch([
    statusResponse(503),
    statusResponse(503),
    statusResponse(503),
  ]);
  const bridge = createOpenUiStreamImports({
    fetch,
    sleep: immediateSleep(delays),
  });

  bridge.start(STREAM_URL, "{}", "{}");
  const events = await waitFor(
    bridge,
    queued => terminalEvent(queued) !== undefined,
  );

  assert.equal(calls.length, 3);
  assert.deepEqual(delays, [500, 1000]);
  assert.deepEqual(
    retryEvents(events).map(event => [event.attempt, event.delay_ms]),
    [
      [2, 500],
      [3, 1000],
    ],
  );
  const failed = terminalEvent(events);
  assert.equal(failed.type, "failed");
  assert.equal(failed.kind, "transport");
  assert.match(failed.message, /HTTP 503/);
});

test("abort clears a pending retry timer and never replays the next attempt", async () => {
  const sleeps = [];
  const { fetch, calls } = queueFetch([
    statusResponse(503),
    sseResponse(["data: must not arrive\n\n", "data: [DONE]\n\n"]),
  ]);
  const sleep = (ms, signal) =>
    new Promise(resolve => {
      const record = { ms, signal, aborted: false };
      sleeps.push(record);
      signal.addEventListener(
        "abort",
        () => {
          record.aborted = true;
          resolve();
        },
        { once: true },
      );
    });
  const bridge = createOpenUiStreamImports({ fetch, sleep });

  bridge.start(STREAM_URL, "{}", "{}");
  const events = await waitFor(bridge, queued =>
    queued.some(event => event.type === "retrying"),
  );
  assert.equal(retryEvents(events).length, 1);
  assert.equal(calls.length, 1);
  assert.equal(sleeps.length, 1);
  assert.equal(sleeps[0].ms, 500);

  bridge.cancel();
  await new Promise(resolve => setTimeout(resolve, 20));
  assert.equal(sleeps[0].aborted, true);
  assert.equal(calls.length, 1);
  assert.deepEqual(takeEvents(bridge), []);
});

test("abort cancels the active fetch without emitting a failure", async () => {
  let calls = 0;
  let aborted = false;
  const fetch = (_url, init) =>
    new Promise((_resolve, reject) => {
      calls += 1;
      init.signal.addEventListener(
        "abort",
        () => {
          aborted = true;
          reject(Object.assign(new Error("aborted"), { name: "AbortError" }));
        },
        { once: true },
      );
    });
  const bridge = createOpenUiStreamImports({
    fetch,
    sleep: immediateSleep([]),
  });

  bridge.start(STREAM_URL, "{}", "{}");
  while (calls === 0) {
    await new Promise(resolve => setTimeout(resolve, 1));
  }
  bridge.cancel();
  await new Promise(resolve => setTimeout(resolve, 20));

  assert.equal(aborted, true);
  assert.equal(calls, 1);
  assert.deepEqual(takeEvents(bridge), []);
  assert.equal(globalThis.__openuiStreamBridgeDebug.lastError, "");
});

test("observe stores the latest live state and bounded history", () => {
  const bridge = createOpenUiStreamImports({
    fetch: () => Promise.reject("unused"),
  });
  bridge.observe(JSON.stringify({
    phase: "receiving",
    status: "receiving chunk 3",
    content: "root = Stack([title])",
  }));
  assert.deepEqual(globalThis.__mouiOpenUiLiveObservation, {
    phase: "receiving",
    status: "receiving chunk 3",
    content: "root = Stack([title])",
  });
  for (let index = 0; index < 5005; index += 1) {
    bridge.observe(JSON.stringify({ phase: "receiving", index }));
  }
  assert.equal(globalThis.__mouiOpenUiLiveObservationHistory.length, 5000);
  assert.equal(globalThis.__mouiOpenUiLiveObservationHistory.at(-1).index, 5004);
  bridge.observe("{bad json");
  assert.equal(globalThis.__mouiOpenUiLiveObservation.parseError, true);
  assert.equal(bridge.publish_source, undefined);
  assert.equal(bridge.publish_source_chunks, undefined);
});
