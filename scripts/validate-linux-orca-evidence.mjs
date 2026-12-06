#!/usr/bin/env node

import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import {
  LINUX_CANONICAL_IDS,
  LINUX_EVIDENCE_ACTIONS,
  LINUX_UNVERIFIED_BOUNDARIES,
} from "./validate-linux-accessibility-evidence.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));

export const LINUX_ORCA_ROUTE = "showcase/accessibility-probe";
export const LINUX_ORCA_APP = "MoUI Showcase";
export const LINUX_ORCA_READER = "Orca";
export const LINUX_ORCA_L3_ROOT = "artifacts/accessibility/linux/orca-full";
export const LINUX_ORCA_L2_ROOT = "artifacts/accessibility/linux";
export const LINUX_ORCA_RUNBOOK = "scripts/linux-orca-evidence.md";

export const SPOKEN_OUTPUT_SOURCES = new Set([
  "listened",
  "recorded-audio",
  "speech-dispatcher-log",
  "orca-speech-log",
]);

export const TRANSCRIPTION_METHODS = new Set([
  "listened-and-transcribed",
  "audio-recording-transcript",
  "speech-dispatcher-log",
  "orca-speech-log",
]);

export const SPEECH_EVIDENCE_KINDS = new Set([
  "recorded-audio",
  "speech-dispatcher-log",
  "orca-speech-log",
]);

const PLACEHOLDER_TEXTS = new Set([
  "",
  "todo",
  "tbd",
  "unknown",
  "n/a",
  "na",
  "placeholder",
  "example",
  "sample",
  "none",
  "null",
]);

const isObject = value =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const isString = value => typeof value === "string" && value.trim().length > 0;
const isSha256 = value => typeof value === "string" && /^[a-f0-9]{64}$/.test(value);
const isPlaceholder = value =>
  typeof value !== "string" ||
  PLACEHOLDER_TEXTS.has(value.trim().toLowerCase()) ||
  /^<.*>$/.test(value.trim());
const isIsoTimestamp = value =>
  typeof value === "string" &&
  value.includes("T") &&
  !Number.isNaN(Date.parse(value));

const push = (failures, path, message) => failures.push(`${path}: ${message}`);

const artifactKindsByPath = artifacts => {
  const map = new Map();
  if (!Array.isArray(artifacts)) return map;
  for (const artifact of artifacts) {
    if (isObject(artifact) && isString(artifact.path)) {
      map.set(artifact.path, artifact.kind);
    }
  }
  return map;
};

const artifactByKind = (artifacts, kind) =>
  Array.isArray(artifacts) ? artifacts.find(artifact => artifact?.kind === kind) : undefined;

const isPathUnder = (path, root) =>
  typeof path === "string" && (path === root || path.startsWith(`${root}/`));

const normalizeRepoPath = path =>
  typeof path === "string" ? path.replaceAll("\\", "/") : "";

const readJsonArtifact = (path, artifactContents) => {
  if (!artifactContents || typeof path !== "string") return null;
  const content = artifactContents[path];
  if (content === undefined) return null;
  try {
    return JSON.parse(Buffer.isBuffer(content) ? content.toString("utf8") : String(content));
  } catch {
    return null;
  }
};

const validateArtifacts = (manifest, artifactContents, failures) => {
  const artifacts = manifest.artifacts;
  if (!Array.isArray(artifacts) || artifacts.length === 0) {
    push(failures, "evidence.artifacts", "must contain at least one artifact");
    return;
  }
  const seenPaths = new Set();
  for (const [index, artifact] of artifacts.entries()) {
    const path = `evidence.artifacts[${index}]`;
    if (!isObject(artifact)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!isString(artifact.kind)) {
      push(failures, `${path}.kind`, "must be a non-empty string");
    }
    const repoPath = normalizeRepoPath(artifact.path);
    if (!isString(repoPath)) {
      push(failures, `${path}.path`, "must be a non-empty repo-relative path");
    } else if (!isPathUnder(repoPath, LINUX_ORCA_L3_ROOT) &&
               !isPathUnder(repoPath, LINUX_ORCA_L2_ROOT)) {
      push(failures, `${path}.path`, "must stay under artifacts/accessibility/linux/");
    } else if (isPathUnder(repoPath, LINUX_ORCA_L3_ROOT) &&
               !isString(artifact.kind)) {
      push(failures, `${path}.path`, "must identify the evidence artifact kind");
    } else if (["linux-l2-manifest", "linux-l2-probe"].includes(artifact.kind) &&
               isPathUnder(repoPath, LINUX_ORCA_L3_ROOT)) {
      push(failures, `${path}.path`, "L2 artifacts must stay outside the L3 directory");
    } else if (seenPaths.has(repoPath)) {
      push(failures, `${path}.path`, `contains duplicate path ${repoPath}`);
    } else {
      seenPaths.add(repoPath);
    }
    if (!isSha256(artifact.sha256)) {
      push(failures, `${path}.sha256`, "must be a sha256 hex digest");
    }
    if (!Number.isInteger(artifact.bytes) || artifact.bytes <= 0) {
      push(failures, `${path}.bytes`, "must be a positive integer");
    }
    if (artifactContents && isString(repoPath)) {
      const content = artifactContents[repoPath];
      if (content === undefined) {
        push(failures, `${path}.path`, "artifact file is missing");
      } else {
        const actual = createHash("sha256").update(content).digest("hex");
        if (actual !== artifact.sha256) {
          push(failures, `${path}.sha256`, "does not match the artifact file");
        }
        if (Buffer.byteLength(content) !== artifact.bytes) {
          push(failures, `${path}.bytes`, "does not match the artifact file");
        }
      }
    }
  }
};

