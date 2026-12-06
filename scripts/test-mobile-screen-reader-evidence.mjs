#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  validateCatalog,
  validatePlatformBindings,
  validateRepository,
  validateScreenReaderRecord,
} from "./validate-mobile-screen-reader-evidence.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const catalogPath = join(
  repoRoot,
  "checks/accessibility-mobile-screen-reader.json",
);
const producer = join(
  repoRoot,
  "scripts/record-mobile-screen-reader-evidence.mjs",
);
const validator = join(
  repoRoot,
  "scripts/validate-mobile-screen-reader-evidence.mjs",
);
const tempRoots = [];

const readJson = path => JSON.parse(readFileSync(path, "utf8"));
const clone = value => structuredClone(value);
const catalog = readJson(catalogPath);
const platformRecords = {
  android: readJson(join(repoRoot, "checks/platforms/android.json")),
  ios: readJson(join(repoRoot, "checks/platforms/ios.json")),
  harmonyos: readJson(join(repoRoot, "checks/platforms/harmonyos.json")),
};
const recordById = id => {
  const record = catalog.records.find(candidate => candidate.id === id);
  assert(record, `missing fixture record ${id}`);
  return clone(record);
};
const makeTemp = () => {
  const root = mkdtempSync(join(tmpdir(), "moui-mobile-screen-reader-"));
  tempRoots.push(root);
  return root;
};

after(() => {
  for (const root of tempRoots) {
    rmSync(root, { recursive: true, force: true });
  }
});

test("current catalog and platform bindings are valid", () => {
  assert.deepEqual(validateCatalog(catalog), []);
  assert.deepEqual(
    validatePlatformBindings(catalog, platformRecords),
    [],
  );
  const result = validateRepository(repoRoot, { catalogPath });
  assert.equal(result.recordCount, 5);
  assert.deepEqual(result.passedPhysicalPlatforms, []);
});

test("--require-passed fails closed with exact prerequisites", () => {
  assert.throws(
    () => validateRepository(repoRoot, { catalogPath, requirePassed: true }),
    /screen-reader gate: android has no passed physical screen-reader session/,
  );
  assert.throws(
    () => validateRepository(repoRoot, { catalogPath, requirePassed: true }),
    /adb devices -l/,
  );
  assert.throws(
    () => validateRepository(repoRoot, { catalogPath, requirePassed: true }),
    /xcrun devicectl list devices/,
  );
  assert.throws(
    () => validateRepository(repoRoot, { catalogPath, requirePassed: true }),
    /hdc list targets/,
  );
  const cli = spawnSync(
    process.execPath,
    [validator, "--repo-root", repoRoot, "--require-passed"],
    { encoding: "utf8" },
  );
  assert.notEqual(cli.status, 0);
  assert.match(cli.stderr, /screen-reader gate: android/);
});

test("physical passed without navigation or spoken output fails", () => {
  const record = recordById("ios-physical-voiceover");
  record.status = "passed";
  record.physicalDeviceClaim = true;
  record.deviceIdentity.state = "connected";
  record.screenReader.service = "com.apple.VoiceOver";
  record.screenReader.version = "26.3.1";
  record.passedMarkers = ["screen-reader:voiceover=passed"];
  record.prerequisites = [];
  record.provenance.artifact = "artifacts/accessibility/mobile/ios/voiceover-session.json";
  const failures = validateScreenReaderRecord(record, "record");
  assert(
    failures.some(
      failure =>
        failure.includes("session.navigation") &&
        failure.includes("actual screen-reader navigation"),
    ),
    failures.join("\n"),
  );
  assert(
    failures.some(
      failure =>
        failure.includes("session.spokenOutput") &&
        failure.includes("actual spoken output"),
    ),
    failures.join("\n"),
  );
});

test("emulator passed cannot satisfy the physical screen-reader claim", () => {
  const record = recordById("android-emulator-talkback");
  record.status = "passed";
  record.physicalDeviceClaim = true;
  record.passedMarkers = ["screen-reader:talkback=passed"];
  record.session.navigation = [
    { action: "swipe-next", target: "MoUI Showcase", result: "spoken" },
  ];
  record.session.spokenOutput = ["MoUI Showcase"];
  record.prerequisites = [];
  const failures = validateScreenReaderRecord(record, "record");
  assert(
    failures.some(
      failure =>
        failure.includes("physicalDeviceClaim") &&
        failure.includes("emulator/simulator evidence"),
    ),
    failures.join("\n"),
  );
});

test("platform physical screen-reader summary cannot point at simulator evidence", () => {
  const ios = clone(platformRecords.ios);
  const simulatorRecord = recordById("ios-simulator-voiceover");
  ios.screenReader = {
    recordId: simulatorRecord.id,
    status: "passed",
    deviceKind: "physical",
    physicalDeviceClaim: true,
    artifact: simulatorRecord.provenance.artifact,
    observedAt: simulatorRecord.provenance.observedAt,
    reason:
      "This fixture relabels a simulator accessibility record as a physical VoiceOver pass.",
  };
  const failures = validatePlatformBindings(catalog, {
    ...platformRecords,
    ios,
  });
  assert(
    failures.some(failure =>
      failure.includes("cannot relabel emulator/simulator evidence as physical-device evidence"),
    ),
    failures.join("\n"),
  );
});

