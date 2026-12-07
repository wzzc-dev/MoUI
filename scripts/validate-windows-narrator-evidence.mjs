#!/usr/bin/env node

import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import {
  isPlaceholderSpeech,
  parseNarratorEtlXml,
  speechMatchesIdentifier,
} from "./windows-narrator-speech-log.mjs";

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
  "windows-narrator-etw-trace",
  "windows-narrator-etw-xml",
  "windows-narrator-session",
  "windows-uia-l2-manifest",
  "showcase-app-log",
  "build-log",
]);

const DRIVE_METHODS = new Set([
  "uia-focus-plus-invoke-plus-narrator-scan",
  "uia-focus-plus-narrator-scan",
]);

const SESSION_MODES = new Set(["manual", "owner-authorized-assisted"]);

const REQUIRED_UNVERIFIED = [
  "narrator-exhaustive-controls-and-states",
  "narrator-keyboard-only-parity",
  "narrator-braille",
  "narrator-future-windows-builds",
  "narrator-speech-viewer-screenshot",
];

const PARTIAL_UNVERIFIED = [
  "narrator-full-navigable-coverage",
  "a11y.grid-narrator-navigation",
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
const isEtwTime = value =>
  typeof value === "string" &&
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{7}\S*$/.test(value);
const isSafeRelativeArtifactPath = value =>
  typeof value === "string" &&
  value.startsWith("artifacts/accessibility/windows/") &&
  !value.includes("..") &&
  !value.includes("\\");
const push = (failures, path, message) => failures.push(`${path}: ${message}`);

const createHashFor = path =>
  createHash("sha256").update(readFileSync(path)).digest("hex");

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
      } else if (isSha256(artifact.sha256) && createHashFor(absolute) !== artifact.sha256) {
        push(failures, `${path}.sha256`, "does not match the artifact file");
      }
    }
  }
  return artifacts;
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
    push(failures, "evidence.blocked.readerState", "must record Narrator and session state, including unknown");
  }
};

const validateProvenance = (manifest, failures, kindPaths) => {
  const provenance = manifest.provenance;
  if (!isObject(provenance)) {
    push(failures, "evidence.provenance", "must record matching-host provenance");
    return;
  }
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
    ["etlPath", "windows-narrator-etw-trace"],
    ["narratorXmlPath", "windows-narrator-etw-xml"],
    ["sessionPath", "windows-narrator-session"],
    ["l2ManifestPath", "windows-uia-l2-manifest"],
  ]) {
    if (provenance[field] !== kindPaths.get(kind)) {
      push(failures, `evidence.provenance.${field}`, `must match the ${kind} artifact path`);
    }
  }
  for (const field of [
    "etlSha256",
    "narratorXmlSha256",
    "sessionSha256",
    "l2ManifestSha256",
  ]) {
    if (!isSha256(provenance[field])) {
      push(failures, `evidence.provenance.${field}`, "must be a SHA-256 digest");
    }
  }
};

