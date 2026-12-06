#!/usr/bin/env node

import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const DEFAULT_REPO_ROOT = resolve(fileURLToPath(new URL("..", import.meta.url)));
const CATALOG_PATH = "checks/accessibility-mobile-screen-reader.json";
const CATALOG_SCHEMA_VERSION = 2;
const PLATFORMS = ["android", "ios", "harmonyos"];
const STATUSES = new Set(["passed", "partial", "blocked"]);
const DEVICE_KINDS = new Set(["physical", "emulator", "simulator", "unknown"]);
const SEMANTICS_STATUSES = new Set(["passed", "partial", "blocked", "documented"]);
const NAVIGATION_RESULTS = new Set([
  "spoken",
  "focused",
  "activated",
  "observed",
  "rejected",
  "failed",
  "blocked",
]);
const ONLINE_DEVICE_STATES = new Set([
  "device",
  "connected",
  "booted",
  "online",
  "available",
]);
const SHA256_PATTERN = /^[a-f0-9]{64}$/;
const SEMANTICS_RELATION = "separate-from-screen-reader";
const INVENTORY_FIELDS = [
  "kind",
  "observedAt",
  "host",
  "artifact",
  "artifactSha256",
  "commands",
  "onlinePhysicalDevices",
  "observedDeviceKinds",
  "devices",
  "codesigning",
  "summary",
];
const INVENTORY_COMMAND_FIELDS = [
  "id",
  "command",
  "startedAt",
  "endedAt",
  "exitCode",
  "output",
  "outputSha256",
  "artifact",
];
const ONLINE_DEVICE_FIELDS = [
  "id",
  "platform",
  "name",
  "model",
  "serial",
  "state",
  "os",
  "transport",
];
const CAPTURE_FIELDS = [
  "method",
  "command",
  "artifact",
  "artifactSha256",
  "capturedAt",
];
const RECORD_FIELDS = [
  "id",
  "platform",
  "status",
  "deviceKind",
  "deviceIdentity",
  "os",
  "screenReader",
  "semanticsEvidence",
  "inventory",
  "session",
  "passedMarkers",
  "observedMarkers",
  "unverifiedCapabilities",
  "prerequisites",
  "provenance",
  "reason",
  "physicalDeviceClaim",
];
const PLATFORM_SUMMARY_FIELDS = [
  "recordId",
  "relatedRecordIds",
  "status",
  "deviceKind",
  "physicalDeviceClaim",
  "semanticsEvidence",
  "artifact",
  "artifactSha256",
  "observedAt",
  "reason",
];

const isObject = value =>
  typeof value === "object" && value !== null && !Array.isArray(value);

const isNonEmptyString = value =>
  typeof value === "string" && value.trim().length > 0;

const isActionableString = (value, minimumLength = 1) =>
  isNonEmptyString(value) &&
  value.trim().length >= minimumLength &&
  !["unknown", "none", "n/a", "todo", "tbd"].includes(
    value.trim().toLowerCase(),
  );

const isIsoTimestamp = value => {
  if (
    typeof value !== "string" ||
    !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(value)
  ) {
    return false;
  }
  return !Number.isNaN(Date.parse(value));
};

const isCommit = value =>
  typeof value === "string" && /^[0-9a-f]{7,40}$/.test(value);

const isSha256 = value =>
  typeof value === "string" && SHA256_PATTERN.test(value);

const isArtifactPath = value =>
  isNonEmptyString(value) && !value.trim().endsWith("/");

const sha256File = path =>
  createHash("sha256").update(readFileSync(path)).digest("hex");

const push = (failures, path, message) => {
  failures.push(`${path}: ${message}`);
};

const verifyArtifactFile = (
  artifact,
  expectedSha256,
  path,
  failures,
  options = {},
) => {
  if (!options.verifyArtifacts) return;
  if (!isArtifactPath(artifact)) {
    push(failures, path, "must cite a file, not a directory, when verifying artifacts");
    return;
  }
  const absolute = resolve(options.repoRoot ?? DEFAULT_REPO_ROOT, artifact);
  if (!existsSync(absolute)) {
    push(failures, path, `does not exist at ${artifact}`);
    return;
  }
  if (!isSha256(expectedSha256) || sha256File(absolute) !== expectedSha256) {
    push(failures, path, `sha256 does not match ${artifact}`);
  }
};

const validateObjectKeys = (value, path, allowedKeys, failures) => {
  for (const key of Object.keys(value)) {
    if (!allowedKeys.includes(key)) {
      push(failures, path, `contains unsupported field ${key}`);
    }
  }
};

const validateStringArray = (
  value,
  path,
  failures,
  { nonEmpty = false, unique = true } = {},
) => {
  if (!Array.isArray(value)) {
    push(failures, path, "must be an array of non-empty strings");
    return [];
  }
  if (nonEmpty && value.length === 0) {
    push(failures, path, "must not be empty");
  }
  const seen = new Set();
  for (const [index, item] of value.entries()) {
    if (!isNonEmptyString(item)) {
      push(failures, `${path}[${index}]`, "must be a non-empty string");
      continue;
    }
    if (unique && seen.has(item)) {
      push(failures, path, `contains duplicate value ${JSON.stringify(item)}`);
    }
    seen.add(item);
  }
  return value.filter(isNonEmptyString);
};

