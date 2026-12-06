#!/usr/bin/env node

import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import {
  isPlaceholderSpeech,
  parseNvdaSpeakingLines,
  speechMatchesIdentifier,
} from "./windows-nvda-speech-log.mjs";

const EXPECTED_ROLES = {
  "a11y.button": "button",
  "a11y.checkbox": "checkbox",
  "a11y.slider": "slider",
  "a11y.textfield": "text_field",
  "a11y.dialog": "dialog",
  "a11y.tree": "tree",
  "a11y.grid": "grid",
  "a11y.scroll": "scroll_view",
  "a11y.status": "status",
  "a11y.alert": "alert",
  "a11y.image": "image",
  "a11y.separator": "separator",
};

const ARTIFACT_KINDS = new Set([
  "windows-nvda-speech-log",
  "windows-screenreader-session",
  "windows-uia-l2-manifest",
  "showcase-app-log",
  "build-log",
]);

const DRIVE_METHODS = new Set([
  "uia-focus-plus-nvda-object-navigation",
  "uia-focus-plus-invoke-plus-nvda-object-navigation",
]);

const SESSION_MODES = new Set(["manual", "owner-authorized-assisted"]);

const REQUIRED_UNVERIFIED = [
  "narrator",
  "narrator-spoken-output",
  "nvda-speech-viewer-screenshot",
  "screen-reader-exhaustive-controls-and-states",
  "screen-reader-keyboard-only-parity",
  "screen-reader-future-windows-builds",
];

const isObject = value =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const isNonEmptyString = value =>
  typeof value === "string" && value.trim().length > 0;
const isSha256 = value =>
  typeof value === "string" && /^[a-f0-9]{64}$/i.test(value);
const isIsoTimestamp = value =>
  typeof value === "string" &&
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(value) &&
  !Number.isNaN(Date.parse(value));
const isLogTime = value =>
  typeof value === "string" && /^\d{2}:\d{2}:\d{2}\.\d{3}$/.test(value);
const isSafeRelativeArtifactPath = value =>
  typeof value === "string" &&
  value.startsWith("artifacts/accessibility/windows/") &&
  !value.includes("..") &&
  !value.includes("\\");
const push = (failures, path, message) => failures.push(`${path}: ${message}`);

const validateArtifacts = (manifest, failures, repoRoot) => {
  const artifacts = manifest.artifacts;
  if (!Array.isArray(artifacts) || artifacts.length === 0) {
    push(failures, "evidence.artifacts", "must contain at least one artifact");
    return [];
  }
  const seen = new Set();
  for (const [index, artifact] of artifacts.entries()) {
    const path = `evidence.artifacts[${index}]`;
    if (!isObject(artifact)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!isSafeRelativeArtifactPath(artifact.path)) {
      push(failures, `${path}.path`, "must stay under artifacts/accessibility/windows/");
    }
    if (seen.has(artifact.path)) {
      push(failures, "evidence.artifacts", `contains duplicate path ${artifact.path}`);
    }
    seen.add(artifact.path);
    if (!ARTIFACT_KINDS.has(artifact.kind)) {
      push(failures, `${path}.kind`, `must be one of ${[...ARTIFACT_KINDS].join(", ")}`);
    }
    if (!isSha256(artifact.sha256)) {
      push(failures, `${path}.sha256`, "must be a SHA-256 digest");
    }
    if (repoRoot && isSafeRelativeArtifactPath(artifact.path)) {
      const absolute = resolve(repoRoot, artifact.path);
      if (!existsSync(absolute)) {
        push(failures, `${path}.path`, "artifact file does not exist");
      } else if (isSha256(artifact.sha256)) {
        const actual = createHashFor(absolute);
        if (actual !== artifact.sha256) {
          push(failures, `${path}.sha256`, "does not match the artifact file");
        }
      }
    }
  }
  return artifacts;
};

const createHashFor = path => {
  return createHash("sha256").update(readFileSync(path)).digest("hex");
};

