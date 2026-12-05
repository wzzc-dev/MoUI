#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";

import {
  LINUX_ROUTE_MARKER_PREFIX,
  REQUIRED_FIRST_FRAME_MARKER,
} from "./lib/linux-route-markers.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const verifier = join(repoRoot, "scripts/verify-linux-route-markers.mjs");
const tempRoots = [];

const fixture = lines => {
  const root = mkdtempSync(join(tmpdir(), "moui-linux-route-markers-"));
  tempRoots.push(root);
  const path = join(root, "first-frame.log");
  writeFileSync(path, `${lines.join("\n")}\n`);
  return path;
};

const routeLine = (
  presenter = "skia-hybrid",
  surface = "vulkan-gpu",
  surfaceGpu = "true",
  gpuContext = "available",
  presentKind = "host-gpu-surface",
) =>
  `${LINUX_ROUTE_MARKER_PREFIX} presenter_route=${presenter}; ` +
  `surface_route=${surface}; surface_gpu=${surfaceGpu}; ` +
  `gpu_context=${gpuContext}; present_kind=${presentKind}; ` +
  "dimensions=1280x720";

const runVerifier = path =>
  spawnSync(process.execPath, [verifier, "--log", path], {
    encoding: "utf8",
  });

after(() => {
  for (const root of tempRoots) {
    rmSync(root, { recursive: true, force: true });
  }
});

test("a live Linux product route marker passes", () => {
  const path = fixture([
    routeLine(),
    REQUIRED_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /presenter_route=skia-hybrid/);
  assert.match(result.stdout, /surface_route=vulkan-gpu/);
  assert.match(result.stdout, /surface_gpu=true/);
  assert.match(result.stdout, /gpu_context=available/);
  assert.match(result.stdout, /present_kind=host-gpu-surface/);
});

test("the app entrypoint route token is not route evidence", () => {
  const path = fixture([
    "  route=examples/showcase/linux_skia",
    REQUIRED_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing marker/);
  assert.match(result.stderr, /not route evidence/);
  assert.match(
    result.stderr,
    /reproduce full evidence: bash scripts\/linux-platform-evidence\.sh/,
  );
});

test("a missing surface route field fails with field, expectation, and source", () => {
  const path = fixture([
    `${LINUX_ROUTE_MARKER_PREFIX} presenter_route=skia-hybrid; ` +
      "surface_gpu=true; gpu_context=available; " +
      "present_kind=host-gpu-surface; dimensions=1280x720",
    REQUIRED_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing route field: surface_route/);
  assert.match(result.stderr, /expected: vulkan-gpu/);
  assert.match(result.stderr, /observed: <missing>/);
  assert.match(result.stderr, /source: .*first-frame\.log/);
  assert.match(result.stderr, /artifact moui-linux-platform-evidence/);
});

test("a raster fallback reports every product-route mismatch", () => {
  const path = fixture([
    routeLine("skia-raster", "raster", "false", "none", "cpu-pixel-frame"),
    REQUIRED_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /route field mismatch: presenter_route/);
  assert.match(result.stderr, /expected: skia-hybrid/);
  assert.match(result.stderr, /observed: skia-raster/);
  assert.match(result.stderr, /route field mismatch: surface_route/);
  assert.match(result.stderr, /observed: raster/);
  assert.match(result.stderr, /route field mismatch: surface_gpu/);
  assert.match(result.stderr, /observed: false/);
  assert.match(result.stderr, /route field mismatch: gpu_context/);
  assert.match(result.stderr, /observed: none/);
  assert.match(result.stderr, /route field mismatch: present_kind/);
  assert.match(result.stderr, /observed: cpu-pixel-frame/);
});

test("a route marker without a presented first frame is not evidence", () => {
  const path = fixture([routeLine()]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing first-frame marker/);
});

test("an unreadable log fails with its absolute path and artifact", () => {
  const root = mkdtempSync(join(tmpdir(), "moui-linux-route-markers-"));
  tempRoots.push(root);
  const path = join(root, "missing.log");
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /cannot read log/);
  assert.match(result.stderr, new RegExp(path.replaceAll("\\", "\\\\")));
  assert.match(result.stderr, /artifact moui-linux-platform-evidence/);
});
