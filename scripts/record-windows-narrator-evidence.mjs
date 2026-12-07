#!/usr/bin/env node

import { createHash } from "node:crypto";
import { release } from "node:os";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";
import {
  narratorSpeechToUtc,
  parseNarratorEtlXml,
  selectSpeechForIdentifier,
  speechMatchesIdentifier,
} from "./windows-narrator-speech-log.mjs";
import { validateWindowsNarratorEvidence } from "./validate-windows-narrator-evidence.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const defaultSession = resolve(
  repoRoot,
  "artifacts/accessibility/windows/narrator/session.json",
);
const defaultEtl = resolve(
  repoRoot,
  "artifacts/accessibility/windows/narrator/narrator.etl",
);
const defaultXml = resolve(
  repoRoot,
  "artifacts/accessibility/windows/narrator/narrator.xml",
);
const defaultL2Manifest = resolve(repoRoot, "artifacts/accessibility/windows/manifest.json");
const defaultManifest = resolve(
  repoRoot,
  "artifacts/accessibility/windows/narrator/manifest.json",
);
const runbookPath = "scripts/windows-narrator-evidence.md";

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

const GRID_MISSING_PREREQUISITE =
  "Narrator scan, structural, and table navigation plus Narrator find do not announce the " +
  "non-focusable DataGrid container; only its A1/B1 cells are spoken. Make a11y.grid or a " +
  "labeled wrapper keyboard-focusable, or expose a labeled group, so the container is announced.";

const GRID_BOUNDARY =
  "This blocked entry is scoped to a11y.grid on this host and commit. It is not a passed grid " +
  "navigation, does not promote the UIA L2 record, and must not be counted as full canonical coverage.";

const usage = () => {
  console.error(
    "Usage: node scripts/record-windows-narrator-evidence.mjs " +
    "--write-blocked [--manifest PATH] [--session PATH] [--narrator-xml PATH] " +
    "[--narrator-etl PATH] [--l2-manifest PATH] [--command TEXT] [--allow-dirty] [--require-passed]\n" +
    "   or: node scripts/record-windows-narrator-evidence.mjs --record " +
    "--session PATH --narrator-xml PATH [--narrator-etl PATH] [--l2-manifest PATH] " +
    "[--manifest PATH] [--command TEXT] [--allow-dirty] [--require-passed]",
  );
};

const options = {
  mode: "",
  session: defaultSession,
  etl: defaultEtl,
  xml: defaultXml,
  l2Manifest: defaultL2Manifest,
  manifest: defaultManifest,
  command: "powershell -NoProfile -ExecutionPolicy Bypass -File scripts/windows-narrator-evidence.ps1",
  requireClean: true,
  requirePassed: false,
};
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (arg === "--write-blocked") {
    options.mode = "blocked";
  } else if (arg === "--record") {
    options.mode = "record";
  } else if ([
    "--session",
    "--narrator-xml",
    "--narrator-etl",
    "--l2-manifest",
    "--manifest",
    "--command",
  ].includes(arg)) {
    const value = args[index + 1];
    if (!value) throw new Error(`${arg} requires a value`);
    if (arg === "--session") options.session = resolve(repoRoot, value);
    if (arg === "--narrator-xml") options.xml = resolve(repoRoot, value);
    if (arg === "--narrator-etl") options.etl = resolve(repoRoot, value);
    if (arg === "--l2-manifest") options.l2Manifest = resolve(repoRoot, value);
    if (arg === "--manifest") options.manifest = resolve(repoRoot, value);
    if (arg === "--command") options.command = value;
    index += 1;
  } else if (arg === "--allow-dirty") {
    options.requireClean = false;
  } else if (arg === "--require-passed") {
    options.requirePassed = true;
  } else if (arg === "--help" || arg === "-h") {
    usage();
    process.exit(0);
  } else {
    throw new Error(`unknown argument: ${arg}`);
  }
}
if (!options.mode) options.mode = existsSync(options.session) ? "record" : "blocked";

const toRepoPath = path => relative(repoRoot, resolve(path)).split(sep).join("/");
const isInsideRepoArtifacts = path => {
  const repoPath = toRepoPath(path);
  return repoPath.startsWith("artifacts/accessibility/windows/") && !repoPath.includes("..");
};
const sha256 = path => {
  if (!existsSync(path)) return "";
  return createHash("sha256").update(readFileSync(path)).digest("hex");
};
const readJson = path => JSON.parse(readFileSync(path, "utf8"));
const runGit = commandArgs => {
  const result = spawnSync("git", commandArgs, { cwd: repoRoot, encoding: "utf8" });
  return {
    ok: result.status === 0,
    stdout: (result.stdout ?? "").trim(),
    stderr: (result.stderr ?? "").trim(),
  };
};
const iso = value => {
  if (typeof value !== "string") return "";
  const parsed = Date.parse(value);
  return Number.isNaN(parsed) ? "" : new Date(parsed).toISOString();
};
const nonEmpty = value => typeof value === "string" && value.trim().length > 0;