const validateNativeTree = (manifest, probe, failures) => {
  const tree = manifest.nativeTree;
  if (!isObject(tree)) {
    push(failures, "evidence.nativeTree", "must describe the matching UIA L2 tree");
    return;
  }
  if (tree.source !== "uia-client") {
    push(failures, "evidence.nativeTree.source", "must be uia-client");
  }
  const nodes = Array.isArray(tree.nodes) ? tree.nodes : [];
  if (!Array.isArray(tree.nodes)) {
    push(failures, "evidence.nativeTree.nodes", "must be an array");
  }
  const byId = new Map();
  for (const [index, node] of nodes.entries()) {
    if (!isObject(node) || !isNonEmptyString(node.id)) {
      push(failures, `evidence.nativeTree.nodes[${index}]`, "must identify an a11y.* node");
      continue;
    }
    byId.set(node.id, node);
  }
  for (const control of probe.controls) {
    const node = byId.get(control.id);
    if (!node) {
      push(failures, "evidence.nativeTree.nodes", `is missing ${control.id}`);
      continue;
    }
    if (node.role !== EXPECTED_ROLES[control.id]) {
      push(failures, `evidence.nativeTree.nodes.${control.id}.role`, `must be ${EXPECTED_ROLES[control.id]}`);
    }
    if (typeof node.name !== "string") {
      push(failures, `evidence.nativeTree.nodes.${control.id}.name`, "must be a string");
    }
  }
  if (tree.nodeCount !== probe.controls.length) {
    push(failures, "evidence.nativeTree.nodeCount", `must be ${probe.controls.length}`);
  }
};

const validateBlocked = (manifest, probe, failures, repoRoot) => {
  if (manifest.screenReaderActive !== false) {
    push(failures, "evidence.screenReaderActive", "must be false for blocked evidence");
  }
  for (const field of ["navigation", "spokenOutput", "spokenOutputObservations"]) {
    if (!Array.isArray(manifest[field]) || manifest[field].length !== 0) {
      push(failures, `evidence.${field}`, "blocked evidence must be an empty array");
    }
  }
  const blocked = manifest.blocked;
  if (!isObject(blocked)) {
    push(failures, "evidence.blocked", "is required when result=blocked");
    return;
  }
  if (!isNonEmptyString(blocked.reason) || blocked.reason.trim().length < 20) {
    push(failures, "evidence.blocked.reason", "must explain the missing prerequisite");
  }
  if (!isIsoTimestamp(blocked.observedAt)) {
    push(failures, "evidence.blocked.observedAt", "must be an ISO timestamp");
  }
  if (blocked.host !== manifest.host) {
    push(failures, "evidence.blocked.host", "must match evidence.host");
  }
  if (!Array.isArray(blocked.missingPrerequisites) ||
      blocked.missingPrerequisites.length === 0 ||
      blocked.missingPrerequisites.some(item => !isNonEmptyString(item))) {
    push(failures, "evidence.blocked.missingPrerequisites", "must list concrete missing prerequisites");
  }
  if (!isNonEmptyString(blocked.command)) {
    push(failures, "evidence.blocked.command", "must record the fail-closed command");
  }
  if (!isNonEmptyString(blocked.runbook) ||
      !(blocked.runbook.startsWith("scripts/") || blocked.runbook.startsWith("docs/"))) {
    push(failures, "evidence.blocked.runbook", "must point at the manual runbook");
  } else if (repoRoot && !existsSync(resolve(repoRoot, blocked.runbook))) {
    push(failures, "evidence.blocked.runbook", "runbook file does not exist");
  }
  const state = blocked.readerState;
  if (!isObject(state) ||
      ![true, false, null].includes(state.installed) ||
      ![true, false, null].includes(state.running) ||
      ![true, false, null].includes(state.interactive) ||
      ![null, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9].includes(state.session)) {
    push(failures, "evidence.blocked.readerState", "must record NVDA and session state, including unknown");
  }
};

