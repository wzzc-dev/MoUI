import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { isDeepStrictEqual } from "node:util";
import { inferBrowserIdentity } from "./web-browser-identity.mjs";

export const WEB_ACCESSIBILITY_MATRIX_SOURCE =
  "checks/accessibility-probe.json#webAccessibilityTree";
export const WEB_ACCESSIBILITY_FAMILIES = [
  "chrome",
  "safari",
  "edge",
  "firefox",
];
export const WEB_ACCESSIBILITY_PASSED_FAMILIES = ["chrome", "safari", "edge"];
export const WEB_ACCESSIBILITY_ENGINE_DISTINCT_FAMILIES = ["chrome", "safari"];

const STATUSES = new Set(["passed", "blocked", "unverified", "failed"]);
const FAMILY_ENGINES = new Map([
  ["chrome", "chromium"],
  ["chromium", "chromium"],
  ["edge", "chromium"],
  ["firefox", "gecko"],
  ["safari", "webkit"],
]);
const ENGINE_ROLES = new Map([
  ["chrome", "reference-engine"],
  ["safari", "distinct-engine"],
  ["edge", "same-engine-product"],
  ["firefox", "not-captured"],
]);
const PRESENTER_ROUTES = new Set(["browser-webgpu", "browser-canvas2d"]);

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
const isIsoDateTime = value =>
  typeof value === "string" &&
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(value) &&
  !Number.isNaN(Date.parse(value));
const isArtifactPath = value =>
  isNonEmptyString(value) &&
  value.startsWith("artifacts/") &&
  !value.includes("..") &&
  !value.startsWith("/");
const numberOrNaN = value => {
  if (typeof value === "number") return value;
  if (typeof value === "string" && value.trim() !== "") return Number(value);
  return Number.NaN;
};
const same = (left, right) => isDeepStrictEqual(left, right);
const readJson = (root, relativePath) =>
  JSON.parse(readFileSync(join(root, relativePath), "utf8"));

export const sha256File = path =>
  createHash("sha256").update(readFileSync(path)).digest("hex");

export const webAccessibilityCanonicalIds = probe => {
  const expected = probe?.webAccessibilityTree?.expected;
  if (!isRecord(expected)) throw new Error("probe.webAccessibilityTree.expected is required");
  return Object.keys(expected);
};

export const webAccessibilityInitialIds = probe => {
  const dialog = probe?.webAccessibilityTree?.dialogActivation?.dialog;
  return webAccessibilityCanonicalIds(probe).filter(id => id !== dialog);
};

export const webAccessibilityDialogId = probe =>
  probe?.webAccessibilityTree?.dialogActivation?.dialog ?? "";

export const webAccessibilityCapture = (probe, family) =>
  probe?.webAccessibilityTree?.captureMethods?.[family] ?? null;

const isChromiumCdpFamily = family => family === "chrome" || family === "edge";

const propertiesOf = node => {
  if (isRecord(node.properties)) return node.properties;
  const properties = {};
  for (const property of node.properties ?? []) {
    if (!isRecord(property)) continue;
    properties[property.name] = property.value?.value ?? null;
  }
  return properties;
};

const chromeValue = node => {
  const value = node.value?.value ?? node.value;
  return value === undefined || value === "" ? null : value;
};

const safariValue = node => {
  const value = node.value;
  return value === undefined || value === "" ? null : value;
};

const chromeChecked = node => {
  const properties = propertiesOf(node);
  return properties.checked === true || properties.checked === "true";
};

const safariChecked = node =>
  node.value === true || node.value === 1 || node.value === "1";

const chromeEditable = node => {
  const editable = propertiesOf(node).editable;
  return editable !== undefined &&
    editable !== null &&
    editable !== false &&
    editable !== "false";
};

const safariNodeName = node => node.title || node.description || "";

