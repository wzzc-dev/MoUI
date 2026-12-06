#!/usr/bin/env node

import { createHash } from "node:crypto";
import { release } from "node:os";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";
import {
  parseNvdaSpeakingLines,
  selectSpeechForIdentifier,
} from "./windows-nvda-speech-log.mjs";
import { validateWindowsScreenReaderEvidence } from "./validate-windows-screenreader-evidence.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const defaultSession = resolve(
  repoRoot,
  "artifacts/accessibility/windows/screenreader/session.json",
);
const defaultNvdaLog = resolve(
  repoRoot,
  "artifacts/accessibility/windows/screenreader/nvda.log",
);
const defaultL2Manifest = resolve(repoRoot, "artifacts/accessibility/windows/manifest.json");
const defaultManifest = resolve(
  repoRoot,
  "artifacts/accessibility/windows/screenreader/manifest.json",
);
const runbookPath = "scripts/windows-screenreader-evidence.md";

const REQUIRED_UNVERIFIED = [
  "narrator",
  "narrator-spoken-output",
  "nvda-speech-viewer-screenshot",
  "screen-reader-exhaustive-controls-and-states",
  "screen-reader-keyboard-only-parity",
  "screen-reader-future-windows-builds",
];

const usage = () => {
  console.error(
    "Usage: node scripts/record-windows-screenreader-evidence.mjs " +
    "--write-blocked [--manifest PATH] [--session PATH] [--nvda-log PATH] " +
    "[--l2-manifest PATH] [--command TEXT] [--allow-dirty] [--require-passed]\n" +
    "   or: node scripts/record-windows-screenreader-evidence.mjs --record " +
    "--session PATH --nvda-log PATH [--l2-manifest PATH] [--manifest PATH] " +
    "[--command TEXT] [--allow-dirty] [--require-passed]",
  );
};