export const validateWindowsScreenReaderEvidence = (
  manifest,
  probe,
  { repoRoot = null, requirePassed = false } = {},
) => {
  const failures = [];
  if (!isObject(manifest)) return ["evidence: must be a JSON object"];
  if (!isObject(probe) || !Array.isArray(probe.controls)) {
    return ["probe: must be the canonical accessibility probe contract"];
  }
  const canonicalIds = new Set(probe.controls.map(control => control.id));
  const navigable = Array.isArray(probe.screenReaderCoverage?.navigable)
    ? probe.screenReaderCoverage.navigable
    : [];
  const structural = Array.isArray(probe.screenReaderCoverage?.structural)
    ? probe.screenReaderCoverage.structural
    : [];
  const navigableSet = new Set(navigable);
  const structuralSet = new Set(structural);

  if (manifest.level !== "L3") push(failures, "evidence.level", "must be L3");
  if (manifest.backend !== "windows") push(failures, "evidence.backend", "must be windows");
  if (manifest.screenReader !== "NVDA") {
    push(failures, "evidence.screenReader", "must be NVDA; Narrator or SAPI cannot satisfy this gate");
  }
  if (manifest.window !== probe.route) {
    push(failures, "evidence.window", `must be the canonical probe route ${JSON.stringify(probe.route)}`);
  }
  if (!isNonEmptyString(manifest.host)) push(failures, "evidence.host", "must identify the host");
  if (!isNonEmptyString(manifest.os) || !/^Windows\b/i.test(manifest.os)) {
    push(failures, "evidence.os", "must identify a Windows build");
  }
  if (!isNonEmptyString(manifest.architecture)) {
    push(failures, "evidence.architecture", "must identify the architecture");
  }
  if (!/^[0-9a-f]{7,40}$/i.test(String(manifest.commit ?? ""))) {
    push(failures, "evidence.commit", "must be a concrete git commit");
  }
  if (!isIsoTimestamp(manifest.timestamp)) {
    push(failures, "evidence.timestamp", "must be an ISO timestamp");
  }
  if (!isNonEmptyString(manifest.command)) {
    push(failures, "evidence.command", "must record the exact command");
  }
  if (typeof manifest.screenReaderActive !== "boolean") {
    push(failures, "evidence.screenReaderActive", "must record whether NVDA was active");
  }

  if (manifest.result === "blocked") {
    validateBlocked(manifest, probe, failures, repoRoot);
    if (manifest.provenance !== undefined) {
      const blockedProvenance = manifest.provenance;
      if (!isObject(blockedProvenance)) {
        push(failures, "evidence.provenance", "must be an object when present");
      } else {
        if (blockedProvenance.observedAt !== undefined &&
            !isIsoTimestamp(blockedProvenance.observedAt)) {
          push(failures, "evidence.provenance.observedAt", "must be a UTC timestamp");
        }
        if (blockedProvenance.command !== undefined &&
            !isNonEmptyString(blockedProvenance.command)) {
          push(failures, "evidence.provenance.command", "must be non-empty when present");
        }
      }
    }
    if (requirePassed) {
      push(failures, "evidence.result", "must be passed when screen-reader evidence is required");
    }
    return failures;
  }

  const artifacts = validateArtifacts(manifest, failures, repoRoot);
  const kindPaths = new Map(artifacts.map(artifact => [artifact.kind, artifact.path]));

  const provenance = manifest.provenance;
  if (!isObject(provenance)) {
    push(failures, "evidence.provenance", "must record matching-host provenance");
  } else {
    if (provenance.kind !== "matching-host-artifact") {
      push(failures, "evidence.provenance.kind", "must be matching-host-artifact");
    }
    for (const field of ["host", "os", "architecture", "commit"]) {
      if (provenance[field] !== manifest[field]) {
        push(failures, `evidence.provenance.${field}`, `must match evidence.${field}`);
      }
    }
    if (provenance.worktreeClean !== true) {
      push(failures, "evidence.provenance.worktreeClean", "must be true");
    }
    if (!isIsoTimestamp(provenance.observedAt)) {
      push(failures, "evidence.provenance.observedAt", "must be a UTC timestamp");
    }
    if (provenance.command !== manifest.command) {
      push(failures, "evidence.provenance.command", "must match evidence.command");
    }
    for (const [field, kind] of [
      ["nvdaLogPath", "windows-nvda-speech-log"],
      ["sessionPath", "windows-screenreader-session"],
      ["l2ManifestPath", "windows-uia-l2-manifest"],
    ]) {
      if (provenance[field] !== kindPaths.get(kind)) {
        push(failures, `evidence.provenance.${field}`, `must match the ${kind} artifact path`);
      }
    }
    if (!isSha256(provenance.nvdaLogSha256)) {
      push(failures, "evidence.provenance.nvdaLogSha256", "must be a SHA-256 digest");
    }
    if (!isSha256(provenance.sessionSha256)) {
      push(failures, "evidence.provenance.sessionSha256", "must be a SHA-256 digest");
    }
    if (!isSha256(provenance.l2ManifestSha256)) {
      push(failures, "evidence.provenance.l2ManifestSha256", "must be a SHA-256 digest");
    }
  }

  if (manifest.result !== "passed" && manifest.result !== "failed") {
    push(failures, "evidence.result", "must be passed, blocked, or failed");
    return failures;
  }

  const requireComplete = manifest.result === "passed";
  if (manifest.screenReaderActive !== true) {
    push(failures, "evidence.screenReaderActive", "must be true when NVDA ran");
  }
  validateNativeTree(manifest, probe, failures);

  const session = manifest.screenReaderSession;
  if (!isObject(session)) {
    push(failures, "evidence.screenReaderSession", "must describe the real NVDA session");
  } else {
    if (session.reader !== "NVDA") push(failures, "evidence.screenReaderSession.reader", "must be NVDA");
    if (!SESSION_MODES.has(session.mode)) {
      push(failures, "evidence.screenReaderSession.mode", "must be manual or owner-authorized-assisted");
    }
    if (!isNonEmptyString(session.app)) push(failures, "evidence.screenReaderSession.app", "must be non-empty");
    if (session.route !== manifest.window) {
      push(failures, "evidence.screenReaderSession.route", "must match evidence.window");
    }
    if (!isIsoTimestamp(session.startedAt) || !isIsoTimestamp(session.endedAt) ||
        Date.parse(session.endedAt) <= Date.parse(session.startedAt)) {
      push(failures, "evidence.screenReaderSession", "requires ordered start/end timestamps");
    }
    if (!Number.isInteger(session.nvdaPid) || session.nvdaPid <= 0) {
      push(failures, "evidence.screenReaderSession.nvdaPid", "must identify the observed NVDA process");
    }
    if (!isNonEmptyString(session.nvdaVersion)) {
      push(failures, "evidence.screenReaderSession.nvdaVersion", "must identify the NVDA version");
    }
    if (!isNonEmptyString(session.nvdaInstallPath)) {
      push(failures, "evidence.screenReaderSession.nvdaInstallPath", "must identify the install path");
    }
    if (!isNonEmptyString(session.nvdaLanguage)) {
      push(failures, "evidence.screenReaderSession.nvdaLanguage", "must record the reader language");
    }
    if (session.nvdaLogPath !== kindPaths.get("windows-nvda-speech-log")) {
      push(failures, "evidence.screenReaderSession.nvdaLogPath", "must match the speech-log artifact");
    }
    if (!Number.isInteger(session.captureSession) || session.captureSession <= 0) {
      push(failures, "evidence.screenReaderSession.captureSession", "must be a non-zero Windows session");
    }
    if (session.interactive !== true) {
      push(failures, "evidence.screenReaderSession.interactive", "must be an interactive session");
    }
    if (!DRIVE_METHODS.has(session.driveMethod)) {
      push(failures, "evidence.screenReaderSession.driveMethod", "must identify the real navigation method");
    }
    if (!isNonEmptyString(session.command)) {
      push(failures, "evidence.screenReaderSession.command", "must record the exact launch command");
    }
  }

  const permissions = manifest.permissions;
  if (!isObject(permissions)) {
    push(failures, "evidence.permissions", "must describe session permissions");
  } else {
    for (const field of ["accessibilityTrusted", "automationUsed", "nvdaRunningAtBegin", "nvdaRunningAtEnd"]) {
      if (typeof permissions[field] !== "boolean") {
        push(failures, `evidence.permissions.${field}`, "must be boolean");
      }
    }
    if (requireComplete) {
      if (permissions.accessibilityTrusted !== true) {
        push(failures, "evidence.permissions.accessibilityTrusted", "must be true for passed evidence");
      }
      if (permissions.nvdaRunningAtBegin !== true || permissions.nvdaRunningAtEnd !== true) {
        push(failures, "evidence.permissions", "must show NVDA running at begin and end");
      }
      if (permissions.automationUsed !== true) {
        push(failures, "evidence.permissions.automationUsed", "must be true for the assisted capture");
      }
    }
  }

  const navigation = Array.isArray(manifest.navigation) ? manifest.navigation : [];
  const observations = Array.isArray(manifest.spokenOutputObservations)
    ? manifest.spokenOutputObservations
    : [];
  const spokenOutput = Array.isArray(manifest.spokenOutput) ? manifest.spokenOutput : [];
  if (!Array.isArray(manifest.navigation)) push(failures, "evidence.navigation", "must be an array");
  if (!Array.isArray(manifest.spokenOutputObservations)) {
    push(failures, "evidence.spokenOutputObservations", "must be an array");
  }
  if (!Array.isArray(manifest.spokenOutput)) push(failures, "evidence.spokenOutput", "must be an array");

  if (!isObject(session) || !isIsoTimestamp(session.startedAt) || !isIsoTimestamp(session.endedAt)) {
    // Session timestamps are required before timestamp membership can be judged.
  } else {
    const start = Date.parse(session.startedAt);
    const end = Date.parse(session.endedAt);
    const inSession = value =>
      isIsoTimestamp(value) && Date.parse(value) >= start - 1000 && Date.parse(value) <= end + 1000;
    const seenIds = new Set();
    for (const [index, event] of navigation.entries()) {
      const path = `evidence.navigation[${index}]`;
      if (!isObject(event)) {
        push(failures, path, "must be an object");
        continue;
      }
      if (event.sequence !== index + 1) push(failures, `${path}.sequence`, "must be contiguous starting at 1");
      if (!inSession(event.at)) push(failures, `${path}.at`, "must be inside the session");
      if (!isNonEmptyString(event.action)) push(failures, `${path}.action`, "must record the action");
      if (!isNonEmptyString(event.focusTraversal)) {
        push(failures, `${path}.focusTraversal`, "must record the observed navigation path");
      }
      if (!canonicalIds.has(event.identifier)) {
        push(failures, `${path}.identifier`, "must be a canonical a11y.* Probe identifier");
      } else if (structuralSet.has(event.identifier)) {
        push(failures, `${path}.identifier`, "is structural evidence and must not be navigation");
      } else if (!navigableSet.has(event.identifier)) {
        push(failures, `${path}.identifier`, "must be a navigable canonical Probe control");
      }
      if (event.result !== "observed") push(failures, `${path}.result`, "must be observed");
      if (seenIds.has(event.identifier)) {
        push(failures, "evidence.navigation", `duplicates ${event.identifier}`);
      }
      seenIds.add(event.identifier);
    }
    if (requireComplete) {
      for (const id of navigable) {
        if (!seenIds.has(id)) push(failures, "evidence.navigation", `is missing observed navigation for ${id}`);
      }
    }
  }

  const navigationById = new Map();
  for (const event of navigation) {
    if (isObject(event) && isNonEmptyString(event.identifier)) navigationById.set(event.identifier, event);
  }
  if (requireComplete && observations.length < navigable.length) {
    push(failures, "evidence.spokenOutputObservations", "needs one real spoken observation per navigable control");
  }
  const seenNavigation = new Set();
  for (const [index, observation] of observations.entries()) {
    const path = `evidence.spokenOutputObservations[${index}]`;
    if (!isObject(observation)) {
      push(failures, path, "must be an object");
      continue;
    }
    const event = navigationById.get(observation.identifier);
    if (!event || observation.navigationSequence !== event.sequence) {
      push(failures, `${path}.navigationSequence`, "must reference the matching navigation event");
    } else {
      seenNavigation.add(event.sequence);
    }
    if (observation.source !== "nvda-speech-log") {
      push(failures, `${path}.source`, "must be nvda-speech-log; SAPI, UIA text, or synthetic text is rejected");
    }
    if (!Number.isInteger(observation.logLine) || observation.logLine <= 0) {
      push(failures, `${path}.logLine`, "must point at the NVDA debug log line");
    }
    if (!isLogTime(observation.logTime)) {
      push(failures, `${path}.logTime`, "must record the NVDA log clock time");
    }
    if (!isIsoTimestamp(observation.at)) {
      push(failures, `${path}.at`, "must be a UTC timestamp");
    }
    if (!isNonEmptyString(observation.text) || isPlaceholderSpeech(observation.text)) {
      push(failures, `${path}.text`, "must contain actual spoken text, not a placeholder");
    } else if (isNonEmptyString(observation.identifier) &&
        !speechMatchesIdentifier(observation.text, observation.identifier)) {
      push(
        failures,
        `${path}.text`,
        "must contain the Probe label or role NVDA actually announced for this identifier",
      );
    }
    if (observation.result !== "observed") {
      push(failures, `${path}.result`, "must be observed");
    }
  }
  if (requireComplete) {
    for (const event of navigation) {
      if (isObject(event) && !seenNavigation.has(event.sequence)) {
        push(failures, "evidence.spokenOutputObservations", `is missing speech for navigation ${event.sequence}`);
      }
    }
  }
  for (const [index, text] of spokenOutput.entries()) {
    if (!isNonEmptyString(text) || isPlaceholderSpeech(text)) {
      push(failures, `evidence.spokenOutput[${index}]`, "must contain actual spoken text");
    } else if (observations[index]?.text !== text) {
      push(failures, `evidence.spokenOutput[${index}]`, "must match the ordered observation");
    }
  }

  const structuralEvidence = Array.isArray(manifest.structuralEvidence)
    ? manifest.structuralEvidence
    : [];
  if (!Array.isArray(manifest.structuralEvidence)) {
    push(failures, "evidence.structuralEvidence", "must be an array");
  }
  const nodes = Array.isArray(manifest.nativeTree?.nodes) ? manifest.nativeTree.nodes : [];
  const nodesById = new Map(nodes.filter(node => isObject(node) && isNonEmptyString(node.id))
    .map(node => [node.id, node]));
  const seenStructural = new Set();
  for (const [index, entry] of structuralEvidence.entries()) {
    const path = `evidence.structuralEvidence[${index}]`;
    if (!isObject(entry)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!structuralSet.has(entry.identifier)) {
      push(failures, `${path}.identifier`, "must be a structural canonical Probe control");
      continue;
    }
    if (seenStructural.has(entry.identifier)) {
      push(failures, "evidence.structuralEvidence", `duplicates ${entry.identifier}`);
    }
    seenStructural.add(entry.identifier);
    if (!isNonEmptyString(entry.nativeRole)) push(failures, `${path}.nativeRole`, "must record the native role");
    if (!isNonEmptyString(entry.label)) push(failures, `${path}.label`, "must record the native label");
    if (entry.navigable !== false) push(failures, `${path}.navigable`, "must be false");
    if (!isNonEmptyString(entry.reason) || entry.reason.trim().length < 20) {
      push(failures, `${path}.reason`, "must explain why it is outside linear navigation");
    }
    if (entry.result !== "observed") push(failures, `${path}.result`, "must be observed");
    const node = nodesById.get(entry.identifier);
    if (!node) {
      push(failures, `${path}.identifier`, "is absent from the native UIA tree");
    } else {
      if (entry.nativeRole !== node.role) {
        push(failures, `${path}.nativeRole`, "does not match the native UIA role");
      }
      const nativeLabel = node.name || node.value?.value || "";
      if (entry.label !== nativeLabel) {
        push(failures, `${path}.label`, "does not match the native UIA name/value");
      }
    }
  }
  if (requireComplete) {
    for (const id of structuralSet) {
      if (!seenStructural.has(id)) push(failures, "evidence.structuralEvidence", `is missing ${id}`);
    }
  }

  if (requireComplete && Array.isArray(manifest.failures) && manifest.failures.length > 0) {
    push(failures, "evidence.failures", "must be empty for passed evidence");
  }
  if (manifest.result === "failed" && requirePassed) {
    push(failures, "evidence.result", "must be passed when screen-reader evidence is required");
  }

  const unverified = Array.isArray(manifest.unverifiedCapabilities)
    ? manifest.unverifiedCapabilities
    : [];
  for (const capability of REQUIRED_UNVERIFIED) {
    if (!unverified.includes(capability)) {
      push(failures, "evidence.unverifiedCapabilities", `must retain unverified capability ${capability}`);
    }
  }

  if (repoRoot && requireComplete) {
    const logPath = provenance?.nvdaLogPath;
    if (isNonEmptyString(logPath) && existsSync(resolve(repoRoot, logPath))) {
      const entries = parseNvdaSpeakingLines(readFileSync(resolve(repoRoot, logPath), "utf8"));
      const byLine = new Map(entries.map(entry => [entry.lineNumber, entry]));
      for (const [index, observation] of observations.entries()) {
        const entry = byLine.get(observation.logLine);
        if (!entry) {
          push(failures, `evidence.spokenOutputObservations[${index}].logLine`, "does not exist in the NVDA log");
        } else if (entry.text !== observation.text) {
          push(failures, `evidence.spokenOutputObservations[${index}].text`, "does not match the NVDA log line");
        }
      }
    }
    const l2Path = provenance?.l2ManifestPath;
    if (isNonEmptyString(l2Path) && existsSync(resolve(repoRoot, l2Path))) {
      let l2 = null;
      try {
        l2 = JSON.parse(readFileSync(resolve(repoRoot, l2Path), "utf8"));
      } catch (error) {
        push(failures, "evidence.provenance.l2ManifestPath", `is not valid JSON: ${error.message}`);
      }
      if (l2) {
        if (l2.level !== "L2" || l2.result !== "passed" || l2.backend !== "windows" ||
            l2.nativeTree?.source !== "uia-client") {
          push(failures, "evidence.provenance.l2ManifestPath", "must reference a passed Windows UIA L2 manifest");
        }
        for (const field of ["commit", "host", "os", "architecture", "window"]) {
          if (l2[field] !== manifest[field]) {
            push(failures, "evidence.provenance.l2ManifestPath", `L2 ${field} must match the L3 manifest`);
          }
        }
      }
    }
  }

  return failures;
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-windows-screenreader-evidence.mjs " +
    "--manifest PATH [--probe PATH] [--require-passed] [--check-artifacts]",
  );
};