const validateSession = (manifest, failures, kindPaths) => {
  const session = manifest.screenReaderSession;
  if (!isObject(session)) {
    push(failures, "evidence.screenReaderSession", "must describe the real Narrator session");
    return;
  }
  if (session.reader !== "Narrator") {
    push(failures, "evidence.screenReaderSession.reader", "must be Narrator");
  }
  if (!SESSION_MODES.has(session.mode)) {
    push(failures, "evidence.screenReaderSession.mode", "must be manual or owner-authorized-assisted");
  }
  if (!isNonEmptyString(session.app)) {
    push(failures, "evidence.screenReaderSession.app", "must be non-empty");
  }
  if (session.route !== manifest.window) {
    push(failures, "evidence.screenReaderSession.route", "must match evidence.window");
  }
  if (!isIsoTimestamp(session.startedAt) || !isIsoTimestamp(session.endedAt) ||
      Date.parse(session.endedAt) <= Date.parse(session.startedAt)) {
    push(failures, "evidence.screenReaderSession", "requires ordered start/end timestamps");
  }
  if (!Number.isInteger(session.narratorPid) || session.narratorPid <= 0) {
    push(failures, "evidence.screenReaderSession.narratorPid", "must identify the observed Narrator process");
  }
  if (!Array.isArray(session.narratorPids) ||
      session.narratorPids.length === 0 ||
      session.narratorPids.some(pid => !Number.isInteger(pid) || pid <= 0) ||
      !session.narratorPids.includes(session.narratorPid)) {
    push(failures, "evidence.screenReaderSession.narratorPids", "must list the observed Narrator process IDs");
  }
  if (!isNonEmptyString(session.narratorVersion)) {
    push(failures, "evidence.screenReaderSession.narratorVersion", "must identify the Narrator version");
  }
  if (!isNonEmptyString(session.narratorInstallPath)) {
    push(failures, "evidence.screenReaderSession.narratorInstallPath", "must identify the Narrator executable");
  }
  if (!isNonEmptyString(session.narratorLanguage)) {
    push(failures, "evidence.screenReaderSession.narratorLanguage", "must record the reader language");
  }
  if (session.narratorXmlPath !== kindPaths.get("windows-narrator-etw-xml")) {
    push(failures, "evidence.screenReaderSession.narratorXmlPath", "must match the ETW XML artifact");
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
};

const validateCoverage = ({
  manifest,
  probe,
  failures,
  navigation,
  observations,
  blocked,
}) => {
  const navigable = probe.screenReaderCoverage.navigable;
  const structural = new Set(probe.screenReaderCoverage.structural);
  const canonical = new Set(probe.controls.map(control => control.id));
  const navigationIds = new Set();
  const blockedIds = new Set();
  const requireComplete = manifest.result === "passed" || manifest.result === "partial";

  for (const [index, entry] of blocked.entries()) {
    const path = `evidence.blockedIdentifiers[${index}]`;
    if (!isObject(entry)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!canonical.has(entry.identifier) || structural.has(entry.identifier) ||
        !navigable.includes(entry.identifier)) {
      push(failures, `${path}.identifier`, "must be a navigable canonical Probe control");
    }
    if (blockedIds.has(entry.identifier)) {
      push(failures, "evidence.blockedIdentifiers", `duplicates ${entry.identifier}`);
    }
    blockedIds.add(entry.identifier);
    if (entry.result !== "blocked") {
      push(failures, `${path}.result`, "must be blocked");
    }
    if (!isNonEmptyString(entry.reason) || entry.reason.trim().length < 20) {
      push(failures, `${path}.reason`, "must explain why the control was not announced");
    }
    if (!isNonEmptyString(entry.missingPrerequisite) ||
        entry.missingPrerequisite.trim().length < 40) {
      push(failures, `${path}.missingPrerequisite`, "must state the exact product prerequisite");
    }
    if (!isNonEmptyString(entry.boundary) || entry.boundary.trim().length < 20) {
      push(failures, `${path}.boundary`, "must state the evidence boundary");
    }
    if (!Array.isArray(entry.attemptedActions) ||
        entry.attemptedActions.length < 2 ||
        entry.attemptedActions.some(action => !isNonEmptyString(action))) {
      push(failures, `${path}.attemptedActions`, "must list the real navigation attempts");
    }
    const events = Array.isArray(entry.observedSpeechEvents) ? entry.observedSpeechEvents : [];
    if (!Array.isArray(entry.observedSpeechEvents) || events.length === 0) {
      push(failures, `${path}.observedSpeechEvents`, "must contain the observed speech during the attempts");
    }
    const eventTexts = [];
    for (const [eventIndex, event] of events.entries()) {
      const eventPath = `${path}.observedSpeechEvents[${eventIndex}]`;
      if (!isObject(event)) {
        push(failures, eventPath, "must be an object");
        continue;
      }
      if (!Number.isInteger(event.eventIndex) || event.eventIndex <= 0) {
        push(failures, `${eventPath}.eventIndex`, "must be a positive ETW speech event index");
      }
      if (!isNonEmptyString(event.text) || isPlaceholderSpeech(event.text)) {
        push(failures, `${eventPath}.text`, "must contain actual spoken text");
      } else {
        eventTexts.push(event.text);
        if (speechMatchesIdentifier(event.text, entry.identifier)) {
          push(failures, `${eventPath}.text`, "was announced and must be recorded as navigation, not blocked");
        }
      }
      if (event.at !== undefined && !isIsoTimestamp(event.at)) {
        push(failures, `${eventPath}.at`, "must be a UTC timestamp");
      }
      if (event.etwTime !== undefined && !isEtwTime(event.etwTime)) {
        push(failures, `${eventPath}.etwTime`, "must be the raw ETW SystemTime");
      }
    }
    if (Array.isArray(entry.observedSpeech) &&
        (entry.observedSpeech.length !== eventTexts.length ||
         entry.observedSpeech.some((text, index) => text !== eventTexts[index]))) {
      push(failures, `${path}.observedSpeech`, "must match the observed speech events");
    }
  }

  for (const [index, event] of navigation.entries()) {
    const path = `evidence.navigation[${index}]`;
    if (!isObject(event)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!canonical.has(event.identifier) || structural.has(event.identifier) ||
        !navigable.includes(event.identifier)) {
      push(failures, `${path}.identifier`, "must be a navigable canonical Probe control");
    }
    if (navigationIds.has(event.identifier)) {
      push(failures, "evidence.navigation", `duplicates ${event.identifier}`);
    }
    if (blockedIds.has(event.identifier)) {
      push(failures, "evidence.navigation", `cannot also be blocked: ${event.identifier}`);
    }
    navigationIds.add(event.identifier);
  }

  if (requireComplete) {
    for (const id of navigable) {
      if (!navigationIds.has(id) && !blockedIds.has(id)) {
        push(failures, "evidence.navigation", `is missing observed or blocked coverage for ${id}`);
      }
    }
    if (manifest.result === "partial" && blockedIds.size === 0) {
      push(failures, "evidence.blockedIdentifiers", "is required for partial coverage");
    }
    if (manifest.result === "passed" && blockedIds.size > 0) {
      push(failures, "evidence.blockedIdentifiers", "must be empty for passed coverage");
    }
  }

  const navigationSequences = new Set();
  for (const [index, event] of navigation.entries()) {
    const path = `evidence.navigation[${index}]`;
    if (!isObject(event)) continue;
    if (event.sequence !== index + 1) {
      push(failures, `${path}.sequence`, "must be contiguous starting at 1");
    }
    if (!isNonEmptyString(event.action)) push(failures, `${path}.action`, "must record the action");
    if (!isNonEmptyString(event.focusTraversal)) {
      push(failures, `${path}.focusTraversal`, "must record the observed navigation path");
    }
    if (!isIsoTimestamp(event.at)) push(failures, `${path}.at`, "must be a UTC timestamp");
    if (event.result !== "observed") push(failures, `${path}.result`, "must be observed");
    navigationSequences.add(event.sequence);
  }

  const observedNavigation = new Set();
  const seenEventIndexes = new Set();
  for (const [index, observation] of observations.entries()) {
    const path = `evidence.spokenOutputObservations[${index}]`;
    if (!isObject(observation)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!navigationSequences.has(observation.navigationSequence)) {
      push(failures, `${path}.navigationSequence`, "must reference the matching navigation event");
    } else {
      observedNavigation.add(observation.navigationSequence);
      const navigationEvent = navigation[observation.navigationSequence - 1];
      if (isObject(navigationEvent) && observation.identifier !== navigationEvent.identifier) {
        push(failures, `${path}.identifier`, "must match the navigation event identifier");
      }
    }
    if (observation.source !== "narrator-etw") {
      push(failures, `${path}.source`, "must be narrator-etw; NVDA, SAPI, UIA text, or synthetic text is rejected");
    }
    if (!Number.isInteger(observation.eventIndex) || observation.eventIndex <= 0) {
      push(failures, `${path}.eventIndex`, "must point at the ETW speech event");
    } else if (seenEventIndexes.has(observation.eventIndex)) {
      push(failures, "evidence.spokenOutputObservations", `duplicates ETW event ${observation.eventIndex}`);
    }
    seenEventIndexes.add(observation.eventIndex);
    if (!isEtwTime(observation.etwTime)) {
      push(failures, `${path}.etwTime`, "must record the raw ETW SystemTime");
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
        "must contain the Probe label or role Narrator actually announced for this identifier",
      );
    }
    if (observation.result !== "observed") {
      push(failures, `${path}.result`, "must be observed");
    }
  }
  if (requireComplete) {
    for (const sequence of navigationSequences) {
      if (!observedNavigation.has(sequence)) {
        push(failures, "evidence.spokenOutputObservations", `is missing speech for navigation ${sequence}`);
      }
    }
  }
};

