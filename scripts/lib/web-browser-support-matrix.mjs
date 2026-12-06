import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import {
  loadWebAccessibilityProbe,
  validateWebAccessibilityTreeSection,
} from "./web-accessibility-tree.mjs";
import { validateWebScreenReaderL3Section } from "./web-screen-reader-l3.mjs";

export const WEB_BROWSER_SUPPORT_MATRIX_PATH =
  "checks/web-browser-support.json";
export const REQUIRED_BROWSER_FAMILIES = ["chrome", "edge", "firefox", "safari"];

const STATUSES = new Set(["passed", "blocked", "unverified", "failed"]);
const PROVENANCE_KINDS = new Set([
  "github-actions",
  "matching-host-artifact",
  "host-prerequisite",
]);
const CAPABILITIES = new Set([
  "webgpu-showcase-first-frame",
  "webgpu-showcase-runtime-presentation",
]);
const BASE_PASS_MARKERS = [
  "navigatorGpu",
  "adapterAvailable",
  "deviceAvailable",
  "wasmStarted",
  "statusRunning",
  "canvasSized",
  "nonblankScreenshot",
  "presentFrame",
];
const FULL_RUNTIME_MARKERS = [
  "cleanConsole",
  "resizeInputText",
  "showcaseRendererMarkers",
  "targetClosed",
];
const FAMILY_ENGINES = new Map([
  ["chrome", "chromium"],
  ["chromium", "chromium"],
  ["edge", "chromium"],
  ["firefox", "gecko"],
  ["safari", "webkit"],
]);

const isRecord = value =>
  value !== null && typeof value === "object" && !Array.isArray(value);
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

const readJson = (root, relativePath) => {
  const path = join(root, relativePath);
  if (!existsSync(path)) throw new Error(`missing required file: ${relativePath}`);
  try {
    return JSON.parse(readFileSync(path, "utf8"));
  } catch (error) {
    throw new Error(`invalid JSON in ${relativePath}: ${error.message}`);
  }
};

export const inferBrowserFamily = (product, userAgent) => {
  if (product.includes("Edg") || userAgent.includes("Edg/")) return "edge";
  if (product.includes("Firefox") || userAgent.includes("Firefox/")) return "firefox";
  if (product.includes("Chromium") || userAgent.includes("Chromium")) return "chromium";
  if (product.includes("Chrome") || userAgent.includes("Chrome/")) return "chrome";
  if (product.includes("Safari") || userAgent.includes("Safari/")) return "safari";
  return "unknown";
};

const validateBrowserIdentity = (browser, label, errors, { requireWebGpu = false } = {}) => {
  if (!isRecord(browser)) {
    errors.push(`${label} must be an object`);
    return;
  }
  for (const field of ["family", "engine", "product", "version", "userAgent", "presenterRoute"]) {
    if (!isNonEmptyString(browser[field])) {
      errors.push(`${label}.${field} must not be empty`);
    }
  }
  if (!FAMILY_ENGINES.has(browser.family)) {
    errors.push(
      `${label}.family must be one of ${[...FAMILY_ENGINES.keys()].join(", ")}`,
    );
    return;
  }
  if (browser.engine !== FAMILY_ENGINES.get(browser.family)) {
    errors.push(
      `${label}.engine must be ${FAMILY_ENGINES.get(browser.family)} for family ${browser.family}`,
    );
  }
  if (inferBrowserFamily(browser.product ?? "", browser.userAgent ?? "") !== browser.family) {
    errors.push(
      `${label}.family ${browser.family} does not match the recorded product/userAgent`,
    );
  }
  if (
    browser.presenterRoute !== "browser-webgpu" &&
    browser.presenterRoute !== "browser-canvas2d"
  ) {
    errors.push(`${label}.presenterRoute must be browser-webgpu or browser-canvas2d`);
  }
  if (requireWebGpu && browser.presenterRoute !== "browser-webgpu") {
    errors.push(`${label}.presenterRoute must be browser-webgpu`);
  }
};

