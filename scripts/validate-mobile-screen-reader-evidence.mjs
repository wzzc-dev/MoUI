#!/usr/bin/env node

import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const DEFAULT_REPO_ROOT = resolve(fileURLToPath(new URL("..", import.meta.url)));
const CATALOG_PATH = "checks/accessibility-mobile-screen-reader.json";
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
const RECORD_FIELDS = [
  "id",
  "platform",
  "status",
  "deviceKind",
  "deviceIdentity",
  "os",
  "screenReader",
  "semanticsEvidence",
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

const push = (failures, path, message) => {
  failures.push(`${path}: ${message}`);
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
};

const validateScreenReader = (screenReader, path, record, failures) => {
  if (!isObject(screenReader)) {
    push(failures, path, "must be an object naming the screen reader");
    return;
  }
  validateObjectKeys(
    screenReader,
    path,
    ["name", "service", "version", "versionCode"],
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
    for (const field of ["service", "version"]) {
      if (!isNonEmptyString(String(screenReader[field] ?? ""))) {
        push(
          failures,
          `${path}.${field}`,
          "is required for a passed screen-reader session",
        );
      }
    }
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
    ["kind", "status", "artifact", "note"],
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
    validateObjectKeys(entry, entryPath, ["action", "target", "result", "note"], failures);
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

const validateProvenance = (provenance, path, record, failures) => {
  if (!isObject(provenance)) {
    push(failures, path, "must be an object");
    return;
  }
  validateObjectKeys(
    provenance,
    path,
    ["producer", "command", "artifact", "observedAt", "commit", "host"],
    failures,
  );
  for (const field of ["producer", "command", "artifact", "host"]) {
    if (!isNonEmptyString(provenance[field])) {
      push(failures, `${path}.${field}`, "must not be empty");
    }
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
};

export const validateScreenReaderRecord = (
  record,
  path = "record",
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
  if (!isObject(record.session)) {
    push(failures, `${path}.session`, "must be an object");
  } else {
    validateObjectKeys(
      record.session,
      `${path}.session`,
      ["navigation", "spokenOutput", "observations"],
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
      if (spokenOutput.length === 0) {
        push(
          failures,
          `${path}.session.spokenOutput`,
          "must record actual spoken output for a passed session",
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
  validateStringArray(
    record.unverifiedCapabilities,
    `${path}.unverifiedCapabilities`,
    failures,
  );
  validatePrerequisites(record.prerequisites, `${path}.prerequisites`, record, failures);
  validateProvenance(record.provenance, `${path}.provenance`, record, failures);
  if (!isActionableString(record.reason, 20)) {
    push(failures, `${path}.reason`, "must explain the status concretely");
  }
  return failures;
};

export const validateCatalog = catalog => {
  const failures = [];
  if (!isObject(catalog)) return ["catalog: must be a JSON object"];
  if (catalog.schemaVersion !== 1) {
    push(failures, "catalog.schemaVersion", "must be 1");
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
    failures.push(...validateScreenReaderRecord(record, path));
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
    ["kind", "status", "artifact", "note", "relation"],
    failures,
  );
  for (const field of ["kind", "artifact", "note", "relation"]) {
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
  if (evidence.relation !== "separate-from-screen-reader") {
    push(
      failures,
      `${path}.relation`,
      "must be separate-from-screen-reader",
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
  for (const field of ["kind", "status", "artifact", "note"]) {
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
  { requirePassed = false, platforms = [], catalogPath = CATALOG_PATH } = {},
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
    ...validateCatalog(catalog),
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
    "[--require-passed]",
  );
};

const parseArgs = args => {
  const options = {
    repoRoot: DEFAULT_REPO_ROOT,
    catalogPath: CATALOG_PATH,
    requirePassed: false,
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