const validateStructural = (manifest, probe, failures) => {
  const structuralSet = new Set(probe.screenReaderCoverage.structural);
  const structuralEvidence = Array.isArray(manifest.structuralEvidence)
    ? manifest.structuralEvidence
    : [];
  if (!Array.isArray(manifest.structuralEvidence)) {
    push(failures, "evidence.structuralEvidence", "must be an array");
  }
  const nodes = Array.isArray(manifest.nativeTree?.nodes) ? manifest.nativeTree.nodes : [];
  const nodesById = new Map(nodes.filter(node => isObject(node) && isNonEmptyString(node.id))
    .map(node => [node.id, node]));
  const seen = new Set();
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
    if (seen.has(entry.identifier)) {
      push(failures, "evidence.structuralEvidence", `duplicates ${entry.identifier}`);
    }
    seen.add(entry.identifier);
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
    if (entry.eventIndex !== undefined &&
        (!Number.isInteger(entry.eventIndex) || entry.eventIndex <= 0)) {
      push(failures, `${path}.eventIndex`, "must be a positive ETW speech event index");
    }
    if (entry.spokenText !== undefined &&
        (!isNonEmptyString(entry.spokenText) || isPlaceholderSpeech(entry.spokenText))) {
      push(failures, `${path}.spokenText`, "must contain actual spoken text");
    }
    if (entry.etwTime !== undefined && !isEtwTime(entry.etwTime)) {
      push(failures, `${path}.etwTime`, "must be the raw ETW SystemTime");
    }
  }
  if ((manifest.result === "passed" || manifest.result === "partial")) {
    for (const id of structuralSet) {
      if (!seen.has(id)) push(failures, "evidence.structuralEvidence", `is missing ${id}`);
    }
  }
};