const liveForChrome = node => {
  if ((node.role?.value ?? node.role) === "status") return "polite";
  if ((node.role?.value ?? node.role) === "alert") return "assertive";
  return "";
};

const liveForSafari = node => {
  if (node.subrole === "AXApplicationStatus") return "polite";
  if (node.subrole === "AXApplicationAlert") return "assertive";
  return "";
};

const modalForChrome = node =>
  propertiesOf(node).modal === true || propertiesOf(node).modal === "true";

const modalForSafari = node => node.subrole === "AXApplicationDialog";

const expectedState = (probe, id) =>
  probe.webAccessibilityTree.expected[id]?.state ?? {};

const chromeCanonicalRole = (probe, id) =>
  probe.webAccessibilityTree.expected[id]?.canonicalRole ?? "";

const stateFor = (probe, family, id, node) => {
  const expected = expectedState(probe, id);
  const state = {};
  if (Object.hasOwn(expected, "checked")) {
    state.checked = family === "chrome" ? chromeChecked(node) : safariChecked(node);
  }
  if (Object.hasOwn(expected, "editable")) {
    state.editable = family === "chrome" ? chromeEditable(node) : node.role === "AXTextField";
  }
  if (Object.hasOwn(expected, "live")) {
    state.live = family === "chrome" ? liveForChrome(node) : liveForSafari(node);
  }
  if (Object.hasOwn(expected, "modal")) {
    state.modal = family === "chrome" ? modalForChrome(node) : modalForSafari(node);
  }
  return state;
};

const numericRangeFor = (probe, family, id, node) => {
  const expected = probe.webAccessibilityTree.expected[id];
  if (!isRecord(expected?.numericRange)) return undefined;
  if (family === "chrome") {
    const properties = propertiesOf(node);
    return {
      min: numberOrNaN(properties.valuemin ?? node.minValue),
      max: numberOrNaN(properties.valuemax ?? node.maxValue),
    };
  }
  return {
    min: numberOrNaN(node.minValue),
    max: numberOrNaN(node.maxValue),
  };
};

export const normalizeChromeAccessibilityNode = (probe, node, family = "chrome") => {
  const id = node.semanticId ?? "";
  const chromiumFamily = isChromiumCdpFamily(family) ? "chrome" : family;
  const range = numericRangeFor(probe, chromiumFamily, id, node);
  const result = {
    id,
    backendDOMNodeId: node.backendDOMNodeId ?? null,
    nativeRole:
      node.role?.value ??
      (typeof node.role === "string" ? node.role : node.nativeRole ?? ""),
    nativeSubrole:
      node.subrole?.value ??
      (typeof node.subrole === "string" ? node.subrole : node.nativeSubrole ?? ""),
    canonicalRole: chromeCanonicalRole(probe, id),
    name: node.name?.value ?? node.name ?? "",
    value: chromeValue(node),
    valueDescription: propertiesOf(node).valuetext ?? node.valueDescription ?? "",
    state: stateFor(probe, chromiumFamily, id, node),
    actions: Array.isArray(node.actions) ? [...node.actions] : [],
  };
  if (range) result.numericRange = range;
  return result;
};

export const normalizeSafariAccessibilityNode = (probe, node) => {
  const id = node.semanticId ?? "";
  const range = numericRangeFor(probe, "safari", id, node);
  const result = {
    id,
    domIdentifier: node.domIdentifier ?? "",
    nativeRole: node.role ?? node.nativeRole ?? "",
    nativeSubrole: node.subrole ?? node.nativeSubrole ?? "",
    canonicalRole: probe.webAccessibilityTree.expected[id]?.canonicalRole ?? "",
    name: safariNodeName(node),
    value: safariValue(node),
    valueDescription: node.valueDescription ?? "",
    state: stateFor(probe, "safari", id, node),
    actions: Array.isArray(node.actions) ? [...node.actions] : [],
  };
  if (range) result.numericRange = range;
  return result;
};