test("blocked records with passed markers fail", () => {
  const record = recordById("ios-physical-voiceover");
  record.passedMarkers = ["screen-reader:voiceover=passed"];
  const failures = validateScreenReaderRecord(record, "record");
  assert(
    failures.some(
      failure =>
        failure.includes("passedMarkers") &&
        failure.includes("must be empty when status is not passed"),
    ),
    failures.join("\n"),
  );
});

test("blocked records without exact prerequisites fail", () => {
  const record = recordById("ios-physical-voiceover");
  record.prerequisites = [];
  const failures = validateScreenReaderRecord(record, "record");
  assert(
    failures.some(failure =>
      failure.includes("exact reproducible prerequisites"),
    ),
    failures.join("\n"),
  );
});

test("semantics-only evidence cannot pass screen-reader validation", () => {
  const record = recordById("ios-simulator-voiceover");
  record.status = "passed";
  record.deviceIdentity.state = "Booted";
  record.screenReader.service = "com.apple.VoiceOver";
  record.screenReader.version = "26.3";
  record.semanticsEvidence.status = "passed";
  record.passedMarkers = ["semantics:uiaaccessibility-tree=passed"];
  record.prerequisites = [];
  record.provenance.artifact = "artifacts/accessibility/mobile/ios/voiceover-session.json";
  const failures = validateScreenReaderRecord(record, "record");
  assert(
    failures.some(failure => failure.includes("actual screen-reader navigation")),
    failures.join("\n"),
  );
  assert(
    failures.some(failure => failure.includes("actual spoken output")),
    failures.join("\n"),
  );
  record.semanticsEvidence.spokenOutput = ["fake spoken output"];
  const substitutedFailures = validateScreenReaderRecord(record, "record");
  assert(
    substitutedFailures.some(failure =>
      failure.includes("unsupported field spokenOutput"),
    ),
    substitutedFailures.join("\n"),
  );
});

test("producer refuses a passed descriptor without navigation or spoken output", () => {
  const root = makeTemp();
  const descriptorPath = join(root, "descriptor.json");
  const catalogCopy = join(root, "catalog.json");
  const original = readJson(catalogPath);
  writeFileSync(catalogCopy, `${JSON.stringify(original, null, 2)}\n`);
  const descriptor = recordById("ios-simulator-voiceover");
  descriptor.status = "passed";
  descriptor.deviceIdentity.state = "Booted";
  descriptor.screenReader.service = "com.apple.VoiceOver";
  descriptor.screenReader.version = "26.3";
  descriptor.passedMarkers = ["semantics:tree=passed"];
  descriptor.prerequisites = [];
  descriptor.provenance.artifact = "artifacts/accessibility/mobile/ios/voiceover-session.json";
  writeFileSync(descriptorPath, `${JSON.stringify(descriptor, null, 2)}\n`);
  const result = spawnSync(
    process.execPath,
    [
      producer,
      "--descriptor",
      descriptorPath,
      "--catalog",
      catalogCopy,
      "--skip-artifact",
      "--observed-at",
      "2026-12-05T15:00:00Z",
    ],
    { encoding: "utf8" },
  );
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /actual screen-reader navigation/);
  assert.match(result.stderr, /actual spoken output/);
  const afterFailure = readJson(catalogCopy);
  assert.deepEqual(afterFailure, original);
});

test("producer records a valid blocked descriptor and keeps the gate closed", () => {
  const root = makeTemp();
  const descriptorPath = join(root, "descriptor.json");
  const catalogCopy = join(root, "catalog.json");
  const original = readJson(catalogPath);
  writeFileSync(catalogCopy, `${JSON.stringify(original, null, 2)}\n`);
  const descriptor = recordById("android-physical-talkback");
  writeFileSync(descriptorPath, `${JSON.stringify(descriptor, null, 2)}\n`);
  const result = spawnSync(
    process.execPath,
    [
      producer,
      "--descriptor",
      descriptorPath,
      "--catalog",
      catalogCopy,
      "--skip-artifact",
      "--observed-at",
      "2026-12-05T15:05:00Z",
    ],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const updated = readJson(catalogCopy);
  assert.deepEqual(validateCatalog(updated), []);
  const updatedRecord = updated.records.find(
    record => record.id === "android-physical-talkback",
  );
  assert.equal(updatedRecord.provenance.observedAt, "2026-12-05T15:05:00Z");
  assert.equal(updatedRecord.status, "blocked");
  assert.deepEqual(updatedRecord.passedMarkers, []);
  assert.throws(
    () =>
      validateRepository(repoRoot, {
        catalogPath,
        requirePassed: true,
        platforms: ["android"],
      }),
    /screen-reader gate: android/,
  );
});