const validateL2Reference = (manifest, l2, l2Probe, failures) => {
  const l2Ref = manifest.l2;
  if (!isObject(l2Ref)) {
    push(failures, "evidence.l2", "must identify the separate L2 record");
    return;
  }
  if (l2Ref.level !== "L2") push(failures, "evidence.l2.level", "must be L2");
  if (l2Ref.result !== "passed") push(failures, "evidence.l2.result", "must be passed");
  if (l2Ref.present !== true) {
    push(failures, "evidence.l2.present", "must identify an existing L2 manifest");
  }
  if (l2Ref.matchesCurrent !== true) {
    push(failures, "evidence.l2.matchesCurrent", "must match the current host and commit");
  }
  if (l2Ref.promoted !== false) {
    push(failures, "evidence.l2.promoted", "must be false; L2 is never promoted");
  }
  for (const field of ["commit", "host", "os", "architecture"]) {
    if (l2Ref[field] !== manifest[field]) {
      push(failures, `evidence.l2.${field}`, `must match evidence.${field}`);
    }
  }
  if (!isPathUnder(normalizeRepoPath(l2Ref.path), LINUX_ORCA_L2_ROOT) ||
      isPathUnder(normalizeRepoPath(l2Ref.path), LINUX_ORCA_L3_ROOT)) {
    push(failures, "evidence.l2.path", "must reference the separate Linux L2 manifest");
  }
  if (!isSha256(l2Ref.sha256)) {
    push(failures, "evidence.l2.sha256", "must be a sha256 digest");
  }
  const l2Artifact = artifactByKind(manifest.artifacts, "linux-l2-manifest");
  if (!l2Artifact || l2Artifact.path !== l2Ref.path || l2Artifact.sha256 !== l2Ref.sha256) {
    push(failures, "evidence.l2.sha256", "must match the L2 manifest artifact");
  }
  if (!isPathUnder(normalizeRepoPath(l2Ref.probePath), LINUX_ORCA_L2_ROOT) ||
      isPathUnder(normalizeRepoPath(l2Ref.probePath), LINUX_ORCA_L3_ROOT)) {
    push(failures, "evidence.l2.probePath", "must reference the separate L2 probe artifact");
  }
  const probeArtifact = artifactByKind(manifest.artifacts, "linux-l2-probe");
  if (!probeArtifact || probeArtifact.path !== l2Ref.probePath ||
      probeArtifact.sha256 !== l2Ref.probeSha256) {
    push(failures, "evidence.l2.probePath", "must match the L2 probe artifact");
  }
  if (!isObject(l2)) {
    push(failures, "evidence.l2", "L2 manifest could not be loaded");
    return;
  }
  if (l2.level !== "L2" || l2.backend !== "linux" ||
      l2.window !== LINUX_ORCA_ROUTE || l2.result !== "passed") {
    push(failures, "evidence.l2", "must reference a passed Linux Showcase Probe L2 manifest");
  }
  for (const field of ["commit", "host", "os", "architecture"]) {
    if (l2[field] !== manifest[field]) {
      push(failures, `evidence.l2.${field}`, `must match evidence.${field}`);
    }
  }
  if (l2.nativeTree?.source !== "at-spi-client") {
    push(failures, "evidence.l2.nativeTree.source", "must be at-spi-client");
  }
  if (JSON.stringify(l2.nativeTree?.requiredIdentifiers) !==
      JSON.stringify(LINUX_CANONICAL_IDS)) {
    push(failures, "evidence.l2.nativeTree.requiredIdentifiers", "must list all canonical Probe IDs");
  }
  if (JSON.stringify(l2.nativeTree?.observedIdentifiers) !==
      JSON.stringify(LINUX_CANONICAL_IDS)) {
    push(failures, "evidence.l2.nativeTree.observedIdentifiers", "must list all canonical Probe IDs");
  }
  if (!Array.isArray(l2.nativeTree?.missingIdentifiers) ||
      l2.nativeTree.missingIdentifiers.length > 0) {
    push(failures, "evidence.l2.nativeTree.missingIdentifiers", "must be empty");
  }
  if (!Array.isArray(l2.failures) || l2.failures.length > 0) {
    push(failures, "evidence.l2.failures", "must be empty");
  }
  if (!Array.isArray(l2.actions)) {
    push(failures, "evidence.l2.actions", "must be an array");
  } else {
    const observed = new Set(l2.actions.map(action => `${action?.id}/${action?.kind}`));
    for (const [id, kind] of LINUX_EVIDENCE_ACTIONS) {
      if (!observed.has(`${id}/${kind}`)) {
        push(failures, "evidence.l2.actions", `is missing ${id} ${kind}`);
      }
    }
    for (const [index, action] of l2.actions.entries()) {
      if (!isObject(action) || action.result !== "passed" ||
          action.source !== "at-spi-client") {
        push(failures, `evidence.l2.actions[${index}]`, "must be a passed at-spi-client action");
      }
    }
  }
  if (!Array.isArray(l2.unverifiedCapabilities) ||
      !l2.unverifiedCapabilities.includes("screen-reader-navigation") ||
      !l2.unverifiedCapabilities.includes("spoken-output")) {
    push(
      failures,
      "evidence.l2.unverifiedCapabilities",
      "must keep screen-reader-navigation and spoken-output unverified",
    );
  }
  if (!isObject(l2Probe) || !isObject(l2Probe.controls)) {
    push(failures, "evidence.l2.probePath", "L2 probe controls could not be loaded");
  }
};