const nativeRolePairAllowed = (probe, family, id, role, subrole) => {
  const pairs = probe.webAccessibilityTree.captureMethods?.[family]?.nativeRoles?.[id];
  if (!Array.isArray(pairs) || pairs.length < 2) return false;
  return pairs[0] === role && pairs[1] === subrole;
};

const validateName = (expected, node, path, errors) => {
  if (Object.hasOwn(expected, "name") && node.name !== expected.name) {
    errors.push(`${path}.name ${JSON.stringify(node.name)} != ${JSON.stringify(expected.name)}`);
  }
  if (Object.hasOwn(expected, "namePrefix") &&
      !`${node.name ?? ""}`.startsWith(expected.namePrefix)) {
    errors.push(
      `${path}.name must start with ${JSON.stringify(expected.namePrefix)}`,
    );
  }
};

const validateCanonicalNode = (probe, family, id, node, path, errors) => {
  const expected = probe.webAccessibilityTree.expected?.[id];
  if (!isRecord(node)) {
    errors.push(`${path} must be an object`);
    return;
  }
  if (!isRecord(expected)) {
    errors.push(`${path} references unknown canonical id ${id}`);
    return;
  }
  if (node.id !== id) errors.push(`${path}.id must be ${id}`);
  if (!isNonEmptyString(node.nativeRole)) errors.push(`${path}.nativeRole must not be empty`);
  if (typeof node.nativeSubrole !== "string") {
    errors.push(`${path}.nativeSubrole must be a string`);
  }
  if (!nativeRolePairAllowed(probe, family, id, node.nativeRole, node.nativeSubrole)) {
    const pairs =
      probe.webAccessibilityTree.captureMethods?.[family]?.nativeRoles?.[id] ?? [];
    errors.push(
      `${path} native role/subrole ${node.nativeRole}/${node.nativeSubrole} is not the observed ${family} pair ${pairs.join("/")}`,
    );
  }
  if (node.canonicalRole !== expected.canonicalRole) {
    errors.push(
      `${path}.canonicalRole ${JSON.stringify(node.canonicalRole)} != ${JSON.stringify(expected.canonicalRole)}`,
    );
  }
  validateName(expected, node, path, errors);
  if (Object.hasOwn(expected, "value") && !same(node.value, expected.value)) {
    errors.push(
      `${path}.value ${JSON.stringify(node.value)} != ${JSON.stringify(expected.value)}`,
    );
  }
  if (isRecord(expected.numericRange)) {
    if (!isRecord(node.numericRange) ||
        node.numericRange.min !== expected.numericRange.min ||
        node.numericRange.max !== expected.numericRange.max) {
      errors.push(
        `${path}.numericRange must be ${expected.numericRange.min}..${expected.numericRange.max}`,
      );
    }
  }
  if (!isRecord(node.state)) {
    errors.push(`${path}.state must be an object`);
  } else {
    for (const [key, value] of Object.entries(expected.state ?? {})) {
      if (!Object.hasOwn(node.state, key)) {
        errors.push(`${path}.state.${key} is missing`);
      } else if (!same(node.state[key], value)) {
        errors.push(
          `${path}.state.${key} ${JSON.stringify(node.state[key])} != ${JSON.stringify(value)}`,
        );
      }
    }
  }
  if (!Array.isArray(node.actions)) {
    errors.push(`${path}.actions must be an array`);
  }
  const requiredActions =
    probe.webAccessibilityTree.captureMethods?.[family]?.nativeActionRequirements?.[id] ?? [];
  if (Array.isArray(node.actions)) {
    for (const action of requiredActions) {
      if (!node.actions.includes(action)) {
        errors.push(`${path}.actions is missing ${action}`);
      }
    }
  }
  if (isChromiumCdpFamily(family) && !Number.isInteger(node.backendDOMNodeId)) {
    errors.push(`${path}.backendDOMNodeId must be an integer`);
  }
  if (family === "safari" && !isNonEmptyString(node.domIdentifier)) {
    errors.push(`${path}.domIdentifier must not be empty`);
  }
};