const gitFacts = () => {
  const commitResult = runGit(["rev-parse", "HEAD"]);
  const statusResult = runGit(["status", "--porcelain", "--untracked-files=no"]);
  return {
    commit: commitResult.ok ? commitResult.stdout : "",
    commitError: commitResult.ok ? "" : commitResult.stderr,
    worktreeClean: statusResult.ok && statusResult.stdout.length === 0,
  };
};

const hostFacts = () => ({
  host: process.env.COMPUTERNAME ?? "",
  os: `Windows ${release()}`,
  architecture: process.arch === "x64" ? "x86_64" : process.arch === "ia32" ? "x86" : process.arch,
});

const blockedReaderState = session => ({
  installed: Boolean(session?.narrator?.installed),
  running: Boolean(session?.narrator?.runningAtBegin || session?.narrator?.runningAtEnd),
  interactive: Boolean(session?.interactive),
  session: Number.isInteger(session?.session) ? session.session : null,
});

const writeBlocked = (missingPrerequisites, detail, session) => {
  const git = gitFacts();
  const base = hostFacts();
  const s = session && typeof session === "object" ? session : {};
  const host = nonEmpty(s.host) ? s.host : base.host;
  const os = nonEmpty(s.os) ? s.os : base.os;
  const architecture = nonEmpty(s.architecture) ? s.architecture : base.architecture;
  const observedAt = new Date().toISOString();
  const manifest = {
    level: "L3",
    commit: git.commit,
    host,
    os,
    architecture,
    window: "showcase/accessibility-probe",
    backend: "windows",
    screenReader: "Narrator",
    screenReaderActive: false,
    timestamp: observedAt,
    command: options.command,
    navigation: [],
    spokenOutput: [],
    spokenOutputObservations: [],
    structuralEvidence: [],
    blockedIdentifiers: [],
    result: "blocked",
    blocked: {
      reason: `No genuine Narrator screen-reader session produced spoken output: ${detail}`,
      observedAt,
      host,
      readerState: blockedReaderState(s),
      missingPrerequisites,
      command: "node scripts/record-windows-narrator-evidence.mjs --write-blocked",
      runbook: runbookPath,
    },
    failures: missingPrerequisites.map(item => `blocked: ${item}`),
    unverifiedCapabilities: [...REQUIRED_UNVERIFIED],
    provenance: {
      kind: "matching-host-artifact",
      host,
      os,
      architecture,
      commit: git.commit,
      worktreeClean: git.worktreeClean,
      observedAt,
      command: options.command,
    },
  };
  mkdirSync(dirname(options.manifest), { recursive: true });
  writeFileSync(options.manifest, `${JSON.stringify(manifest, null, 2)}\n`);
  console.log(`wrote blocked evidence ${toRepoPath(options.manifest)}`);
  if (options.requirePassed) process.exit(1);
};

const l2Nodes = l2 => {
  const nodes = Array.isArray(l2?.nativeTree?.nodes) ? l2.nativeTree.nodes : [];
  return nodes
    .filter(node => node && typeof node.id === "string")
    .map(node => ({
      id: node.id,
      role: node.role,
      name: typeof node.name === "string" ? node.name : "",
      value: node.value && typeof node.value === "object" ? node.value : {},
    }));
};

const speechEventsInWindow = (events, attempt, localUtcOffsetMinutes) => {
  const start = Date.parse(attempt.startedAt);
  const end = Date.parse(attempt.endedAt);
  if (Number.isNaN(start) || Number.isNaN(end) || end < start) return [];
  const configuredSlack = Number(attempt.slackMs);
  const slackMs = Number.isFinite(configuredSlack) && configuredSlack >= 0
    ? configuredSlack
    : 2500;
  return events
    .map(event => ({
      ...event,
      at: narratorSpeechToUtc(event.wallTime, localUtcOffsetMinutes),
    }))
    .filter(event => event.at && Date.parse(event.at) >= start - slackMs &&
      Date.parse(event.at) <= end + slackMs);
};