const validatePassedStack = (manifest, failures) => {
  const reader = manifest.reader;
  const speech = manifest.speech;
  const session = manifest.session;
  const srSession = manifest.screenReaderSession;

  if (!isObject(reader)) {
    push(failures, "evidence.reader", "must be an object");
  } else {
    if (reader.kind !== "gnome-orca") {
      push(failures, "evidence.reader.kind", "must be gnome-orca");
    }
    if (reader.installed !== true) push(failures, "evidence.reader.installed", "must be true");
    if (reader.running !== true) push(failures, "evidence.reader.running", "must be true");
    if (reader.binaryPath !== "/usr/bin/orca") {
      push(failures, "evidence.reader.binaryPath", "must be the system GNOME Orca entrypoint");
    }
    if (!isString(reader.version) || isPlaceholder(reader.version)) {
      push(failures, "evidence.reader.version", "must record the observed Orca version");
    }
    if (!isString(reader.packageVersion) || isPlaceholder(reader.packageVersion)) {
      push(failures, "evidence.reader.packageVersion", "must record the installed package version");
    }
    if (!Number.isInteger(reader.pid) || reader.pid <= 0) {
      push(failures, "evidence.reader.pid", "must identify the running Orca process");
    }
    if (!isString(reader.startedAt) || isPlaceholder(reader.startedAt)) {
      push(failures, "evidence.reader.startedAt", "must record the observed process start");
    }
  }

  if (!isObject(speech)) {
    push(failures, "evidence.speech", "must be an object");
  } else {
    if (speech.kind !== "speech-dispatcher") {
      push(failures, "evidence.speech.kind", "must be speech-dispatcher");
    }
    if (speech.installed !== true) push(failures, "evidence.speech.installed", "must be true");
    if (speech.running !== true) push(failures, "evidence.speech.running", "must be true");
    if (!["/usr/bin/speech-dispatcher", "/usr/libexec/speech-dispatcher"].includes(
      speech.binaryPath,
    )) {
      push(failures, "evidence.speech.binaryPath", "must be the system speech-dispatcher");
    }
    if (!isString(speech.version) || isPlaceholder(speech.version)) {
      push(failures, "evidence.speech.version", "must record the observed speech-dispatcher version");
    }
    if (!isString(speech.packageVersion) || isPlaceholder(speech.packageVersion)) {
      push(failures, "evidence.speech.packageVersion", "must record the installed package version");
    }
    if (!Number.isInteger(speech.pid) || speech.pid <= 0) {
      push(failures, "evidence.speech.pid", "must identify the running speech-dispatcher process");
    }
    if (speech.audioOutputAvailable !== true) {
      push(failures, "evidence.speech.audioOutputAvailable", "must be true for spoken output");
    }
    if (!isString(speech.audioServer) || isPlaceholder(speech.audioServer)) {
      push(failures, "evidence.speech.audioServer", "must record the audio server");
    }
    if (!isString(speech.audioDevice) || isPlaceholder(speech.audioDevice)) {
      push(failures, "evidence.speech.audioDevice", "must record the audio output device");
    }
  }

  if (!isObject(session)) {
    push(failures, "evidence.session", "must be an object");
  } else {
    if (!["wayland", "x11"].includes(session.type)) {
      push(failures, "evidence.session.type", "must be an interactive Wayland or X11 session");
    }
    if (!isString(session.desktop) || !/gnome/i.test(session.desktop)) {
      push(failures, "evidence.session.desktop", "must identify a GNOME desktop");
    }
    if (session.interactive !== true) {
      push(failures, "evidence.session.interactive", "must be true");
    }
    if (session.headless !== false) {
      push(failures, "evidence.session.headless", "must be false; headless runs cannot be L3");
    }
    if (session.gnomeShellRunning !== true) {
      push(failures, "evidence.session.gnomeShellRunning", "must be true");
    }
    if (session.ssh !== false) {
      push(failures, "evidence.session.ssh", "must be false for a local desktop session");
    }
    if (!isString(session.display) || isPlaceholder(session.display)) {
      push(failures, "evidence.session.display", "must record the graphical display");
    }
  }

  if (!isObject(srSession)) {
    push(failures, "evidence.screenReaderSession", "must be an object");
  } else {
    if (!["manual", "owner-authorized-assisted"].includes(srSession.mode)) {
      push(
        failures,
        "evidence.screenReaderSession.mode",
        "must be manual or owner-authorized-assisted",
      );
    }
    if (srSession.app !== LINUX_ORCA_APP || srSession.route !== LINUX_ORCA_ROUTE) {
      push(failures, "evidence.screenReaderSession", "must identify the Showcase Accessibility Probe");
    }
    if (!isIsoTimestamp(srSession.startedAt) || !isIsoTimestamp(srSession.endedAt) ||
        Date.parse(srSession.endedAt) <= Date.parse(srSession.startedAt)) {
      push(
        failures,
        "evidence.screenReaderSession",
        "must contain ordered session start/end timestamps",
      );
    }
    if (!Number.isInteger(srSession.readerPid) || srSession.readerPid <= 0 ||
        srSession.readerPid !== reader?.pid) {
      push(failures, "evidence.screenReaderSession.readerPid", "must match the same Orca process");
    }
    if (!isString(srSession.readerVersion) || srSession.readerVersion !== reader?.version) {
      push(failures, "evidence.screenReaderSession.readerVersion", "must match reader.version");
    }
    if (!Number.isInteger(srSession.speechPid) || srSession.speechPid <= 0 ||
        srSession.speechPid !== speech?.pid) {
      push(
        failures,
        "evidence.screenReaderSession.speechPid",
        "must match the same speech-dispatcher process",
      );
    }
    if (!isString(srSession.speechVersion) || srSession.speechVersion !== speech?.version) {
      push(failures, "evidence.screenReaderSession.speechVersion", "must match speech.version");
    }
    if (!isString(srSession.recordedBy) || isPlaceholder(srSession.recordedBy)) {
      push(failures, "evidence.screenReaderSession.recordedBy", "must identify the operator");
    }
    if (!TRANSCRIPTION_METHODS.has(srSession.transcriptionMethod)) {
      push(
        failures,
        "evidence.screenReaderSession.transcriptionMethod",
        `must be one of ${[...TRANSCRIPTION_METHODS].join(", ")}`,
      );
    }
  }

  if (!isObject(manifest.permissions)) {
    push(failures, "evidence.permissions", "must be an object");
  } else {
    const permissions = manifest.permissions;
    if (permissions.keyboardNavigationUsed !== true) {
      push(failures, "evidence.permissions.keyboardNavigationUsed", "must be true");
    }
    if (permissions.readerSpeechCaptured !== true) {
      push(failures, "evidence.permissions.readerSpeechCaptured", "must be true");
    }
    if (permissions.screenReaderControlAutomationUsed !== false) {
      push(
        failures,
        "evidence.permissions.screenReaderControlAutomationUsed",
        "must be false; ordinary keyboard navigation is required",
      );
    }
    if (manifest.screenReaderSession?.mode === "manual" &&
        permissions.automationUsed !== false) {
      push(failures, "evidence.permissions.automationUsed", "must be false for a manual transcript");
    }
    if (manifest.screenReaderSession?.mode === "owner-authorized-assisted") {
      if (permissions.automationUsed !== true) {
        push(
          failures,
          "evidence.permissions.automationUsed",
          "must be true for an owner-authorized assisted session",
        );
      }
      if (permissions.keyboardShortcutsSent !== true) {
        push(
          failures,
          "evidence.permissions.keyboardShortcutsSent",
          "must be true for an owner-authorized assisted session",
        );
      }
    }
  }
};

