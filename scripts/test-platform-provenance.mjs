#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  cpSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const validator = join(repoRoot, "scripts/validate-platform-provenance.mjs");
const tempRoots = [];

const makeFixture = () => {
  const root = mkdtempSync(join(tmpdir(), "moui-platform-provenance-"));
  tempRoots.push(root);
  cpSync(join(repoRoot, "checks/platforms"), join(root, "checks/platforms"), {
    recursive: true,
  });
  cpSync(
    join(repoRoot, "checks/platform-matrix.json"),
    join(root, "checks/platform-matrix.json"),
  );
  cpSync(
    join(repoRoot, "checks/portfolio-governance.json"),
    join(root, "checks/portfolio-governance.json"),
  );
  return root;
};

const runValidator = root =>
  spawnSync(process.execPath, [validator, "--repo-root", root], {
    encoding: "utf8",
  });

const readJson = (root, relativePath) =>
  JSON.parse(readFileSync(join(root, relativePath), "utf8"));

const writeJson = (root, relativePath, value) => {
  writeFileSync(
    join(root, relativePath),
    `${JSON.stringify(value, null, 2)}\n`,
  );
};

after(() => {
  for (const root of tempRoots) {
    rmSync(root, { recursive: true, force: true });
  }
});

test("current platform records satisfy provenance and routing", () => {
  const result = runValidator(makeFixture());
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /platform provenance: ok \(8 platform records\)/);
});

test("experimental metal-direct as a product route fails", () => {
  const root = makeFixture();
  const path = "checks/platforms/macos.json";
  const macos = readJson(root, path);
  macos.rendererL2.presenterRoute = "metal-direct";
  macos.actualPresenterRoute = "metal-direct";
  writeJson(root, path, macos);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /metal-direct/);
  assert.match(result.stderr, /experimental/);
});

test("stale passed evidence fails", () => {
  const root = makeFixture();
  const path = "checks/platforms/windows.json";
  const windows = readJson(root, path);
  windows.evidenceProvenance.verifiedOn = "2020-01-01";
  windows.sourceBuild.verifiedOn = "2020-01-01";
  writeJson(root, path, windows);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /stale/);
});

test("a later failed attempt cannot keep runtimeL3 passed", () => {
  const root = makeFixture();
  const path = "checks/platforms/windows.json";
  const windows = readJson(root, path);
  windows.runtimeL3.status = "passed";
  windows.latestAttempt = {
    kind: "github-actions",
    status: "failed",
    workflow: "MoUI Windows Platform Evidence",
    runId: "46802938367",
    artifact: "moui-windows-platform-evidence",
    url: "https://github.com/wzzc-dev/MoUI/actions/runs/46802938367",
    headSha: "da5fc84ad",
    verifiedOn: "2026-12-02",
    observed: "showcase step failed",
  };
  writeJson(root, path, windows);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /runtimeL3=passed/);
});

test("a passed fact without provenance fails", () => {
  const root = makeFixture();
  const path = "checks/platforms/windows.json";
  const windows = readJson(root, path);
  delete windows.evidenceProvenance;
  writeJson(root, path, windows);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /evidenceProvenance/);
});

test("owner mismatch with portfolio governance fails", () => {
  const root = makeFixture();
  const path = "checks/platforms/macos.json";
  const macos = readJson(root, path);
  macos.owner = "renderers/metal";
  writeJson(root, path, macos);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /portfolio governance owner/);
});