const options = {
  mode: "",
  session: defaultSession,
  nvdaLog: defaultNvdaLog,
  l2Manifest: defaultL2Manifest,
  manifest: defaultManifest,
  command: "powershell -NoProfile -ExecutionPolicy Bypass -File scripts/windows-screenreader-evidence.ps1",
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
    "--nvda-log",
    "--l2-manifest",
    "--manifest",
    "--command",
  ].includes(arg)) {
    const value = args[index + 1];
    if (!value) throw new Error(`${arg} requires a value`);
    if (arg === "--session") options.session = resolve(repoRoot, value);
    if (arg === "--nvda-log") options.nvdaLog = resolve(repoRoot, value);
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
const logTimeToIso = (session, logTime) => {
  if (!/^\d{2}:\d{2}:\d{2}\.\d{3}$/.test(String(logTime ?? "")) ||
      !/^\d{4}-\d{2}-\d{2}$/.test(String(session?.localDate ?? ""))) {
    return "";
  }
  const offset = Number(session?.localUtcOffsetMinutes);
  if (!Number.isFinite(offset)) return "";
  const parsed = Date.parse(`${session.localDate}T${logTime}Z`) - offset * 60000;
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
  installed: Boolean(session?.nvda?.installed),
  running: Boolean(session?.nvda?.runningAtBegin || session?.nvda?.runningAtEnd),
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
    screenReader: "NVDA",
    screenReaderActive: false,
    timestamp: observedAt,
    command: options.command,
    navigation: [],
    spokenOutput: [],
    spokenOutputObservations: [],
    structuralEvidence: [],
    result: "blocked",
    blocked: {
      reason: `No genuine NVDA screen-reader session produced spoken output: ${detail}`,
      observedAt,
      host,
      readerState: blockedReaderState(s),
      missingPrerequisites,
      command: "node scripts/record-windows-screenreader-evidence.mjs --write-blocked",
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

const record = () => {
  const missing = [];
  if (!existsSync(options.session)) missing.push("a real NVDA capture session file");
  if (!existsSync(options.nvdaLog)) missing.push("an NVDA debug speech log");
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
    if (!session.nvda?.installed) missing.push("NVDA installed at the recorded install path");
    if (!session.nvda?.runningAtBegin || !session.nvda?.runningAtEnd) {
      missing.push("NVDA observed running before and after navigation");
    }
    if (!Number.isInteger(session.session) || session.session <= 0) {
      missing.push("an interactive Windows session (session > 0) with a desktop");
    }
    if (session.interactive !== true) missing.push("UserInteractive=true in the capture session");
    if (!nonEmpty(session.nvda?.version)) missing.push("the observed NVDA version");
    if (!nonEmpty(session.nvda?.installPath)) missing.push("the NVDA install path");
    if (!Array.isArray(session.navigation) || session.navigation.length === 0) {
      missing.push("canonical Probe navigation events recorded by the driver");
    }
  }

  const logText = existsSync(options.nvdaLog) ? readFileSync(options.nvdaLog, "utf8") : "";
  const speechLines = parseNvdaSpeakingLines(logText);
  if (logText && speechLines.length === 0) missing.push("NVDA Speaking lines in the debug log");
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

  const navigationEvents = Array.isArray(session.navigation) ? session.navigation : [];
  const eventById = new Map();
  for (const event of navigationEvents) {
    if (event && typeof event.identifier === "string") eventById.set(event.identifier, event);
  }
  const navigable = probe.screenReaderCoverage.navigable;
  const usedLines = new Set();
  const observations = [];
  const navigation = [];
  for (const identifier of navigable) {
    const event = eventById.get(identifier);
    const speech = selectSpeechForIdentifier(speechLines, identifier, usedLines);
    if (!event) {
      failures.push(`capture session has no navigation event for ${identifier}`);
      continue;
    }
    if (!speech) {
      failures.push(`NVDA log has no spoken output for ${identifier}`);
      continue;
    }
    usedLines.add(speech.lineNumber);
    const at = iso(event.at) || iso(session.endedAt) || new Date().toISOString();
    const observedAtLogTime = logTimeToIso(session, speech.time);
    const sequence = navigation.length + 1;
    navigation.push({
      sequence,
      at: observedAtLogTime || at,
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
      at,
      text: speech.text,
      source: "nvda-speech-log",
      logLine: speech.lineNumber,
      logTime: speech.time,
      result: "observed",
    });
  }
  if (navigation.length !== navigable.length) {
    failures.push(`capture covered ${navigation.length}/${navigable.length} navigable Probe controls`);
  }

  const separatorId = probe.screenReaderCoverage.structural[0];
  const separatorNode = nodeById.get(separatorId);
  const separatorSpeech = selectSpeechForIdentifier(speechLines, separatorId, usedLines);
  if (!separatorNode) {
    failures.push(`UIA L2 tree is missing structural ${separatorId}`);
  }
  if (!separatorSpeech) {
    failures.push(`NVDA log has no structural observation for ${separatorId}`);
  } else {
    usedLines.add(separatorSpeech.lineNumber);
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
      logLine: separatorSpeech.lineNumber,
      logTime: separatorSpeech.time,
    }]
    : [];

  const sessionPath = toRepoPath(options.session);
  const logPath = toRepoPath(options.nvdaLog);
  const l2Path = toRepoPath(options.l2Manifest);
  if (!isInsideRepoArtifacts(options.session) || !isInsideRepoArtifacts(options.nvdaLog) ||
      !isInsideRepoArtifacts(options.l2Manifest)) {
    failures.push("capture artifacts must stay under artifacts/accessibility/windows/");
  }

  const observedAt = iso(session.endedAt) || new Date().toISOString();
  const startedAt = iso(session.startedAt) || observedAt;
  const manifest = {
    level: "L3",
    commit: session.commit || git.commit,
    host: String(session.host ?? ""),
    os: String(session.os ?? ""),
    architecture: String(session.architecture ?? ""),
    window: probe.route,
    backend: "windows",
    screenReader: "NVDA",
    screenReaderActive: true,
    timestamp: observedAt,
    command: options.command,
    screenReaderSession: {
      reader: "NVDA",
      mode: "owner-authorized-assisted",
      app: "MoUI Showcase",
      route: probe.route,
      startedAt,
      endedAt: observedAt,
      nvdaPid: Number(session.nvda?.pid ?? 0),
      nvdaVersion: String(session.nvda?.version ?? ""),
      nvdaInstallPath: String(session.nvda?.installPath ?? ""),
      nvdaLanguage: String(session.nvda?.language ?? ""),
      nvdaLogPath: logPath,
      captureSession: Number(session.session ?? 0),
      interactive: session.interactive === true,
      driveMethod: String(session.driveMethod ?? "uia-focus-plus-nvda-object-navigation"),
      command: String(session.command ?? ""),
    },
    permissions: {
      accessibilityTrusted: true,
      automationUsed: true,
      nvdaRunningAtBegin: Boolean(session.nvda?.runningAtBegin),
      nvdaRunningAtEnd: Boolean(session.nvda?.runningAtEnd),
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
    result: "passed",
    failures,
    unverifiedCapabilities: [...REQUIRED_UNVERIFIED],
    provenance: {
      kind: "matching-host-artifact",
      host: String(session.host ?? ""),
      os: String(session.os ?? ""),
      architecture: String(session.architecture ?? ""),
      commit: session.commit || git.commit,
      worktreeClean: git.worktreeClean,
      observedAt,
      command: options.command,
      nvdaLogPath: logPath,
      sessionPath,
      l2ManifestPath: l2Path,
      nvdaLogSha256: sha256(options.nvdaLog),
      sessionSha256: sha256(options.session),
      l2ManifestSha256: sha256(options.l2Manifest),
    },
    artifacts: [
      { kind: "windows-nvda-speech-log", path: logPath, sha256: sha256(options.nvdaLog) },
      { kind: "windows-screenreader-session", path: sessionPath, sha256: sha256(options.session) },
      { kind: "windows-uia-l2-manifest", path: l2Path, sha256: sha256(options.l2Manifest) },
    ],
  };
  const sessionFailures = validateWindowsScreenReaderEvidence(manifest, probe, {
    repoRoot,
    requirePassed: true,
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
};

if (options.mode === "blocked") {
  writeBlocked(
    [
      "interactive Windows desktop session (session > 0)",
      "NVDA installed and started with -l 10 -f <log>",
      "real NVDA Speaking lines for the canonical Probe controls",
      "a passed matching-host Windows UIA L2 manifest",
    ],
    "--write-blocked was requested",
    null,
  );
} else {
  record();
}