const validateProvenance = (provenance, label, entry, errors) => {
  if (!isRecord(provenance)) {
    errors.push(`${label} must be an object with matching provenance`);
    return;
  }
  if (!PROVENANCE_KINDS.has(provenance.kind)) {
    errors.push(
      `${label}.kind must be one of ${[...PROVENANCE_KINDS].join(", ")}`,
    );
  }
  if (!isIsoDate(provenance.verifiedOn)) {
    errors.push(`${label}.verifiedOn must be a real ISO date (YYYY-MM-DD)`);
  }
  if (!isNonEmptyString(provenance.host)) {
    errors.push(`${label}.host must not be empty`);
  }
  if (!isNonEmptyString(provenance.reproduceCommand)) {
    errors.push(`${label}.reproduceCommand must not be empty`);
  }
  if (entry.status === "passed" && provenance.kind === "host-prerequisite") {
    errors.push(`${label}: a passed browser cell cannot use host-prerequisite provenance`);
  }
  if (
    entry.status === "passed" ||
    provenance.kind === "matching-host-artifact" ||
    provenance.kind === "github-actions"
  ) {
    if (!isNonEmptyString(provenance.artifact)) {
      errors.push(`${label}.artifact must not be empty`);
    }
  }
  if (provenance.kind === "github-actions") {
    for (const field of ["workflow", "runId", "url", "headSha"]) {
      if (!isNonEmptyString(provenance[field])) {
        errors.push(`${label}.${field} must not be empty for GitHub Actions evidence`);
      }
    }
    if (
      isNonEmptyString(provenance.runId) &&
      isNonEmptyString(provenance.url) &&
      !provenance.url.includes(`/actions/runs/${provenance.runId}`)
    ) {
      errors.push(`${label}.url must point at run ${provenance.runId}`);
    }
  }
  if (provenance.browser === undefined) {
    if (entry.status === "passed") {
      errors.push(`${label}.browser is required for a passed browser cell`);
    }
  } else {
    validateBrowserIdentity(provenance.browser, `${label}.browser`, errors, {
      requireWebGpu: entry.status === "passed",
    });
    if (provenance.browser.family !== entry.family) {
      errors.push(
        `${label}.browser.family ${provenance.browser.family} does not match ${entry.family}`,
      );
    }
    if (provenance.browser.engine !== entry.engine) {
      errors.push(
        `${label}.browser.engine ${provenance.browser.engine} does not match ${entry.engine}`,
      );
    }
  }
};

const validatePassObserved = (observed, capability, label, errors) => {
  if (!isRecord(observed)) {
    errors.push(`${label} must be an object for a passed browser cell`);
    return;
  }
  const required = [...BASE_PASS_MARKERS];
  if (capability === "webgpu-showcase-runtime-presentation") {
    required.push(...FULL_RUNTIME_MARKERS);
  }
  for (const marker of required) {
    if (observed[marker] !== true) {
      errors.push(`${label}.${marker} must be true for a passed browser cell`);
    }
  }
};

const validateBlocker = (blocker, label, errors) => {
  if (!isRecord(blocker)) {
    errors.push(`${label} must be an object with the exact missing capability`);
    return;
  }
  if (blocker.kind !== "browser-capability" && blocker.kind !== "host-prerequisite") {
    errors.push(`${label}.kind must be browser-capability or host-prerequisite`);
  }
  for (const field of ["missing", "detail"]) {
    if (!isNonEmptyString(blocker[field])) {
      errors.push(`${label}.${field} must not be empty`);
    }
  }
};

const validateEntry = (entry, index, errors) => {
  const label = `families[${index}]`;
  if (!isRecord(entry)) {
    errors.push(`${label} must be an object`);
    return;
  }
  if (!isNonEmptyString(entry.family)) {
    errors.push(`${label}.family must not be empty`);
  }
  if (!FAMILY_ENGINES.has(entry.family)) {
    errors.push(`${label}.family must be one of ${[...FAMILY_ENGINES.keys()].join(", ")}`);
  } else if (entry.engine !== FAMILY_ENGINES.get(entry.family)) {
    errors.push(
      `${label}.engine must be ${FAMILY_ENGINES.get(entry.family)} for family ${entry.family}`,
    );
  }
  if (!STATUSES.has(entry.status)) {
    errors.push(`${label}.status must be passed, blocked, unverified, or failed`);
  }
  if (!CAPABILITIES.has(entry.capability)) {
    errors.push(
      `${label}.capability must be one of ${[...CAPABILITIES].join(", ")}`,
    );
  }
  if (!isNonEmptyString(entry.reason)) {
    errors.push(`${label}.reason must not be empty`);
  }
  validateProvenance(entry.provenance, `${label}.provenance`, entry, errors);
  if (entry.status === "passed") {
    if (entry.blocker !== undefined) {
      errors.push(`${label} cannot carry a blocker while status is passed`);
    }
    validatePassObserved(entry.observed, entry.capability, `${label}.observed`, errors);
    if (entry.provenance?.browser?.presenterRoute !== "browser-webgpu") {
      errors.push(
        `${label}.provenance.browser.presenterRoute must be browser-webgpu for a passed cell`,
      );
    }
  } else {
    validateBlocker(entry.blocker, `${label}.blocker`, errors);
    if (isRecord(entry.observed)) {
      const hasFailure = BASE_PASS_MARKERS.some(marker => entry.observed[marker] !== true);
      if (!hasFailure) {
        errors.push(
          `${label}: blocked/unverified/failed browser legs must record at least one missing marker`,
        );
      }
    }
  }
};