const validateBrowserIdentity = (browser, label, errors) => {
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
    errors.push(`${label}.family must be one of ${[...FAMILY_ENGINES.keys()].join(", ")}`);
    return;
  }
  if (browser.engine !== FAMILY_ENGINES.get(browser.family)) {
    errors.push(`${label}.engine must be ${FAMILY_ENGINES.get(browser.family)}`);
  }
  const inferred = inferBrowserIdentity(browser.product ?? "", browser.userAgent ?? "");
  if (inferred.family !== browser.family) {
    errors.push(`${label}.family ${browser.family} does not match product/userAgent`);
  }
  if (!PRESENTER_ROUTES.has(browser.presenterRoute)) {
    errors.push(`${label}.presenterRoute must be browser-webgpu or browser-canvas2d`);
  }
};

const validateProvenance = (provenance, entry, label, errors) => {
  if (!isRecord(provenance)) {
    errors.push(`${label} must be an object`);
    return;
  }
  if (provenance.kind !== "matching-host-artifact") {
    errors.push(`${label}.kind must be matching-host-artifact`);
  }
  if (!isIsoDate(provenance.verifiedOn)) {
    errors.push(`${label}.verifiedOn must be a real ISO date`);
  }
  if (!isIsoDateTime(provenance.capturedAt)) {
    errors.push(`${label}.capturedAt must be an ISO-8601 UTC timestamp`);
  }
  for (const field of ["host", "os", "architecture", "tool", "reproduceCommand"]) {
    if (!isNonEmptyString(provenance[field])) {
      errors.push(`${label}.${field} must not be empty`);
    }
  }
  if (!isArtifactPath(provenance.artifact)) {
    errors.push(`${label}.artifact must be a repository-relative artifacts/ path`);
  }
  if (!/^[a-f0-9]{64}$/.test(provenance.artifactSha256 ?? "")) {
    errors.push(`${label}.artifactSha256 must be a lowercase SHA-256 digest`);
  }
  if (!isArtifactPath(provenance.manifest)) {
    errors.push(`${label}.manifest must be a repository-relative artifacts/ path`);
  }
  if (provenance.browser !== undefined) {
    errors.push(`${label}.browser must stay on the entry so it cannot diverge`);
  }
  if (!isNonEmptyString(entry.idMapping)) {
    errors.push(`${label}.idMapping must describe how canonical ids were mapped`);
  }
};

const validateBlocker = (blocker, label, errors) => {
  if (!isRecord(blocker)) {
    errors.push(`${label} must be an object`);
    return;
  }
  if (!new Set(["browser-capability", "host-prerequisite", "evidence-boundary"])
    .has(blocker.kind)) {
    errors.push(`${label}.kind is not a supported accessibility blocker`);
  }
  for (const field of ["missing", "detail"]) {
    if (!isNonEmptyString(blocker[field])) {
      errors.push(`${label}.${field} must not be empty`);
    }
  }
};