const validateStatusArtifacts = (
  manifest,
  statusStart,
  statusEnd,
  failures,
) => {
  if (!isObject(statusStart) || !isObject(statusEnd)) {
    push(failures, "evidence.provenance", "status start/end artifacts could not be loaded");
    return;
  }
  for (const [label, status] of [["start", statusStart], ["end", statusEnd]]) {
    if (status.host !== manifest.host || status.os !== manifest.os ||
        status.architecture !== manifest.architecture || status.commit !== manifest.commit) {
      push(failures, `evidence.provenance.status${label}`, "provenance does not match evidence");
    }
    if (status.reader?.running !== true ||
        status.reader?.pid !== manifest.reader?.pid ||
        status.reader?.version !== manifest.reader?.version) {
      push(failures, `evidence.provenance.status${label}`, "Orca process changed during the session");
    }
    if (status.speech?.running !== true ||
        status.speech?.pid !== manifest.speech?.pid ||
        status.speech?.version !== manifest.speech?.version) {
      push(
        failures,
        `evidence.provenance.status${label}`,
        "speech-dispatcher process changed during the session",
      );
    }
    if (status.session?.interactive !== true || status.session?.headless !== false) {
      push(failures, `evidence.provenance.status${label}`, "session was not interactive");
    }
  }
  const session = manifest.screenReaderSession;
  if (isIsoTimestamp(session?.startedAt) &&
      Date.parse(session.startedAt) + 1000 < Date.parse(statusStart.observedAt)) {
    push(failures, "evidence.screenReaderSession.startedAt", "must be after the start status");
  }
  if (isIsoTimestamp(session?.endedAt) &&
      Date.parse(session.endedAt) - 1000 > Date.parse(statusEnd.observedAt)) {
    push(failures, "evidence.screenReaderSession.endedAt", "must be before the end status");
  }
};