const validatePlatformWebRecord = (web, entries, errors) => {
  if (web.browserSupportMatrix !== WEB_BROWSER_SUPPORT_MATRIX_PATH) {
    errors.push(
      `checks/platforms/web.json.browserSupportMatrix must be ${WEB_BROWSER_SUPPORT_MATRIX_PATH}`,
    );
  }
  validateBrowserIdentity(
    web.browser,
    "checks/platforms/web.json.browser",
    errors,
  );
  if (web.actualPresenterRoute !== web.browser?.presenterRoute) {
    errors.push(
      "checks/platforms/web.json.actualPresenterRoute must match browser.presenterRoute",
    );
  }
  const matching = entries.find(entry => entry.family === web.browser?.family);
  if (!matching) {
    errors.push(
      `checks/platforms/web.json browser family ${web.browser?.family} is missing from the support matrix`,
    );
    return;
  }
  if (matching.status !== "passed") {
    errors.push(
      `checks/platforms/web.json claims a passed browser family but matrix status is ${matching.status}`,
    );
  }
  const evidenceBrowser = matching.provenance?.browser;
  if (evidenceBrowser?.family !== web.browser.family) {
    errors.push(
      "checks/platforms/web.json browser family does not match its matrix provenance",
    );
  }
  for (const field of ["version", "userAgent", "presenterRoute"]) {
    if (evidenceBrowser?.[field] !== web.browser[field]) {
      errors.push(
        `checks/platforms/web.json browser.${field} must match the matrix provenance`,
      );
    }
  }
};

export const validateWebBrowserSupportMatrix = (
  repoRoot,
  { requireArtifacts = false, requirePassed = false } = {},
) => {
  const root = resolve(repoRoot);
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const web = readJson(root, "checks/platforms/web.json");
  const probe = loadWebAccessibilityProbe(root);
  const errors = [];
  if (matrix.schemaVersion !== 1) errors.push("schemaVersion must be 1");
  if (matrix.platform !== "web") errors.push("platform must be web");
  if (!isNonEmptyString(matrix.evidenceBoundary)) {
    errors.push("evidenceBoundary must not be empty");
  }
  if (!Array.isArray(matrix.requiredFamilies)) {
    errors.push("requiredFamilies must be an array");
  } else {
    for (const family of REQUIRED_BROWSER_FAMILIES) {
      if (!matrix.requiredFamilies.includes(family)) {
        errors.push(`requiredFamilies must include ${family}`);
      }
    }
  }
  if (!Array.isArray(matrix.families)) {
    errors.push("families must be an array");
  } else {
    const seen = new Set();
    matrix.families.forEach((entry, index) => {
      validateEntry(entry, index, errors);
      if (isNonEmptyString(entry?.family)) {
        if (seen.has(entry.family)) {
          errors.push(`families contains duplicate family ${entry.family}`);
        }
        seen.add(entry.family);
      }
    });
    for (const family of REQUIRED_BROWSER_FAMILIES) {
      if (!seen.has(family)) {
        errors.push(`families is missing required browser family ${family}`);
      }
    }
    validatePlatformWebRecord(web, matrix.families, errors);
  }
  errors.push(
    ...validateWebAccessibilityTreeSection(
      root,
      matrix.accessibilityTree,
      probe,
      { requireArtifacts },
    ),
  );
  errors.push(
    ...validateWebScreenReaderL3Section(
      root,
      matrix.screenReaderL3,
      probe,
      { requireArtifacts, requirePassed },
    ),
  );
  if (errors.length > 0) throw new Error(errors.join("\n"));
  return {
    familyCount: matrix.families.length,
    accessibilityFamilyCount: matrix.accessibilityTree.families.length,
    screenReaderFamilyCount: matrix.screenReaderL3.families.length,
    artifactsRequired: requireArtifacts,
  };
};