const validateDialogEvidence = (probe, family, entry, errors, label) => {
  const activation = probe.webAccessibilityTree.dialogActivation;
  const expectedActivationKind =
    probe.webAccessibilityTree.captureMethods?.[family]?.activationKind ?? "";
  const evidence = entry.dialogEvidence;
  if (!isRecord(evidence)) {
    errors.push(`${label}.dialogEvidence must be an object`);
    return;
  }
  if (evidence.dialogInitiallyPresent !== false) {
    errors.push(`${label}.dialogEvidence.dialogInitiallyPresent must be false`);
  }
  if (evidence.backgroundIsolated !== true) {
    errors.push(`${label}.dialogEvidence.backgroundIsolated must be true`);
  }
  const initialIds = webAccessibilityInitialIds(probe);
  if (!same(evidence.initialSemanticIds, initialIds)) {
    errors.push(
      `${label}.dialogEvidence.initialSemanticIds must match the canonical non-dialog ids`,
    );
  }
  if (!same(evidence.afterSemanticIds, [activation.dialog])) {
    errors.push(
      `${label}.dialogEvidence.afterSemanticIds must contain only ${activation.dialog}`,
    );
  }
  const receipt = evidence.activationReceipt;
  if (!isRecord(receipt)) {
    errors.push(`${label}.dialogEvidence.activationReceipt must be an object`);
  } else {
    for (const field of ["kind", "nativeAction", "status", "beforeGeneration", "afterGeneration"]) {
      if (!isNonEmptyString(receipt[field])) {
        errors.push(`${label}.dialogEvidence.activationReceipt.${field} must not be empty`);
      }
    }
    if (receipt.status !== "passed") {
      errors.push(`${label}.dialogEvidence.activationReceipt.status must be passed`);
    }
    if (receipt.beforeGeneration === receipt.afterGeneration) {
      errors.push(`${label}.dialogEvidence.activationReceipt must advance a generation`);
    }
  }
  if (evidence.activationTarget !== activation.target) {
    errors.push(`${label}.dialogEvidence.activationTarget must be ${activation.target}`);
  }
  if (evidence.activationKind !== expectedActivationKind) {
    errors.push(
      `${label}.dialogEvidence.activationKind must be ${expectedActivationKind}`,
    );
  }
  validateCanonicalNode(
    probe,
    family,
    activation.dialog,
    evidence.node,
    `${label}.dialogEvidence.node`,
    errors,
  );
};

export const validateWebAccessibilityCanonicalNodes = (probe, family, nodes) => {
  const errors = [];
  const initialIds = webAccessibilityInitialIds(probe);
  if (!Array.isArray(nodes) || nodes.length !== initialIds.length) {
    return ["nodes must contain every canonical non-dialog id"];
  }
  const seen = new Set();
  for (const [index, node] of nodes.entries()) {
    if (!isRecord(node)) {
      errors.push(`nodes[${index}] must be an object`);
      continue;
    }
    if (seen.has(node.id)) errors.push(`nodes contains duplicate id ${node.id}`);
    seen.add(node.id);
    validateCanonicalNode(
      probe,
      family,
      node.id,
      node,
      `nodes[${index}]`,
      errors,
    );
  }
  for (const id of initialIds) {
    if (!seen.has(id)) errors.push(`nodes is missing ${id}`);
  }
  return errors;
};

export const validateWebAccessibilityDialog = (probe, family, dialogEvidence) => {
  const errors = [];
  validateDialogEvidence(
    probe,
    family,
    { dialogEvidence },
    errors,
    "accessibility",
  );
  return errors;
};