const validateNavigationAndSpeech = (manifest, probe, l2Probe, failures) => {
  const navigation = manifest.navigation;
  const observations = manifest.spokenOutputObservations;
  const spokenOutput = manifest.spokenOutput;
  const navigable = probe.screenReaderCoverage?.navigable ?? [];
  const structural = new Set(probe.screenReaderCoverage?.structural ?? []);
  const controls = l2Probe?.controls ?? {};
  const session = manifest.screenReaderSession;
  const start = isIsoTimestamp(session?.startedAt) ? Date.parse(session.startedAt) : null;
  const end = isIsoTimestamp(session?.endedAt) ? Date.parse(session.endedAt) : null;
  const inSession = value =>
    isIsoTimestamp(value) &&
    (start === null || Date.parse(value) >= start - 1000) &&
    (end === null || Date.parse(value) <= end + 1000);

  if (!Array.isArray(navigation) || navigation.length < navigable.length) {
    push(
      failures,
      "evidence.navigation",
      "passed evidence requires observed navigation for every navigable Probe control",
    );
  }
  if (!Array.isArray(observations) || observations.length < navigable.length) {
    push(
      failures,
      "evidence.spokenOutputObservations",
      "passed evidence requires spoken output for every navigation event",
    );
  }
  if (!Array.isArray(spokenOutput) || spokenOutput.length < navigable.length) {
    push(
      failures,
      "evidence.spokenOutput",
      "passed evidence requires actual spoken output for every navigable Probe control",
    );
  }
  if (!Array.isArray(navigation) || !Array.isArray(observations) ||
      !Array.isArray(spokenOutput)) {
    return;
  }

  const seenIdentifiers = new Set();
  const navigationBySequence = new Map();
  for (const [index, event] of navigation.entries()) {
    const path = `evidence.navigation[${index}]`;
    if (!isObject(event)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (event.sequence !== index + 1) {
      push(failures, `${path}.sequence`, "must be contiguous starting at 1");
    } else {
      navigationBySequence.set(event.sequence, event);
    }
    if (!inSession(event.at)) {
      push(failures, `${path}.at`, "must be an observed timestamp inside the session");
    }
    if (!navigable.includes(event.identifier)) {
      push(failures, `${path}.identifier`, "must be a navigable canonical Probe control");
    } else {
      seenIdentifiers.add(event.identifier);
    }
    if (structural.has(event.identifier)) {
      push(failures, `${path}.identifier`, "structural evidence must not be a navigation event");
    }
    if (!isString(event.action) || isPlaceholder(event.action)) {
      push(failures, `${path}.action`, "must record the observed Orca navigation action");
    }
    if (!isString(event.screenReaderCommand) || isPlaceholder(event.screenReaderCommand)) {
      push(failures, `${path}.screenReaderCommand`, "must record the exact Orca command");
    }
    if (!isString(event.focusTraversal) || !event.focusTraversal.includes(event.identifier)) {
      push(
        failures,
        `${path}.focusTraversal`,
        "must record the observed path to the canonical identifier",
      );
    }
    if (!isObject(event.focusedNode) ||
        event.focusedNode.identifier !== event.identifier ||
        !isString(event.focusedNode.role)) {
      push(failures, `${path}.focusedNode`, "must record the focused AT-SPI node");
    } else {
      const control = controls[event.identifier];
      if (isObject(control) && event.focusedNode.role !== control.role) {
        push(failures, `${path}.focusedNode.role`, "must match the L2 native role");
      }
    }
    if (event.observedBy !== "orca") {
      push(failures, `${path}.observedBy`, "must be orca");
    }
    if (event.readerPid !== session?.readerPid) {
      push(failures, `${path}.readerPid`, "must match the observed Orca process");
    }
    if (event.result !== "observed") {
      push(failures, `${path}.result`, "must be observed; failed navigation cannot pass L3");
    }
  }
  for (const id of navigable) {
    if (!seenIdentifiers.has(id)) {
      push(failures, "evidence.navigation", `is missing observed navigation for ${id}`);
    }
  }

  const seenNavigationSequences = new Set();
  for (const [index, observation] of observations.entries()) {
    const path = `evidence.spokenOutputObservations[${index}]`;
    if (!isObject(observation)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (observation.sequence !== index + 1) {
      push(failures, `${path}.sequence`, "must be contiguous starting at 1");
    }
    const navigationEvent = navigationBySequence.get(observation.navigationSequence);
    if (!navigationEvent) {
      push(failures, `${path}.navigationSequence`, "must reference an observed navigation event");
    } else {
      seenNavigationSequences.add(observation.navigationSequence);
      if (isIsoTimestamp(observation.at) && isIsoTimestamp(navigationEvent.at) &&
          Date.parse(observation.at) + 1000 < Date.parse(navigationEvent.at)) {
        push(failures, `${path}.at`, "must not precede the referenced navigation event");
      }
    }
    if (!inSession(observation.at)) {
      push(failures, `${path}.at`, "must be an observed timestamp inside the session");
    }
    if (!isString(observation.text) || isPlaceholder(observation.text) ||
        observation.text.trim().length < 2) {
      push(failures, `${path}.text`, "must contain actual spoken text, not a placeholder");
    }
    if (!SPOKEN_OUTPUT_SOURCES.has(observation.source)) {
      push(
        failures,
        `${path}.source`,
        `must be one of ${[...SPOKEN_OUTPUT_SOURCES].join(", ")}`,
      );
    }
    if (observation.result !== "observed") {
      push(failures, `${path}.result`, "must be observed; failed speech capture cannot pass L3");
    }
  }
  for (const sequence of navigationBySequence.keys()) {
    if (!seenNavigationSequences.has(sequence)) {
      push(
        failures,
        "evidence.spokenOutputObservations",
        `is missing spoken output for navigation sequence ${sequence}`,
      );
    }
  }
  for (const [index, text] of spokenOutput.entries()) {
    if (!isString(text) || isPlaceholder(text) || text.trim().length < 2) {
      push(failures, `evidence.spokenOutput[${index}]`, "must contain actual spoken text");
    } else if (observations[index]?.text !== text) {
      push(
        failures,
        `evidence.spokenOutput[${index}]`,
        "must match the ordered spoken-output observation",
      );
    }
  }
};

const validateStructuralEvidence = (manifest, probe, l2Probe, failures) => {
  const structural = probe.screenReaderCoverage?.structural ?? [];
  const evidence = manifest.structuralEvidence;
  if (!Array.isArray(evidence) || evidence.length === 0) {
    push(
      failures,
      "evidence.structuralEvidence",
      "must record every structural canonical Probe control",
    );
    return;
  }
  const controls = l2Probe?.controls ?? {};
  const seen = new Set();
  for (const [index, entry] of evidence.entries()) {
    const path = `evidence.structuralEvidence[${index}]`;
    if (!isObject(entry)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (!structural.includes(entry.identifier)) {
      push(failures, `${path}.identifier`, "must identify a structural canonical Probe control");
      continue;
    }
    if (seen.has(entry.identifier)) {
      push(failures, "evidence.structuralEvidence", `contains duplicate entry ${entry.identifier}`);
      continue;
    }
    seen.add(entry.identifier);
    if (entry.navigable !== false) {
      push(failures, `${path}.navigable`, "must be false for structural evidence");
    }
    if (!isString(entry.reason) || entry.reason.trim().length < 20) {
      push(failures, `${path}.reason`, "must explain why the control is outside linear navigation");
    }
    if (entry.result !== "observed") {
      push(failures, `${path}.result`, "must be observed");
    }
    const control = controls[entry.identifier];
    if (!isObject(control)) {
      push(failures, `${path}.identifier`, "is absent from the referenced L2 probe tree");
      continue;
    }
    if (entry.nativeRole !== control.role) {
      push(failures, `${path}.nativeRole`, "must match the L2 native role");
    }
    if (entry.label !== (control.name ?? "")) {
      push(failures, `${path}.label`, "must match the L2 native label");
    }
  }
  for (const id of structural) {
    if (!seen.has(id)) {
      push(failures, "evidence.structuralEvidence", `is missing ${id}`);
    }
  }
};

const validateSpeechEvidence = (manifest, failures) => {
  const provenance = manifest.provenance;
  const kind = provenance?.speechEvidenceKind;
  if (!SPEECH_EVIDENCE_KINDS.has(kind)) {
    push(
      failures,
      "evidence.provenance.speechEvidenceKind",
      `must be one of ${[...SPEECH_EVIDENCE_KINDS].join(", ")}`,
    );
    return;
  }
  const expectedKind = {
    "listened-and-transcribed": "recorded-audio",
    "audio-recording-transcript": "recorded-audio",
    "speech-dispatcher-log": "speech-dispatcher-log",
    "orca-speech-log": "orca-speech-log",
  }[manifest.screenReaderSession?.transcriptionMethod];
  if (kind !== expectedKind) {
    push(
      failures,
      "evidence.provenance.speechEvidenceKind",
      `must be ${expectedKind} for ${manifest.screenReaderSession?.transcriptionMethod}`,
    );
  }
  const artifactKind = {
    "recorded-audio": "audio-recording",
    "speech-dispatcher-log": "speech-dispatcher-log",
    "orca-speech-log": "orca-speech-log",
  }[kind];
  const artifact = artifactByKind(manifest.artifacts, artifactKind);
  if (!artifact) {
    push(failures, "evidence.artifacts", `is missing ${artifactKind}`);
    return;
  }
  const provenancePath = kind === "recorded-audio"
    ? provenance.audioRecordingPath
    : kind === "speech-dispatcher-log"
      ? provenance.speechLogPath
      : provenance.orcaSpeechLogPath;
  if (provenancePath !== artifact.path) {
    push(failures, "evidence.provenance", "speech evidence path must match the artifact record");
  }
  const sources = new Set(
    (manifest.spokenOutputObservations ?? []).map(observation => observation?.source),
  );
  const expectedSource = kind === "recorded-audio" ? "recorded-audio"
    : kind === "speech-dispatcher-log" ? "speech-dispatcher-log"
      : "orca-speech-log";
  if (!sources.has(expectedSource) && !sources.has("listened")) {
    push(
      failures,
      "evidence.spokenOutputObservations",
      `must reference ${expectedSource} observations`,
    );
  }
  if (manifest.permissions?.readerSpeechCaptured !== true) {
    push(failures, "evidence.permissions.readerSpeechCaptured", "must be true");
  }
  if (manifest.permissions?.audioRecordingUsed !== true &&
      kind === "recorded-audio") {
    push(failures, "evidence.permissions.audioRecordingUsed", "must be true");
  }
};

const validatePassedProvenance = (manifest, failures, options) => {
  const provenance = manifest.provenance;
  if (!isObject(provenance)) {
    push(failures, "evidence.provenance", "must be an object");
    return;
  }
  if (!isIsoTimestamp(provenance.recordedAt)) {
    push(failures, "evidence.provenance.recordedAt", "must be an ISO timestamp");
  }
  for (const field of ["command", "sessionCommand", "recordedBy", "operatorAttestation"]) {
    if (!isString(provenance[field]) || isPlaceholder(provenance[field])) {
      push(failures, `evidence.provenance.${field}`, "must be recorded");
    }
  }
  if (provenance.recordedBy !== manifest.screenReaderSession?.recordedBy) {
    push(failures, "evidence.provenance.recordedBy", "must match the session operator");
  }
  if (provenance.transcriptionMethod !== manifest.screenReaderSession?.transcriptionMethod) {
    push(
      failures,
      "evidence.provenance.transcriptionMethod",
      "must match the screen-reader session",
    );
  }
  const transcript = artifactByKind(manifest.artifacts, "orca-session-transcript");
  if (!transcript || provenance.sessionPath !== transcript.path) {
    push(failures, "evidence.provenance.sessionPath", "must match the session transcript");
  }
  const statusStart = artifactByKind(manifest.artifacts, "orca-status-start");
  if (!statusStart || provenance.statusStartPath !== statusStart.path) {
    push(failures, "evidence.provenance.statusStartPath", "must match the start status artifact");
  }
  const statusEnd = artifactByKind(manifest.artifacts, "orca-status-end");
  if (!statusEnd || provenance.statusEndPath !== statusEnd.path) {
    push(failures, "evidence.provenance.statusEndPath", "must match the end status artifact");
  }
  const l2 = artifactByKind(manifest.artifacts, "linux-l2-manifest");
  if (!l2 || provenance.l2ManifestPath !== l2.path) {
    push(failures, "evidence.provenance.l2ManifestPath", "must match the L2 manifest artifact");
  }
  if (provenance.l2ManifestSha256 !== manifest.l2?.sha256) {
    push(failures, "evidence.provenance.l2ManifestSha256", "must match the L2 reference");
  }
  if (manifest.artifactPath !== transcript?.path) {
    push(failures, "evidence.artifactPath", "must point at the Orca session transcript");
  }
  if (!Array.isArray(manifest.commands) || manifest.commands.length < 2 ||
      manifest.commands.some(command => !isString(command) || isPlaceholder(command))) {
    push(failures, "evidence.commands", "must record the exact evidence commands");
  } else {
    if (!manifest.commands.some(command => command.includes("record-linux-orca-evidence.mjs"))) {
      push(failures, "evidence.commands", "must include the recorder command");
    }
    if (!manifest.commands.some(command => command.includes("validate-linux-orca-evidence.mjs"))) {
      push(failures, "evidence.commands", "must include the validator command");
    }
  }
  const statusStartDoc = options.statusStartDocument ??
    readJsonArtifact(provenance.statusStartPath, options.artifactContents);
  const statusEndDoc = options.statusEndDocument ??
    readJsonArtifact(provenance.statusEndPath, options.artifactContents);
  validateStatusArtifacts(manifest, statusStartDoc, statusEndDoc, failures);
  validateSpeechEvidence(manifest, failures);
};

const validateBlocked = (manifest, options, failures) => {
  if (manifest.screenReaderActive !== false) {
    push(failures, "evidence.screenReaderActive", "must be false for blocked evidence");
  }
  if ((manifest.navigation?.length ?? 0) !== 0 ||
      (manifest.spokenOutput?.length ?? 0) !== 0 ||
      (manifest.spokenOutputObservations?.length ?? 0) !== 0 ||
      (manifest.structuralEvidence?.length ?? 0) !== 0) {
    push(
      failures,
      "evidence",
      "blocked evidence must not contain fabricated navigation, speech, or structural observations",
    );
  }
  if (manifest.l2?.promoted !== false) {
    push(failures, "evidence.l2.promoted", "must be false; blocked evidence never promotes L2");
  }
  const blocked = manifest.blocked;
  if (!isObject(blocked)) {
    push(failures, "evidence.blocked", "is required when result=blocked");
    return;
  }
  if (!isString(blocked.reason) || blocked.reason.trim().length < 20) {
    push(failures, "evidence.blocked.reason", "must explain the missing prerequisite");
  }
  if (!isIsoTimestamp(blocked.observedAt)) {
    push(failures, "evidence.blocked.observedAt", "must be an ISO timestamp");
  }
  for (const field of ["host", "os", "architecture"]) {
    if (blocked[field] !== manifest[field]) {
      push(failures, `evidence.blocked.${field}`, "must match the observed host");
    }
  }
  if (blocked.l3PromotedFromL2 !== false) {
    push(failures, "evidence.blocked.l3PromotedFromL2", "must be false");
  }
  if (!Array.isArray(blocked.missingPrerequisites) ||
      blocked.missingPrerequisites.length === 0) {
    push(failures, "evidence.blocked.missingPrerequisites", "must list exact missing prerequisites");
  } else {
    for (const [index, prerequisite] of blocked.missingPrerequisites.entries()) {
      if (!isString(prerequisite) || prerequisite.trim().length < 10 ||
          isPlaceholder(prerequisite)) {
        push(
          failures,
          `evidence.blocked.missingPrerequisites[${index}]`,
          "must be a concrete prerequisite",
        );
      }
    }
  }
  if (blocked.runbook !== LINUX_ORCA_RUNBOOK) {
    push(failures, "evidence.blocked.runbook", `must be ${LINUX_ORCA_RUNBOOK}`);
  } else if (options.repoRoot && !existsSync(resolve(options.repoRoot, LINUX_ORCA_RUNBOOK))) {
    push(failures, "evidence.blocked.runbook", "runbook file does not exist");
  }
  if (!isObject(manifest.reader) || typeof manifest.reader.installed !== "boolean" ||
      typeof manifest.reader.running !== "boolean") {
    push(failures, "evidence.reader", "must record installed/running state");
  }
  if (!isObject(manifest.speech) || typeof manifest.speech.installed !== "boolean" ||
      typeof manifest.speech.running !== "boolean" ||
      typeof manifest.speech.audioOutputAvailable !== "boolean") {
    push(failures, "evidence.speech", "must record installed/running/audio state");
  }
  if (!isObject(manifest.session)) {
    push(failures, "evidence.session", "must record the observed desktop session");
  }
  for (const kind of ["orca-status"]) {
    if (!artifactByKind(manifest.artifacts, kind)) {
      push(failures, "evidence.artifacts", `is missing ${kind}`);
    }
  }
};

export const validateLinuxOrcaEvidence = (
  manifest,
  {
    probeCatalog,
    l2Manifest,
    l2Probe,
    statusStartDocument,
    statusEndDocument,
    artifactContents,
    expectedCommit,
    expectedHost,
    expectedOs,
    expectedArchitecture,
    requirePassed = false,
    repoRoot: root = null,
  } = {},
) => {
  const failures = [];
  if (!isObject(manifest)) return ["evidence: must be an object"];
  if (manifest.schemaVersion !== 1) {
    push(failures, "evidence.schemaVersion", "must be 1");
  }
  if (manifest.level !== "L3") {
    push(failures, "evidence.level", "must be L3; L2 cannot satisfy screen-reader evidence");
  }
  for (const field of ["commit", "host", "os", "architecture", "window", "backend"]) {
    if (!isString(manifest[field])) {
      push(failures, `evidence.${field}`, "must be a non-empty string");
    }
  }
  if (manifest.window !== LINUX_ORCA_ROUTE) {
    push(failures, "evidence.window", `must be ${LINUX_ORCA_ROUTE}`);
  }
  if (manifest.backend !== "linux") push(failures, "evidence.backend", "must be linux");
  if (manifest.screenReader !== LINUX_ORCA_READER) {
    push(failures, "evidence.screenReader", "must be Orca");
  }
  if (expectedCommit && manifest.commit !== expectedCommit) {
    push(failures, "evidence.commit", `must match the matching-host commit ${expectedCommit}`);
  }
  if (expectedHost && manifest.host !== expectedHost) {
    push(failures, "evidence.host", `must match the matching host ${expectedHost}`);
  }
  if (expectedOs && manifest.os !== expectedOs) {
    push(failures, "evidence.os", `must match the matching host OS ${expectedOs}`);
  }
  if (expectedArchitecture && manifest.architecture !== expectedArchitecture) {
    push(
      failures,
      "evidence.architecture",
      `must match the matching host architecture ${expectedArchitecture}`,
    );
  }
  if (manifest.result === "passed") {
    if (manifest.screenReaderActive !== true) {
      push(failures, "evidence.screenReaderActive", "must be true for passed L3 evidence");
    }
    if (!Array.isArray(manifest.failures) || manifest.failures.length > 0) {
      push(failures, "evidence.failures", "must be empty for passed L3 evidence");
    }
    if (!isObject(probeCatalog)) {
      push(failures, "probe", "catalog could not be loaded");
    }
    validateArtifacts(manifest, artifactContents, failures);
    validatePassedStack(manifest, failures);
    validateL2Reference(manifest, l2Manifest, l2Probe, failures);
    validatePassedProvenance(manifest, failures, {
      artifactContents,
      statusStartDocument,
      statusEndDocument,
    });
    if (isObject(probeCatalog)) {
      validateNavigationAndSpeech(manifest, probeCatalog, l2Probe, failures);
      validateStructuralEvidence(manifest, probeCatalog, l2Probe, failures);
    }
    for (const kind of [
      "orca-session-transcript",
      "orca-status-start",
      "orca-status-end",
      "linux-l2-manifest",
      "linux-l2-probe",
    ]) {
      if (!artifactByKind(manifest.artifacts, kind)) {
        push(failures, "evidence.artifacts", `is missing ${kind}`);
      }
    }
    if (optionsRepoRoot(root, manifest)) {
      const l2Path = manifest.l2?.path;
      if (isString(l2Path) && !existsSync(resolve(root, l2Path))) {
        push(failures, "evidence.l2.path", "L2 manifest file does not exist");
      }
    }
  } else if (manifest.result === "blocked") {
    validateArtifacts(manifest, artifactContents, failures);
    validateBlocked(manifest, { requirePassed, repoRoot: root }, failures);
  } else {
    push(failures, "evidence.result", "must be passed or blocked for L3 evidence");
  }
  if (requirePassed && manifest.result !== "passed") {
    push(failures, "evidence.result", "must be passed when screen-reader L3 evidence is required");
  }
  return failures;
};

const optionsRepoRoot = (root, manifest) =>
  root && isString(manifest.l2?.path);

const readJson = path => JSON.parse(readFileSync(resolve(path), "utf8"));
const shellText = (command, args) =>
  execFileSync(command, args, { encoding: "utf8" }).trim();

const currentOs = () => {
  const content = readFileSync("/etc/os-release", "utf8");
  return content.split(/\r?\n/).find(line => line.startsWith("PRETTY_NAME="))
    ?.replace(/^PRETTY_NAME=/, "").replace(/^"|"$/g, "") ?? "Linux";
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-linux-orca-evidence.mjs " +
    "[--manifest PATH] [--l2-manifest PATH] [--l2-probe PATH] " +
    "[--probe-catalog PATH] [--expected-commit SHA] [--expected-host HOST] " +
    "[--expected-os OS] [--expected-architecture ARCH] [--require-passed]",
  );
};

const parseArgs = args => {
  const options = {
    manifest: `${LINUX_ORCA_L3_ROOT}/manifest.json`,
    l2Manifest: `${LINUX_ORCA_L2_ROOT}/manifest.json`,
    l2Probe: `${LINUX_ORCA_L2_ROOT}/probe.json`,
    probeCatalog: "checks/accessibility-probe.json",
    expectedCommit: "",
    expectedHost: "",
    expectedOs: "",
    expectedArchitecture: "",
    requirePassed: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if ([
      "--manifest", "--l2-manifest", "--l2-probe", "--probe-catalog",
      "--expected-commit", "--expected-host", "--expected-os", "--expected-architecture",
    ].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--manifest") options.manifest = value;
      if (arg === "--l2-manifest") options.l2Manifest = value;
      if (arg === "--l2-probe") options.l2Probe = value;
      if (arg === "--probe-catalog") options.probeCatalog = value;
      if (arg === "--expected-commit") options.expectedCommit = value;
      if (arg === "--expected-host") options.expectedHost = value;
      if (arg === "--expected-os") options.expectedOs = value;
      if (arg === "--expected-architecture") options.expectedArchitecture = value;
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

const artifactContentsFor = (manifest, root) => {
  const contents = {};
  if (!isObject(manifest) || !Array.isArray(manifest.artifacts)) return contents;
  for (const artifact of manifest.artifacts) {
    if (isString(artifact?.path) && existsSync(resolve(root, artifact.path))) {
      contents[artifact.path] = readFileSync(resolve(root, artifact.path));
    }
  }
  return contents;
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
  options.expectedCommit ||= shellText("git", ["rev-parse", "HEAD"]);
  options.expectedHost ||= shellText("uname", ["-n"]);
  options.expectedOs ||= currentOs();
  options.expectedArchitecture ||= shellText("uname", ["-m"]);

  let manifest;
  try {
    manifest = readJson(resolve(options.manifest));
  } catch (error) {
    console.error(`Linux Orca L3 evidence validation failed: ${error.message}`);
    process.exit(1);
  }
  const l2Path = isString(manifest?.l2?.path) ? manifest.l2.path : options.l2Manifest;
  const l2ProbePath = isString(manifest?.l2?.probePath)
    ? manifest.l2.probePath
    : options.l2Probe;
  const l2Manifest = existsSync(resolve(l2Path)) ? readJson(resolve(l2Path)) : null;
  const l2Probe = existsSync(resolve(l2ProbePath)) ? readJson(resolve(l2ProbePath)) : null;
  const artifactContents = artifactContentsFor(manifest, repoRoot);
  const failures = validateLinuxOrcaEvidence(manifest, {
    probeCatalog: readJson(resolve(options.probeCatalog)),
    l2Manifest,
    l2Probe,
    artifactContents,
    expectedCommit: options.expectedCommit,
    expectedHost: options.expectedHost,
    expectedOs: options.expectedOs,
    expectedArchitecture: options.expectedArchitecture,
    requirePassed: options.requirePassed,
    repoRoot,
  });
  if (failures.length > 0) {
    console.error("Linux Orca L3 evidence validation failed:");
    for (const failure of failures) console.error(`- ${failure}`);
    process.exit(1);
  }
  if (manifest.result === "blocked") {
    console.log("Linux Orca L3 evidence is blocked with exact prerequisites (fail closed).");
  } else {
    console.log("Linux Orca L3 screen-reader navigation and spoken-output evidence passed.");
  }
};

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main();
}