const validateArtifactCrossChecks = (manifest, probe, failures, repoRoot) => {
  if (!repoRoot) return;
  const xmlPath = manifest.provenance?.narratorXmlPath;
  if (!isNonEmptyString(xmlPath) || !existsSync(resolve(repoRoot, xmlPath))) return;
  const events = parseNarratorEtlXml(readFileSync(resolve(repoRoot, xmlPath), "utf8"));
  const byIndex = new Map(events.map(event => [event.eventIndex, event]));
  for (const [index, observation] of (manifest.spokenOutputObservations ?? []).entries()) {
    const event = byIndex.get(observation.eventIndex);
    if (!event) {
      push(
        failures,
        `evidence.spokenOutputObservations[${index}].eventIndex`,
        "does not exist in the ETW XML",
      );
    } else if (event.text !== observation.text) {
      push(
        failures,
        `evidence.spokenOutputObservations[${index}].text`,
        "does not match the ETW XML",
      );
    }
  }
  for (const [blockedIndex, blocked] of (manifest.blockedIdentifiers ?? []).entries()) {
    for (const [eventIndex, entry] of (blocked.observedSpeechEvents ?? []).entries()) {
      const event = byIndex.get(entry.eventIndex);
      if (!event) {
        push(
          failures,
          `evidence.blockedIdentifiers[${blockedIndex}].observedSpeechEvents[${eventIndex}].eventIndex`,
          "does not exist in the ETW XML",
        );
      } else if (event.text !== entry.text) {
        push(
          failures,
          `evidence.blockedIdentifiers[${blockedIndex}].observedSpeechEvents[${eventIndex}].text`,
          "does not match the ETW XML",
        );
      }
    }
    if (events.some(event => speechMatchesIdentifier(event.text, blocked.identifier))) {
      push(
        failures,
        `evidence.blockedIdentifiers[${blockedIndex}]`,
        "Narrator announced this identifier somewhere in the ETW trace; record it as navigation",
      );
    }
  }
  const l2Path = manifest.provenance?.l2ManifestPath;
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
};