const main = () => {
  let manifestPath = "";
  let probePath = "checks/accessibility-probe.json";
  let requirePassed = false;
  let checkArtifacts = false;
  const args = process.argv.slice(2);
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (arg === "--manifest" || arg === "--probe") {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a path`);
      if (arg === "--manifest") manifestPath = resolve(value);
      if (arg === "--probe") probePath = resolve(value);
      index += 1;
    } else if (arg === "--require-passed") {
      requirePassed = true;
    } else if (arg === "--check-artifacts") {
      checkArtifacts = true;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  if (!manifestPath) {
    usage();
    process.exit(2);
  }
  const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
  const manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
  const probe = JSON.parse(readFileSync(probePath, "utf8"));
  const failures = validateWindowsScreenReaderEvidence(manifest, probe, {
    repoRoot: checkArtifacts ? repoRoot : null,
    requirePassed,
  });
  if (failures.length > 0) {
    console.error("Windows screen-reader L3 evidence validation failed:");
    for (const failure of failures) console.error(`- ${failure}`);
    process.exit(1);
  }
  console.log(
    `Windows screen-reader L3 evidence passed (${manifest.result}, ` +
    `${manifest.navigation.length} navigations, ${manifest.spokenOutput.length} speech observations).`,
  );
};

if (process.argv[1] &&
    pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  try {
    main();
  } catch (error) {
    console.error(error.message);
    process.exit(2);
  }
}