const validateDeviceIdentity = (identity, path, record, failures) => {
  if (identity === null) {
    if (record.status === "passed") {
      push(failures, path, "is required for a passed screen-reader session");
    }
    if (record.deviceKind !== "unknown") {
      push(
        failures,
        path,
        `must identify the observed ${record.deviceKind} device`,
      );
    }
    return;
  }
  if (!isObject(identity)) {
    push(failures, path, "must be an object or null");
    return;
  }
  validateObjectKeys(
    identity,
    path,
    ["id", "name", "model", "serial", "state", "coreDeviceId", "hostname"],
    failures,
  );
  for (const field of ["id", "name", "model", "serial", "state"]) {
    if (!isNonEmptyString(identity[field])) {
      push(failures, `${path}.${field}`, "must not be empty");
    }
  }
  for (const field of ["coreDeviceId", "hostname"]) {
    if (identity[field] !== undefined && !isNonEmptyString(identity[field])) {
      push(failures, `${path}.${field}`, "must not be empty when present");
    }
  }
  if (record.status === "passed" && !ONLINE_DEVICE_STATES.has(identity.state)) {
    push(
      failures,
      `${path}.state`,
      `must be online for a passed session (found ${identity.state ?? "<missing>"})`,
    );
  }
  if (record.status === "passed" && record.deviceKind === "physical") {
    if (
      record.platform === "android" &&
      (/^emulator-/.test(identity.serial) ||
        /sdk_gphone|emu64|avd/i.test(identity.model))
    ) {
      push(
        failures,
        path,
        "must identify a physical Android serial/model; emulator identity cannot satisfy the physical gate",
      );
    }
    if (record.platform === "ios" && !isNonEmptyString(identity.coreDeviceId)) {
      push(
        failures,
        `${path}.coreDeviceId`,
        "is required to identify a physical iOS device",
      );
    }
    if (
      record.platform === "harmonyos" &&
      !isNonEmptyString(identity.serial) &&
      !isNonEmptyString(identity.hostname)
    ) {
      push(
        failures,
        path,
        "must include a serial or hostname for a physical HarmonyOS target",
      );
    }
  }
};

const validateOs = (os, path, record, failures) => {
  if (os === null) {
    if (record.status === "passed") {
      push(failures, path, "is required for a passed screen-reader session");
    }
    if (record.deviceKind !== "unknown") {
      push(failures, path, `must record the ${record.deviceKind} OS/build`);
    }
    return;
  }
  if (!isObject(os)) {
    push(failures, path, "must be an object or null");
    return;
  }
  validateObjectKeys(os, path, ["version", "apiLevel", "build"], failures);
  if (!isActionableString(os.version)) {
    push(failures, `${path}.version`, "must be a concrete OS version");
  }
  if (os.apiLevel !== undefined && !isNonEmptyString(String(os.apiLevel))) {
    push(failures, `${path}.apiLevel`, "must not be empty when present");
  }
  if (os.build !== undefined && !isNonEmptyString(os.build)) {
    push(failures, `${path}.build`, "must not be empty when present");
  }
  if (
    record.status === "passed" &&
    record.deviceKind === "physical" &&
    !isNonEmptyString(os.build)
  ) {
    push(
      failures,
      `${path}.build`,
      "is required for a passed physical session",
    );
  }
};

const validateScreenReader = (screenReader, path, record, failures) => {
  if (!isObject(screenReader)) {
    push(failures, path, "must be an object naming the screen reader");
    return;
  }
  validateObjectKeys(
    screenReader,
    path,
    ["name", "service", "version", "versionCode", "active"],
    failures,
  );
  if (!isNonEmptyString(screenReader.name)) {
    push(failures, `${path}.name`, "must not be empty");
  } else {
    if (
      record.platform === "android" &&
      !/talkback/i.test(screenReader.name)
    ) {
      push(failures, `${path}.name`, "must name TalkBack for Android evidence");
    }
    if (
      record.platform === "ios" &&
      !/voiceover/i.test(screenReader.name)
    ) {
      push(
        failures,
        `${path}.name`,
        "must name iOS VoiceOver for iOS evidence",
      );
    }
    if (
      record.platform === "harmonyos" &&
      !/screen reader/i.test(screenReader.name)
    ) {
      push(
        failures,
        `${path}.name`,
        "must name a HarmonyOS screen reader",
      );
    }
  }
  for (const field of ["service", "version", "versionCode"]) {
    if (
      screenReader[field] !== undefined &&
      !isNonEmptyString(String(screenReader[field]))
    ) {
      push(failures, `${path}.${field}`, "must not be empty when present");
    }
  }
  if (record.status === "passed") {
    if (screenReader.active !== true) {
      push(
        failures,
        `${path}.active`,
        "must be true for a passed screen-reader session",
      );
    }
    for (const field of ["service", "version"]) {
      if (!isNonEmptyString(String(screenReader[field] ?? ""))) {
        push(
          failures,
          `${path}.${field}`,
          "is required for a passed screen-reader session",
        );
      }
    }
  } else if (typeof screenReader.active !== "boolean") {
    push(failures, `${path}.active`, "must record whether the screen reader was active");
  } else if (record.status === "blocked" && screenReader.active !== false) {
    push(failures, `${path}.active`, "must be false for a blocked session");
  }
};

const validateSemanticsEvidence = (evidence, path, failures) => {
  if (!isObject(evidence)) {
    push(failures, path, "must be an object");
    return;
  }
  validateObjectKeys(
    evidence,
    path,
    ["kind", "status", "artifact", "note", "relation", "level"],
    failures,
  );
  for (const field of ["kind", "artifact", "note"]) {
    if (!isNonEmptyString(evidence[field])) {
      push(failures, `${path}.${field}`, "must not be empty");
    }
  }
  if (!SEMANTICS_STATUSES.has(evidence.status)) {
    push(
      failures,
      `${path}.status`,
      "must be passed, partial, blocked, or documented",
    );
  }
  if (evidence.relation !== SEMANTICS_RELATION) {
    push(failures, `${path}.relation`, `must be ${SEMANTICS_RELATION}`);
  }
  if (evidence.level !== "L2") {
    push(
      failures,
      `${path}.level`,
      "must be L2; semantics evidence cannot populate L3 spoken output",
    );
  }
};

const validateNavigation = (navigation, path, failures) => {
  if (!Array.isArray(navigation)) {
    push(failures, path, "must be an array of navigation observations");
    return [];
  }
  for (const [index, entry] of navigation.entries()) {
    const entryPath = `${path}[${index}]`;
    if (!isObject(entry)) {
      push(failures, entryPath, "must be an object");
      continue;
    }
    validateObjectKeys(
      entry,
      entryPath,
      ["action", "target", "result", "note", "spokenText"],
      failures,
    );
    for (const field of ["action", "target", "result"]) {
      if (!isNonEmptyString(entry[field])) {
        push(failures, `${entryPath}.${field}`, "must not be empty");
      }
    }
    if (!NAVIGATION_RESULTS.has(entry.result)) {
      push(
        failures,
        `${entryPath}.result`,
        "must be spoken, focused, activated, observed, rejected, failed, or blocked",
      );
    }
    if (entry.result === "spoken" && !isActionableString(entry.spokenText, 2)) {
      push(
        failures,
        `${entryPath}.spokenText`,
        "is required when result is spoken",
      );
    }
    if (
      entry.spokenText !== undefined &&
      !isNonEmptyString(entry.spokenText)
    ) {
      push(
        failures,
        `${entryPath}.spokenText`,
        "must not be empty when present",
      );
    }
    if (entry.note !== undefined && !isNonEmptyString(entry.note)) {
      push(failures, `${entryPath}.note`, "must not be empty when present");
    }
  }
  return navigation.filter(isObject);
};

