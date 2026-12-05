#!/usr/bin/env node

import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const DEFAULT_REPO_ROOT = resolve(fileURLToPath(new URL("..", import.meta.url)));
const MAX_EVIDENCE_AGE_DAYS = 45;
const STATUS_VALUES = new Set(["passed", "partial", "failed"]);
const PROVENANCE_KINDS = new Set([
  "github-actions",
  "matching-host-artifact",
  "pending",
]);
const PROVENANCE_STATUSES = new Set([
  "passed",
  "partial",
  "failed",
  "pending",
  "unverified",
]);
const ATTEMPT_STATUSES = new Set(["passed", "failed", "cancelled"]);
const PHYSICAL_DEVICE_STATUSES = new Set(["passed", "unverified", "blocked"]);
const PHYSICAL_DEVICE_KINDS = new Set([
  "physical",
  "emulator",
  "simulator",
  "unknown",
]);
const ONLINE_DEVICE_STATES = new Set([
  "device",
  "connected",
  "booted",
  "online",
  "available",
]);
const MOBILE_PHYSICAL_ROUTES = {
  android: {
    presenterRoute: "cpu-blit-anative-window",
    surfaceRoute: "anative-window",
  },
  ios: {
    presenterRoute: "cpu-blit-calayer",
    surfaceRoute: "calayer",
  },
};

// The product route for each platform. These ids and route labels come from
// checks/platform-matrix.json, checks/portfolio-governance.json, and the
// renderer provider modules; experimental providers stay out of this table.
const PRODUCT_ROUTES = {
  macos: {
    routeId: "macos-skia",
    presenterRoute: "skia-hybrid",
    surfaceRoute: "metal-gpu",
  },
  web: {
    routeId: "web-webgpu",
    presenterRoute: "browser-webgpu",
  },
  windows: {
    routeId: "windows-skia",
    presenterRoute: "skia-hybrid",
    surfaceRoute: "direct3d-gpu",
  },
  linux: {
    routeId: "linux-skia",
    presenterRoute: "skia-hybrid",
    surfaceRoute: "vulkan-gpu",
  },
  android: {
    routeId: "android-skia",
    presenterRoute: "cpu-blit-anative-window",
  },
  ios: {
    routeId: "ios-skia",
    presenterRoute: "cpu-blit-calayer",
  },
  harmonyos: {
    routeId: "harmonyos-skia",
    presenterRoute: "egl-direct",
  },
  wechat: {
    routeId: "wechat-canvas2d",
    presenterRoute: "canvas2d-wasm",
  },
};

const EXPERIMENTAL_ROUTE_HINTS = new Map([
  [
    "metal-direct",
    "experimental moui_metal_renderer provider (invariants R8: no product commitment, not part of the Skia product route)",
  ],
]);

const readJson = (root, relativePath) => {
  const path = join(root, relativePath);
  if (!existsSync(path)) throw new Error(`missing required file: ${relativePath}`);
  try {
    return JSON.parse(readFileSync(path, "utf8"));
  } catch (error) {
    throw new Error(`invalid JSON in ${relativePath}: ${error.message}`);
  }
};

const isNonEmptyString = value =>
  typeof value === "string" && value.trim().length > 0;

const isIsoDate = value => {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    return false;
  }
  const parsed = new Date(`${value}T00:00:00Z`);
  return (
    !Number.isNaN(parsed.getTime()) &&
    parsed.toISOString().slice(0, 10) === value
  );
};

const ageInDays = isoDate => {
  const parsed = Date.parse(`${isoDate}T00:00:00Z`);
  return Math.floor((Date.now() - parsed) / 86_400_000);
};

const isIsoTimestamp = value => {
  if (
    typeof value !== "string" ||
    !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(value)
  ) {
    return false;
  }
  return !Number.isNaN(Date.parse(value));
};

const isActionableString = (value, minimumLength = 1) =>
  isNonEmptyString(value) &&
  value.trim().length >= minimumLength &&
  !["unknown", "none", "n/a", "todo", "tbd"].includes(
    value.trim().toLowerCase(),
  );

