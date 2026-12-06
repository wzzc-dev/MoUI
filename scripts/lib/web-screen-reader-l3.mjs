import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { isDeepStrictEqual } from "node:util";
import { spawnSync } from "node:child_process";
import { inferBrowserIdentity } from "./web-browser-identity.mjs";
import { sha256File } from "./web-accessibility-tree.mjs";

export const WEB_SCREEN_READER_L3_SOURCE =
  "checks/accessibility-probe.json#screenReaderCoverage";
export const WEB_SCREEN_READER_L3_FAMILIES = [
  "chrome",
  "safari",
  "edge",
  "firefox",
];
export const WEB_VOICEOVER_CAPTURE_METHOD = "voiceover-caption-ocr";
export const WEB_VOICEOVER_NAVIGATION_KIND = "voiceover-item-chooser";
export const WEB_VOICEOVER_ACTIVATION_KIND = "voiceover-vo-space";

const STATUSES = new Set(["passed", "blocked", "unverified", "failed"]);
const SCREEN_READER_EVIDENCE_VALUES = new Set(["claimed", "not-claimed"]);
const FAMILY_ENGINES = new Map([
  ["chrome", "chromium"],
  ["edge", "chromium"],
  ["firefox", "gecko"],
  ["safari", "webkit"],
]);
const PRESENTER_ROUTES = new Set(["browser-webgpu", "browser-canvas2d"]);
const SOURCES = new Set(["voiceover-caption-ocr"]);
const BLOCKER_KINDS = new Set([
  "browser-capability",
  "host-prerequisite",
  "evidence-boundary",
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
const isIsoDateTime = value =>
  typeof value === "string" &&
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(value) &&
  !Number.isNaN(Date.parse(value));
const isArtifactPath = value =>
  isNonEmptyString(value) &&
  value.startsWith("artifacts/") &&
  !value.includes("..") &&
  !value.startsWith("/");
const isSha256 = value => /^[a-f0-9]{64}$/.test(value ?? "");
const same = (left, right) => isDeepStrictEqual(left, right);

export const normalizeCaptionOcr = value =>
  `${value ?? ""}`
    .replace(/\r/g, "\n")
    .split("\n")
    .map(line => line.trim())
    .filter(Boolean)
    .join(" ")
    .replace(/^[×X]\s*/u, "")
    .replace(/\s+/g, " ")
    .trim();

export const webScreenReaderNavigableIds = probe => {
  const ids = probe?.screenReaderCoverage?.navigable;
  if (!Array.isArray(ids) || ids.length === 0) {
    throw new Error("probe.screenReaderCoverage.navigable is required");
  }
  return [...ids];
};

export const webScreenReaderStructuralIds = probe => {
  const ids = probe?.screenReaderCoverage?.structural;
  if (!Array.isArray(ids)) {
    throw new Error("probe.screenReaderCoverage.structural is required");
  }
  return [...ids];
};

const readJson = (root, relativePath) =>
  JSON.parse(readFileSync(join(root, relativePath), "utf8"));

const expectedLabel = (probe, id) => {
  const expected = probe?.webAccessibilityTree?.expected?.[id];
  if (isNonEmptyString(expected?.namePrefix)) return expected.namePrefix.trim();
  if (isNonEmptyString(expected?.name)) return expected.name.trim();
  return "";
};

const labelObserved = (probe, id, text) => {
  const label = expectedLabel(probe, id);
  return label.length > 0 && `${text ?? ""}`.includes(label);
};

const validateBrowser = (browser, family, label, errors) => {
  if (!isRecord(browser)) {
    errors.push(`${label} must be an object`);
    return;
  }
  for (const field of [
    "family", "engine", "product", "version", "userAgent", "presenterRoute",
  ]) {
    if (!isNonEmptyString(browser[field])) {
      errors.push(`${label}.${field} must not be empty`);
    }
  }
  if (!FAMILY_ENGINES.has(browser.family)) {
    errors.push(`${label}.family is not a known web family`);
  } else if (browser.engine !== FAMILY_ENGINES.get(browser.family)) {
    errors.push(`${label}.engine must be ${FAMILY_ENGINES.get(browser.family)}`);
  }
  if (browser.family !== family) {
    errors.push(`${label}.family ${browser.family} != ${family}`);
  }
  const inferred = inferBrowserIdentity(browser.product ?? "", browser.userAgent ?? "");
  if (inferred.family !== browser.family) {
    errors.push(`${label}.family ${browser.family} does not match product/userAgent`);
  }
  if (!PRESENTER_ROUTES.has(browser.presenterRoute)) {
    errors.push(`${label}.presenterRoute must be browser-webgpu or browser-canvas2d`);
  }
};

const validateCaption = (caption, label, errors, { required = true } = {}) => {
  if (caption === undefined && !required) return;
  if (!isRecord(caption)) {
    errors.push(`${label} must be an object`);
    return;
  }
  if (!isArtifactPath(caption.path)) {
    errors.push(`${label}.path must be a repository-relative artifacts/ path`);
  }
  if (!isSha256(caption.sha256)) {
    errors.push(`${label}.sha256 must be a lowercase SHA-256 digest`);
  }
};

const validateChooserCaption = (caption, label, errors) => {
  validateCaption(caption, label, errors);
  if (!isRecord(caption)) return;
  if (!Number.isInteger(caption.windowId) || caption.windowId <= 0) {
    errors.push(`${label}.windowId must be a positive caption-window id`);
  }
  if (!isNonEmptyString(caption.text)) {
    errors.push(`${label}.text must not be empty`);
  }
  if (!isNonEmptyString(caption.rawOcrText)) {
    errors.push(`${label}.rawOcrText must not be empty`);
  } else if (normalizeCaptionOcr(caption.rawOcrText) !== caption.text) {
    errors.push(`${label}.text must be the normalized OCR text`);
  }
};

const chooserCaptionObserved = (probe, id, caption) =>
  isRecord(caption) && labelObserved(probe, id, caption.text);

const validateNavigation = (navigation, label, errors, { requireVoSpace = false } = {}) => {
  if (!Array.isArray(navigation) || navigation.length === 0) {
    errors.push(`${label} must be a non-empty array`);
    return;
  }
  let sawVoSpace = false;
  for (const [index, step] of navigation.entries()) {
    const stepLabel = `${label}[${index}]`;
    if (!isRecord(step)) {
      errors.push(`${stepLabel} must be an object`);
      continue;
    }
    if (!isNonEmptyString(step.kind)) {
      errors.push(`${stepLabel}.kind must not be empty`);
    }
    if (!isNonEmptyString(step.command) && !isNonEmptyString(step.shortcut)) {
      errors.push(`${stepLabel} must record a command or shortcut`);
    }
    if (step.shortcut === "VO+Space") sawVoSpace = true;
  }
  if (requireVoSpace && !sawVoSpace) {
    errors.push(`${label} must record the VO+Space selection step`);
  }
};

const validateObservation = (probe, observation, label, errors) => {
  if (!isRecord(observation)) {
    errors.push(`${label} must be an object`);
    return;
  }
  const id = observation.id;
  if (!isNonEmptyString(id)) {
    errors.push(`${label}.id must not be empty`);
    return;
  }
  if (!webScreenReaderNavigableIds(probe).includes(id)) {
    errors.push(`${label}.id ${id} is not a navigable canonical id`);
  }
  if (observation.result !== "observed") {
    errors.push(`${label}.result must be observed`);
  }
  if (!SOURCES.has(observation.source)) {
    errors.push(`${label}.source must be ${[...SOURCES].join(", ")}; AX/DOM text is not L3 speech`);
  }
  if (!isNonEmptyString(observation.spokenText)) {
    errors.push(`${label}.spokenText must not be empty`);
  } else if (!labelObserved(probe, id, observation.spokenText)) {
    errors.push(
      `${label}.spokenText does not contain the canonical label ${JSON.stringify(expectedLabel(probe, id))}`,
    );
  }
  if (!isNonEmptyString(observation.rawOcrText)) {
    errors.push(`${label}.rawOcrText must not be empty`);
  } else if (normalizeCaptionOcr(observation.rawOcrText) !== observation.spokenText) {
    errors.push(`${label}.spokenText must be the normalized OCR text, not a typed label`);
  }
  validateChooserCaption(
    observation.chooserCaption,
    `${label}.chooserCaption`,
    errors,
  );
  if (!chooserCaptionObserved(probe, id, observation.chooserCaption)) {
    errors.push(
      `${label}.chooserCaption.text must contain the canonical label ${JSON.stringify(expectedLabel(probe, id))}`,
    );
  }
  if (!isIsoDateTime(observation.observedAt)) {
    errors.push(`${label}.observedAt must be an ISO-8601 UTC timestamp`);
  }
  validateNavigation(observation.navigation, `${label}.navigation`, errors, {
    requireVoSpace: true,
  });
  validateCaption(observation.caption, `${label}.caption`, errors);
  if (isRecord(observation.caption) &&
      isArtifactPath(observation.caption.path) &&
      observation.caption.path.endsWith(".png") === false) {
    errors.push(`${label}.caption.path must point at a captured PNG`);
  }
};

const validateDialog = (probe, dialog, label, errors) => {
  if (!isRecord(dialog)) {
    errors.push(`${label} must be an object`);
    return;
  }
  const dialogId = probe?.webAccessibilityTree?.dialogActivation?.dialog ?? "";
  const targetId = probe?.webAccessibilityTree?.dialogActivation?.target ?? "";
  if (dialog.dialogId !== dialogId) errors.push(`${label}.dialogId must be ${dialogId}`);
  if (dialog.activationTarget !== targetId) {
    errors.push(`${label}.activationTarget must be ${targetId}`);
  }
  if (dialog.dialogInitiallyPresent !== false) {
    errors.push(`${label}.dialogInitiallyPresent must be false`);
  }
  if (dialog.backgroundIsolated !== true) {
    errors.push(`${label}.backgroundIsolated must be true`);
  }
  for (const field of [
    "beforeGeneration", "afterGeneration", "beforeIds", "afterIds",
  ]) {
    if (dialog[field] === undefined) errors.push(`${label}.${field} is required`);
  }
  if (!isNonEmptyString(dialog.beforeGeneration)) {
    errors.push(`${label}.beforeGeneration must not be empty`);
  }
  if (!isNonEmptyString(dialog.afterGeneration)) {
    errors.push(`${label}.afterGeneration must not be empty`);
  }
  if (dialog.beforeGeneration === dialog.afterGeneration) {
    errors.push(`${label} activation must advance a semantics generation`);
  }
  const initialIds = webScreenReaderNavigableIds(probe)
    .filter(id => id !== dialogId);
  if (!same(dialog.beforeIds, initialIds)) {
    errors.push(`${label}.beforeIds must list the canonical non-dialog ids`);
  }
  if (!same(dialog.afterIds, [dialogId])) {
    errors.push(`${label}.afterIds must contain only ${dialogId}`);
  }
  validateNavigation(dialog.activation, `${label}.activation`, errors, {
    requireVoSpace: true,
  });
  if (!isNonEmptyString(dialog.activationSpokenText)) {
    errors.push(`${label}.activationSpokenText must not be empty`);
  }
  validateCaption(dialog.activationCaption, `${label}.activationCaption`, errors);

  const spoken = dialog.spokenOutput;
  if (!isRecord(spoken)) {
    errors.push(`${label}.spokenOutput must be an object`);
  } else {
    if (spoken.id !== dialogId) errors.push(`${label}.spokenOutput.id must be ${dialogId}`);
    if (!SOURCES.has(spoken.source)) {
      errors.push(`${label}.spokenOutput.source must be voiceover-caption-ocr`);
    }
    if (!isNonEmptyString(spoken.spokenText)) {
      errors.push(`${label}.spokenOutput.spokenText must not be empty`);
    }
    if (!isNonEmptyString(spoken.rawOcrText) ||
        normalizeCaptionOcr(spoken.rawOcrText) !== spoken.spokenText) {
      errors.push(`${label}.spokenOutput.spokenText must be the normalized OCR text`);
    }
    validateChooserCaption(
      spoken.chooserCaption,
      `${label}.spokenOutput.chooserCaption`,
      errors,
    );
    if (!chooserCaptionObserved(probe, dialogId, spoken.chooserCaption)) {
      errors.push(
        `${label}.spokenOutput.chooserCaption.text must contain the dialog label`,
      );
    }
    validateNavigation(spoken.navigation, `${label}.spokenOutput.navigation`, errors, {
      requireVoSpace: true,
    });
    validateCaption(spoken.caption, `${label}.spokenOutput.caption`, errors);
  }
  const dismissal = dialog.dismissal;
  if (!isRecord(dismissal)) {
    errors.push(`${label}.dismissal must be an object`);
  } else {
    if (!isNonEmptyString(dismissal.kind)) {
      errors.push(`${label}.dismissal.kind must not be empty`);
    }
    if (!isNonEmptyString(dismissal.generationBefore) ||
        !isNonEmptyString(dismissal.generationAfter) ||
        dismissal.generationBefore === dismissal.generationAfter) {
      errors.push(`${label}.dismissal must advance a semantics generation`);
    }
    if (!same(dismissal.idsAfter, initialIds)) {
      errors.push(`${label}.dismissal.idsAfter must restore the canonical non-dialog ids`);
    }
    if (dismissal.status !== "passed") {
      errors.push(`${label}.dismissal.status must be passed`);
    }
  }
};

const validateStructural = (probe, evidence, label, errors) => {
  if (!Array.isArray(evidence) || evidence.length === 0) {
    errors.push(`${label} must be a non-empty array`);
    return;
  }
  const structuralIds = webScreenReaderStructuralIds(probe);
  const seen = new Set();
  for (const [index, item] of evidence.entries()) {
    const itemLabel = `${label}[${index}]`;
    if (!isRecord(item)) {
      errors.push(`${itemLabel} must be an object`);
      continue;
    }
    if (!structuralIds.includes(item.id)) {
      errors.push(`${itemLabel}.id must be one of ${structuralIds.join(", ")}`);
    }
    if (seen.has(item.id)) errors.push(`${label} contains duplicate id ${item.id}`);
    seen.add(item.id);
    if (item.presentInAxTree !== true) {
      errors.push(`${itemLabel}.presentInAxTree must be true`);
    }
    if (item.navigable !== false) {
      errors.push(`${itemLabel}.navigable must be false for structural evidence`);
    }
    if (item.linearTraversal !== "excluded") {
      errors.push(`${itemLabel}.linearTraversal must be excluded`);
    }
    if (!isNonEmptyString(item.reason)) {
      errors.push(`${itemLabel}.reason must not be empty`);
    }
    if (item.caption !== undefined) {
      validateCaption(item.caption, `${itemLabel}.caption`, errors);
    }
  }
  for (const id of structuralIds) {
    if (!seen.has(id)) errors.push(`${label} is missing ${id}`);
  }
};

const validateProvenance = (provenance, label, errors) => {
  if (!isRecord(provenance)) {
    errors.push(`${label} must be an object`);
    return;
  }
  if (provenance.kind !== "matching-host-artifact") {
    errors.push(`${label}.kind must be matching-host-artifact`);
  }
  for (const field of [
    "authorizedBy", "authorization", "host", "os", "osBuild", "architecture",
    "commit", "tool", "reproduceCommand",
  ]) {
    if (!isNonEmptyString(provenance[field])) {
      errors.push(`${label}.${field} must not be empty`);
    }
  }
  if (!isIsoDate(provenance.verifiedOn)) {
    errors.push(`${label}.verifiedOn must be a real ISO date`);
  }
  if (!isIsoDateTime(provenance.observedAt)) {
    errors.push(`${label}.observedAt must be an ISO-8601 UTC timestamp`);
  }
  if (!/^[a-f0-9]{40}$/.test(provenance.commit ?? "")) {
    errors.push(`${label}.commit must be a full lowercase git commit`);
  }
  if (!Array.isArray(provenance.commands) || provenance.commands.length === 0 ||
      provenance.commands.some(command => !isNonEmptyString(command))) {
    errors.push(`${label}.commands must list the exact commands used`);
  }
  if (!isArtifactPath(provenance.artifact)) {
    errors.push(`${label}.artifact must be a repository-relative artifacts/ path`);
  }
  if (!isSha256(provenance.artifactSha256)) {
    errors.push(`${label}.artifactSha256 must be a lowercase SHA-256 digest`);
  }
  if (!isArtifactPath(provenance.manifest)) {
    errors.push(`${label}.manifest must be a repository-relative artifacts/ path`);
  }
};

const validateBlockedEntry = (entry, label, errors) => {
  if (entry.captureMethod !== "not-captured" ||
      entry.navigationKind !== "not-run" ||
      entry.activationKind !== "not-run") {
    errors.push(`${label} must not claim a capture while status is ${entry.status}`);
  }
  if (entry.observations !== undefined || entry.dialogEvidence !== undefined) {
    errors.push(`${label} must not carry speech observations without a passed capture`);
  }
  if (!isRecord(entry.blocker)) {
    errors.push(`${label}.blocker must be an object`);
    return;
  }
  if (!BLOCKER_KINDS.has(entry.blocker.kind)) {
    errors.push(`${label}.blocker.kind is not a supported blocker`);
  }
  for (const field of ["missing", "detail"]) {
    if (!isNonEmptyString(entry.blocker[field])) {
      errors.push(`${label}.blocker.${field} must not be empty`);
    }
  }
};

const verifyArtifacts = (repoRoot, probe, entry, label, errors, verifyCaptions) => {
  const artifactPath = join(repoRoot, entry.provenance.artifact);
  if (!existsSync(artifactPath)) {
    errors.push(`${label}.provenance.artifact does not exist: ${entry.provenance.artifact}`);
  } else if (sha256File(artifactPath) !== entry.provenance.artifactSha256) {
    errors.push(`${label}.provenance.artifactSha256 does not match the session artifact`);
  }
  const manifestPath = join(repoRoot, entry.provenance.manifest);
  if (!existsSync(manifestPath)) {
    errors.push(`${label}.provenance.manifest does not exist: ${entry.provenance.manifest}`);
    return;
  }
  let manifest;
  try {
    manifest = readJson(repoRoot, entry.provenance.manifest);
  } catch (error) {
    errors.push(`${label}.provenance.manifest is invalid JSON: ${error.message}`);
    return;
  }
  if (manifest.kind !== "web-voiceover-l3-manifest" ||
      manifest.level !== "L3" ||
      manifest.family !== entry.family ||
      !same(manifest.evidence, entry)) {
    errors.push(`${label}.provenance.manifest does not contain the same L3 evidence`);
  }
  if (isRecord(manifest.session) &&
      manifest.session.path !== entry.provenance.artifact) {
    errors.push(`${label}.provenance.manifest.session.path does not match provenance.artifact`);
  }
  if (isRecord(manifest.session) &&
      manifest.session.sha256 !== entry.provenance.artifactSha256) {
    errors.push(`${label}.provenance.manifest.session.sha256 does not match provenance.artifactSha256`);
  }
  const captionPairs = [
    ...(entry.observations ?? []).flatMap(item => [
      {
        caption: item.chooserCaption,
        rawOcrText: item.chooserCaption?.rawOcrText,
      },
      {
        caption: item.caption,
        rawOcrText: item.rawOcrText,
      },
    ]),
    {
      caption: entry.dialogEvidence?.activationCaption,
      rawOcrText: entry.dialogEvidence?.activationRawOcrText,
    },
    {
      caption: entry.dialogEvidence?.spokenOutput?.chooserCaption,
      rawOcrText: entry.dialogEvidence?.spokenOutput?.chooserCaption?.rawOcrText,
    },
    {
      caption: entry.dialogEvidence?.spokenOutput?.caption,
      rawOcrText: entry.dialogEvidence?.spokenOutput?.rawOcrText,
    },
    ...(entry.structuralEvidence ?? []).map(item => ({
      caption: item.caption,
      rawOcrText: item.rawOcrText,
    })),
  ].filter(pair => isRecord(pair.caption));
  for (const [index, pair] of captionPairs.entries()) {
    const { caption } = pair;
    const captionPath = join(repoRoot, caption.path);
    if (!existsSync(captionPath)) {
      errors.push(`${label}.caption[${index}] does not exist: ${caption.path}`);
      continue;
    }
    if (sha256File(captionPath) !== caption.sha256) {
      errors.push(`${label}.caption[${index}].sha256 does not match the PNG`);
    }
    if (!verifyCaptions || process.platform !== "darwin") continue;
    const result = spawnSync(
      "xcrun",
      ["swift", "scripts/macos-caption-ocr.swift", captionPath],
      { cwd: repoRoot, encoding: "utf8", timeout: 30000 },
    );
    if (result.status !== 0) {
      errors.push(
        `${label}.caption[${index}] OCR verification failed: ` +
        `${(result.stderr || result.stdout || "").trim()}`,
      );
      continue;
    }
    const reOcr = normalizeCaptionOcr(result.stdout);
    const recorded = normalizeCaptionOcr(pair.rawOcrText);
    if (!recorded || (reOcr !== recorded && !reOcr.includes(recorded))) {
      errors.push(
        `${label}.caption[${index}] OCR re-check ${JSON.stringify(reOcr)} ` +
        `does not contain the recorded ${JSON.stringify(recorded)}`,
      );
    }
  }
};

const validateFamily = (
  repoRoot,
  probe,
  entry,
  index,
  { requireArtifacts, verifyCaptions },
  errors,
) => {
  const label = `screenReaderL3.families[${index}]`;
  if (!isRecord(entry)) {
    errors.push(`${label} must be an object`);
    return;
  }
  if (!WEB_SCREEN_READER_L3_FAMILIES.includes(entry.family)) {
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
  validateBrowser(entry.browser, entry.family, `${label}.browser`, errors);
  if (entry.status !== "passed") {
    validateBlockedEntry(entry, label, errors);
    if (entry.family === "firefox" &&
        !`${entry.blocker?.detail ?? ""}`.includes("No WebGPU adapter available.")) {
      errors.push(`${label}.blocker.detail must retain the exact WebGPU adapter failure`);
    }
    return;
  }
  if (entry.captureMethod !== WEB_VOICEOVER_CAPTURE_METHOD) {
    errors.push(`${label}.captureMethod must be ${WEB_VOICEOVER_CAPTURE_METHOD}`);
  }
  if (entry.navigationKind !== WEB_VOICEOVER_NAVIGATION_KIND) {
    errors.push(`${label}.navigationKind must be ${WEB_VOICEOVER_NAVIGATION_KIND}`);
  }
  if (entry.activationKind !== WEB_VOICEOVER_ACTIVATION_KIND) {
    errors.push(`${label}.activationKind must be ${WEB_VOICEOVER_ACTIVATION_KIND}`);
  }
  if (entry.browser?.presenterRoute !== "browser-webgpu") {
    errors.push(`${label}.browser.presenterRoute must be browser-webgpu for L3`);
  }
  const voiceOver = entry.voiceOver;
  if (!isRecord(voiceOver)) {
    errors.push(`${label}.voiceOver must be an object`);
  } else {
    if (!isNonEmptyString(voiceOver.version)) {
      errors.push(`${label}.voiceOver.version must not be empty`);
    }
    if (!isNonEmptyString(voiceOver.build)) {
      errors.push(`${label}.voiceOver.build must not be empty`);
    }
    if (!Number.isInteger(voiceOver.pid) || voiceOver.pid <= 0) {
      errors.push(`${label}.voiceOver.pid must be a positive integer`);
    }
    if (voiceOver.runningAtBegin !== true || voiceOver.runningAtEnd !== true) {
      errors.push(`${label}.voiceOver must be running at begin and end`);
    }
    if (voiceOver.accessibilityTrusted !== true) {
      errors.push(`${label}.voiceOver.accessibilityTrusted must be true`);
    }
  }
  validateProvenance(entry.provenance, `${label}.provenance`, errors);
  if (!Array.isArray(entry.observations)) {
    errors.push(`${label}.observations must be an array`);
  } else {
    const expected = webScreenReaderNavigableIds(probe)
      .filter(id => id !== probe.webAccessibilityTree.dialogActivation.dialog);
    const seen = new Set();
    for (const [observationIndex, observation] of entry.observations.entries()) {
      validateObservation(
        probe,
        observation,
        `${label}.observations[${observationIndex}]`,
        errors,
      );
      if (isRecord(observation) && isNonEmptyString(observation.id)) {
        if (seen.has(observation.id)) {
          errors.push(`${label}.observations contains duplicate ${observation.id}`);
        }
        seen.add(observation.id);
      }
    }
    for (const id of expected) {
      if (!seen.has(id)) errors.push(`${label}.observations is missing ${id}`);
    }
  }
  validateStructural(
    probe,
    entry.structuralEvidence,
    `${label}.structuralEvidence`,
    errors,
  );
  validateDialog(probe, entry.dialogEvidence, `${label}.dialogEvidence`, errors);
  if (requireArtifacts) {
    verifyArtifacts(repoRoot, probe, entry, label, errors, verifyCaptions);
  }
};

export const validateWebScreenReaderL3Section = (
  repoRoot,
  section,
  probe,
  {
    requirePassed = false,
    requireArtifacts = false,
    verifyCaptions = false,
    requireFamily = "",
  } = {},
) => {
  const root = resolve(repoRoot);
  const errors = [];
  if (!isRecord(section)) return ["screenReaderL3 must be an object"];
  if (section.level !== "L3") {
    errors.push("screenReaderL3.level must be L3; AX-tree evidence cannot satisfy L3");
  }
  if (section.source !== WEB_SCREEN_READER_L3_SOURCE) {
    errors.push(`screenReaderL3.source must be ${WEB_SCREEN_READER_L3_SOURCE}`);
  }
  if (!SCREEN_READER_EVIDENCE_VALUES.has(section.screenReaderEvidence)) {
    errors.push(
      "screenReaderL3.screenReaderEvidence must be claimed or not-claimed",
    );
  }
  if (!isRecord(section.screenReader)) {
    errors.push("screenReaderL3.screenReader must be an object");
  } else {
    for (const field of ["name", "version", "build"]) {
      if (!isNonEmptyString(section.screenReader[field])) {
        errors.push(`screenReaderL3.screenReader.${field} must not be empty`);
      }
    }
  }
  if (!isNonEmptyString(section.evidenceBoundary)) {
    errors.push("screenReaderL3.evidenceBoundary must not be empty");
  }
  if (!same(section.requiredNavigableCanonicalIds, webScreenReaderNavigableIds(probe))) {
    errors.push(
      "screenReaderL3.requiredNavigableCanonicalIds must match the canonical navigable ids",
    );
  }
  if (!same(section.structuralCanonicalIds, webScreenReaderStructuralIds(probe))) {
    errors.push(
      "screenReaderL3.structuralCanonicalIds must match the canonical structural ids",
    );
  }
  if (!isRecord(section.claim)) {
    errors.push("screenReaderL3.claim must be an object");
  } else {
    if (!isNonEmptyString(section.claim.scope)) {
      errors.push("screenReaderL3.claim.scope must not be empty");
    }
    if (typeof section.claim.webAccessibilityMature !== "boolean") {
      errors.push("screenReaderL3.claim.webAccessibilityMature must be a boolean");
    }
    if (!Array.isArray(section.claim.residualBoundaries)) {
      errors.push("screenReaderL3.claim.residualBoundaries must be an array");
    }
  }
  if (!Array.isArray(section.requiredPassedFamilies) ||
      section.requiredPassedFamilies.length === 0) {
    errors.push("screenReaderL3.requiredPassedFamilies must be a non-empty array");
  }
  if (!Array.isArray(section.families)) {
    errors.push("screenReaderL3.families must be an array");
    return errors;
  }
  const seen = new Set();
  section.families.forEach((entry, index) => {
    validateFamily(
      root,
      probe,
      entry,
      index,
      { requireArtifacts, verifyCaptions },
      errors,
    );
    if (isRecord(entry) && isNonEmptyString(entry.family)) {
      if (seen.has(entry.family)) {
        errors.push(`screenReaderL3.families contains duplicate ${entry.family}`);
      }
      seen.add(entry.family);
    }
  });
  for (const family of WEB_SCREEN_READER_L3_FAMILIES) {
    if (!seen.has(family)) {
      errors.push(`screenReaderL3.families is missing ${family}`);
    }
  }
  const passedFamilies = section.families
    .filter(entry => entry?.status === "passed")
    .map(entry => entry.family);
  if (section.screenReaderEvidence === "claimed" && passedFamilies.length === 0) {
    errors.push(
      "screenReaderL3.screenReaderEvidence cannot be claimed without a passed VoiceOver session",
    );
  }
  if (section.screenReaderEvidence === "not-claimed" && passedFamilies.length > 0) {
    errors.push(
      "screenReaderL3.screenReaderEvidence must be claimed when a family has passed L3",
    );
  }
  if (requirePassed) {
    const required = Array.isArray(section.requiredPassedFamilies)
      ? section.requiredPassedFamilies
      : [];
    if (requireFamily) required.push(requireFamily);
    for (const family of new Set(required)) {
      if (!passedFamilies.includes(family)) {
        errors.push(
          `screenReaderL3 requires a passed ${family} VoiceOver session; ` +
          "AX trees, DOM semantics, and typed labels are not L3",
        );
      }
    }
    if (passedFamilies.length === 0) {
      errors.push("screenReaderL3 has no passed VoiceOver session");
    }
  }
  if (!same(
    section.claim?.webAccessibilityMature,
    passedFamilies.length === WEB_SCREEN_READER_L3_FAMILIES.length,
  ) && section.claim?.webAccessibilityMature === true) {
    errors.push(
      "screenReaderL3.claim.webAccessibilityMature cannot be true while a family is not passed",
    );
  }
  return errors;
};

export const loadWebScreenReaderProbe = repoRoot =>
  readJson(resolve(repoRoot), "checks/accessibility-probe.json");