const validateArtifact = (repoRoot, probe, family, entry, errors, label) => {
  const artifactPath = join(repoRoot, entry.provenance.artifact);
  if (!existsSync(artifactPath)) {
    errors.push(`${label}.provenance.artifact does not exist: ${entry.provenance.artifact}`);
    return;
  }
  const actualSha = sha256File(artifactPath);
  if (actualSha !== entry.provenance.artifactSha256) {
    errors.push(`${label}.provenance.artifactSha256 does not match the AX snapshot`);
  }
  let artifact;
  try {
    artifact = readJson(repoRoot, entry.provenance.artifact);
  } catch (error) {
    errors.push(`${label}.provenance.artifact is invalid JSON: ${error.message}`);
    return;
  }
  if (artifact.mode !== "web-accessibility-tree" ||
      artifact.source !== WEB_ACCESSIBILITY_MATRIX_SOURCE) {
    errors.push(`${label}.provenance.artifact has the wrong mode/source`);
  }
  const capture = artifact.capture;
  if (!isRecord(capture)) {
    errors.push(`${label}.provenance.artifact.capture must be an object`);
  } else {
    for (const field of ["method", "platformQuery", "activationKind"]) {
      const entryField = field === "method" ? "captureMethod" : field;
      if (capture[field] !== entry[entryField]) {
        errors.push(
          `${label}.provenance.artifact.capture.${field} does not match the matrix`,
        );
      }
    }
    if (!same(capture.browser, entry.browser)) {
      errors.push(`${label}.provenance.artifact.capture.browser does not match the matrix`);
    }
    for (const field of ["host", "os", "architecture", "capturedAt"]) {
      if (capture[field] !== entry.provenance[field]) {
        errors.push(`${label}.provenance.artifact.capture.${field} does not match provenance`);
      }
    }
  }
  const chromiumCdp = isChromiumCdpFamily(family);
  const normalize = chromiumCdp
    ? normalizeChromeAccessibilityNode
    : normalizeSafariAccessibilityNode;
  const mappingKey = chromiumCdp
    ? "semanticIdByBackendNodeId"
    : "semanticIdByDomIdentifier";
  const initialMapping = artifact.initial?.mapping?.[mappingKey];
  if (!isRecord(initialMapping) || !Array.isArray(artifact.initial?.nodes)) {
    errors.push(`${label}.provenance.artifact.initial snapshot/mapping is incomplete`);
  } else {
    const normalizedInitial = [];
    for (const id of webAccessibilityInitialIds(probe)) {
      const nativeId = Object.entries(initialMapping)
        .find(([, semanticId]) => semanticId === id)?.[0];
      const rawNode = artifact.initial.nodes.find(node =>
        chromiumCdp
          ? `${node.backendDOMNodeId}` === `${nativeId}`
          : node.domIdentifier === nativeId,
      );
      if (!rawNode) {
        errors.push(`${label}.provenance.artifact.initial is missing ${id}`);
        continue;
      }
      normalizedInitial.push(
        chromiumCdp
          ? normalize(probe, { ...rawNode, semanticId: id }, family)
          : normalize(probe, { ...rawNode, semanticId: id }),
      );
    }
    if (!same(normalizedInitial, entry.nodes)) {
      errors.push(`${label}.nodes do not match the initial AX snapshot`);
    }
  }
  const dialogId = webAccessibilityDialogId(probe);
  const dialogMapping = artifact.dialog?.mapping?.[mappingKey];
  if (!isRecord(dialogMapping) || !Array.isArray(artifact.dialog?.nodes)) {
    errors.push(`${label}.provenance.artifact.dialog snapshot/mapping is incomplete`);
  } else {
    const nativeId = Object.entries(dialogMapping)
      .find(([, semanticId]) => semanticId === dialogId)?.[0];
    const rawDialog = artifact.dialog.nodes.find(node =>
      chromiumCdp
        ? `${node.backendDOMNodeId}` === `${nativeId}`
        : node.domIdentifier === nativeId,
    );
    if (!rawDialog) {
      errors.push(`${label}.provenance.artifact.dialog is missing ${dialogId}`);
    } else if (!same(
      chromiumCdp
        ? normalize(probe, { ...rawDialog, semanticId: dialogId }, family)
        : normalize(probe, { ...rawDialog, semanticId: dialogId }),
      entry.dialogEvidence.node,
    )) {
      errors.push(`${label}.dialogEvidence.node does not match the dialog AX snapshot`);
    }
  }
  if (!same(artifact.dialogActivation, entry.dialogEvidence)) {
    errors.push(`${label}.dialogEvidence does not match the AX snapshot receipt`);
  }
  if (!isArtifactPath(entry.provenance.manifest)) return;
  const manifestPath = join(repoRoot, entry.provenance.manifest);
  if (!existsSync(manifestPath)) {
    errors.push(`${label}.provenance.manifest does not exist: ${entry.provenance.manifest}`);
    return;
  }
  try {
    const manifest = readJson(repoRoot, entry.provenance.manifest);
    if (!same(manifest.matrixEvidence, entry)) {
      errors.push(`${label}.provenance.manifest.matrixEvidence does not match the matrix`);
    }
  } catch (error) {
    errors.push(`${label}.provenance.manifest is invalid JSON: ${error.message}`);
  }
};

