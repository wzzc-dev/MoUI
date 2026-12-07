#!/usr/bin/env node

import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import vm from "node:vm";

const rootArg = process.argv.indexOf("--root");
if (rootArg >= 0 && !process.argv[rootArg + 1]) {
  throw new Error("Usage: node scripts/test-playground-compile.mjs [--root <packaged-playground>]");
}
const root = resolve(rootArg >= 0 ? process.argv[rootArg + 1] : "dist/playground");
const workerPath = join(root, "host/compiler-worker.js");
const mooncWorkerPath = join(root, "assets/moonc-worker.js");
for (const path of [workerPath, mooncWorkerPath]) {
  assert.ok(existsSync(path), `missing ${path}`);
}

const require = createRequire(import.meta.url);
const moonc = require(mooncWorkerPath);
const workerUrl = pathToFileURL(workerPath);
let pendingResolve;
let pendingTimer;
const sandbox = {
  console,
  URL,
  TextDecoder,
  TextEncoder,
  setTimeout,
  clearTimeout,
  setInterval,
  clearInterval,
  queueMicrotask,
  location: { href: workerUrl.href },
  module: { exports: {} },
  exports: {},
  importScripts(url) {
    const expected = new URL("../assets/moonc-worker.js", workerUrl.href).href;
    assert.equal(url, expected, "compiler worker loaded an unexpected script");
    sandbox.module.exports = moonc;
  },
  postMessage(message) {
    if (!pendingResolve) throw new Error("compiler worker posted an unexpected result");
    const resolveMessage = pendingResolve;
    pendingResolve = undefined;
    clearTimeout(pendingTimer);
    resolveMessage(message);
  },
  async fetch(input) {
    const url = new URL(input);
    assert.equal(url.protocol, "file:", `unexpected playground asset URL: ${url.href}`);
    const path = fileURLToPath(url);
    if (!existsSync(path)) {
      return {
        ok: false,
        status: 404,
        arrayBuffer: async () => new ArrayBuffer(0),
        json: async () => ({}),
        text: async () => "",
      };
    }
    const bytes = readFileSync(path);
    return {
      ok: true,
      status: 200,
      async arrayBuffer() {
        return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      },
      async json() {
        return JSON.parse(bytes.toString("utf8"));
      },
      async text() {
        return bytes.toString("utf8");
      },
    };
  },
};
sandbox.self = sandbox;
sandbox.exports = sandbox.module.exports;
vm.createContext(sandbox);
vm.runInContext(readFileSync(workerPath, "utf8"), sandbox, { filename: workerPath });

const catalogPath = join(root, "lessons/catalog.json");
assert.ok(existsSync(catalogPath), `missing ${catalogPath}`);
const catalog = JSON.parse(readFileSync(catalogPath, "utf8"));
assert.ok(Array.isArray(catalog.lessons) && catalog.lessons.length > 0, "lesson catalog is empty");

const diagnosticsText = result =>
  (result.diagnostics || [])
    .map(item => `${item.file}:${item.line}:${item.column} ${item.message}`)
    .join("\n");

let revision = 0;
for (const lesson of catalog.lessons) {
  assert.match(String(lesson.id), /^[a-z0-9-]+$/, "lesson id is invalid");
  const lessonRoot = join(root, "lessons", lesson.id);
  const mainPath = join(lessonRoot, "main.mbt");
  const packagePath = join(lessonRoot, "moon.pkg");
  assert.ok(existsSync(mainPath), `missing ${mainPath}`);
  assert.ok(existsSync(packagePath), `missing ${packagePath}`);
  const files = {
    "main.mbt": readFileSync(mainPath, "utf8"),
    "moon.pkg": readFileSync(packagePath, "utf8"),
  };
  const resultPromise = new Promise((resolveResult, rejectResult) => {
    pendingResolve = resolveResult;
    pendingTimer = setTimeout(() => {
      pendingResolve = undefined;
      rejectResult(new Error(`${lesson.id} compile timed out`));
    }, 120_000);
  });
  try {
    await sandbox.self.onmessage({
      data: { type: "compile", revision: ++revision, files, lessonId: lesson.id },
    });
  } catch (error) {
    clearTimeout(pendingTimer);
    pendingResolve = undefined;
    throw error;
  }
  const message = await resultPromise;
  assert.equal(message.type, "compile-result", `${lesson.id} returned an unexpected worker message`);
  const result = message.result;
  assert.equal(
    result.status,
    "success",
    `${lesson.id} failed: ${diagnosticsText(result) || "no diagnostics"}`,
  );
  const wasmBytes = Buffer.from(result.wasmBytes || []);
  assert.ok(wasmBytes.length > 8, `${lesson.id} produced no wasm`);
  assert.equal(wasmBytes.subarray(0, 4).toString("hex"), "0061736d", `${lesson.id} produced invalid wasm`);
  console.log(`${lesson.id}: ${wasmBytes.length} wasm bytes`);
}

console.log(`playground compile validation ok: ${catalog.lessons.length} lessons through ${workerPath}`);
