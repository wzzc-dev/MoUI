#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";

import {
  imeMarkerPrefix,
  REQUIRED_IME_MARKERS,
} from "./lib/macos-ime-markers.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const verifier = join(repoRoot, "scripts/verify-macos-ime-markers.mjs");
const tempRoots = [];

const fixture = (lines, app = "text-input-fixture") => {
  const root = mkdtempSync(join(tmpdir(), "moui-macos-ime-markers-"));
  tempRoots.push(root);
  const path = join(root, `${app}.log`);
  writeFileSync(path, `${lines.join("\n")}\n`);
  return { path, app };
};

const completeLog = (app = "text-input-fixture") => {
  const { prefix } = imeMarkerPrefix(app);
  return REQUIRED_IME_MARKERS.map(marker => `${prefix} ${marker}`);
};

const runVerifier = ({ path, app }) =>
  spawnSync(
    process.execPath,
    [verifier, "--log", path, "--app", app],
    { encoding: "utf8" },
  );

after(() => {
  for (const root of tempRoots) {
    rmSync(root, { recursive: true, force: true });
  }
});

test("all eight matching-host IME markers pass", () => {
  const log = fixture(completeLog());
  const result = runVerifier(log);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /markers=8\/8/);
  assert.match(result.stdout, /app=text-input-fixture/);
  assert.doesNotMatch(result.stdout, /app=app=/);
});

test("a missing marker reports the marker, app, and log path", () => {
  const missing = "MoUI native IME composition visual passed";
  const log = fixture(completeLog().filter(line => !line.includes(missing)));
  const result = runVerifier(log);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /macOS IME marker verification failed/);
  assert.match(result.stderr, new RegExp(missing));
  assert.match(result.stderr, /app=text-input-fixture/);
  assert.match(result.stderr, new RegExp(log.path.replaceAll("\\", "\\\\")));
});

test("a failure marker fails even when all passed markers exist", () => {
  const log = fixture([
    ...completeLog(),
    "MoUI native IME runtime failed commit-delete=false",
  ]);
  const result = runVerifier(log);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /failure marker: .*commit-delete=false/);
});

test("markers for another app do not satisfy the requested app", () => {
  const log = fixture(completeLog("app=showcase"));
  const result = runVerifier(log);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /app=text-input-fixture/);
  assert.match(result.stderr, /matched markers: 0\/8/);
});

test("generic AppKit tokens are not sufficient IME evidence", () => {
  const log = fixture([
    "MoUI native IME runtime matching-host native-app renderer=application app=text-input-fixture platform-protocol=macos-marked-text NSTextInputClient",
    "appkit-setMarkedText appkit-firstRectForCharacterRange appkit-insertText",
  ]);
  const result = runVerifier(log);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /matched markers: 0\/8/);
});

test("an unreadable log fails with its absolute path", () => {
  const root = mkdtempSync(join(tmpdir(), "moui-macos-ime-markers-"));
  tempRoots.push(root);
  const path = join(root, "missing.log");
  const result = runVerifier({ path, app: "text-input-fixture" });
  assert.equal(result.status, 1);
  assert.match(result.stderr, /cannot read log/);
  assert.match(result.stderr, new RegExp(path.replaceAll("\\", "\\\\")));
});