const record = () => {
  const missing = [];
  if (!existsSync(options.session)) missing.push("a real Narrator capture session file");
  if (!existsSync(options.xml)) missing.push("a Narrator ETW XML transcript");
  if (!existsSync(options.l2Manifest)) missing.push("a passed Windows UIA L2 manifest");
  let session = null;
  if (existsSync(options.session)) {
    try {
      session = readJson(options.session);
    } catch (error) {
      missing.push(`a valid session JSON (${error.message})`);
    }
  }
  if (session) {
    if (!session.narrator?.installed) missing.push("Narrator present at the recorded executable path");
    if (!session.narrator?.runningAtBegin || !session.narrator?.runningAtEnd) {
      missing.push("Narrator observed running before and after navigation");
    }
    if (!Number.isInteger(session.session) || session.session <= 0) {
      missing.push("an interactive Windows session (session > 0) with a desktop");
    }
    if (session.interactive !== true) missing.push("UserInteractive=true in the capture session");
    if (!nonEmpty(session.narrator?.version)) missing.push("the observed Narrator version");
    if (!nonEmpty(session.narrator?.installPath)) missing.push("the Narrator install path");
    if (!Array.isArray(session.navigation) || session.navigation.length === 0) {
      missing.push("canonical Probe navigation events recorded by the driver");
    }
  }

  const xmlText = existsSync(options.xml) ? readFileSync(options.xml, "utf8") : "";
  const speechEvents = xmlText ? parseNarratorEtlXml(xmlText) : [];
  if (xmlText && speechEvents.length === 0) missing.push("Narrator SpokenText events in the ETW XML");
  if (missing.length > 0) {
    writeBlocked(missing, missing.join("; "), session);
    return;
  }

  const probe = readJson(resolve(repoRoot, "checks/accessibility-probe.json"));
  const l2 = readJson(options.l2Manifest);
  const git = gitFacts();
  const failures = [];
  if (!git.commit) failures.push(`git rev-parse HEAD failed: ${git.commitError}`);
  if (options.requireClean && !git.worktreeClean) {
    failures.push("tracked worktree is dirty; commit the capture source first");
  }
  if (l2.level !== "L2" || l2.result !== "passed" || l2.backend !== "windows" ||
      l2.nativeTree?.source !== "uia-client") {
    failures.push("the referenced UIA manifest is not a passed Windows UIA L2 artifact");
  }
  const nodes = l2Nodes(l2);
  const nodeById = new Map(nodes.map(node => [node.id, node]));
  for (const control of probe.controls) {
    if (!nodeById.has(control.id)) {
      failures.push(`UIA L2 tree is missing ${control.id}`);
    }
  }

  const offset = Number(session.localUtcOffsetMinutes);
  const navigationEvents = Array.isArray(session.navigation) ? session.navigation : [];
  const eventById = new Map();
  for (const event of navigationEvents) {
    if (event && typeof event.identifier === "string") eventById.set(event.identifier, event);
  }
  const attempts = Array.isArray(session.blockedAttempts) ? session.blockedAttempts : [];
  const attemptsById = new Map();
  for (const attempt of attempts) {
    if (attempt && typeof attempt.identifier === "string") {
      if (!attemptsById.has(attempt.identifier)) attemptsById.set(attempt.identifier, []);
      attemptsById.get(attempt.identifier).push(attempt);
    }
  }
  const navigable = probe.screenReaderCoverage.navigable;
  const usedIndexes = new Set();
  const observations = [];
  const navigation = [];
  const blockedIdentifiers = [];
  for (const identifier of navigable) {
    const event = eventById.get(identifier);
    const identifierAttempts = attemptsById.get(identifier) ?? [];
    if (!event && identifierAttempts.length === 0) {
      failures.push(`capture session has no navigation or blocked attempt for ${identifier}`);
      continue;
    }
    if (identifierAttempts.length > 0) {
      if (event) {
        failures.push(`${identifier} has both navigation and blocked evidence`);
        continue;
      }
      const observedSpeechEvents = [];
      const seenEventIndexes = new Set();
      for (const attempt of identifierAttempts) {
        for (const speechEvent of speechEventsInWindow(speechEvents, attempt, offset)) {
          if (seenEventIndexes.has(speechEvent.eventIndex)) continue;
          seenEventIndexes.add(speechEvent.eventIndex);
          observedSpeechEvents.push({
            eventIndex: speechEvent.eventIndex,
            etwTime: speechEvent.etwTime,
            at: speechEvent.at,
            text: speechEvent.text,
          });
        }
      }
      if (observedSpeechEvents.length === 0) {
        failures.push(`Narrator ETW XML has no speech during the ${identifier} blocked attempt`);
      }
      if (observedSpeechEvents.some(entry => speechMatchesIdentifier(entry.text, identifier))) {
        failures.push(`${identifier} was actually announced and must be recorded as navigation`);
      }
      const actions = identifierAttempts.flatMap(attempt =>
        Array.isArray(attempt.actions) ? attempt.actions : []);
      const firstAttempt = identifierAttempts[0];
      blockedIdentifiers.push({
        identifier,
        result: "blocked",
        reason: String(firstAttempt.reason ?? ""),
        missingPrerequisite: String(firstAttempt.missingPrerequisite ?? GRID_MISSING_PREREQUISITE),
        boundary: String(firstAttempt.boundary ?? GRID_BOUNDARY),
        attemptedActions: actions.map(action => String(action.action ?? "")).filter(Boolean),
        observedSpeech: observedSpeechEvents.map(entry => entry.text),
        observedSpeechEvents,
      });
      continue;
    }
    const speech = selectSpeechForIdentifier(speechEvents, identifier, usedIndexes);
    if (!speech) {
      failures.push(`Narrator ETW XML has no spoken output for ${identifier}`);
      continue;
    }
    usedIndexes.add(speech.eventIndex);
    const at = narratorSpeechToUtc(speech.wallTime, offset);
    const observedAt = at || iso(event.at) || new Date().toISOString();
    const sequence = navigation.length + 1;
    navigation.push({
      sequence,
      at: observedAt,
      action: String(event.action ?? ""),
      identifier,
      role: nodeById.get(identifier)?.role ?? "",
      focusTraversal: String(event.focusTraversal ?? ""),
      result: "observed",
    });
    observations.push({
      sequence: observations.length + 1,
      navigationSequence: sequence,
      identifier,
      at: observedAt,
      text: speech.text,
      source: "narrator-etw",
      eventIndex: speech.eventIndex,
      etwTime: speech.etwTime,
      result: "observed",
    });
  }

  const separatorId = probe.screenReaderCoverage.structural[0];
  const separatorNode = nodeById.get(separatorId);
  const separatorSpeech = selectSpeechForIdentifier(speechEvents, separatorId, usedIndexes);
  if (!separatorNode) {
    failures.push(`UIA L2 tree is missing structural ${separatorId}`);
  }
  if (!separatorSpeech) {
    failures.push(`Narrator ETW XML has no structural observation for ${separatorId}`);
  } else {
    usedIndexes.add(separatorSpeech.eventIndex);
  }
  const structuralEvidence = separatorNode && separatorSpeech
    ? [{
      identifier: separatorId,
      nativeRole: separatorNode.role,
      label: separatorNode.name || separatorNode.value?.value || "",
      navigable: false,
      reason: probe.screenReaderCoverage.structuralPolicy[separatorId],
      result: "observed",
      spokenText: separatorSpeech.text,
      eventIndex: separatorSpeech.eventIndex,
      etwTime: separatorSpeech.etwTime,
    }]
    : [];

  const sessionPath = toRepoPath(options.session);
  const xmlPath = toRepoPath(options.xml);
  const etlPath = toRepoPath(options.etl);
  const l2Path = toRepoPath(options.l2Manifest);
  if (!isInsideRepoArtifacts(options.session) || !isInsideRepoArtifacts(options.xml) ||
      !isInsideRepoArtifacts(options.etl) || !isInsideRepoArtifacts(options.l2Manifest)) {
    failures.push("capture artifacts must stay under artifacts/accessibility/windows/");
  }

  const observedAt = iso(session.endedAt) || new Date().toISOString();
  const startedAt = iso(session.startedAt) || observedAt;
  const narrator = session.narrator ?? {};
  const narratorPids = Array.isArray(narrator.pids)
    ? narrator.pids.filter(pid => Number.isInteger(pid) && pid > 0)
    : [];
  const narratorPid = Number(narrator.pid ?? narratorPids[0] ?? 0);
  if (!narratorPids.includes(narratorPid) && Number.isInteger(narratorPid) && narratorPid > 0) {
    narratorPids.unshift(narratorPid);
  }
  const artifacts = [
    { kind: "windows-narrator-etw-trace", path: etlPath, sha256: sha256(options.etl) },
    { kind: "windows-narrator-etw-xml", path: xmlPath, sha256: sha256(options.xml) },
    { kind: "windows-narrator-session", path: sessionPath, sha256: sha256(options.session) },
    { kind: "windows-uia-l2-manifest", path: l2Path, sha256: sha256(options.l2Manifest) },
  ];
  const appLog = session.app?.stderrPath ? resolve(repoRoot, session.app.stderrPath) : "";
  if (appLog && existsSync(appLog) && isInsideRepoArtifacts(appLog)) {
    artifacts.push({
      kind: "showcase-app-log",
      path: toRepoPath(appLog),
      sha256: sha256(appLog),
    });
  }
  const result = failures.length > 0 ? "failed" :
    (blockedIdentifiers.length > 0 ? "partial" : "passed");
  const unverifiedCapabilities = [
    ...REQUIRED_UNVERIFIED,
    ...(blockedIdentifiers.length > 0 ? PARTIAL_UNVERIFIED : []),
  ];
  const manifest = {
    level: "L3",
    commit: session.commit || git.commit,
    host: String(session.host ?? ""),
    os: String(session.os ?? ""),
    architecture: String(session.architecture ?? ""),
    window: probe.route,
    backend: "windows",
    screenReader: "Narrator",
    screenReaderActive: true,
    timestamp: observedAt,
    command: options.command,
    screenReaderSession: {
      reader: "Narrator",
      mode: "owner-authorized-assisted",
      app: "MoUI Showcase",
      route: probe.route,
      startedAt,
      endedAt: observedAt,
      narratorPid,
      narratorPids,
      narratorVersion: String(narrator.version ?? ""),
      narratorFileVersion: String(narrator.fileVersion ?? ""),
      narratorProductVersion: String(narrator.productVersion ?? ""),
      narratorInstallPath: String(narrator.installPath ?? ""),
      narratorLanguage: String(narrator.language ?? ""),
      narratorXmlPath: xmlPath,
      captureSession: Number(session.session ?? 0),
      interactive: session.interactive === true,
      driveMethod: String(session.driveMethod ?? "uia-focus-plus-invoke-plus-narrator-scan"),
      command: String(session.command ?? ""),
    },
    permissions: {
      accessibilityTrusted: true,
      automationUsed: true,
      narratorRunningAtBegin: Boolean(narrator.runningAtBegin),
      narratorRunningAtEnd: Boolean(narrator.runningAtEnd),
    },
    nativeTree: {
      source: "uia-client",
      nodeCount: nodes.length,
      nodes,
    },
    navigation,
    spokenOutput: observations.map(observation => observation.text),
    spokenOutputObservations: observations,
    structuralEvidence,
    blockedIdentifiers,
    result,
    failures,
    unverifiedCapabilities,
    provenance: {
      kind: "matching-host-artifact",
      host: String(session.host ?? ""),
      os: String(session.os ?? ""),
      architecture: String(session.architecture ?? ""),
      commit: session.commit || git.commit,
      worktreeClean: git.worktreeClean,
      observedAt,
      command: options.command,
      etlPath,
      narratorXmlPath: xmlPath,
      sessionPath,
      l2ManifestPath: l2Path,
      etlSha256: sha256(options.etl),
      narratorXmlSha256: sha256(options.xml),
      sessionSha256: sha256(options.session),
      l2ManifestSha256: sha256(options.l2Manifest),
    },
    artifacts,
  };
  const sessionFailures = validateWindowsNarratorEvidence(manifest, probe, {
    repoRoot,
    requirePassed: false,
  });
  manifest.failures = [...failures, ...sessionFailures];
  if (manifest.failures.length > 0) manifest.result = "failed";
  mkdirSync(dirname(options.manifest), { recursive: true });
  writeFileSync(options.manifest, `${JSON.stringify(manifest, null, 2)}\n`);
  console.log(`wrote ${toRepoPath(options.manifest)} (${manifest.result})`);
  if (manifest.failures.length > 0) {
    for (const failure of manifest.failures) console.error(`- ${failure}`);
    if (options.requirePassed) process.exit(1);
  }
  if (options.requirePassed && manifest.result !== "passed") {
    console.error("- evidence.result: must be passed when Narrator evidence is required");
    process.exit(1);
  }
};

if (options.mode === "blocked") {
  writeBlocked(
    [
      "interactive Windows desktop session (session > 0)",
      "Narrator started in the interactive session with ETW provider Microsoft-Windows-Narrator",
      "real Narrator SpokenText events for the canonical Probe controls",
      "a passed matching-host Windows UIA L2 manifest",
    ],
    "--write-blocked was requested",
    null,
  );
} else {
  record();
}