export const validateWindowsNarratorEvidence = (
  manifest,
  probe,
  { repoRoot = null, requirePassed = false, requireObserved = false } = {},
) => {
  const failures = [];
  if (!isObject(manifest)) return ["evidence: must be a JSON object"];
  if (!isObject(probe) || !Array.isArray(probe.controls)) {
    return ["probe: must be the canonical accessibility probe contract"];
  }
  const navigable = Array.isArray(probe.screenReaderCoverage?.navigable)
    ? probe.screenReaderCoverage.navigable
    : [];
  const structural = Array.isArray(probe.screenReaderCoverage?.structural)
    ? probe.screenReaderCoverage.structural
    : [];
  const canonicalIds = new Set(probe.controls.map(control => control.id));
  const structuralSet = new Set(structural);
  const navigableSet = new Set(navigable);

  if (manifest.level !== "L3") push(failures, "evidence.level", "must be L3");
  if (manifest.backend !== "windows") push(failures, "evidence.backend", "must be windows");
  if (manifest.screenReader !== "Narrator") {
    push(failures, "evidence.screenReader", "must be Narrator; NVDA or SAPI cannot satisfy this gate");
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
    push(failures, "evidence.screenReaderActive", "must record whether Narrator was active");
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
      push(failures, "evidence.result", "must be passed when Narrator evidence is required");
    }
    if (requireObserved) {
      push(failures, "evidence.result", "must be observed (passed or partial) for Narrator coverage");
    }
    return failures;
  }

  if (!["passed", "partial", "failed"].includes(manifest.result)) {
    push(failures, "evidence.result", "must be passed, partial, blocked, or failed");
    return failures;
  }

  const artifacts = validateArtifacts(manifest, failures, repoRoot);
  const kindPaths = new Map(artifacts.map(artifact => [artifact.kind, artifact.path]));
  validateProvenance(manifest, failures, kindPaths);
  validateSession(manifest, failures, kindPaths);

  const permissions = manifest.permissions;
  if (!isObject(permissions)) {
    push(failures, "evidence.permissions", "must describe session permissions");
  } else {
    for (const field of [
      "accessibilityTrusted",
      "automationUsed",
      "narratorRunningAtBegin",
      "narratorRunningAtEnd",
    ]) {
      if (typeof permissions[field] !== "boolean") {
        push(failures, `evidence.permissions.${field}`, "must be boolean");
      }
    }
    if (manifest.result !== "failed") {
      if (permissions.accessibilityTrusted !== true) {
        push(failures, "evidence.permissions.accessibilityTrusted", "must be true for real evidence");
      }
      if (permissions.narratorRunningAtBegin !== true || permissions.narratorRunningAtEnd !== true) {
        push(failures, "evidence.permissions", "must show Narrator running at begin and end");
      }
      if (permissions.automationUsed !== true) {
        push(failures, "evidence.permissions.automationUsed", "must be true for the assisted capture");
      }
    }
  }

  if (manifest.screenReaderActive !== true && manifest.result === "passed") {
    push(failures, "evidence.screenReaderActive", "must be true when Narrator ran");
  }
  validateNativeTree(manifest, probe, failures);
  validateStructural(manifest, probe, failures);

  const navigation = Array.isArray(manifest.navigation) ? manifest.navigation : [];
  const observations = Array.isArray(manifest.spokenOutputObservations)
    ? manifest.spokenOutputObservations
    : [];
  const spokenOutput = Array.isArray(manifest.spokenOutput) ? manifest.spokenOutput : [];
  const blocked = Array.isArray(manifest.blockedIdentifiers) ? manifest.blockedIdentifiers : [];
  if (requireObserved && manifest.result !== "blocked" &&
      navigation.length < navigable.length - 1) {
    push(
      failures,
      "evidence.navigation",
      `must observe at least ${navigable.length - 1} navigable controls for Narrator coverage`,
    );
  }
  if (!Array.isArray(manifest.navigation)) push(failures, "evidence.navigation", "must be an array");
  if (!Array.isArray(manifest.spokenOutputObservations)) {
    push(failures, "evidence.spokenOutputObservations", "must be an array");
  }
  if (!Array.isArray(manifest.spokenOutput)) push(failures, "evidence.spokenOutput", "must be an array");
  if (!Array.isArray(manifest.blockedIdentifiers)) {
    push(failures, "evidence.blockedIdentifiers", "must be an array");
  }

  const session = manifest.screenReaderSession;
  if (isObject(session) && isIsoTimestamp(session.startedAt) && isIsoTimestamp(session.endedAt)) {
    const start = Date.parse(session.startedAt);
    const end = Date.parse(session.endedAt);
    const inSession = value =>
      isIsoTimestamp(value) && Date.parse(value) >= start - 1000 && Date.parse(value) <= end + 1000;
    for (const [index, event] of navigation.entries()) {
      if (isObject(event) && !inSession(event.at)) {
        push(failures, `evidence.navigation[${index}].at`, "must be inside the session");
      }
    }
    for (const [index, observation] of observations.entries()) {
      if (isObject(observation) && !inSession(observation.at)) {
        push(failures, `evidence.spokenOutputObservations[${index}].at`, "must be inside the session");
      }
    }
    for (const [blockedIndex, entry] of blocked.entries()) {
      for (const [eventIndex, event] of (entry.observedSpeechEvents ?? []).entries()) {
        if (isObject(event) && event.at !== undefined && !inSession(event.at)) {
          push(
            failures,
            `evidence.blockedIdentifiers[${blockedIndex}].observedSpeechEvents[${eventIndex}].at`,
            "must be inside the session",
          );
        }
      }
    }
  }

  validateCoverage({
    manifest,
    probe,
    failures,
    navigation,
    observations,
    blocked,
  });

  for (const [index, text] of spokenOutput.entries()) {
    if (!isNonEmptyString(text) || isPlaceholderSpeech(text)) {
      push(failures, `evidence.spokenOutput[${index}]`, "must contain actual spoken text");
    } else if (observations[index]?.text !== text) {
      push(failures, `evidence.spokenOutput[${index}]`, "must match the ordered observation");
    }
  }
  if (manifest.result !== "failed" && observations.length !== navigation.length) {
    push(failures, "evidence.spokenOutputObservations", "must contain one observation per navigation event");
  }
  if (manifest.result !== "failed" && spokenOutput.length !== observations.length) {
    push(failures, "evidence.spokenOutput", "must match the observation count");
  }

  if (manifest.result === "failed" && requirePassed) {
    push(failures, "evidence.result", "must be passed when Narrator evidence is required");
  }
  if (manifest.result === "failed" && requireObserved) {
    push(failures, "evidence.result", "must be observed (passed or partial) for Narrator coverage");
  }
  if (manifest.result === "partial" && requirePassed) {
    push(failures, "evidence.result", "must be passed when Narrator evidence is required");
  }
  if (manifest.result !== "failed" &&
      Array.isArray(manifest.failures) && manifest.failures.length > 0) {
    push(failures, "evidence.failures", "must be empty for real evidence");
  }

  const unverified = Array.isArray(manifest.unverifiedCapabilities)
    ? manifest.unverifiedCapabilities
    : [];
  for (const capability of REQUIRED_UNVERIFIED) {
    if (!unverified.includes(capability)) {
      push(failures, "evidence.unverifiedCapabilities", `must retain unverified capability ${capability}`);
    }
  }
  if (manifest.result === "partial") {
    for (const capability of PARTIAL_UNVERIFIED) {
      if (!unverified.includes(capability)) {
        push(failures, "evidence.unverifiedCapabilities", `must retain unverified capability ${capability}`);
      }
    }
  }

  validateArtifactCrossChecks(manifest, probe, failures, repoRoot);
  return failures;
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-windows-narrator-evidence.mjs " +
    "--manifest PATH [--probe PATH] [--require-passed] [--require-observed] [--check-artifacts]",
  );
};

const main = () => {
  let manifestPath = "";
  let probePath = "checks/accessibility-probe.json";
  let requirePassed = false;
  let requireObserved = false;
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
    } else if (arg === "--require-observed") {
      requireObserved = true;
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
  const failures = validateWindowsNarratorEvidence(manifest, probe, {
    repoRoot: checkArtifacts ? repoRoot : null,
    requirePassed,
    requireObserved,
  });
  if (failures.length > 0) {
    console.error("Windows Narrator L3 evidence validation failed:");
    for (const failure of failures) console.error(`- ${failure}`);
    process.exit(1);
  }
  console.log(
    `Windows Narrator L3 evidence passed (${manifest.result}, ` +
    `${manifest.navigation.length} navigations, ${manifest.blockedIdentifiers.length} blocked, ` +
    `${manifest.spokenOutput.length} speech observations).`,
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