const hasPassedStatus = record =>
  [record.sourceBuild?.status, record.rendererL2?.status, record.runtimeL3?.status]
    .includes("passed");

const validateProvenance = (record, label, errors) => {
  const provenance = record.evidenceProvenance;
  if (!provenance || typeof provenance !== "object") {
    if (hasPassedStatus(record)) {
      errors.push(
        `${label}: a passed platform fact requires evidenceProvenance with a date and artifact`,
      );
    }
    return;
  }
  if (!PROVENANCE_KINDS.has(provenance.kind)) {
    errors.push(
      `${label}.evidenceProvenance.kind must be one of ${[...PROVENANCE_KINDS].join(", ")}`,
    );
  }
  if (!PROVENANCE_STATUSES.has(provenance.status)) {
    errors.push(
      `${label}.evidenceProvenance.status must be one of ${[...PROVENANCE_STATUSES].join(", ")}`,
    );
  }
  if (!isIsoDate(provenance.verifiedOn)) {
    errors.push(
      `${label}.evidenceProvenance.verifiedOn must be a real ISO date (YYYY-MM-DD)`,
    );
  }
  if (!isNonEmptyString(provenance.artifact)) {
    errors.push(`${label}.evidenceProvenance.artifact must not be empty`);
  }
  if (
    (record.rendererL2?.status === "passed" ||
      record.runtimeL3?.status === "passed") &&
    provenance.status !== "passed"
  ) {
    errors.push(
      `${label}: rendererL2/runtimeL3 passed requires evidenceProvenance.status=passed (found ${provenance.status})`,
    );
  }
  if (provenance.kind === "github-actions") {
    if (!/^\d+$/.test(String(provenance.runId ?? ""))) {
      errors.push(
        `${label}.evidenceProvenance.runId must be a numeric GitHub Actions run id`,
      );
    }
    if (!isNonEmptyString(provenance.workflow)) {
      errors.push(`${label}.evidenceProvenance.workflow must not be empty`);
    }
    if (
      !isNonEmptyString(provenance.url) ||
      !provenance.url.includes(`/actions/runs/${provenance.runId}`)
    ) {
      errors.push(
        `${label}.evidenceProvenance.url must point at run ${provenance.runId}`,
      );
    }
    if (!/^[0-9a-f]{7,40}$/.test(String(provenance.headSha ?? ""))) {
      errors.push(
        `${label}.evidenceProvenance.headSha must be a 7-40 character git sha`,
      );
    }
  }
  if (provenance.kind === "matching-host-artifact") {
    if (!isNonEmptyString(provenance.host)) {
      errors.push(`${label}.evidenceProvenance.host must not be empty`);
    }
  }
  if (
    isIsoDate(record.sourceBuild?.verifiedOn) &&
    isIsoDate(provenance.verifiedOn) &&
    record.sourceBuild.verifiedOn !== provenance.verifiedOn
  ) {
    errors.push(
      `${label}: sourceBuild.verifiedOn must match evidenceProvenance.verifiedOn`,
    );
  }
};

