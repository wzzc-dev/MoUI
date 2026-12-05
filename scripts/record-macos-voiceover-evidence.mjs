#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { createHash, randomUUID } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { validateEvidenceManifest } from "./validate-accessibility-foundation.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const probeSource = resolve(repoRoot, "scripts/macos-accessibility-probe.swift");
const probeCatalog = resolve(repoRoot, "checks/accessibility-probe.json");
const runbookPath = "scripts/macos-voiceover-evidence.md";
const defaultL2Manifest = "artifacts/accessibility/macos/manifest.json";
const defaultBlockedManifest = "artifacts/accessibility/macos/voiceover/manifest.json";
const defaultBlockedStatus = "artifacts/accessibility/macos/voiceover/status.json";
const appIdentity = "MoUI Showcase";
const routeIdentity = "showcase/accessibility-probe";
const transcriptionMethods = new Set([
  "listened-and-transcribed",
  "audio-recording-transcript",
  "voiceover-speech-log",
  "voiceover-caption-ocr",
]);
const sessionModes = new Set(["manual", "owner-authorized-assisted"]);

const usage = () => {
  console.error(
    "Usage:\n" +
    "  node scripts/record-macos-voiceover-evidence.mjs --status\n" +
    "  node scripts/record-macos-voiceover-evidence.mjs --write-blocked " +
    "[--manifest PATH]\n" +
    "  node scripts/record-macos-voiceover-evidence.mjs --begin-session " +
    "--session PATH --authorized-by NAME [--l2-manifest PATH] " +
    "[--session-mode manual|owner-authorized-assisted]\n" +
    "  node scripts/record-macos-voiceover-evidence.mjs --finalize " +
    "--session PATH\n" +
    "\nThe producer never launches, toggles, or sends shortcuts to VoiceOver.",
  );
};