const validatePrerequisites = (prerequisites, path, record, failures) => {
  if (!Array.isArray(prerequisites)) {
    push(failures, path, "must be an array of exact prerequisite steps");
    return;
  }
  if (record.status === "blocked" && prerequisites.length === 0) {
    push(
      failures,
      path,
      "must contain exact reproducible prerequisites for a blocked session",
    );
  }
  if (record.status === "passed" && prerequisites.length > 0) {
    push(failures, path, "must be empty for a passed session");
  }
  for (const [index, prerequisite] of prerequisites.entries()) {
    const entryPath = `${path}[${index}]`;
    if (!isObject(prerequisite)) {
      push(failures, entryPath, "must be an object");
      continue;
    }
    validateObjectKeys(prerequisite, entryPath, ["step", "command"], failures);
    if (!isActionableString(prerequisite.step, 12)) {
      push(failures, `${entryPath}.step`, "must be an actionable step");
    }
    if (!isActionableString(prerequisite.command, 3)) {
      push(failures, `${entryPath}.command`, "must be an exact command");
    }
  }
};

const validateInventory = (
  inventory,
  path,
  record,
  failures,
  options,
) => {
  if (inventory === null) {
    if (record.status === "blocked") {
      push(
        failures,
        path,
        "is required for a blocked record; cite the live inventory run that established the boundary",
      );
    }
    if (record.status === "passed" && record.deviceKind === "physical") {
      push(
        failures,
        path,
        "is required for a passed physical session",
      );
    }
    return;
  }
  if (!isObject(inventory)) {
    push(failures, path, "must be an object or null");
    return;
  }
  validateObjectKeys(inventory, path, INVENTORY_FIELDS, failures);
  for (const field of [
    "kind",
    "observedAt",
    "host",
    "artifact",
    "artifactSha256",
    "commands",
    "onlinePhysicalDevices",
  ]) {
    if (!Object.hasOwn(inventory, field)) {
      push(failures, path, `is missing required field ${field}`);
    }
  }
  if (inventory.kind !== "live-device-inventory") {
    push(
      failures,
      `${path}.kind`,
      "must be live-device-inventory",
    );
  }
  if (!isIsoTimestamp(inventory.observedAt)) {
    push(failures, `${path}.observedAt`, "must be a real UTC ISO timestamp");
  }
  if (!isNonEmptyString(inventory.host)) {
    push(failures, `${path}.host`, "must not be empty");
  }
  if (!isArtifactPath(inventory.artifact)) {
    push(
      failures,
      `${path}.artifact`,
      "must cite an inventory summary file, not a directory",
    );
  }
  if (!isSha256(inventory.artifactSha256)) {
    push(failures, `${path}.artifactSha256`, "must be a lowercase SHA-256 digest");
  } else {
    verifyArtifactFile(
      inventory.artifact,
      inventory.artifactSha256,
      `${path}.artifactSha256`,
      failures,
      options,
    );
  }
  if (!Array.isArray(inventory.commands) || inventory.commands.length === 0) {
    push(failures, `${path}.commands`, "must contain exact inventory commands");
  } else {
    for (const [index, command] of inventory.commands.entries()) {
      const commandPath = `${path}.commands[${index}]`;
      if (!isObject(command)) {
        push(failures, commandPath, "must be an object");
        continue;
      }
      validateObjectKeys(command, commandPath, INVENTORY_COMMAND_FIELDS, failures);
      for (const field of [
        "id",
        "command",
        "startedAt",
        "endedAt",
        "exitCode",
        "outputSha256",
        "artifact",
      ]) {
        if (!Object.hasOwn(command, field)) {
          push(failures, commandPath, `is missing required field ${field}`);
        }
      }
      if (!isActionableString(command.id, 2)) {
        push(failures, `${commandPath}.id`, "must not be empty");
      }
      if (!isActionableString(command.command, 3)) {
        push(failures, `${commandPath}.command`, "must be an exact command");
      }
      if (!isIsoTimestamp(command.startedAt)) {
        push(failures, `${commandPath}.startedAt`, "must be a real UTC ISO timestamp");
      }
      if (!isIsoTimestamp(command.endedAt)) {
        push(failures, `${commandPath}.endedAt`, "must be a real UTC ISO timestamp");
      }
      if (!Number.isInteger(command.exitCode)) {
        push(failures, `${commandPath}.exitCode`, "must be an integer exit code");
      }
      if (!isSha256(command.outputSha256)) {
        push(failures, `${commandPath}.outputSha256`, "must be a lowercase SHA-256 digest");
      }
      if (!isArtifactPath(command.artifact)) {
        push(failures, `${commandPath}.artifact`, "must cite a captured output file");
      }
      if (command.output !== undefined && typeof command.output !== "string") {
        push(failures, `${commandPath}.output`, "must be a string when present");
      }
      if (isSha256(command.outputSha256)) {
        verifyArtifactFile(
          command.artifact,
          command.outputSha256,
          `${commandPath}.artifact`,
          failures,
          options,
        );
      }
    }
  }
  if (!Array.isArray(inventory.onlinePhysicalDevices)) {
    push(
      failures,
      `${path}.onlinePhysicalDevices`,
      "must be an array of online physical devices",
    );
  } else {
    for (const [index, device] of inventory.onlinePhysicalDevices.entries()) {
      const devicePath = `${path}.onlinePhysicalDevices[${index}]`;
      if (!isObject(device)) {
        push(failures, devicePath, "must be an object");
        continue;
      }
      validateObjectKeys(device, devicePath, ONLINE_DEVICE_FIELDS, failures);
      for (const field of ["id", "platform", "state"]) {
        if (!isNonEmptyString(device[field])) {
          push(failures, `${devicePath}.${field}`, "must not be empty");
        }
      }
      if (!PLATFORMS.includes(device.platform)) {
        push(failures, `${devicePath}.platform`, "must be a supported platform");
      }
      if (!ONLINE_DEVICE_STATES.has(device.state)) {
        push(
          failures,
          `${devicePath}.state`,
          "must be online; offline devices belong in commands output, not onlinePhysicalDevices",
        );
      }
      for (const field of ["name", "model", "serial", "os", "transport"]) {
        if (device[field] !== undefined && !isNonEmptyString(device[field])) {
          push(failures, `${devicePath}.${field}`, "must not be empty when present");
        }
      }
    }
  }
  if (inventory.observedDeviceKinds !== undefined) {
    if (!Array.isArray(inventory.observedDeviceKinds)) {
      push(failures, `${path}.observedDeviceKinds`, "must be an array");
    } else {
      for (const [index, kind] of inventory.observedDeviceKinds.entries()) {
        if (!DEVICE_KINDS.has(kind)) {
          push(
            failures,
            `${path}.observedDeviceKinds[${index}]`,
            "must be physical, emulator, simulator, or unknown",
          );
        }
      }
    }
  }
  if (inventory.devices !== undefined && !Array.isArray(inventory.devices)) {
    push(failures, `${path}.devices`, "must be an array when present");
  }
  if (inventory.codesigning !== undefined) {
    if (!isObject(inventory.codesigning)) {
      push(failures, `${path}.codesigning`, "must be an object when present");
    } else {
      for (const [key, value] of Object.entries(inventory.codesigning)) {
        if (!["identities", "provisioningProfiles"].includes(key)) {
          push(failures, `${path}.codesigning`, `contains unsupported field ${key}`);
        } else if (!Number.isInteger(value) || value < 0) {
          push(failures, `${path}.codesigning.${key}`, "must be a non-negative integer");
        }
      }
    }
  }
  if (inventory.summary !== undefined && !isNonEmptyString(inventory.summary)) {
    push(failures, `${path}.summary`, "must not be empty when present");
  }

  const onlineDevices = Array.isArray(inventory.onlinePhysicalDevices)
    ? inventory.onlinePhysicalDevices.filter(isObject)
    : [];
  if (record.status === "blocked" && onlineDevices.length > 0) {
    push(
      failures,
      `${path}.onlinePhysicalDevices`,
      "cannot contain an online physical device while the session status is blocked",
    );
  }
  if (
    record.status === "blocked" &&
    record.provenance?.observedAt !== inventory.observedAt
  ) {
    push(
      failures,
      `${path}.observedAt`,
      "must match provenance.observedAt for a blocked record",
    );
  }
  if (record.status === "passed" && record.deviceKind === "physical") {
    const identity = record.deviceIdentity;
    if (!isObject(identity)) {
      push(
        failures,
        `${path}.onlinePhysicalDevices`,
        "is required to prove the passed physical identity",
      );
    } else if (
      !onlineDevices.some(device =>
        device.id === identity.id ||
        (isNonEmptyString(device.serial) && device.serial === identity.serial))
    ) {
      push(
        failures,
        `${path}.onlinePhysicalDevices`,
        "must include the passed physical device identity",
      );
    }
  }
};