const validateLatestAttempt = (record, label, errors) => {
  const attempt = record.latestAttempt;
  if (attempt == null) return;
  if (typeof attempt !== "object" || Array.isArray(attempt)) {
    errors.push(`${label}.latestAttempt must be an object`);
    return;
  }
  if (!PROVENANCE_KINDS.has(attempt.kind)) {
    errors.push(
      `${label}.latestAttempt.kind must be one of ${[...PROVENANCE_KINDS].join(", ")}`,
    );
  }
  if (!ATTEMPT_STATUSES.has(attempt.status)) {
    errors.push(
      `${label}.latestAttempt.status must be one of ${[...ATTEMPT_STATUSES].join(", ")}`,
    );
  }
  if (!isIsoDate(attempt.verifiedOn)) {
    errors.push(
      `${label}.latestAttempt.verifiedOn must be a real ISO date (YYYY-MM-DD)`,
    );
  }
  if (!isNonEmptyString(attempt.artifact)) {
    errors.push(`${label}.latestAttempt.artifact must not be empty`);
  }
  if (attempt.kind === "github-actions") {
    if (!/^\d+$/.test(String(attempt.runId ?? ""))) {
      errors.push(
        `${label}.latestAttempt.runId must be a numeric GitHub Actions run id`,
      );
    }
    if (!isNonEmptyString(attempt.workflow)) {
      errors.push(`${label}.latestAttempt.workflow must not be empty`);
    }
    if (
      !isNonEmptyString(attempt.url) ||
      !attempt.url.includes(`/actions/runs/${attempt.runId}`)
    ) {
      errors.push(
        `${label}.latestAttempt.url must point at run ${attempt.runId}`,
      );
    }
    if (!/^[0-9a-f]{7,40}$/.test(String(attempt.headSha ?? ""))) {
      errors.push(
        `${label}.latestAttempt.headSha must be a 7-40 character git sha`,
      );
    }
  }
  const provenance = record.evidenceProvenance;
  if (
    isIsoDate(provenance?.verifiedOn) &&
    isIsoDate(attempt.verifiedOn) &&
    attempt.verifiedOn < provenance.verifiedOn
  ) {
    errors.push(
      `${label}.latestAttempt.verifiedOn must not predate evidenceProvenance.verifiedOn`,
    );
  }
  if (attempt.status !== "passed" && record.runtimeL3?.status === "passed") {
    errors.push(
      `${label}: a later ${attempt.status} attempt cannot keep runtimeL3=passed; record the failed runtime state`,
    );
  }
};

const validateStaleness = (record, label, errors) => {
  if (!hasPassedStatus(record)) return;
  const verifiedOn = record.evidenceProvenance?.verifiedOn;
  if (!isIsoDate(verifiedOn)) {
    errors.push(
      `${label}: a passed platform fact must carry a dated evidenceProvenance`,
    );
    return;
  }
  const age = ageInDays(verifiedOn);
  if (age < 0) {
    errors.push(`${label}: evidenceProvenance.verifiedOn is in the future`);
  } else if (age > MAX_EVIDENCE_AGE_DAYS) {
    errors.push(
      `${label}: evidence is stale (${age} days old; max ${MAX_EVIDENCE_AGE_DAYS}); refresh the platform run`,
    );
  }
};

const validateStatusSection = (record, key, label, errors) => {
  const section = record[key];
  if (!section || typeof section !== "object") {
    errors.push(`${label}.${key} must be an object`);
    return;
  }
  if (!STATUS_VALUES.has(section.status)) {
    errors.push(`${label}.${key}.status must be passed, partial, or failed`);
  }
};

