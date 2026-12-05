#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";

import {
  MACOS_ROUTE_MARKER_PREFIX,
  MACOS_SHOWCASE_FIRST_FRAME_MARKER,
} from "./lib/macos-route-markers.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const verifier = join(repoRoot, "scripts/verify-macos-route-markers.mjs");
const tempRoots = [];

const fixture = lines => {
  const root = mkdtempSync(join(tmpdir(), "moui-macos-route-markers-"));
  tempRoots.push(root);
  const path = join(root, "showcase.log");
  writeFileSync(path, `${lines.join("\n")}\n`);
  return path;
};

const routeLine = ({
  presenter = "skia-hybrid",
  surface = "metal-gpu",
  presentKind = "host-gpu-surface",
  surfaceGpu = "true",
  gpuContext = "available",
  dimensions = "1280x720",
  extra = "",
} = {}) =>
  `${MACOS_ROUTE_MARKER_PREFIX} presenter_route=${presenter}; ` +
  `surface_route=${surface}; surface_gpu=${surfaceGpu}; ` +
  `gpu_context=${gpuContext}; present_kind=${presentKind}; ` +
  `dimensions=${dimensions}${extra}`;

const runVerifier = path =>
  spawnSync(process.execPath, [verifier, "--log", path], {
    encoding: "utf8",
  });

after(() => {
  for (const root of tempRoots) {
    rmSync(root, { recursive: true, force: true });
  }
});