const validateCapture = (capture, path, record, failures, options) => {
  if (!isObject(capture)) {
    push(failures, path, "must be an object");
    return;
  }
  validateObjectKeys(capture, path, CAPTURE_FIELDS, failures);
  for (const field of CAPTURE_FIELDS) {
    if (!Object.hasOwn(capture, field)) {
      push(failures, path, `is missing required field ${field}`);
    }
  }
  if (!isActionableString(capture.method, 3)) {
    push(failures, `${path}.method`, "must name the capture method");
  }
  if (!isActionableString(capture.command, 3)) {
    push(failures, `${path}.command`, "must be the exact capture command");
  }
  if (!isArtifactPath(capture.artifact)) {
    push(failures, `${path}.artifact`, "must cite a captured session artifact file");
  }
  if (!isSha256(capture.artifactSha256)) {
    push(failures, `${path}.artifactSha256`, "must be a lowercase SHA-256 digest");
  } else {
    verifyArtifactFile(
      capture.artifact,
      capture.artifactSha256,
      `${path}.artifactSha256`,
      failures,
      options,
    );
  }
  if (!isIsoTimestamp(capture.capturedAt)) {
    push(failures, `${path}.capturedAt`, "must be a real UTC ISO timestamp");
  }
  if (
    record.semanticsEvidence &&
    capture.artifact === record.semanticsEvidence.artifact
  ) {
    push(
      failures,
      `${path}.artifact`,
      "must be a screen-reader session artifact distinct from semantics-only evidence",
    );
  }
};