const validatePhysicalDevice = (record, platform, label, errors) => {
  const contract = MOBILE_PHYSICAL_ROUTES[platform];
  if (!contract) return;
  const physical = record.physicalDevice;
  if (!physical || typeof physical !== "object" || Array.isArray(physical)) {
    errors.push(
      `${label}.physicalDevice must be an object with an explicit passed, unverified, or blocked status`,
    );
    return;
  }
  if (!PHYSICAL_DEVICE_STATUSES.has(physical.status)) {
    errors.push(
      `${label}.physicalDevice.status must be passed, unverified, or blocked`,
    );
  }
  if (!PHYSICAL_DEVICE_KINDS.has(physical.deviceKind)) {
    errors.push(
      `${label}.physicalDevice.deviceKind must be physical, emulator, simulator, or unknown`,
    );
  }
  if (!isNonEmptyString(physical.os)) {
    errors.push(`${label}.physicalDevice.os must not be empty`);
  }
  if (!isNonEmptyString(physical.transport)) {
    errors.push(`${label}.physicalDevice.transport must not be empty`);
  }
  if (!isIsoTimestamp(physical.observedAt)) {
    errors.push(
      `${label}.physicalDevice.observedAt must be a real UTC ISO timestamp`,
    );
  }
  if (!Array.isArray(physical.firstFrameMarkers)) {
    errors.push(`${label}.physicalDevice.firstFrameMarkers must be an array`);
  } else {
    for (const marker of physical.firstFrameMarkers) {
      if (!isNonEmptyString(marker)) {
        errors.push(
          `${label}.physicalDevice.firstFrameMarkers entries must be non-empty strings`,
        );
      }
    }
  }
  if (
    physical.presenterRoute !== "unverified" &&
    typeof physical.presenterRoute !== "string"
  ) {
    errors.push(
      `${label}.physicalDevice.presenterRoute must be a string or unverified`,
    );
  }
  if (
    physical.surfaceRoute !== "unverified" &&
    typeof physical.surfaceRoute !== "string"
  ) {
    errors.push(
      `${label}.physicalDevice.surfaceRoute must be a string or unverified`,
    );
  }
  if (!isNonEmptyString(physical.command)) {
    errors.push(`${label}.physicalDevice.command must not be empty`);
  }
  if (!isNonEmptyString(physical.reason)) {
    errors.push(`${label}.physicalDevice.reason must not be empty`);
  }
  if (
    physical.deviceIdentity !== null &&
    physical.deviceIdentity !== undefined
  ) {
    const identity = physical.deviceIdentity;
    if (typeof identity !== "object" || Array.isArray(identity)) {
      errors.push(
        `${label}.physicalDevice.deviceIdentity must be an object or null`,
      );
    } else {
      for (const key of ["id", "name", "model", "serial", "state"]) {
        if (!isNonEmptyString(identity[key])) {
          errors.push(
            `${label}.physicalDevice.deviceIdentity.${key} must not be empty`,
          );
        }
      }
    }
  }

  if (physical.status !== "passed") {
    if (!isActionableString(physical.reason, 20)) {
      errors.push(
        `${label}.physicalDevice.reason must explain the non-passed status`,
      );
    }
    if (isNonEmptyString(physical.presenterRoute) &&
      physical.presenterRoute !== "unverified") {
      errors.push(
        `${label}.physicalDevice.presenterRoute must stay unverified unless status=passed`,
      );
    }
    if (
      isNonEmptyString(physical.surfaceRoute) &&
      physical.surfaceRoute !== "unverified"
    ) {
      errors.push(
        `${label}.physicalDevice.surfaceRoute must stay unverified unless status=passed`,
      );
    }
    if (
      physical.status === "blocked" &&
      Array.isArray(physical.firstFrameMarkers) &&
      physical.firstFrameMarkers.length > 0
    ) {
      errors.push(
        `${label}.physicalDevice.firstFrameMarkers must be empty when status=blocked`,
      );
    }
    return;
  }

  if (physical.deviceKind !== "physical") {
    errors.push(
      `${label}.physicalDevice passed requires deviceKind=physical; ${physical.deviceKind} evidence cannot satisfy the physical-device boundary`,
    );
  }
  if (
    !physical.deviceIdentity ||
    typeof physical.deviceIdentity !== "object" ||
    Array.isArray(physical.deviceIdentity)
  ) {
    errors.push(
      `${label}.physicalDevice passed requires a concrete deviceIdentity`,
    );
  } else {
    const identity = physical.deviceIdentity;
    if (!ONLINE_DEVICE_STATES.has(identity.state)) {
      errors.push(
        `${label}.physicalDevice.deviceIdentity.state must be online (found ${identity.state ?? "<missing>"})`,
      );
    }
  }
  if (!isActionableString(physical.os) || physical.os === "unknown") {
    errors.push(`${label}.physicalDevice passed requires a concrete os`);
  }
  if (
    !isActionableString(physical.transport) ||
    physical.transport === "unknown"
  ) {
    errors.push(
      `${label}.physicalDevice passed requires a concrete transport`,
    );
  }
  if (
    !Array.isArray(physical.firstFrameMarkers) ||
    !physical.firstFrameMarkers.some(
      marker =>
        marker.startsWith("stability:first_frame=") &&
        !["fail", "unobserved"].includes(marker.split("=").slice(1).join("=")),
    )
  ) {
    errors.push(
      `${label}.physicalDevice passed requires a passed stability:first_frame marker`,
    );
  }
  if (physical.presenterRoute !== contract.presenterRoute) {
    errors.push(
      `${label}.physicalDevice.presenterRoute must be ${contract.presenterRoute} when status=passed`,
    );
  }
  if (physical.surfaceRoute !== contract.surfaceRoute) {
    errors.push(
      `${label}.physicalDevice.surfaceRoute must be ${contract.surfaceRoute} when status=passed`,
    );
  }
  if (!isActionableString(physical.artifact)) {
    errors.push(
      `${label}.physicalDevice passed requires a concrete artifact`,
    );
  }
  if (
    !isActionableString(physical.runProvenance) ||
    ["blocked", "unverified"].includes(physical.runProvenance)
  ) {
    errors.push(
      `${label}.physicalDevice passed requires concrete runProvenance`,
    );
  }
  if (!isActionableString(physical.command)) {
    errors.push(
      `${label}.physicalDevice passed requires the exact command that produced the evidence`,
    );
  }
  if (!isActionableString(physical.reason, 20)) {
    errors.push(
      `${label}.physicalDevice passed requires a concrete supporting reason`,
    );
  }
};

