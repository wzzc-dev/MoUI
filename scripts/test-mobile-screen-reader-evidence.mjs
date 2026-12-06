#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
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
const sha256 = value => createHash("sha256").update(value).digest("hex");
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
const writeArtifact = (root, relativePath, text) => {
  const path = join(root, relativePath);
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text);
  return { artifact: path, artifactSha256: sha256(text) };
};

const makeValidPhysicalRecord = (platform = "ios") => {
  const root = makeTemp();
  const baseId =
    platform === "android"
      ? "android-physical-talkback"
      : "ios-physical-voiceover";
  const record = recordById(baseId);
  const spokenText =
    platform === "android"
      ? "Activate service probe"
      : "Activate service probe, button";
  const identity =
    platform === "android"
      ? {
          id: "R58M12345678",
          name: "Pixel 8",
          model: "Pixel 8",
          serial: "R58M12345678",
          state: "device",
        }
      : {
          id: "00008150-001E43AE2688401C",
          name: "zc的iPhone",
          model: "iPhone Air (iPhone18,4)",
          serial: "DN7XGTDWMH",
          state: "connected",
          coreDeviceId: "D008FD1C-6A08-51B9-9355-7AFB76E39D4A",
        };
  const os =
    platform === "android"
      ? {
          version: "14",
          apiLevel: "34",
          build: "google/sdk_gphone64_arm64/emu64a:14/UE1A.230829.050/12077443:userdebug/dev-keys",
        }
      : { version: "26.3.1", build: "23D8133" };
  const screenReader =
    platform === "android"
      ? {
          name: "TalkBack",
          service:
            "com.google.android.marvin.talkback/com.google.android.marvin.talkback.TalkBackService",
          version: "14.2.0.618048417",
          active: true,
        }
      : {
          name: "iOS VoiceOver",
          service: "com.apple.VoiceOver",
          version: "26.3.1",
          active: true,
        };
  const inventoryArtifact = writeArtifact(
    root,
    `artifacts/accessibility/mobile/${platform}/inventory-summary.json`,
    `${JSON.stringify({ kind: "fixture-inventory" })}\n`,
  );
  const commandArtifact = writeArtifact(
    root,
    `artifacts/accessibility/mobile/${platform}/inventory-command.txt`,
    `${platform} inventory output\n`,
  );
  const captureArtifact = writeArtifact(
    root,
    `artifacts/accessibility/mobile/${platform}/screen-reader-session.json`,
    `${JSON.stringify({ spokenText })}\n`,
  );

  record.status = "passed";
  record.deviceKind = "physical";
  record.physicalDeviceClaim = true;
  record.deviceIdentity = identity;
  record.os = os;
  record.screenReader = screenReader;
  record.semanticsEvidence = null;
  record.inventory = {
    kind: "live-device-inventory",
    observedAt: "2026-12-06T12:00:00Z",
    host: "fixture-host",
    artifact: inventoryArtifact.artifact,
    artifactSha256: inventoryArtifact.artifactSha256,
    commands: [
      {
        id: "fixture-inventory",
        command: "fixture inventory command",
        startedAt: "2026-12-06T11:59:59Z",
        endedAt: "2026-12-06T12:00:00Z",
        exitCode: 0,
        output: `${platform} inventory output\n`,
        outputSha256: commandArtifact.artifactSha256,
        artifact: commandArtifact.artifact,
      },
    ],
    onlinePhysicalDevices: [
      {
        id: identity.id,
        platform,
        name: identity.name,
        model: identity.model,
        serial: identity.serial,
        state: identity.state,
        os: os.version,
        transport: platform === "android" ? "usb" : "coredevice",
      },
    ],
    observedDeviceKinds: ["physical"],
    summary: "A matching physical device was online for the fixture session.",
  };
  record.session = {
    navigation: [
      {
        action: "screen-reader-next",
        target: "Activate service probe",
        result: "spoken",
        spokenText,
      },
    ],
    spokenOutput: [spokenText],
    observations: [
      "The screen reader was active and the navigation result was observed.",
    ],
    capture: {
      method: "fixture-session-capture",
      command: "fixture screen-reader capture command",
      artifact: captureArtifact.artifact,
      artifactSha256: captureArtifact.artifactSha256,
      capturedAt: "2026-12-06T12:30:00Z",
    },
  };
  record.passedMarkers = ["screen-reader:fixture=passed"];
  record.observedMarkers = ["fixture:spoken-navigation=observed"];
  record.unverifiedCapabilities = [];
  record.prerequisites = [];
  record.provenance = {
    producer: "fixture producer",
    commands: [
      "fixture inventory command",
      "fixture screen-reader capture command",
    ],
    artifact: captureArtifact.artifact,
    artifactSha256: captureArtifact.artifactSha256,
    observedAt: "2026-12-06T12:30:00Z",
    commit: "2cf9ba1",
    host: "fixture-host",
  };
  record.reason =
    "A physical device was online and the screen reader spoke the observed navigation target.";
  return { record, root };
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

test("a valid physical record with spoken navigation is accepted", () => {
  const { record, root } = makeValidPhysicalRecord("ios");
  assert.deepEqual(
    validateScreenReaderRecord(record, "record", {
      repoRoot: root,
      verifyArtifacts: true,
    }),
    [],
  );
});

test("emulator identity cannot be relabeled as a physical Android session", () => {
  const { record, root } = makeValidPhysicalRecord("android");
  record.deviceIdentity.serial = "emulator-5554";
  record.deviceIdentity.id = "emulator-5554";
  record.deviceIdentity.model = "sdk_gphone64_arm64";
  record.inventory.onlinePhysicalDevices[0].id = "emulator-5554";
  record.inventory.onlinePhysicalDevices[0].serial = "emulator-5554";
  record.inventory.onlinePhysicalDevices[0].model = "sdk_gphone64_arm64";
  const failures = validateScreenReaderRecord(record, "record", {
    repoRoot: root,
    verifyArtifacts: true,
  });
  assert(
    failures.some(
      failure =>
        failure.includes("physical Android serial/model") &&
        failure.includes("emulator identity"),
    ),
    failures.join("\n"),
  );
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

test("a passed physical record requires active screen reader, session capture, and linked speech", () => {
  const { record, root } = makeValidPhysicalRecord("ios");

  const missingActive = clone(record);
  delete missingActive.screenReader.active;
  assert(
    validateScreenReaderRecord(missingActive, "record", {
      repoRoot: root,
      verifyArtifacts: true,
    }).some(failure => failure.includes("screenReader.active")),
  );

  const missingCapture = clone(record);
  delete missingCapture.session.capture;
  assert(
    validateScreenReaderRecord(missingCapture, "record", {
      repoRoot: root,
      verifyArtifacts: true,
    }).some(failure => failure.includes("session.capture")),
  );

  const missingSpokenText = clone(record);
  delete missingSpokenText.session.navigation[0].spokenText;
  assert(
    validateScreenReaderRecord(missingSpokenText, "record", {
      repoRoot: root,
      verifyArtifacts: true,
    }).some(failure =>
      failure.includes("session.navigation[0].spokenText") &&
      failure.includes("is required when result is spoken"),
    ),
  );

  const unlinkedSpeech = clone(record);
  unlinkedSpeech.session.navigation[0].spokenText = "not in spoken output";
  assert(
    validateScreenReaderRecord(unlinkedSpeech, "record", {
      repoRoot: root,
      verifyArtifacts: true,
    }).some(failure =>
      failure.includes("must link a spokenText value to session.spokenOutput"),
    ),
  );

  const missingHash = clone(record);
  delete missingHash.provenance.artifactSha256;
  assert(
    validateScreenReaderRecord(missingHash, "record", {
      repoRoot: root,
      verifyArtifacts: true,
    }).some(failure => failure.includes("provenance.artifactSha256")),
  );

  const directoryArtifact = clone(record);
  directoryArtifact.provenance.artifact = "artifacts/accessibility/mobile/ios/";
  assert(
    validateScreenReaderRecord(directoryArtifact, "record", {
      repoRoot: root,
      verifyArtifacts: true,
    }).some(failure => failure.includes("must cite a file with a SHA-256")),
  );
});

test("blocked records cannot contain online physical devices or omit inventory", () => {
  const onlineDeviceRecord = recordById("ios-physical-voiceover");
  onlineDeviceRecord.inventory.onlinePhysicalDevices = [
    {
      id: onlineDeviceRecord.deviceIdentity.id,
      platform: "ios",
      state: "available",
    },
  ];
  assert(
    validateScreenReaderRecord(onlineDeviceRecord, "record").some(failure =>
      failure.includes("onlinePhysicalDevices") &&
      failure.includes("cannot contain an online physical device"),
    ),
  );

  const noInventoryRecord = recordById("ios-physical-voiceover");
  noInventoryRecord.inventory = null;
  assert(
    validateScreenReaderRecord(noInventoryRecord, "record").some(failure =>
      failure.includes("inventory") &&
      failure.includes("is required for a blocked record"),
    ),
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
  record.screenReader.active = true;
  record.screenReader.service = "com.apple.VoiceOver";
  record.screenReader.version = "26.3";
  record.semanticsEvidence.status = "passed";
  record.passedMarkers = ["screen-reader:voiceover=passed"];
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

test("schema v1 is rejected", () => {
  const oldCatalog = clone(catalog);
  oldCatalog.schemaVersion = 1;
  assert(
    validateCatalog(oldCatalog).some(failure =>
      failure.includes("catalog.schemaVersion") &&
      failure.includes("must be 2"),
    ),
  );
});

test("producer refuses a passed descriptor without navigation or spoken output", () => {
  const root = makeTemp();
  const descriptorPath = join(root, "descriptor.json");
  const catalogCopy = join(root, "catalog.json");
  const original = readJson(catalogPath);
  writeFileSync(catalogCopy, `${JSON.stringify(original, null, 2)}\n`);
  const { record } = makeValidPhysicalRecord("ios");
  record.session.navigation = [];
  record.session.spokenOutput = [];
  writeFileSync(descriptorPath, `${JSON.stringify(record, null, 2)}\n`);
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
      "2026-12-06T12:30:00Z",
    ],
    { encoding: "utf8" },
  );
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /actual screen-reader navigation/);
  assert.match(result.stderr, /actual spoken output/);
  const afterFailure = readJson(catalogCopy);
  assert.deepEqual(afterFailure, original);
});

test("producer records a valid passed physical descriptor", () => {
  const root = makeTemp();
  const descriptorPath = join(root, "descriptor.json");
  const catalogCopy = join(root, "catalog.json");
  writeFileSync(catalogCopy, `${JSON.stringify(catalog, null, 2)}\n`);
  const { record } = makeValidPhysicalRecord("ios");
  writeFileSync(descriptorPath, `${JSON.stringify(record, null, 2)}\n`);
  const result = spawnSync(
    process.execPath,
    [
      producer,
      "--descriptor",
      descriptorPath,
      "--catalog",
      catalogCopy,
      "--skip-artifact",
    ],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const updated = readJson(catalogCopy);
  assert.deepEqual(validateCatalog(updated), []);
  const updatedRecord = updated.records.find(
    candidate => candidate.id === record.id,
  );
  assert.equal(updatedRecord.status, "passed");
  assert.equal(updatedRecord.physicalDeviceClaim, true);
  assert.equal(updatedRecord.provenance.observedAt, "2026-12-06T12:30:00Z");
});

test("producer records a valid blocked descriptor and keeps the gate closed", () => {
  const root = makeTemp();
  const descriptorPath = join(root, "descriptor.json");
  const catalogCopy = join(root, "catalog.json");
  writeFileSync(catalogCopy, `${JSON.stringify(catalog, null, 2)}\n`);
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
      "2026-12-06T15:05:00Z",
    ],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  const updated = readJson(catalogCopy);
  assert.deepEqual(validateCatalog(updated), []);
  const updatedRecord = updated.records.find(
    candidate => candidate.id === "android-physical-talkback",
  );
  assert.equal(updatedRecord.provenance.observedAt, descriptor.inventory.observedAt);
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

test("producer snapshot write does not overwrite a cited inventory artifact", () => {
  const root = makeTemp();
  const descriptorPath = join(root, "descriptor.json");
  const catalogCopy = join(root, "catalog.json");
  const inventoryPath = join(root, "inventory-summary.json");
  const inventoryText = `${JSON.stringify({ kind: "fixture-inventory" })}\n`;
  writeFileSync(inventoryPath, inventoryText);
  writeFileSync(catalogCopy, `${JSON.stringify(catalog, null, 2)}\n`);
  const descriptor = recordById("android-physical-talkback");
  descriptor.inventory.artifact = inventoryPath;
  descriptor.inventory.artifactSha256 = sha256(inventoryText);
  descriptor.provenance.artifact = inventoryPath;
  descriptor.provenance.artifactSha256 = sha256(inventoryText);
  writeFileSync(descriptorPath, `${JSON.stringify(descriptor, null, 2)}\n`);
  const result = spawnSync(
    process.execPath,
    [
      producer,
      "--descriptor",
      descriptorPath,
      "--catalog",
      catalogCopy,
    ],
    { encoding: "utf8" },
  );
  assert.equal(result.status, 0, result.stderr);
  assert.equal(readFileSync(inventoryPath, "utf8"), inventoryText);
  assert.equal(
    readFileSync(join(root, "inventory-summary-screen-reader-record.json"), "utf8").length > 0,
    true,
  );
});