const validateProvenance = (
  provenance,
  path,
  record,
  failures,
  options = {},
) => {
  if (!isObject(provenance)) {
    push(failures, path, "must be an object");
    return;
  }
  validateObjectKeys(
    provenance,
    path,
    [
      "producer",
      "command",
      "commands",
      "artifact",
      "artifactSha256",
      "observedAt",
      "commit",
      "host",
    ],
    failures,
  );
  for (const field of ["producer", "artifact", "host"]) {
    if (!isNonEmptyString(provenance[field])) {
      push(failures, `${path}.${field}`, "must not be empty");
    }
  }
  if (provenance.command !== undefined && !isNonEmptyString(provenance.command)) {
    push(failures, `${path}.command`, "must not be empty when present");
  }
  if (provenance.commands !== undefined) {
    const commands = validateStringArray(
      provenance.commands,
      `${path}.commands`,
      failures,
      { nonEmpty: true },
    );
    for (const [index, command] of commands.entries()) {
      if (!isActionableString(command, 3)) {
        push(failures, `${path}.commands[${index}]`, "must be an exact command");
      }
    }
  }
  if (
    ["passed", "blocked"].includes(record.status) &&
    !Array.isArray(provenance.commands)
  ) {
    push(
      failures,
      `${path}.commands`,
      "must list the exact commands that produced a passed or blocked record",
    );
  }
  if (!isIsoTimestamp(provenance.observedAt)) {
    push(failures, `${path}.observedAt`, "must be a real UTC ISO timestamp");
  }
  if (!isCommit(provenance.commit)) {
    push(failures, `${path}.commit`, "must be a 7-40 character git sha");
  }
  if (
    record.status === "passed" &&
    record.semanticsEvidence &&
    provenance.artifact === record.semanticsEvidence.artifact
  ) {
    push(
      failures,
      `${path}.artifact`,
      "must cite a screen-reader session artifact distinct from semantics-only evidence",
    );
  }
  if (
    ["passed", "blocked"].includes(record.status) &&
    !isArtifactPath(provenance.artifact)
  ) {
    push(
      failures,
      `${path}.artifact`,
      "must cite a file with a SHA-256, not a directory",
    );
  }
  if (["passed", "blocked"].includes(record.status)) {
    if (!isSha256(provenance.artifactSha256)) {
      push(
        failures,
        `${path}.artifactSha256`,
        "must be a lowercase SHA-256 digest for a passed or blocked record",
      );
    } else {
      verifyArtifactFile(
        provenance.artifact,
        provenance.artifactSha256,
        `${path}.artifactSha256`,
        failures,
        options,
      );
    }
  }
  if (record.status === "blocked" && isObject(record.inventory)) {
    if (provenance.artifact !== record.inventory.artifact) {
      push(
        failures,
        `${path}.artifact`,
        "must match inventory.artifact for a blocked record",
      );
    }
    if (provenance.artifactSha256 !== record.inventory.artifactSha256) {
      push(
        failures,
        `${path}.artifactSha256`,
        "must match inventory.artifactSha256 for a blocked record",
      );
    }
    if (provenance.observedAt !== record.inventory.observedAt) {
      push(
        failures,
        `${path}.observedAt`,
        "must match inventory.observedAt for a blocked record",
      );
    }
  }
  if (
    record.status === "passed" &&
    record.deviceKind === "physical"
  ) {
    if (!isObject(record.session?.capture)) {
      push(
        failures,
        `${path}.artifact`,
        "cannot claim a passed physical session without session.capture provenance",
      );
    } else {
      if (record.session.capture.artifact !== provenance.artifact) {
        push(
          failures,
          `${path}.artifact`,
          "must match session.capture.artifact for a passed physical session",
        );
      }
      if (
        record.session.capture.artifactSha256 !== provenance.artifactSha256
      ) {
        push(
          failures,
          `${path}.artifactSha256`,
          "must match session.capture.artifactSha256 for a passed physical session",
        );
      }
      if (record.session.capture.capturedAt !== provenance.observedAt) {
        push(
          failures,
          `${path}.observedAt`,
          "must match session.capture.capturedAt for a passed physical session",
        );
      }
    }
  }
};

export const validateScreenReaderRecord = (
  record,
  path = "record",
  options = {},
) => {
  const failures = [];
  if (!isObject(record)) return [`${path}: must be a JSON object`];
  validateObjectKeys(record, path, RECORD_FIELDS, failures);
  for (const field of RECORD_FIELDS) {
    if (!Object.hasOwn(record, field)) {
      push(failures, path, `is missing required field ${field}`);
    }
  }
  if (
    typeof record.id !== "string" ||
    !/^[a-z][a-z0-9-]{2,}$/.test(record.id)
  ) {
    push(failures, `${path}.id`, "must use stable kebab-case notation");
  }
  if (!PLATFORMS.includes(record.platform)) {
    push(
      failures,
      `${path}.platform`,
      `must be one of ${PLATFORMS.join(", ")}`,
    );
  }
  if (!STATUSES.has(record.status)) {
    push(failures, `${path}.status`, "must be passed, partial, or blocked");
  }
  if (!DEVICE_KINDS.has(record.deviceKind)) {
    push(
      failures,
      `${path}.deviceKind`,
      "must be physical, emulator, simulator, or unknown",
    );
  }
  if (typeof record.physicalDeviceClaim !== "boolean") {
    push(failures, `${path}.physicalDeviceClaim`, "must be boolean");
  } else if (record.physicalDeviceClaim) {
    if (record.deviceKind !== "physical" || record.status !== "passed") {
      push(
        failures,
        `${path}.physicalDeviceClaim`,
        "can be true only for a passed physical-device session; emulator/simulator evidence cannot satisfy the physical screen-reader gate",
      );
    }
  } else if (record.deviceKind === "physical" && record.status === "passed") {
    push(
      failures,
      `${path}.physicalDeviceClaim`,
      "must be true for a passed physical-device session",
    );
  }
  validateDeviceIdentity(record.deviceIdentity, `${path}.deviceIdentity`, record, failures);
  validateOs(record.os, `${path}.os`, record, failures);
  validateScreenReader(record.screenReader, `${path}.screenReader`, record, failures);
  if (record.semanticsEvidence != null) {
    validateSemanticsEvidence(
      record.semanticsEvidence,
      `${path}.semanticsEvidence`,
      failures,
    );
  }
  if (Object.hasOwn(record, "inventory")) {
    validateInventory(
      record.inventory,
      `${path}.inventory`,
      record,
      failures,
      options,
    );
  }
  if (!isObject(record.session)) {
    push(failures, `${path}.session`, "must be an object");
  } else {
    validateObjectKeys(
      record.session,
      `${path}.session`,
      ["navigation", "spokenOutput", "observations", "capture"],
      failures,
    );
    const navigation = validateNavigation(
      record.session.navigation,
      `${path}.session.navigation`,
      failures,
    );
    const spokenOutput = validateStringArray(
      record.session.spokenOutput,
      `${path}.session.spokenOutput`,
      failures,
    );
    for (const [index, entry] of spokenOutput.entries()) {
      if (!isActionableString(entry, 2)) {
        push(
          failures,
          `${path}.session.spokenOutput[${index}]`,
          "must be actual spoken text, not a placeholder",
        );
      }
    }
    if (!Array.isArray(record.session.observations)) {
      push(
        failures,
        `${path}.session.observations`,
        "must be an array of non-empty strings",
      );
    } else {
      validateStringArray(
        record.session.observations,
        `${path}.session.observations`,
        failures,
      );
    }
    if (record.status === "passed") {
      if (navigation.length === 0) {
        push(
          failures,
          `${path}.session.navigation`,
          "must record actual screen-reader navigation for a passed session",
        );
      } else if (
        !navigation.some(entry =>
          ["spoken", "focused", "activated"].includes(entry.result),
        )
      ) {
        push(
          failures,
          `${path}.session.navigation`,
          "must include a spoken, focused, or activated navigation step",
        );
      }
      const spokenNavigation = navigation.filter(
        entry => entry.result === "spoken",
      );
      if (spokenNavigation.length === 0) {
        push(
          failures,
          `${path}.session.navigation`,
          "must include an actual spoken navigation step for L3 evidence",
        );
      } else if (
        !spokenNavigation.some(entry =>
          spokenOutput.includes(entry.spokenText))
      ) {
        push(
          failures,
          `${path}.session.navigation`,
          "must link a spokenText value to session.spokenOutput",
        );
      }
      if (spokenOutput.length === 0) {
        push(
          failures,
          `${path}.session.spokenOutput`,
          "must record actual spoken output for a passed session",
        );
      }
      if (!isObject(record.session.capture)) {
        push(
          failures,
          `${path}.session.capture`,
          "must record the screen-reader session capture provenance for a passed session",
        );
      } else {
        validateCapture(
          record.session.capture,
          `${path}.session.capture`,
          record,
          failures,
          options,
        );
      }
    }
    if (record.status === "blocked" && navigation.length > 0) {
      push(
        failures,
        `${path}.session.navigation`,
        "must be empty for a blocked session",
      );
    }
    if (record.status === "blocked" && spokenOutput.length > 0) {
      push(
        failures,
        `${path}.session.spokenOutput`,
        "must be empty for a blocked session",
      );
    }
  }
  const passedMarkers = validateStringArray(
    record.passedMarkers,
    `${path}.passedMarkers`,
    failures,
  );
  if (record.status === "passed" && passedMarkers.length === 0) {
    push(
      failures,
      `${path}.passedMarkers`,
      "must contain at least one passed screen-reader marker",
    );
  }
  if (
    record.status === "passed" &&
    passedMarkers.length > 0 &&
    !passedMarkers.some(marker => marker.startsWith("screen-reader:"))
  ) {
    push(
      failures,
      `${path}.passedMarkers`,
      "must include a screen-reader: marker; semantics-only markers cannot satisfy L3",
    );
  }
  if (record.status !== "passed" && passedMarkers.length > 0) {
    push(
      failures,
      `${path}.passedMarkers`,
      "must be empty when status is not passed",
    );
  }
  const observedMarkers = validateStringArray(
    record.observedMarkers,
    `${path}.observedMarkers`,
    failures,
  );
  if (record.status === "partial" && observedMarkers.length === 0) {
    push(
      failures,
      `${path}.observedMarkers`,
      "must record at least one observed marker for partial evidence",
    );
  }
  if (record.status === "blocked" && observedMarkers.length === 0) {
    push(
      failures,
      `${path}.observedMarkers`,
      "must record the observed inventory boundary for blocked evidence",
    );
  }
  validateStringArray(
    record.unverifiedCapabilities,
    `${path}.unverifiedCapabilities`,
    failures,
  );
  validatePrerequisites(record.prerequisites, `${path}.prerequisites`, record, failures);
  validateProvenance(
    record.provenance,
    `${path}.provenance`,
    record,
    failures,
    options,
  );
  if (!isActionableString(record.reason, 20)) {
    push(failures, `${path}.reason`, "must explain the status concretely");
  }
  return failures;
};