const validateFamilyEntry = (
  repoRoot,
  probe,
  entry,
  index,
  requireArtifacts,
  errors,
) => {
  const label = `accessibilityTree.families[${index}]`;
  if (!isRecord(entry)) {
    errors.push(`${label} must be an object`);
    return;
  }
  if (!WEB_ACCESSIBILITY_FAMILIES.includes(entry.family)) {
    errors.push(`${label}.family is not a required web family`);
  }
  if (!FAMILY_ENGINES.has(entry.family) ||
      entry.engine !== FAMILY_ENGINES.get(entry.family)) {
    errors.push(`${label}.engine must match family ${entry.family}`);
  }
  if (!STATUSES.has(entry.status)) {
    errors.push(`${label}.status must be passed, blocked, unverified, or failed`);
  }
  if (!isNonEmptyString(entry.reason)) {
    errors.push(`${label}.reason must not be empty`);
  }
  const expectedRole = ENGINE_ROLES.get(entry.family);
  if (entry.engineDistinctRole !== expectedRole) {
    errors.push(
      `${label}.engineDistinctRole must be ${expectedRole} for ${entry.family}`,
    );
  }
  validateBrowserIdentity(entry.browser, `${label}.browser`, errors);
  if (entry.browser?.family !== entry.family) {
    errors.push(`${label}.browser.family must match ${entry.family}`);
  }
  if (entry.browser?.engine !== entry.engine) {
    errors.push(`${label}.browser.engine must match ${entry.engine}`);
  }
  if (entry.status !== "passed") {
    if (entry.captureMethod !== "not-captured" ||
        entry.platformQuery !== "not-run" ||
        entry.activationKind !== "not-run") {
      errors.push(`${label} must not claim a capture while status is ${entry.status}`);
    }
    if (entry.nodes !== undefined || entry.dialogEvidence !== undefined) {
      errors.push(`${label} must not carry AX nodes without a passed capture`);
    }
    validateBlocker(entry.blocker, `${label}.blocker`, errors);
    if (entry.family === "edge" &&
        !`${entry.reason ?? ""}`.includes("Chromium")) {
      errors.push(`${label}.reason must state that Edge shares the Chromium engine`);
    }
    if (entry.family === "firefox" &&
        !`${entry.blocker?.detail ?? ""}`.includes("No WebGPU adapter available.")) {
      errors.push(`${label}.blocker.detail must retain the exact WebGPU adapter failure`);
    }
    return;
  }
  const capture = webAccessibilityCapture(probe, entry.family);
  if (!isRecord(capture)) {
    errors.push(`${label} has no probe capture method for ${entry.family}`);
  } else {
    for (const field of ["method", "platformQuery", "activationKind"]) {
      if (entry[field === "method" ? "captureMethod" : field] !== capture[field]) {
        errors.push(
          `${label}.${field === "method" ? "captureMethod" : field} must be ${capture[field]}`,
        );
      }
    }
  }
  validateProvenance(entry.provenance, entry, `${label}.provenance`, errors);
  const initialIds = webAccessibilityInitialIds(probe);
  if (!Array.isArray(entry.nodes) || entry.nodes.length !== initialIds.length) {
    errors.push(`${label}.nodes must contain every canonical non-dialog id`);
  } else {
    const seen = new Set();
    for (const [nodeIndex, node] of entry.nodes.entries()) {
      if (!isRecord(node)) {
        errors.push(`${label}.nodes[${nodeIndex}] must be an object`);
        continue;
      }
      if (seen.has(node.id)) {
        errors.push(`${label}.nodes contains duplicate id ${node.id}`);
      }
      seen.add(node.id);
      validateCanonicalNode(
        probe,
        entry.family,
        node.id,
        node,
        `${label}.nodes[${nodeIndex}]`,
        errors,
      );
    }
    for (const id of initialIds) {
      if (!seen.has(id)) errors.push(`${label}.nodes is missing ${id}`);
    }
  }
  validateDialogEvidence(probe, entry.family, entry, errors, label);
  if (requireArtifacts) {
    validateArtifact(repoRoot, probe, entry.family, entry, errors, label);
  }
};

