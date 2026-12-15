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

const isoDateDaysAgo = days =>
  new Date(Date.now() - days * 86_400_000).toISOString().slice(0, 10);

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

test("matching-device evidence at 46 days stays inside the 180-day window", () => {
  const root = makeFixture();
  const path = "checks/platforms/harmonyos.json";
  const harmonyos = readJson(root, path);
  const verifiedOn = isoDateDaysAgo(46);
  harmonyos.evidenceProvenance.verifiedOn = verifiedOn;
  harmonyos.sourceBuild.verifiedOn = verifiedOn;
  writeJson(root, path, harmonyos);
  const result = runValidator(root);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /platform provenance: ok/);
});

test("matching-device evidence at 181 days fails the 180-day window", () => {
  const root = makeFixture();
  const path = "checks/platforms/harmonyos.json";
  const harmonyos = readJson(root, path);
  const verifiedOn = isoDateDaysAgo(181);
  harmonyos.evidenceProvenance.verifiedOn = verifiedOn;
  harmonyos.sourceBuild.verifiedOn = verifiedOn;
  writeJson(root, path, harmonyos);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /evidence is stale/);
  assert.match(result.stderr, /max 180 days for matching-device L3/);
});

test("desktop evidence at 46 days fails the 45-day window", () => {
  const root = makeFixture();
  const path = "checks/platforms/windows.json";
  const windows = readJson(root, path);
  const verifiedOn = isoDateDaysAgo(46);
  windows.evidenceProvenance.verifiedOn = verifiedOn;
  windows.sourceBuild.verifiedOn = verifiedOn;
  writeJson(root, path, windows);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /evidence is stale/);
  assert.match(result.stderr, /max 45 days for L3/);
});

test("missing evidenceRequired fails closed", () => {
  const root = makeFixture();
  const path = "checks/platform-matrix.json";
  const matrix = readJson(root, path);
  const harmonyos = matrix.routes.find(route => route.id === "harmonyos-skia");
  delete harmonyos.evidenceRequired;
  writeJson(root, path, matrix);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /evidenceRequired must be a non-empty string/);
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
  assert.match(result.stderr, /retired/);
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
  macos.owner = "renderers/unknown";
  writeJson(root, path, macos);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /portfolio governance owner/);
});

const withPassedPhysicalIos = root => {
  const path = "checks/platforms/ios.json";
  const ios = readJson(root, path);
  ios.physicalDevice = {
    status: "passed",
    deviceKind: "physical",
    deviceIdentity: {
      id: "00008150-001E43AE2688401C",
      name: "zc的iPhone",
      model: "iPhone Air (iPhone18,4)",
      serial: "DN7XGTDWMH",
      state: "connected",
    },
    os: "26.3.1",
    transport: "coredevice",
    observedAt: "2026-12-05T05:18:38Z",
    firstFrameMarkers: ["stability:first_frame=ok"],
    presenterRoute: "cpu-blit-calayer",
    surfaceRoute: "calayer",
    artifact: "artifacts/ios/physical-device-evidence/",
    runProvenance: "local devicectl run recorded by the platform evidence harness",
    command:
      "xcrun devicectl device process launch --device 00008150-001E43AE2688401C --terminate-existing --console --timeout 30 <bundle-id>",
    reason:
      "A physical iPhone run produced a passed first-frame marker and verified presenter and surface routes.",
  };
  writeJson(root, path, ios);
  return { root, ios, path };
};

test("a passed physical-device record accepts real online physical evidence", () => {
  const { root } = withPassedPhysicalIos(makeFixture());
  const result = runValidator(root);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /platform provenance: ok/);
});

test("emulator evidence cannot satisfy a passed physical-device field", () => {
  const { root, ios, path } = withPassedPhysicalIos(makeFixture());
  ios.physicalDevice.deviceKind = "emulator";
  ios.physicalDevice.deviceIdentity.id = "33E45CC1-A8C6-4245-B820-CAFBC9AB6E5C";
  ios.physicalDevice.deviceIdentity.state = "booted";
  writeJson(root, path, ios);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /deviceKind=physical/);
  assert.match(result.stderr, /cannot satisfy the physical-device boundary/);
});

test("offline physical-device evidence cannot be marked passed", () => {
  const { root, ios, path } = withPassedPhysicalIos(makeFixture());
  ios.physicalDevice.deviceIdentity.state = "unavailable";
  writeJson(root, path, ios);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /state must be online/);
});

test("passed physical-device evidence requires a passed first-frame marker", () => {
  const { root, ios, path } = withPassedPhysicalIos(makeFixture());
  ios.physicalDevice.firstFrameMarkers = [];
  writeJson(root, path, ios);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /stability:first_frame/);
});

test("blocked physical-device evidence requires a command and actionable reason", () => {
  const root = makeFixture();
  const path = "checks/platforms/ios.json";
  const ios = readJson(root, path);
  ios.physicalDevice.command = "";
  ios.physicalDevice.reason = "unknown";
  writeJson(root, path, ios);
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /physicalDevice\.command must not be empty/);
  assert.match(result.stderr, /reason must explain/);
});