const parseArgs = args => {
  const options = {
    mode: "",
    session: "",
    manifest: defaultBlockedManifest,
    l2Manifest: defaultL2Manifest,
    authorizedBy: "",
    force: false,
    sessionMode: "manual",
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if ([
      "--session",
      "--manifest",
      "--l2-manifest",
      "--authorized-by",
    ].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--session") options.session = value;
      if (arg === "--manifest") options.manifest = value;
      if (arg === "--l2-manifest") options.l2Manifest = value;
      if (arg === "--authorized-by") options.authorizedBy = value;
      index += 1;
    } else if (arg === "--status") {
      options.mode = "status";
    } else if (arg === "--write-blocked") {
      options.mode = "write-blocked";
    } else if (arg === "--begin-session") {
      options.mode = "begin-session";
    } else if (arg === "--finalize") {
      options.mode = "finalize";
    } else if (arg === "--force") {
      options.force = true;
    } else if (arg === "--session-mode") {
      const value = args[index + 1];
      if (!value) throw new Error("--session-mode requires a value");
      if (!sessionModes.has(value)) {
        throw new Error(`--session-mode must be one of ${[...sessionModes].join(", ")}`);
      }
      options.sessionMode = value;
      index += 1;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  if (!options.mode) throw new Error("choose --status, --write-blocked, --begin-session, or --finalize");
  if ((options.mode === "begin-session" || options.mode === "finalize") &&
      !options.session) {
    throw new Error(`--${options.mode} requires --session`);
  }
  if (options.mode === "begin-session" && !options.authorizedBy.trim()) {
    throw new Error("--begin-session requires --authorized-by NAME");
  }
  return options;
};

const invocationCommand = args =>
  ["node", "scripts/record-macos-voiceover-evidence.mjs", ...args]
    .map(value => /\s/.test(value) ? JSON.stringify(value) : value)
    .join(" ");

const ensureDir = path => mkdirSync(dirname(path), { recursive: true });
const readJson = path => JSON.parse(readFileSync(path, "utf8"));
const writeJson = (path, value) => {
  ensureDir(path);
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
};
const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const toAbsolute = path => resolve(repoRoot, path);
const toRepoPath = path => relative(repoRoot, path).split(sep).join("/");
const isArtifactPath = path =>
  typeof path === "string" &&
  !path.startsWith("/") &&
  !path.includes("..") &&
  path.startsWith("artifacts/");
const requireArtifactPath = path => {
  const repoPath = toRepoPath(toAbsolute(path));
  if (!isArtifactPath(repoPath)) {
    throw new Error(`artifact must stay under artifacts/: ${path}`);
  }
  return repoPath;
};
const artifactRecordFor = (base, kind, path) => {
  const absolute = resolve(base, path);
  const repoPath = relative(base, absolute).split(sep).join("/");
  if (!isArtifactPath(repoPath)) {
    throw new Error(`artifact must stay under artifacts/: ${path}`);
  }
  return {
    kind,
    path: repoPath,
    sha256: sha256(absolute),
  };
};

const shellText = (command, args) => {
  const result = spawnSync(command, args, {
    cwd: repoRoot,
    encoding: "utf8",
  });
  if (result.status !== 0) {
    throw new Error(`${command} ${args.join(" ")} failed: ${result.stderr || result.stdout}`);
  }
  return result.stdout.trim();
};

const hostFacts = () => {
  if (process.platform !== "darwin") {
    return {
      host: shellText("uname", ["-n"]),
      os: `${shellText("uname", ["-s"])}`,
      osBuild: "",
      architecture: shellText("uname", ["-m"]),
      platformSupported: false,
    };
  }
  const productVersion = shellText("sw_vers", ["-productVersion"]);
  const buildVersion = shellText("sw_vers", ["-buildVersion"]);
  return {
    host: shellText("uname", ["-n"]),
    os: `macOS ${productVersion}`,
    osBuild: buildVersion,
    architecture: shellText("uname", ["-m"]),
    platformSupported: true,
  };
};

const swiftStatus = () => {
  if (process.platform !== "darwin") return null;
  const result = spawnSync("xcrun", ["swift", probeSource, "--status"], {
    cwd: repoRoot,
    encoding: "utf8",
  });
  if (result.status !== 0) {
    return {
      probeError: (result.stderr || result.stdout || "swift status failed").trim(),
      accessibilityTrusted: null,
      voiceOver: {
        installed: existsSync("/System/Library/CoreServices/VoiceOver.app"),
        running: null,
        pid: null,
        launchDate: null,
        appPath: "/System/Library/CoreServices/VoiceOver.app",
        bundleIdentifier: "com.apple.VoiceOver",
        version: null,
        build: null,
      },
    };
  }
  try {
    return JSON.parse(result.stdout);
  } catch (error) {
    return {
      probeError: `invalid status JSON: ${error.message}`,
      accessibilityTrusted: null,
      voiceOver: {
        installed: existsSync("/System/Library/CoreServices/VoiceOver.app"),
        running: null,
        pid: null,
        launchDate: null,
        appPath: "/System/Library/CoreServices/VoiceOver.app",
        bundleIdentifier: "com.apple.VoiceOver",
        version: null,
        build: null,
      },
    };
  }
};

export const collectVoiceOverStatus = ({
  command = "node scripts/record-macos-voiceover-evidence.mjs --status",
  observedAt = new Date().toISOString(),
} = {}) => {
  const facts = hostFacts();
  const status = swiftStatus();
  const voiceOver = status?.voiceOver ?? {};
  return {
    schemaVersion: 1,
    observedAt,
    commit: shellText("git", ["rev-parse", "HEAD"]),
    host: facts.host,
    os: facts.os,
    osBuild: facts.osBuild,
    architecture: facts.architecture,
    platformSupported: facts.platformSupported,
    probe: {
      app: appIdentity,
      route: routeIdentity,
    },
    accessibilityTrusted: status?.accessibilityTrusted ?? null,
    accessibilityStatusSource: "AXIsProcessTrusted() via scripts/macos-accessibility-probe.swift --status",
    voiceOver: {
      installed: voiceOver.installed ?? false,
      running: voiceOver.running ?? null,
      pid: voiceOver.pid ?? null,
      launchDate: voiceOver.launchDate ?? null,
      appPath: voiceOver.appPath ?? "/System/Library/CoreServices/VoiceOver.app",
      bundleIdentifier: voiceOver.bundleIdentifier ?? "com.apple.VoiceOver",
      version: voiceOver.version ?? null,
      build: voiceOver.build ?? null,
    },
    automation: {
      globalKeyboardShortcutsSent: false,
      voiceOverToggled: false,
      appleScriptUiAutomationUsed: false,
    },
    probeError: status?.probeError ?? null,
    command,
  };
};

export const missingPrerequisites = (status, l2 = null, { includeTranscript = true } = {}) => {
  const missing = [];
  if (!status.platformSupported) missing.push("a matching macOS host");
  if (status.probeError) {
    missing.push(`a working VoiceOver status probe (${status.probeError})`);
  }
  if (status.accessibilityTrusted !== true) {
    missing.push("Accessibility permission for the shell or agent host that records evidence");
  }
  if (status.voiceOver.running !== true) {
    missing.push("a live VoiceOver process (launched explicitly by the owner; this producer never starts it)");
  }
  if (!(l2?.level === "L2" && l2?.result === "passed")) {
    missing.push("a passed matching-host macOS AX L2 manifest");
  }
  if (includeTranscript && missing.length === 0) {
    missing.push(
      "a real authorized VoiceOver transcript with navigation and spoken-output observations",
    );
  }
  return missing;
};

export const blockedReason = (status, l2, extra) => {
  if (extra) return extra;
  if (!status.platformSupported) {
    return `VoiceOver L3 evidence requires macOS, but the current host is ${status.os} (${status.architecture}). L2 AX evidence cannot satisfy the screen-reader boundary.`;
  }
  if (status.probeError) {
    return `VoiceOver status could not be determined on ${status.host} at ${status.observedAt}: ${status.probeError}. No screen-reader navigation or spoken output was observed, and the producer did not launch or toggle VoiceOver.`;
  }
  if (status.voiceOver.running !== true) {
    const runningState = status.voiceOver.running === false
      ? "was not running"
      : "running state could not be observed";
    return `VoiceOver ${runningState} on ${status.host} at ${status.observedAt} (${status.os}, ${status.architecture}). The producer did not launch or toggle VoiceOver, so no screen-reader navigation or spoken output was observed; the separate AX L2 record cannot be promoted to L3.`;
  }
  if (status.accessibilityTrusted !== true) {
    return `VoiceOver is running on ${status.host}, but Accessibility permission is not granted to the shell or agent host. No authorized L3 transcript was recorded.`;
  }
  if (l2 && !(l2.level === "L2" && l2.result === "passed")) {
    return `VoiceOver is running on ${status.host}, but the referenced macOS AX L2 manifest is not passed. L3 requires a matching passed L2 artifact plus a real VoiceOver transcript.`;
  }
  return `VoiceOver is running on ${status.host}, but no explicitly authorized manual VoiceOver transcript was supplied. The producer does not synthesize navigation, spoken output, or timestamps.`;
};

export const buildBlockedManifest = ({
  status,
  statusPath,
  reason,
  command,
  extraArtifacts = [],
  l2 = null,
  repoBase = repoRoot,
}) => {
  const statusArtifact = artifactRecordFor(repoBase, "voiceover-status", statusPath);
  const artifacts = [
    statusArtifact,
    ...extraArtifacts.map(item => artifactRecordFor(repoBase, item.kind, item.path)),
  ];
  const statusRelative = statusArtifact.path;
  return {
    level: "L3",
    commit: status.commit,
    host: status.host,
    os: status.os,
    architecture: status.architecture,
    window: routeIdentity,
    backend: "macos",
    generations: [],
    semanticsCommits: [],
    nativeTree: {
      source: "ax-api",
      requiredIdentifiers: [],
      missingIdentifiers: [],
      nodes: [],
      nodeCount: 0,
      note: "No L3 session was recorded; this is not AX-native-tree evidence.",
    },
    actions: [],
    keyboardFocus: [],
    accessibilityFocus: [],
    announcements: [],
    environment: {
      platform: status.platformSupported ? "macos" : "unsupported",
      osBuild: status.osBuild,
      voiceOverVersion: status.voiceOver.version,
      l2Promoted: false,
    },
    result: "blocked",
    failures: [reason],
    unverifiedCapabilities: ["voiceover"],
    screenReader: "VoiceOver",
    screenReaderActive: false,
    navigation: [],
    spokenOutput: [],
    spokenOutputObservations: [],
    structuralEvidence: [],
    permissions: {
      accessibilityTrusted: status.accessibilityTrusted,
      automationUsed: false,
      automationPermission: "not-required-for-manual-transcript",
      voiceOverRunningAtBegin: status.voiceOver.running,
      voiceOverRunningAtEnd: status.voiceOver.running,
    },
    screenReaderSession: {
      mode: "unavailable",
      app: appIdentity,
      route: routeIdentity,
      startedAt: null,
      endedAt: null,
      voiceOverPid: null,
      voiceOverVersion: status.voiceOver.version,
    },
    provenance: {
      recordedAt: status.observedAt,
      command,
      statusPath: statusRelative,
    },
    timestamp: status.observedAt,
    command,
    artifactPath: statusRelative,
    artifacts,
    blocked: {
      reason,
      observedAt: status.observedAt,
      host: status.host,
      os: status.os,
      architecture: status.architecture,
      voiceOverRunning: status.voiceOver.running,
      accessibilityTrusted: status.accessibilityTrusted,
      missingPrerequisites: missingPrerequisites(status, l2),
      runbook: runbookPath,
      command,
      l2Manifest: defaultL2Manifest,
      l3PromotedFromL2: false,
    },
  };
};

const validateL2Reference = (l2, status) => {
  const failures = [];
  if (l2.level !== "L2" || l2.result !== "passed") {
    failures.push("the referenced AX manifest is not a passed L2 record");
  }
  for (const field of ["commit", "host", "os", "architecture"]) {
    if (l2[field] !== status[field]) {
      failures.push(`L2 ${field} does not match the current ${field}`);
    }
  }
  if (l2.window !== routeIdentity || l2.backend !== "macos") {
    failures.push("the L2 manifest is not the macOS Showcase Accessibility Probe");
  }
  if (l2.nativeTree?.source !== "ax-api") {
    failures.push("the L2 manifest did not use the native macOS AX API");
  }
  if (!Array.isArray(l2.actions) || l2.actions.length === 0 ||
      l2.actions.some(action => action?.result !== "passed")) {
    failures.push("the L2 manifest does not contain only passed AX actions");
  }
  if (Array.isArray(l2.failures) && l2.failures.length > 0) {
    failures.push("the L2 manifest contains failures");
  }
  return failures;
};

export const validateSessionEnvelope = ({
  session,
  status,
  l2,
  statusStartPath,
  probe,
  repoBase = repoRoot,
}) => {
  const failures = [];
  if (session.schemaVersion !== 1 || session.kind !== "manual-voiceover-session") {
    failures.push("session is not a schemaVersion 1 manual-voiceover-session transcript");
  }
  for (const field of ["commit", "host", "os", "architecture"]) {
    if (session[field] !== status[field]) {
      failures.push(`session ${field} does not match the current matching host`);
    }
  }
  if (session.app !== appIdentity || session.route !== routeIdentity) {
    failures.push("session does not identify the MoUI Showcase Accessibility Probe");
  }
  if (session.consent?.explicit !== true ||
      !session.consent.authorizedBy?.trim() ||
      !session.consent.grantedAt ||
      Number.isNaN(Date.parse(session.consent.grantedAt)) ||
      !session.consent.scope?.trim()) {
    failures.push("explicit owner authorization and consent scope are missing");
  }
  if (status.voiceOver.running !== true ||
      status.voiceOver.pid !== session.voiceOver?.pid ||
      session.voiceOver?.runningAtBegin !== true) {
    failures.push("the same VoiceOver process observed at session start is not running at finalize");
  }
  if (status.accessibilityTrusted !== true ||
      session.permissions?.accessibilityTrusted !== true) {
    failures.push("Accessibility permission was not trusted at session start and finalize");
  }
  const sessionMode = session.mode ?? "manual";
  if (!sessionModes.has(sessionMode)) {
    failures.push(`session mode must be one of ${[...sessionModes].join(", ")}`);
  }
  if (sessionMode === "manual" && session.permissions?.automationUsed !== false) {
    failures.push("manual transcript path requires automationUsed=false");
  }
  if (sessionMode === "owner-authorized-assisted") {
    if (session.permissions?.automationUsed !== true) {
      failures.push("assisted transcript path requires automationUsed=true");
    }
    if (session.permissions?.keyboardShortcutsSent !== true) {
      failures.push("assisted transcript path requires keyboardShortcutsSent=true");
    }
    if (session.permissions?.voiceOverControlAutomationUsed !== false) {
      failures.push("assisted transcript path must not use VoiceOver control automation");
    }
    if (session.permissions?.captionCaptureAutomationUsed !== true) {
      failures.push("assisted transcript path requires captionCaptureAutomationUsed=true");
    }
  }
  if (!isArtifactPath(session.statusStartPath) ||
      !existsSync(resolve(repoBase, session.statusStartPath)) ||
      sha256(resolve(repoBase, session.statusStartPath)) !== session.statusStartSha256) {
    failures.push("session-start VoiceOver status artifact is missing or modified");
  } else {
    let statusStart;
    try {
      statusStart = readJson(resolve(repoBase, session.statusStartPath));
    } catch {
      statusStart = null;
    }
    if (!statusStart ||
        statusStart.host !== session.host ||
        statusStart.os !== session.os ||
        statusStart.architecture !== session.architecture ||
        statusStart.commit !== session.commit ||
        statusStart.voiceOver?.running !== true ||
        statusStart.voiceOver?.pid !== session.voiceOver?.pid ||
        statusStart.accessibilityTrusted !== true) {
      failures.push("session-start VoiceOver status does not match the recorded session provenance");
    }
  }
  if (!isArtifactPath(session.statusEndPath)) {
    failures.push("session-end VoiceOver status artifact path is invalid");
  }
  if (!isArtifactPath(session.l2Evidence?.path) ||
      !existsSync(resolve(repoBase, session.l2Evidence.path)) ||
      sha256(resolve(repoBase, session.l2Evidence.path)) !== session.l2Evidence.sha256) {
    failures.push("matching AX L2 manifest artifact is missing or modified");
  }
  failures.push(...validateL2Reference(l2, status));
  if (session.l2Evidence?.commit !== l2.commit ||
      session.l2Evidence?.result !== l2.result) {
    failures.push("session L2 provenance does not match the referenced AX manifest");
  }
  if (!session.observations?.startedAt || !session.observations?.endedAt ||
      Number.isNaN(Date.parse(session.observations.startedAt)) ||
      Number.isNaN(Date.parse(session.observations.endedAt)) ||
      Date.parse(session.observations.endedAt) <= Date.parse(session.observations.startedAt)) {
    failures.push("observations require ordered startedAt/endedAt timestamps");
  }
  if (!session.observations?.recordedBy?.trim()) {
    failures.push("observations.recordedBy must identify the operator");
  }
  if (!transcriptionMethods.has(session.observations?.transcriptionMethod)) {
    failures.push(
      `observations.transcriptionMethod must be one of ${[...transcriptionMethods].join(", ")}`,
    );
  }
  if (!Array.isArray(session.observations?.navigation) ||
      !Array.isArray(session.observations?.spokenOutput)) {
    failures.push("observations.navigation and observations.spokenOutput must be arrays");
  }
  if (session.observations?.captionEvidence !== undefined) {
    if (!Array.isArray(session.observations.captionEvidence)) {
      failures.push("observations.captionEvidence must be an array when present");
    } else {
      for (const [index, item] of session.observations.captionEvidence.entries()) {
        if (!isArtifactPath(item?.path) ||
            !existsSync(resolve(repoBase, item.path))) {
          failures.push(
            `observations.captionEvidence[${index}].path is missing or outside artifacts/`,
          );
        }
      }
    }
  }
  const knownIdentifiers = new Set(probe.controls.map(control => control.id));
  for (const [index, event] of (session.observations?.navigation ?? []).entries()) {
    if (!knownIdentifiers.has(event?.identifier)) {
      failures.push(`observations.navigation[${index}] is not a canonical probe identifier`);
    }
  }
  if (statusStartPath &&
      relative(repoBase, resolve(repoBase, statusStartPath))
        .split(sep).join("/") !== session.statusStartPath) {
    failures.push("session-start status path does not match the expected session path");
  }
  return failures;
};

export const buildScreenReaderManifest = ({
  session,
  l2,
  statusEnd,
  artifactPaths,
  command,
  probe,
  recordedAt = new Date().toISOString(),
  repoBase = repoRoot,
}) => {
  const artifacts = [
    artifactRecordFor(repoBase, "voiceover-transcript", artifactPaths.transcript),
    artifactRecordFor(repoBase, "voiceover-status-start", artifactPaths.statusStart),
    artifactRecordFor(repoBase, "voiceover-status-end", artifactPaths.statusEnd),
    artifactRecordFor(repoBase, "ax-l2-manifest", artifactPaths.l2Manifest),
  ];
  if (artifactPaths.audioRecording) {
    artifacts.push(
      artifactRecordFor(repoBase, "audio-recording", artifactPaths.audioRecording),
    );
  }
  for (const item of session.observations.captionEvidence ?? []) {
    artifacts.push(
      artifactRecordFor(repoBase, "voiceover-caption-screenshot", item.path),
    );
  }
  const navigation = session.observations.navigation;
  const spokenOutputObservations = session.observations.spokenOutput;
  const nativeNodes = new Map();
  for (const node of Array.isArray(l2.nativeTree?.nodes) ? l2.nativeTree.nodes : []) {
    if (node?.identifier) nativeNodes.set(node.identifier, node);
  }
  if (l2.nativeTree?.dialog?.identifier) {
    nativeNodes.set(l2.nativeTree.dialog.identifier, l2.nativeTree.dialog);
  }
  const structuralEvidence = (probe?.screenReaderCoverage?.structural ?? []).map(identifier => {
    const node = nativeNodes.get(identifier);
    return {
      identifier,
      nativeRole: node?.role ?? "",
      label: node?.description || node?.value || "",
      navigable: false,
      reason: probe?.screenReaderCoverage?.structuralPolicy?.[identifier] ?? "",
      result: "observed",
    };
  });
  return {
    level: "L3",
    commit: l2.commit,
    host: l2.host,
    os: l2.os,
    architecture: l2.architecture,
    window: l2.window,
    backend: "macos",
    generations: l2.generations ?? [],
    semanticsCommits: l2.semanticsCommits ?? [],
    nativeTree: l2.nativeTree,
    actions: l2.actions,
    keyboardFocus: l2.keyboardFocus ?? [],
    accessibilityFocus: l2.accessibilityFocus ?? [],
    announcements: l2.announcements ?? [],
    environment: {
      ...(l2.environment ?? {}),
      sessionMode: session.mode ?? "manual",
      voiceOverVersion: session.voiceOver.version,
      l2Manifest: artifactPaths.l2Manifest,
    },
    result: "passed",
    failures: [],
    unverifiedCapabilities: (l2.unverifiedCapabilities ?? [])
      .filter(capability => capability !== "voiceover"),
    screenReader: "VoiceOver",
    screenReaderActive: true,
    navigation,
    spokenOutput: spokenOutputObservations.map(observation => observation.text),
    spokenOutputObservations,
    structuralEvidence,
    permissions: {
      accessibilityTrusted: session.permissions.accessibilityTrusted,
      automationUsed: session.permissions.automationUsed,
      automationPermission: session.permissions.automationPermission,
      voiceOverRunningAtBegin: session.voiceOver.runningAtBegin,
      voiceOverRunningAtEnd: statusEnd.voiceOver.running,
      keyboardShortcutsSent: session.permissions.keyboardShortcutsSent ?? false,
      voiceOverControlAutomationUsed:
        session.permissions.voiceOverControlAutomationUsed ?? false,
      captionCaptureAutomationUsed:
        session.permissions.captionCaptureAutomationUsed ?? false,
    },
    screenReaderSession: {
      mode: session.mode ?? "manual",
      app: appIdentity,
      route: routeIdentity,
      startedAt: session.observations.startedAt,
      endedAt: session.observations.endedAt,
      voiceOverPid: session.voiceOver.pid,
      voiceOverVersion: session.voiceOver.version,
    },
    provenance: {
      recordedAt,
      command,
      recordedBy: session.observations.recordedBy,
      transcriptionMethod: session.observations.transcriptionMethod,
      transcriptPath: artifactPaths.transcript,
      l2ManifestPath: artifactPaths.l2Manifest,
      sessionCommand: session.command,
      captionScreenshotCount: session.observations.captionEvidence?.length ?? 0,
    },
    timestamp: recordedAt,
    command,
    artifactPath: artifactPaths.transcript,
    artifacts,
  };
};

const writeStatusArtifact = (path, status) => {
  const absolute = toAbsolute(path);
  writeJson(absolute, status);
  return absolute;
};

const finishBlocked = ({
  status,
  manifestPath,
  command,
  reason,
  extraArtifacts = [],
  l2 = null,
  exitCode = 1,
}) => {
  const statusPath = requireArtifactPath(
    manifestPath === defaultBlockedManifest
      ? defaultBlockedStatus
      : resolve(dirname(toAbsolute(manifestPath)), "status.json"),
  );
  writeStatusArtifact(statusPath, status);
  const manifest = buildBlockedManifest({
    status,
    statusPath,
    reason,
    command,
    extraArtifacts,
    l2,
  });
  const probe = readJson(probeCatalog);
  const validation = validateEvidenceManifest(
    manifest,
    probe,
    false,
    false,
    { repoRoot },
  );
  if (validation.length > 0) {
    manifest.failures.push(...validation);
  }
  writeJson(toAbsolute(manifestPath), manifest);
  console.log(`wrote blocked L3 manifest ${requireArtifactPath(manifestPath)}`);
  console.log(`reason: ${reason}`);
  for (const prerequisite of manifest.blocked.missingPrerequisites) {
    console.log(`missing: ${prerequisite}`);
  }
  if (validation.length > 0) {
    for (const failure of validation) console.error(`- ${failure}`);
  }
  return validation.length > 0 ? 2 : exitCode;
};

const main = () => {
  const args = process.argv.slice(2);
  const options = parseArgs(args);
  const command = invocationCommand(args);
  if (options.mode === "status") {
    console.log(JSON.stringify(collectVoiceOverStatus({ command }), null, 2));
    return 0;
  }

  const status = collectVoiceOverStatus({ command });
  const probe = readJson(probeCatalog);

  if (options.mode === "write-blocked") {
    const l2Path = toAbsolute(options.l2Manifest);
    let l2 = null;
    if (existsSync(l2Path)) {
      try {
        l2 = readJson(l2Path);
      } catch {
        l2 = null;
      }
    }
    return finishBlocked({
      status,
      manifestPath: options.manifest,
      command,
      reason: blockedReason(status, l2),
      l2,
      exitCode: 0,
    });
  }

  const sessionPath = requireArtifactPath(options.session);
  const sessionAbsolute = toAbsolute(sessionPath);
  const sessionDir = dirname(sessionAbsolute);

  if (options.mode === "begin-session") {
    if (existsSync(sessionAbsolute) && !options.force) {
      throw new Error(`session already exists; pass --force to replace ${sessionPath}`);
    }
    const l2Path = requireArtifactPath(options.l2Manifest);
    if (!existsSync(toAbsolute(l2Path))) {
      return finishBlocked({
        status,
        manifestPath: options.manifest,
        command,
        reason: blockedReason(status, null, "No matching-host AX L2 manifest exists. Record and pass the L2 probe before starting a VoiceOver L3 session."),
      });
    }
    const l2 = readJson(toAbsolute(l2Path));
    const l2Failures = validateL2Reference(l2, status);
    if (l2Failures.length > 0) {
      return finishBlocked({
        status,
        manifestPath: options.manifest,
        command,
        reason: blockedReason(status, l2, l2Failures.join("; ")),
        l2,
      });
    }
    if (missingPrerequisites(status, l2, { includeTranscript: false }).length > 0) {
      return finishBlocked({
        status,
        manifestPath: options.manifest,
        command,
        reason: blockedReason(status, l2),
        l2,
      });
    }
    const statusStartPath = requireArtifactPath(resolve(sessionDir, "status-start.json"));
    const statusEndPath = requireArtifactPath(resolve(sessionDir, "status-end.json"));
    writeStatusArtifact(statusStartPath, status);
    const session = {
      schemaVersion: 1,
      kind: "manual-voiceover-session",
      sessionId: randomUUID(),
      createdAt: status.observedAt,
      commit: status.commit,
      host: status.host,
      os: status.os,
      osBuild: status.osBuild,
      architecture: status.architecture,
      app: appIdentity,
      route: routeIdentity,
      mode: options.sessionMode,
      command,
      statusStartPath,
      statusStartSha256: sha256(toAbsolute(statusStartPath)),
      statusEndPath,
      l2Evidence: {
        path: l2Path,
        sha256: sha256(toAbsolute(l2Path)),
        commit: l2.commit,
        host: l2.host,
        result: l2.result,
      },
      consent: {
        explicit: true,
        grantedAt: status.observedAt,
        authorizedBy: options.authorizedBy,
        scope: "VoiceOver navigation and spoken-output evidence for the MoUI Showcase Accessibility Probe",
      },
      voiceOver: {
        pid: status.voiceOver.pid,
        version: status.voiceOver.version,
        build: status.voiceOver.build,
        appPath: status.voiceOver.appPath,
        launchDate: status.voiceOver.launchDate,
        runningAtBegin: true,
      },
      permissions: {
        accessibilityTrusted: status.accessibilityTrusted,
        automationUsed: options.sessionMode === "owner-authorized-assisted",
        automationPermission: options.sessionMode === "manual"
          ? "not-required-for-manual-transcript"
          : "owner-authorized-keyboard-navigation-and-caption-capture",
        keyboardShortcutsSent: options.sessionMode === "owner-authorized-assisted",
        voiceOverControlAutomationUsed: false,
        captionCaptureAutomationUsed: options.sessionMode === "owner-authorized-assisted",
        voiceOverRunningAtBegin: true,
      },
      observations: {
        startedAt: "",
        endedAt: "",
        recordedBy: "",
        transcriptionMethod: "listened-and-transcribed",
        navigation: [],
        spokenOutput: [],
        captionEvidence: [],
      },
      notes: "",
    };
    writeJson(sessionAbsolute, session);
    console.log(`wrote VoiceOver session transcript ${sessionPath}`);
    console.log("Fill observations.navigation and observations.spokenOutput while VoiceOver is running.");
    console.log(`Then run: node scripts/record-macos-voiceover-evidence.mjs --finalize --session ${sessionPath}`);
    return 0;
  }

  if (!existsSync(sessionAbsolute)) {
    throw new Error(`session transcript does not exist: ${sessionPath}`);
  }
  const session = readJson(sessionAbsolute);
  const statusEnd = collectVoiceOverStatus({
    command,
    observedAt: new Date().toISOString(),
  });
  const statusEndPath = requireArtifactPath(
    session.statusEndPath || resolve(sessionDir, "status-end.json"),
  );
  writeStatusArtifact(statusEndPath, statusEnd);
  const l2Path = requireArtifactPath(session.l2Evidence?.path ?? options.l2Manifest);
  const l2 = existsSync(toAbsolute(l2Path)) ? readJson(toAbsolute(l2Path)) : {};
  const envelopeFailures = validateSessionEnvelope({
    session,
    status: statusEnd,
    l2,
    statusStartPath: session.statusStartPath,
    probe,
  });
  const manifestPath = requireArtifactPath(
    options.manifest === defaultBlockedManifest
      ? resolve(sessionDir, "manifest.json")
      : options.manifest,
  );
  if (envelopeFailures.length > 0) {
    return finishBlocked({
      status: statusEnd,
      manifestPath,
      command,
      reason: `The VoiceOver transcript did not pass L3 provenance checks: ${envelopeFailures.join("; ")}`,
      extraArtifacts: [{ kind: "voiceover-session-transcript", path: sessionPath }],
      l2,
    });
  }
  const manifest = buildScreenReaderManifest({
    session,
    l2,
    statusEnd,
    probe,
    artifactPaths: {
      transcript: sessionPath,
      statusStart: session.statusStartPath,
      statusEnd: statusEndPath,
      l2Manifest: l2Path,
    },
    command,
  });
  const validation = validateEvidenceManifest(manifest, probe, true, false, {
    repoRoot,
  });
  if (validation.length > 0) {
    return finishBlocked({
      status: statusEnd,
      manifestPath,
      command,
      reason: `The VoiceOver transcript did not pass L3 validation: ${validation.join("; ")}`,
      extraArtifacts: [{ kind: "voiceover-session-transcript", path: sessionPath }],
      l2,
    });
  }
  writeJson(toAbsolute(manifestPath), manifest);
  console.log(`wrote passed L3 VoiceOver manifest ${manifestPath}`);
  console.log(`screen reader: ${manifest.screenReader}`);
  console.log(`navigation events: ${manifest.navigation.length}`);
  console.log(`spoken-output observations: ${manifest.spokenOutput.length}`);
  return 0;
};

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  try {
    process.exit(main());
  } catch (error) {
    console.error(error.message);
    usage();
    process.exit(2);
  }
}