export const validateCatalog = (catalog, options = {}) => {
  const failures = [];
  if (!isObject(catalog)) return ["catalog: must be a JSON object"];
  if (catalog.schemaVersion !== CATALOG_SCHEMA_VERSION) {
    push(
      failures,
      "catalog.schemaVersion",
      `must be ${CATALOG_SCHEMA_VERSION}`,
    );
  }
  if (!isNonEmptyString(catalog.description)) {
    push(failures, "catalog.description", "must not be empty");
  }
  const requiredPlatforms = validateStringArray(
    catalog.requiredPlatforms,
    "catalog.requiredPlatforms",
    failures,
    { nonEmpty: true },
  );
  for (const platform of requiredPlatforms) {
    if (!PLATFORMS.includes(platform)) {
      push(
        failures,
        "catalog.requiredPlatforms",
        `contains unsupported platform ${platform}`,
      );
    }
  }
  if (!Array.isArray(catalog.records) || catalog.records.length === 0) {
    push(failures, "catalog.records", "must be a non-empty array");
    return failures;
  }
  const ids = new Set();
  const seenPlatforms = new Set();
  for (const [index, record] of catalog.records.entries()) {
    const path = `catalog.records[${index}]`;
    failures.push(...validateScreenReaderRecord(record, path, options));
    if (isObject(record)) {
      if (ids.has(record.id)) {
        push(failures, "catalog.records", `contains duplicate id ${record.id}`);
      } else {
        ids.add(record.id);
      }
      if (!requiredPlatforms.includes(record.platform)) {
        push(
          failures,
          `${path}.platform`,
          `must be one of the required platforms ${requiredPlatforms.join(", ")}`,
        );
      }
      seenPlatforms.add(record.platform);
    }
  }
  for (const platform of requiredPlatforms) {
    if (!seenPlatforms.has(platform)) {
      push(
        failures,
        "catalog.records",
        `is missing a screen-reader record for ${platform}`,
      );
    }
  }
  return failures;
};

const validatePlatformSemanticsEvidence = (
  evidence,
  path,
  record,
  failures,
) => {
  if (!isObject(evidence)) {
    push(failures, path, "must be an object");
    return;
  }
  validateObjectKeys(
    evidence,
    path,
    ["kind", "status", "artifact", "note", "relation", "level"],
    failures,
  );
  for (const field of ["kind", "artifact", "note", "relation", "level"]) {
    if (!isNonEmptyString(evidence[field])) {
      push(failures, `${path}.${field}`, "must not be empty");
    }
  }
  if (!SEMANTICS_STATUSES.has(evidence.status)) {
    push(
      failures,
      `${path}.status`,
      "must be passed, partial, blocked, or documented",
    );
  }
  if (evidence.relation !== SEMANTICS_RELATION) {
    push(
      failures,
      `${path}.relation`,
      `must be ${SEMANTICS_RELATION}`,
    );
  }
  if (evidence.level !== "L2") {
    push(
      failures,
      `${path}.level`,
      "must be L2; semantics evidence cannot populate L3 spoken output",
    );
  }
  const catalogEvidence = record.semanticsEvidence;
  if (!catalogEvidence) {
    push(
      failures,
      path,
      "has no matching semanticsEvidence record in the catalog",
    );
    return;
  }
  for (const field of ["kind", "status", "artifact", "note", "relation", "level"]) {
    if (evidence[field] !== catalogEvidence[field]) {
      push(
        failures,
        `${path}.${field}`,
        "must match the catalog semanticsEvidence field",
      );
    }
  }
};

