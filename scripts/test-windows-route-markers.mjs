#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";

import { WINDOWS_ROUTE_MARKER_PREFIX } from "./lib/windows-route-markers.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const verifier = join(repoRoot, "scripts/verify-windows-route-markers.mjs");
const tempRoots = [];

const fixture = lines => {
  const root = mkdtempSync(join(tmpdir(), "moui-windows-route-markers-"));
  tempRoots.push(root);
  const path = join(root, "showcase.log");
  writeFileSync(path, `${lines.join("\n")}\n`);
  return path;
};

const routeLine = (
  presenter = "skia-hybrid",
  surface = "direct3d-gpu",
  presentKind = "host-gpu-surface",
) =>
  `${WINDOWS_ROUTE_MARKER_PREFIX} presenter_route=${presenter}; ` +
  `surface_route=${surface}; surface_gpu=true; gpu_context=available; ` +
  `present_kind=${presentKind}; dimensions=1280x720`;

const runVerifier = path =>
  spawnSync(process.execPath, [verifier, "--log", path], {
    encoding: "utf8",
  });

after(() => {
  for (const root of tempRoots) {
    rmSync(root, { recursive: true, force: true });
  }
});

test("a real Windows product route marker passes", () => {
  const path = fixture([
    "Windows renderer presented first frame; exiting by request; title=MoUI Showcase",
    routeLine(),
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /presenter_route=skia-hybrid/);
  assert.match(result.stdout, /surface_route=direct3d-gpu/);
  assert.match(result.stdout, /present_kind=host-gpu-surface/);
});

test("the app entrypoint route token is not route evidence", () => {
  const path = fixture([
    "  route=examples/showcase/windows_skia",
    "Windows renderer presented first frame; exiting by request; title=MoUI Showcase",
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing marker/);
  assert.match(result.stderr, /not route evidence/);
  assert.match(result.stderr, /reproduce: bash scripts\/windows-platform-evidence\.sh/);
});

test("a missing surface route field fails with field, expectation, and source", () => {
  const path = fixture([
    `${WINDOWS_ROUTE_MARKER_PREFIX} presenter_route=skia-hybrid; ` +
      "present_kind=host-gpu-surface; dimensions=1280x720",
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing route field: surface_route/);
  assert.match(result.stderr, /expected: direct3d-gpu/);
  assert.match(result.stderr, /observed: <missing>/);
  assert.match(result.stderr, /source: .*showcase\.log/);
  assert.match(result.stderr, /artifact moui-windows-platform-evidence/);
});

test("a raster fallback reports the presenter mismatch", () => {
  const path = fixture([
    routeLine("skia-raster", "raster", "cpu-pixel-frame"),
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /route field mismatch: presenter_route/);
  assert.match(result.stderr, /expected: skia-hybrid/);
  assert.match(result.stderr, /observed: skia-raster/);
  assert.match(result.stderr, /route field mismatch: surface_route/);
  assert.match(result.stderr, /observed: raster/);
});

test("the CPU present kind cannot claim the product surface route", () => {
  const path = fixture([routeLine("skia-hybrid", "direct3d-gpu", "cpu-pixel-frame")]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /route field mismatch: present_kind/);
  assert.match(result.stderr, /expected: host-gpu-surface/);
  assert.match(result.stderr, /observed: cpu-pixel-frame/);
});

test("an unreadable log fails with its absolute path and artifact", () => {
  const root = mkdtempSync(join(tmpdir(), "moui-windows-route-markers-"));
  tempRoots.push(root);
  const path = join(root, "missing.log");
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /cannot read log/);
  assert.match(result.stderr, new RegExp(path.replaceAll("\\", "\\\\")));
  assert.match(result.stderr, /artifact moui-windows-platform-evidence/);
});