test("a real macOS Showcase product route marker passes", () => {
  const path = fixture([
    routeLine(),
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /presenter_route=skia-hybrid/);
  assert.match(result.stdout, /surface_route=metal-gpu/);
  assert.match(result.stdout, /present_kind=host-gpu-surface/);
  assert.match(result.stdout, /surface_gpu=true/);
  assert.match(result.stdout, /gpu_context=available/);
  assert.match(result.stdout, /dimensions=1280x720/);
});

test("the app entrypoint route token is not route evidence", () => {
  const path = fixture([
    "  route=examples/showcase/macos_skia",
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing marker/);
  assert.match(result.stderr, /not route evidence/);
  assert.match(
    result.stderr,
    /reproduce: bash scripts\/macos-platform-evidence\.sh/,
  );
});

test("a missing route field fails with field, expectation, and source", () => {
  const path = fixture([
    `${MACOS_ROUTE_MARKER_PREFIX} presenter_route=skia-hybrid; ` +
      "surface_route=metal-gpu; surface_gpu=true; " +
      "gpu_context=available; present_kind=host-gpu-surface",
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing route field: dimensions/);
  assert.match(result.stderr, /expected: positive integer WIDTHxHEIGHT/);
  assert.match(result.stderr, /observed: <missing>/);
  assert.match(result.stderr, /source: .*showcase\.log/);
  assert.match(result.stderr, /artifact moui-macos-platform-evidence/);
});

test("a raster fallback reports presenter and surface mismatches", () => {
  const path = fixture([
    routeLine({
      presenter: "skia-raster",
      surface: "raster",
      presentKind: "cpu-pixel-frame",
      surfaceGpu: "false",
      gpuContext: "none",
    }),
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /route field mismatch: presenter_route/);
  assert.match(result.stderr, /expected: skia-hybrid/);
  assert.match(result.stderr, /observed: skia-raster/);
  assert.match(result.stderr, /route field mismatch: surface_route/);
  assert.match(result.stderr, /observed: raster/);
  assert.match(result.stderr, /route field mismatch: present_kind/);
  assert.match(result.stderr, /observed: cpu-pixel-frame/);
  assert.match(result.stderr, /route field mismatch: surface_gpu/);
  assert.match(result.stderr, /observed: false/);
  assert.match(result.stderr, /route field mismatch: gpu_context/);
  assert.match(result.stderr, /observed: none/);
});

test("a fallback diagnostic in the log fails closed even with a GPU-shaped marker", () => {
  const path = fixture([
    "Skia GPU renderer unavailable at attach; falling back to raster: missing-metal-gpu-context",
    routeLine(),
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /raster\/fallback diagnostic present/);
  assert.match(result.stderr, /falling back to raster/);
});

test("a mismatched presenter fails", () => {
  const path = fixture([routeLine({ presenter: "wgpu" }), MACOS_SHOWCASE_FIRST_FRAME_MARKER]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /route field mismatch: presenter_route/);
  assert.match(result.stderr, /observed: wgpu/);
});

test("a mismatched surface fails", () => {
  const path = fixture([routeLine({ surface: "raster" }), MACOS_SHOWCASE_FIRST_FRAME_MARKER]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /route field mismatch: surface_route/);
  assert.match(result.stderr, /observed: raster/);
});

test("a mismatched present kind fails", () => {
  const path = fixture([routeLine({ presentKind: "cpu-pixel-frame" }), MACOS_SHOWCASE_FIRST_FRAME_MARKER]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /route field mismatch: present_kind/);
  assert.match(result.stderr, /observed: cpu-pixel-frame/);
});

test("an unavailable GPU context cannot claim metal-gpu", () => {
  const path = fixture([
    routeLine({ gpuContext: "metal-runtime-unavailable" }),
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /route field mismatch: gpu_context/);
  assert.match(result.stderr, /observed: metal-runtime-unavailable/);
});

test("a fixture log cannot supply Showcase route evidence", () => {
  const path = fixture([
    routeLine(),
    "MoUI native IME runtime matching-host native-app renderer=application app=text-input-fixture platform-protocol=macos-marked-text NSTextInputClient",
    "macOS renderer presented first frame; exiting by request; title=MoUI Text Input Smoke",
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing Showcase first-frame marker/);
  assert.match(result.stderr, /fixture provenance rejected/);
  assert.match(result.stderr, /app=text-input-fixture/);
});

test("a first-frame-only pass is not a route pass", () => {
  const path = fixture([MACOS_SHOWCASE_FIRST_FRAME_MARKER]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /missing marker/);
});

test("multiple route markers fail deterministically", () => {
  const path = fixture([
    routeLine(),
    routeLine(),
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /ambiguous route markers: found 2/);
  assert.match(result.stderr, /line 1: macOS renderer route:/);
  assert.match(result.stderr, /line 2: macOS renderer route:/);
});

test("multiple conflicting route markers report every observed line", () => {
  const path = fixture([
    routeLine(),
    routeLine({ presenter: "skia-raster", surface: "raster" }),
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /ambiguous route markers: found 2/);
  assert.match(result.stderr, /presenter_route=skia-hybrid/);
  assert.match(result.stderr, /presenter_route=skia-raster/);
});

test("malformed and duplicate route fields fail closed", () => {
  const malformedPath = fixture([
    `${MACOS_ROUTE_MARKER_PREFIX} presenter_route=skia-hybrid; ` +
      "surface_route=metal-gpu; surface_gpu=true; " +
      "gpu_context=available; present_kind=host-gpu-surface; " +
      "dimensions=1280x720; this-is-not-a-field",
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const malformed = runVerifier(malformedPath);
  assert.equal(malformed.status, 1);
  assert.match(malformed.stderr, /malformed route marker segment/);
  assert.match(malformed.stderr, /this-is-not-a-field/);

  const duplicatePath = fixture([
    routeLine({ extra: "; presenter_route=skia-raster" }),
    MACOS_SHOWCASE_FIRST_FRAME_MARKER,
  ]);
  const duplicate = runVerifier(duplicatePath);
  assert.equal(duplicate.status, 1);
  assert.match(duplicate.stderr, /duplicate route field: presenter_route/);
  assert.match(duplicate.stderr, /observed: skia-raster/);
});

test("an unreadable log fails with its absolute path and artifact", () => {
  const root = mkdtempSync(join(tmpdir(), "moui-macos-route-markers-"));
  tempRoots.push(root);
  const path = join(root, "missing.log");
  const result = runVerifier(path);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /cannot read log/);
  assert.match(result.stderr, new RegExp(path.replaceAll("\\", "\\\\")));
  assert.match(result.stderr, /artifact moui-macos-platform-evidence/);
});