export const validateWebAccessibilityTreeSection = (
  repoRoot,
  section,
  probe,
  { requireArtifacts = false } = {},
) => {
  const errors = [];
  const root = resolve(repoRoot);
  if (!isRecord(section)) return ["accessibilityTree must be an object"];
  if (section.source !== WEB_ACCESSIBILITY_MATRIX_SOURCE) {
    errors.push(`accessibilityTree.source must be ${WEB_ACCESSIBILITY_MATRIX_SOURCE}`);
  }
  if (section.level !== "L2") {
    errors.push("accessibilityTree.level must be L2; AX-tree evidence is not screen-reader L3");
  }
  if (section.screenReaderEvidence !== "not-claimed") {
    errors.push("accessibilityTree.screenReaderEvidence must be not-claimed");
  }
  if (!isNonEmptyString(section.evidenceBoundary)) {
    errors.push("accessibilityTree.evidenceBoundary must not be empty");
  }
  const initialIds = webAccessibilityInitialIds(probe);
  if (!same(section.requiredInitialCanonicalIds, initialIds)) {
    errors.push(
      "accessibilityTree.requiredInitialCanonicalIds must match the canonical Probe contract",
    );
  }
  if (section.dialogCanonicalId !== webAccessibilityDialogId(probe)) {
    errors.push(
      `accessibilityTree.dialogCanonicalId must be ${webAccessibilityDialogId(probe)}`,
    );
  }
  if (!Array.isArray(section.requiredFamilies)) {
    errors.push("accessibilityTree.requiredFamilies must be an array");
  } else {
    for (const family of WEB_ACCESSIBILITY_FAMILIES) {
      if (!section.requiredFamilies.includes(family)) {
        errors.push(`accessibilityTree.requiredFamilies is missing ${family}`);
      }
    }
  }
  if (!same(
    section.engineDistinctFamilies,
    WEB_ACCESSIBILITY_ENGINE_DISTINCT_FAMILIES,
  )) {
    errors.push(
      "accessibilityTree.engineDistinctFamilies must be chrome,safari for this evidence",
    );
  }
  if (!Array.isArray(section.families)) {
    errors.push("accessibilityTree.families must be an array");
    return errors;
  }
  const seen = new Set();
  section.families.forEach((entry, index) => {
    validateFamilyEntry(root, probe, entry, index, requireArtifacts, errors);
    if (isRecord(entry) && isNonEmptyString(entry.family)) {
      if (seen.has(entry.family)) {
        errors.push(`accessibilityTree.families contains duplicate ${entry.family}`);
      }
      seen.add(entry.family);
    }
  });
  for (const family of WEB_ACCESSIBILITY_FAMILIES) {
    if (!seen.has(family)) {
      errors.push(`accessibilityTree.families is missing ${family}`);
    }
  }
  for (const family of WEB_ACCESSIBILITY_PASSED_FAMILIES) {
    const entry = section.families.find(item => item?.family === family);
    if (entry?.status !== "passed") {
      errors.push(`accessibilityTree requires a passed ${family} AX-tree capture`);
    }
  }
  const firefox = section.families.find(item => item?.family === "firefox");
  if (firefox?.status !== "blocked") {
    errors.push("accessibilityTree.firefox must remain blocked without a captured AX snapshot");
  }
  return errors;
};

export const loadWebAccessibilityProbe = repoRoot =>
  readJson(resolve(repoRoot), "checks/accessibility-probe.json");