const validatePlatformSummary = (
  summary,
  path,
  record,
  recordsById,
  failures,
) => {
  if (!isObject(summary)) {
    push(failures, path, "must be an object");
    return;
  }
  validateObjectKeys(summary, path, PLATFORM_SUMMARY_FIELDS, failures);
  for (const field of [
    "recordId",
    "status",
    "deviceKind",
    "physicalDeviceClaim",
    "artifact",
    "observedAt",
    "reason",
  ]) {
    if (!Object.hasOwn(summary, field)) {
      push(failures, path, `is missing required field ${field}`);
    }
  }
  if (!isNonEmptyString(summary.recordId)) {
    push(failures, `${path}.recordId`, "must not be empty");
  } else if (!recordsById.has(summary.recordId)) {
    push(failures, `${path}.recordId`, "must reference a catalog record");
  }
  if (!STATUSES.has(summary.status)) {
    push(failures, `${path}.status`, "must be passed, partial, or blocked");
  } else if (summary.status !== record.status) {
    push(
      failures,
      `${path}.status`,
      `must match catalog record status ${record.status}`,
    );
  }
  if (!DEVICE_KINDS.has(summary.deviceKind)) {
    push(
      failures,
      `${path}.deviceKind`,
      "must be physical, emulator, simulator, or unknown",
    );
  } else if (summary.deviceKind !== record.deviceKind) {
    push(
      failures,
      `${path}.deviceKind`,
      `must match catalog record deviceKind ${record.deviceKind}`,
    );
  }
  if (record.deviceKind !== "physical" && summary.deviceKind === "physical") {
    push(
      failures,
      `${path}.deviceKind`,
      "cannot relabel emulator/simulator evidence as physical-device evidence",
    );
  }
  if (typeof summary.physicalDeviceClaim !== "boolean") {
    push(failures, `${path}.physicalDeviceClaim`, "must be boolean");
  } else if (summary.physicalDeviceClaim !== record.physicalDeviceClaim) {
    push(
      failures,
      `${path}.physicalDeviceClaim`,
      `must match catalog record physicalDeviceClaim ${record.physicalDeviceClaim}`,
    );
  }
  if (summary.status === "passed" && record.status !== "passed") {
    push(
      failures,
      `${path}.status`,
      "cannot claim a pass for a blocked or partial catalog record",
    );
  }
  if (summary.relatedRecordIds !== undefined) {
    const related = validateStringArray(
      summary.relatedRecordIds,
      `${path}.relatedRecordIds`,
      failures,
      { nonEmpty: true },
    );
    for (const id of related) {
      if (!recordsById.has(id)) {
        push(
          failures,
          `${path}.relatedRecordIds`,
          `references unknown catalog record ${id}`,
        );
      } else if (recordsById.get(id).platform !== record.platform) {
        push(
          failures,
          `${path}.relatedRecordIds`,
          `record ${id} belongs to ${recordsById.get(id).platform}, not ${record.platform}`,
        );
      } else if (id === summary.recordId) {
        push(
          failures,
          `${path}.relatedRecordIds`,
          "must not repeat the primary recordId",
        );
      }
    }
  }
  if (summary.semanticsEvidence !== undefined) {
    validatePlatformSemanticsEvidence(
      summary.semanticsEvidence,
      `${path}.semanticsEvidence`,
      record,
      failures,
    );
  }
  if (!isNonEmptyString(summary.artifact)) {
    push(failures, `${path}.artifact`, "must not be empty");
  } else if (summary.artifact !== record.provenance.artifact) {
    push(
      failures,
      `${path}.artifact`,
      "must match the catalog record provenance.artifact",
    );
  }
  if (summary.artifactSha256 !== undefined) {
    if (!isSha256(summary.artifactSha256)) {
      push(
        failures,
        `${path}.artifactSha256`,
        "must be a lowercase SHA-256 digest when present",
      );
    } else if (summary.artifactSha256 !== record.provenance.artifactSha256) {
      push(
        failures,
        `${path}.artifactSha256`,
        "must match the catalog record provenance.artifactSha256",
      );
    }
  } else if (record.provenance.artifactSha256 !== undefined) {
    push(
      failures,
      `${path}.artifactSha256`,
      "is required when the catalog record cites an artifact SHA-256",
    );
  }
  if (!isIsoTimestamp(summary.observedAt)) {
    push(failures, `${path}.observedAt`, "must be a real UTC ISO timestamp");
  } else if (summary.observedAt !== record.provenance.observedAt) {
    push(
      failures,
      `${path}.observedAt`,
      "must match the catalog record provenance.observedAt",
    );
  }
  if (!isActionableString(summary.reason, 20)) {
    push(failures, `${path}.reason`, "must explain the status concretely");
  }
};

export const validatePlatformBindings = (
  catalog,
  platformRecords,
) => {
  const failures = [];
  const recordsById = new Map(
    (catalog.records ?? []).filter(isObject).map(record => [record.id, record]),
  );
  for (const platform of catalog.requiredPlatforms ?? []) {
    const platformRecord = platformRecords[platform];
    const path = `checks/platforms/${platform}.json.screenReader`;
    if (!isObject(platformRecord)) {
      push(failures, `checks/platforms/${platform}.json`, "must be an object");
      continue;
    }
    if (!isObject(platformRecord.screenReader)) {
      push(failures, path, "must be an object");
      continue;
    }
    const summary = platformRecord.screenReader;
    const record = recordsById.get(summary.recordId);
    if (!record) {
      push(failures, path, "must reference a catalog record");
      continue;
    }
    if (record.platform !== platform) {
      push(
        failures,
        `${path}.recordId`,
        `must reference a ${platform} record, found ${record.platform}`,
      );
      continue;
    }
    validatePlatformSummary(summary, path, record, recordsById, failures);
    const passedPhysical = (catalog.records ?? []).filter(
      candidate =>
        isObject(candidate) &&
        candidate.platform === platform &&
        candidate.deviceKind === "physical" &&
        candidate.status === "passed",
    );
    if (
      passedPhysical.length > 0 &&
      !passedPhysical.some(candidate => candidate.id === summary.recordId)
    ) {
      push(
        failures,
        `${path}.recordId`,
        "must reference a passed physical screen-reader record when one exists",
      );
    }
    if (
      summary.status === "passed" &&
      summary.deviceKind !== "physical" &&
      summary.physicalDeviceClaim
    ) {
      push(
        failures,
        `${path}.physicalDeviceClaim`,
        "must stay false for emulator/simulator passes",
      );
    }
  }
  return failures;
};

