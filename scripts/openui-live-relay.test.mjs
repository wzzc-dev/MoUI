import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

import { startOpenUiLiveRelay } from "./openui-live-relay.mjs";

const sse = payload => `data: ${JSON.stringify(payload)}\n\n`;

const listen = server =>
  new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => resolve(server.address().port));
  });

const close = server =>
  new Promise(resolve => server.close(resolve));

const startUpstream = handler => {
  const requests = [];
  const server = createServer(async (request, response) => {
    const chunks = [];
    for await (const chunk of request) {
      chunks.push(chunk);
    }
    const body = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    requests.push({ method: request.method, headers: request.headers, body });
    await handler({ request, response, body, index: requests.length });
  });
  return { server, requests };
};

const messagePayload = (text = "Build a live Q4 cockpit") => ({
  model: "test-model",
  messages: [
    { role: "system", content: "Return OpenUI Lang only." },
    { role: "user", content: text },
  ],
});

const readClientStream = async (url, init = {}) => {
  const response = await fetch(url, {
    headers: { accept: "text/event-stream" },
    ...init,
  });
  assert.equal(response.status, 200);
  const text = await response.text();
  const data = text
    .split("\n")
    .filter(line => line.startsWith("data: "))
    .map(line => line.slice(6));
  return {
    requestId: response.headers.get("x-openui-request-id"),
    data,
    content: data
      .filter(value => value !== "[DONE]")
      .map(value => JSON.parse(value).choices[0].delta.content)
      .join(""),
  };
};

test("relay sends a real stream request, retries, and forwards model content", async () => {
  const evidenceDir = mkdtempSync(join(tmpdir(), "openui-relay-"));
  const evidencePath = join(evidenceDir, "evidence.json");
  const { server: upstream, requests } = startUpstream(async ({ response, index }) => {
    if (index === 1) {
      response.writeHead(503, { "content-type": "text/plain" });
      response.end("busy");
      return;
    }
    response.writeHead(200, {
      "content-type": "text/event-stream",
      "cache-control": "no-cache",
    });
    response.write(sse({
      model: "test-model",
      choices: [{ delta: { content: "\n  " } }],
    }));
    response.write(sse({
      model: "test-model",
      choices: [{
        delta: {
          content: "]]>openui:content\nroot = Stack([title])\n",
        },
      }],
    }));
    response.write(sse({
      model: "test-model",
      choices: [{
        delta: {
          content: "title = Text(\"Real stream\")\n]]>openui:end",
        },
      }],
    }));
    response.end("data: [DONE]\n\n");
  });
  const upstreamPort = await listen(upstream);
  const relay = await startOpenUiLiveRelay({
    endpoint: `http://127.0.0.1:${upstreamPort}/v1/chat/completions`,
    model: "test-model",
    evidencePath,
    retryDelayMs: 0,
  });

  try {
    const payload = messagePayload();
    const stream = await readClientStream(
      `${relay.url}?payload=${encodeURIComponent(JSON.stringify(payload))}`,
    );
    assert.equal(requests.length, 2);
    assert.equal(requests[0].method, "POST");
    assert.equal(requests[0].body.model, "test-model");
    assert.equal(requests[0].body.stream, true);
    assert.deepEqual(requests[0].body.messages, payload.messages);
    assert.equal(
      stream.content,
      "]]>openui:content\nroot = Stack([title])\ntitle = Text(\"Real stream\")\n]]>openui:end",
    );
    assert.equal(stream.content.charCodeAt(0), 93);
    assert.equal(stream.data.at(-1), "[DONE]");
    assert.equal(typeof stream.requestId, "string");

    const records = JSON.parse(readFileSync(evidencePath, "utf8"));
    assert.equal(records.length, 1);
    const record = records[0];
    assert.equal(record.terminal, "complete");
    assert.equal(record.attempts.length, 2);
    assert.equal(record.attempts[0].status, 503);
    assert.equal(record.attempts[1].status, 200);
    assert.equal(record.streamedChunks, 2);
    assert.equal(record.responseText, stream.content);
    assert.equal(record.upstreamModel, "test-model");
    assert.equal(record.contentSha256.length, 64);
    assert.equal(JSON.stringify(record).includes("authorization"), false);
    assert.equal(JSON.stringify(record).includes("headers"), false);
  } finally {
    await relay.close();
    await close(upstream);
    rmSync(evidenceDir, { recursive: true, force: true });
  }
});

test("relay accepts a POST stream body without a URL payload", async () => {
  const { server: upstream, requests } = startUpstream(async ({ response }) => {
    response.writeHead(200, {
      "content-type": "text/event-stream",
      "cache-control": "no-cache",
    });
    response.write(sse({
      model: "test-model",
      choices: [{ delta: { content: "root = Stack([title])" } }],
    }));
    response.end("data: [DONE]\n\n");
  });
  const upstreamPort = await listen(upstream);
  const relay = await startOpenUiLiveRelay({
    endpoint: `http://127.0.0.1:${upstreamPort}/v1/chat/completions`,
    model: "test-model",
    evidencePath: null,
    retryDelayMs: 0,
  });

  try {
    const payload = messagePayload("Build from a POST body");
    const stream = await readClientStream(relay.url, {
      method: "POST",
      headers: {
        accept: "text/event-stream",
        "content-type": "application/json",
      },
      body: JSON.stringify(payload),
    });
    assert.equal(requests.length, 1);
    assert.deepEqual(requests[0].body.messages, payload.messages);
    assert.equal(stream.content, "root = Stack([title])");
  } finally {
    await relay.close();
    await close(upstream);
  }
});

test("relay exhausts real attempts without inventing fallback content", async () => {
  const evidenceDir = mkdtempSync(join(tmpdir(), "openui-relay-empty-"));
  const evidencePath = join(evidenceDir, "evidence.json");
  const { server: upstream } = startUpstream(async ({ response }) => {
    response.writeHead(503, { "content-type": "text/plain" });
    response.end("still unavailable");
  });
  const upstreamPort = await listen(upstream);
  const relay = await startOpenUiLiveRelay({
    endpoint: `http://127.0.0.1:${upstreamPort}/v1/chat/completions`,
    model: "test-model",
    evidencePath,
    maxAttempts: 2,
    retryDelayMs: 0,
  });

  try {
    const payload = messagePayload("Show a real failure");
    const response = await fetch(
      `${relay.url}?payload=${encodeURIComponent(JSON.stringify(payload))}`,
    );
    assert.equal(response.status, 502);
    const body = await response.json();
    assert.match(body.error, /upstream HTTP 503/);
    const records = JSON.parse(readFileSync(evidencePath, "utf8"));
    assert.equal(records.length, 1);
    assert.equal(records[0].terminal, "failed");
    assert.equal(records[0].streamedChunks, 0);
    assert.equal(records[0].responseText, "");
    assert.equal(records[0].contentSha256.length, 64);
  } finally {
    await relay.close();
    await close(upstream);
    rmSync(evidenceDir, { recursive: true, force: true });
  }
});