export const validateRepository = repoRoot => {
  const root = resolve(repoRoot);
  const matrix = readJson(root, "checks/platform-matrix.json");
  const governance = readJson(root, "checks/portfolio-governance.json");
  if (matrix.schemaVersion !== 1 || governance.schemaVersion !== 1) {
    throw new Error(
      "checks/platform-matrix.json and checks/portfolio-governance.json must use schemaVersion 1",
    );
  }
  const matrixRoutes = new Map(
    (matrix.routes ?? []).map(route => [route.id, route]),
  );
  const governanceRoutes = new Map(
    (governance.routes ?? []).map(route => [route.id, route]),
  );
  const platformDir = join(root, "checks/platforms");
  if (!existsSync(platformDir)) {
    throw new Error("missing required directory: checks/platforms");
  }
  const files = readdirSync(platformDir)
    .filter(entry => entry.endsWith(".json"))
    .sort();
  const errors = [];
  const seen = new Set();

  for (const file of files) {
    const label = `checks/platforms/${file}`;
    const record = readJson(root, label);
    const platform = file.slice(0, -".json".length);
    if (record.schemaVersion !== 1) {
      errors.push(`${label}.schemaVersion must be 1`);
    }
    if (record.platform !== platform) {
      errors.push(`${label}.platform must match its filename`);
    }
    if (seen.has(platform)) {
      errors.push(`${label}.platform is duplicated: ${platform}`);
    }
    seen.add(platform);
    const contract = PRODUCT_ROUTES[platform];
    if (!contract) {
      errors.push(`${label}: unsupported platform record ${platform}`);
      continue;
    }
    if (!isNonEmptyString(record.owner)) {
      errors.push(`${label}.owner must not be empty`);
    }
    const matrixRoute = matrixRoutes.get(contract.routeId);
    if (!matrixRoute) {
      errors.push(
        `checks/platform-matrix.json is missing product route ${contract.routeId}`,
      );
    } else {
      if (matrixRoute.platform !== platform) {
        errors.push(
          `checks/platform-matrix.json route ${contract.routeId}.platform must be ${platform}`,
        );
      }
      if (matrixRoute.evidenceFile !== label) {
        errors.push(
          `checks/platform-matrix.json route ${contract.routeId}.evidenceFile must be ${label}`,
        );
      }
    }
    const governanceRoute = governanceRoutes.get(contract.routeId);
    if (!governanceRoute) {
      errors.push(
        `checks/portfolio-governance.json is missing route ${contract.routeId}`,
      );
    } else if (governanceRoute.owner !== record.owner) {
      errors.push(
        `${label}.owner must match portfolio governance owner ${governanceRoute.owner}`,
      );
    }

    validateStatusSection(record, "sourceBuild", label, errors);
    validateStatusSection(record, "rendererL2", label, errors);
    validateStatusSection(record, "runtimeL3", label, errors);
    validatePhysicalDevice(record, platform, label, errors);
    if (!isNonEmptyString(record.sourceBuild?.evidence)) {
      errors.push(`${label}.sourceBuild.evidence must not be empty`);
    }
    if (!isNonEmptyString(record.runtimeL3?.evidence)) {
      errors.push(`${label}.runtimeL3.evidence must not be empty`);
    }

    const presenterRoute = record.rendererL2?.presenterRoute;
    if (presenterRoute !== contract.presenterRoute) {
      const experimentalHint = EXPERIMENTAL_ROUTE_HINTS.get(presenterRoute);
      if (experimentalHint) {
        errors.push(
          `${label}.rendererL2.presenterRoute must not be the experimental route "${presenterRoute}" (${experimentalHint}); use the product route ${contract.presenterRoute}`,
        );
      } else {
        errors.push(
          `${label}.rendererL2.presenterRoute must be the product route ${contract.presenterRoute} (found ${presenterRoute ?? "<missing>"})`,
        );
      }
    }
    if (contract.surfaceRoute) {
      if (record.rendererL2?.surfaceRoute !== contract.surfaceRoute) {
        errors.push(
          `${label}.rendererL2.surfaceRoute must be ${contract.surfaceRoute} (found ${record.rendererL2?.surfaceRoute ?? "<missing>"})`,
        );
      }
    }

    const actualPresenterRoute = record.actualPresenterRoute;
    const allowedPresenters = new Set([
      contract.presenterRoute,
      "unverified",
      ...(contract.surfaceRoute ? ["skia-raster"] : []),
    ]);
    if (!allowedPresenters.has(actualPresenterRoute)) {
      const experimentalHint = EXPERIMENTAL_ROUTE_HINTS.get(actualPresenterRoute);
      if (experimentalHint) {
        errors.push(
          `${label}.actualPresenterRoute must not be the experimental route "${actualPresenterRoute}" (${experimentalHint}); record "unverified" until matching-host evidence proves the product route`,
        );
      } else {
        errors.push(
          `${label}.actualPresenterRoute must be ${[...allowedPresenters].join(", ")} (found ${actualPresenterRoute ?? "<missing>"})`,
        );
      }
    }
    if (contract.surfaceRoute) {
      const allowedSurfaces = new Set([
        contract.surfaceRoute,
        "raster",
        "unverified",
      ]);
      if (!allowedSurfaces.has(record.actualSurfaceRoute)) {
        errors.push(
          `${label}.actualSurfaceRoute must be ${[...allowedSurfaces].join(", ")} (found ${record.actualSurfaceRoute ?? "<missing>"})`,
        );
      }
    }

    validateProvenance(record, label, errors);
    validateLatestAttempt(record, label, errors);
    validateStaleness(record, label, errors);
  }

  for (const platform of Object.keys(PRODUCT_ROUTES)) {
    if (!seen.has(platform)) {
      errors.push(`checks/platforms/${platform}.json is missing`);
    }
  }
  if (errors.length > 0) {
    throw new Error(errors.join("\n"));
  }
  return { platformCount: files.length };
};

const usage = () => {
  console.error("Usage: node scripts/validate-platform-provenance.mjs [--repo-root PATH]");
};

const main = () => {
  let repoRoot = DEFAULT_REPO_ROOT;
  const args = process.argv.slice(2);
  for (let index = 0; index < args.length; index += 1) {
    if (args[index] === "--repo-root") {
      const value = args[index + 1];
      if (!value) {
        usage();
        process.exit(2);
      }
      repoRoot = resolve(value);
      index += 1;
    } else if (args[index] === "--help" || args[index] === "-h") {
      usage();
      process.exit(0);
    } else {
      console.error(`unknown argument: ${args[index]}`);
      usage();
      process.exit(2);
    }
  }
  try {
    const result = validateRepository(repoRoot);
    console.log(
      `platform provenance: ok (${result.platformCount} platform records)`,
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