const readJson = (root, relativePath) => {
  const path = join(root, relativePath);
  let content;
  try {
    content = readFileSync(path, "utf8");
  } catch (error) {
    throw new Error(`missing required file: ${relativePath}`);
  }
  try {
    return JSON.parse(content);
  } catch (error) {
    throw new Error(`invalid JSON in ${relativePath}: ${error.message}`);
  }
};

const summarizeRecord = record =>
  `${record.id} (${record.status}, ${record.deviceKind})`;

const gateFailureForPlatform = (catalog, platform) => {
  const records = (catalog.records ?? []).filter(
    record => isObject(record) && record.platform === platform,
  );
  const physicalPassed = records.find(
    record => record.deviceKind === "physical" && record.status === "passed",
  );
  if (physicalPassed) return null;
  const blocked = records.filter(record => record.status === "blocked");
  const parts = [
    `screen-reader gate: ${platform} has no passed physical screen-reader session`,
  ];
  if (blocked.length === 0) {
    parts.push("  no blocked physical record with prerequisites exists");
    return parts.join("\n");
  }
  for (const record of blocked) {
    parts.push(`  ${summarizeRecord(record)}: ${record.reason}`);
    for (const prerequisite of record.prerequisites ?? []) {
      parts.push(
        `    - ${prerequisite.step}: ${prerequisite.command}`,
      );
    }
  }
  return parts.join("\n");
};

export const validateRepository = (
  repoRoot = DEFAULT_REPO_ROOT,
  {
    requirePassed = false,
    verifyArtifacts = false,
    platforms = [],
    catalogPath = CATALOG_PATH,
  } = {},
) => {
  const root = resolve(repoRoot);
  const catalog = isObject(catalogPath)
    ? catalogPath
    : (() => {
        const path = resolve(catalogPath);
        const relative = path.startsWith(`${root}/`)
          ? path.slice(root.length + 1)
          : path;
        if (relative === path) {
          return JSON.parse(readFileSync(path, "utf8"));
        }
        return readJson(root, relative);
      })();
  const platformRecords = {};
  for (const platform of catalog.requiredPlatforms ?? []) {
    platformRecords[platform] = readJson(
      root,
      `checks/platforms/${platform}.json`,
    );
  }
  const failures = [
    ...validateCatalog(catalog, { repoRoot: root, verifyArtifacts }),
    ...validatePlatformBindings(catalog, platformRecords),
  ];
  if (failures.length > 0) {
    throw new Error(failures.join("\n"));
  }
  const targets =
    platforms.length > 0 ? platforms : catalog.requiredPlatforms ?? [];
  for (const platform of targets) {
    if (!(catalog.requiredPlatforms ?? []).includes(platform)) {
      throw new Error(`unknown or unrequired platform: ${platform}`);
    }
  }
  if (requirePassed) {
    const gateFailures = [];
    for (const platform of targets) {
      const failure = gateFailureForPlatform(catalog, platform);
      if (failure) gateFailures.push(failure);
    }
    if (gateFailures.length > 0) {
      throw new Error(gateFailures.join("\n"));
    }
  }
  const passedPhysicalPlatforms = (catalog.requiredPlatforms ?? []).filter(
    platform =>
      (catalog.records ?? []).some(
        record =>
          isObject(record) &&
          record.platform === platform &&
          record.deviceKind === "physical" &&
          record.status === "passed",
      ),
  );
  return {
    recordCount: (catalog.records ?? []).length,
    platformCount: (catalog.requiredPlatforms ?? []).length,
    passedPhysicalPlatforms,
    targets,
  };
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-mobile-screen-reader-evidence.mjs " +
    "[--repo-root PATH] [--catalog PATH] [--platform NAME ...] " +
    "[--require-passed] [--verify-artifacts]",
  );
};

const parseArgs = args => {
  const options = {
    repoRoot: DEFAULT_REPO_ROOT,
    catalogPath: CATALOG_PATH,
    requirePassed: false,
    verifyArtifacts: false,
    platforms: [],
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (arg === "--repo-root") {
      const value = args[index + 1];
      if (!value) throw new Error("--repo-root requires a value");
      options.repoRoot = resolve(value);
      index += 1;
    } else if (arg === "--catalog") {
      const value = args[index + 1];
      if (!value) throw new Error("--catalog requires a value");
      options.catalogPath = value;
      index += 1;
    } else if (arg === "--platform") {
      const value = args[index + 1];
      if (!value) throw new Error("--platform requires a value");
      options.platforms.push(...value.split(",").filter(Boolean));
      index += 1;
    } else if (arg === "--require-passed") {
      options.requirePassed = true;
    } else if (arg === "--verify-artifacts") {
      options.verifyArtifacts = true;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  return options;
};

const main = () => {
  let options;
  try {
    options = parseArgs(process.argv.slice(2));
  } catch (error) {
    console.error(error.message);
    usage();
    process.exit(2);
  }
  try {
    const result = validateRepository(options.repoRoot, {
      requirePassed: options.requirePassed,
      verifyArtifacts: options.verifyArtifacts,
      platforms: options.platforms,
      catalogPath: options.catalogPath,
    });
    const passed = result.passedPhysicalPlatforms.join(", ") || "none";
    console.log(
      `mobile screen-reader evidence: ok (${result.recordCount} records; ` +
      `physical passed: ${passed})`,
    );
  } catch (error) {
    console.error(error.message);
    process.exit(1);
  }
};

if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  main();
}
