#!/usr/bin/env node

import { createHash, randomUUID } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import {
  LINUX_ORCA_APP,
  LINUX_ORCA_L2_ROOT,
  LINUX_ORCA_L3_ROOT,
  LINUX_ORCA_READER,
  LINUX_ORCA_ROUTE,
  LINUX_ORCA_RUNBOOK,
  TRANSCRIPTION_METHODS,
  validateLinuxOrcaEvidence,
} from "./validate-linux-orca-evidence.mjs";
import {
  LINUX_CANONICAL_IDS,
  LINUX_EVIDENCE_ACTIONS,
  LINUX_UNVERIFIED_BOUNDARIES,
} from "./validate-linux-accessibility-evidence.mjs";
import { collectLinuxOrcaStatus } from "./linux-orca-host-facts.mjs";

export { collectLinuxOrcaStatus };

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const probeCatalogPath = "checks/accessibility-probe.json";
const defaultManifest = `${LINUX_ORCA_L3_ROOT}/manifest.json`;
const defaultStatus = `${LINUX_ORCA_L3_ROOT}/status.json`;
const defaultSession = `${LINUX_ORCA_L3_ROOT}/session.json`;
const defaultL2Manifest = `${LINUX_ORCA_L2_ROOT}/manifest.json`;
const defaultL2Probe = `${LINUX_ORCA_L2_ROOT}/probe.json`;
const sessionModes = new Set(["manual", "owner-authorized-assisted"]);

const usage = () => {
  console.error(
    "Usage:\n" +
    "  node scripts/record-linux-orca-evidence.mjs --status\n" +
    "  node scripts/record-linux-orca-evidence.mjs --write-blocked " +
    "[--manifest PATH] [--l2-manifest PATH] [--l2-probe PATH]\n" +
    "  node scripts/record-linux-orca-evidence.mjs --begin-session " +
    "--session PATH --authorized-by NAME [--l2-manifest PATH] [--l2-probe PATH] " +
    "[--session-mode manual|owner-authorized-assisted]\n" +
    "  node scripts/record-linux-orca-evidence.mjs --finalize --session PATH\n" +
    "\nThe producer never launches, toggles, or controls Orca or speech-dispatcher.",
  );
};

const parseArgs = args => {
  const options = {
    mode: "",
    session: "",
    manifest: defaultManifest,
    l2Manifest: defaultL2Manifest,
    l2Probe: defaultL2Probe,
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
      "--l2-probe",
      "--authorized-by",
      "--session-mode",
    ].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--session") options.session = value;
      if (arg === "--manifest") options.manifest = value;
      if (arg === "--l2-manifest") options.l2Manifest = value;
      if (arg === "--l2-probe") options.l2Probe = value;
      if (arg === "--authorized-by") options.authorizedBy = value;
      if (arg === "--session-mode") {
        if (!sessionModes.has(value)) {
          throw new Error(`--session-mode must be one of ${[...sessionModes].join(", ")}`);
        }
        options.sessionMode = value;
      }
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
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  if (!options.mode) {
    throw new Error("choose --status, --write-blocked, --begin-session, or --finalize");
  }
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
  ["node", "scripts/record-linux-orca-evidence.mjs", ...args]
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
    bytes: statSync(absolute).size,
  };
};

const l2IdentityFailures = (l2, status) => {
  const failures = [];
  if (!l2 || l2.level !== "L2" || l2.result !== "passed") {
    failures.push("the referenced Linux AT-SPI manifest is not a passed L2 record");
  } else {
    for (const field of ["commit", "host", "os", "architecture"]) {
      if (l2[field] !== status[field]) {
        failures.push(`L2 ${field} does not match the current ${field}`);
      }
    }
    if (l2.window !== LINUX_ORCA_ROUTE || l2.backend !== "linux") {
      failures.push("the L2 manifest is not the Linux Showcase Accessibility Probe");
    }
    if (l2.nativeTree?.source !== "at-spi-client") {
      failures.push("the L2 manifest did not use the AT-SPI client");
    }
    if (JSON.stringify(l2.nativeTree?.requiredIdentifiers) !==
        JSON.stringify(LINUX_CANONICAL_IDS)) {
      failures.push("the L2 manifest does not require every canonical Probe ID");
    }
    if (JSON.stringify(l2.nativeTree?.observedIdentifiers) !==
        JSON.stringify(LINUX_CANONICAL_IDS)) {
      failures.push("the L2 manifest does not observe every canonical Probe ID");
    }
    if (!Array.isArray(l2.nativeTree?.missingIdentifiers) ||
        l2.nativeTree.missingIdentifiers.length > 0) {
      failures.push("the L2 manifest is missing canonical Probe IDs");
    }
    if (!Array.isArray(l2.actions) || l2.actions.length === 0 ||
        l2.actions.some(action => action?.result !== "passed" ||
          action?.source !== "at-spi-client")) {
      failures.push("the L2 manifest does not contain only passed AT-SPI actions");
    } else {
      const observed = new Set(l2.actions.map(action => `${action.id}/${action.kind}`));
      for (const [id, kind] of LINUX_EVIDENCE_ACTIONS) {
        if (!observed.has(`${id}/${kind}`)) {
          failures.push(`the L2 manifest is missing ${id} ${kind}`);
        }
      }
    }
    if (Array.isArray(l2.failures) && l2.failures.length > 0) {
      failures.push("the L2 manifest contains failures");
    }
    for (const boundary of ["screen-reader-navigation", "spoken-output"]) {
      if (!Array.isArray(l2.unverifiedCapabilities) ||
          !l2.unverifiedCapabilities.includes(boundary)) {
        failures.push(`the L2 manifest does not keep ${boundary} unverified`);
      }
    }
  }
  return failures;
};

const l2Record = (l2, status, l2Path, l2ProbePath) => {
  const l2Abs = toAbsolute(l2Path);
  const probeAbs = toAbsolute(l2ProbePath);
  const failures = l2IdentityFailures(l2, status);
  return {
    level: l2?.level ?? null,
    result: l2?.result ?? null,
    commit: l2?.commit ?? null,
    host: l2?.host ?? null,
    os: l2?.os ?? null,
    architecture: l2?.architecture ?? null,
    path: l2Path,
    sha256: existsSync(l2Abs) ? sha256(l2Abs) : null,
    probePath: l2ProbePath,
    probeSha256: existsSync(probeAbs) ? sha256(probeAbs) : null,
    present: existsSync(l2Abs),
    matchesCurrent: failures.length === 0,
    promoted: false,
    failures,
  };
};

export const missingPrerequisites = (
  status,
  l2Reference = null,
  { includeTranscript = true } = {},
) => {
  const missing = [];
  if (!status.platformSupported) {
    missing.push("a Linux host");
  }
  if (!status.session?.interactive) {
    missing.push(
      "an interactive GNOME desktop session (Wayland or X11) with GNOME Shell, not an SSH tty, Xvfb, or Weston headless",
    );
  }
  if (status.session?.ssh) {
    missing.push("a local desktop terminal rather than the current SSH connection");
  }
  if (!status.reader?.installed) {
    missing.push(
      "GNOME Orca installed system-wide at /usr/bin/orca (the Orca coding CLI is not the GNOME screen reader)",
    );
  }
  if (status.reader?.launcherPath &&
      !status.reader.launcherPath.includes("/usr/bin/orca")) {
    missing.push(
      `a system GNOME Orca launcher distinct from the Orca coding CLI at ${status.reader.launcherPath}`,
    );
  }
  if (!status.reader?.running) {
    missing.push("a running GNOME Orca process in the same graphical session");
  }
  if (!status.reader?.atspiBusAddress) {
    missing.push("the AT-SPI org.a11y.Bus address for the running reader");
  }
  if (!status.speech?.installed) {
    missing.push("speech-dispatcher and spd-say installed system-wide");
  }
  if (!status.speech?.running) {
    missing.push("a running speech-dispatcher service");
  }
  if (!status.speech?.audioOutputAvailable) {
    missing.push(
      "a real audio output device or reachable PulseAudio/PipeWire server for speech-dispatcher",
    );
  }
  if (!l2Reference?.present) {
    missing.push("a passed matching-host Linux AT-SPI L2 manifest");
  } else if (!l2Reference.matchesCurrent) {
    missing.push(
      `a Linux AT-SPI L2 record re-recorded at commit ${status.commit} with matching host, OS, and architecture`,
    );
  }
  if (includeTranscript && missing.length === 0) {
    missing.push(
      "an owner-authorized real Orca navigation and spoken-output session with hash-checked audio or speech-log evidence",
    );
  }
  return missing;
};

export const blockedReason = (status, l2Reference, extra = "") => {
  if (extra) return extra;
  if (!status.platformSupported) {
    return `Linux Orca L3 evidence requires Linux, but the current host is ${status.os} (${status.architecture}). AT-SPI L2 evidence cannot satisfy the screen-reader boundary.`;
  }
  if (!status.session?.interactive) {
    return `No interactive GNOME desktop session was observed on ${status.host} at ${status.observedAt} (XDG_SESSION_TYPE=${status.session?.type || "<empty>"}, DISPLAY=${status.session?.x11Display || "<empty>"}, WAYLAND_DISPLAY=${status.session?.waylandDisplay || "<empty>"}, SSH=${status.session?.ssh}, gnome-shell=${status.session?.gnomeShellRunning}). The producer did not launch Orca or speech-dispatcher, so no real screen-reader navigation or spoken output was observed; headless Weston/Xvfb is not L3.`;
  }
  if (!status.reader?.installed) {
    return `An interactive graphical session exists on ${status.host}, but GNOME Orca is not installed system-wide at /usr/bin/orca. The Orca coding CLI launcher does not satisfy the screen-reader prerequisite, and no Orca navigation or spoken output was observed.`;
  }
  if (!status.reader?.running) {
    return `GNOME Orca is installed on ${status.host}, but it was not running in the observed session. The producer did not launch or toggle Orca, so no screen-reader navigation or spoken output was observed.`;
  }
  if (!status.speech?.running || !status.speech?.audioOutputAvailable) {
    return `Orca is running on ${status.host}, but speech-dispatcher or a real audio output device is unavailable. No audible spoken output was observed, and the producer did not substitute a log-only or inferred transcript.`;
  }
  if (l2Reference && !l2Reference.matchesCurrent) {
    return `The interactive session and speech stack are available on ${status.host}, but the referenced Linux AT-SPI L2 record does not match the current commit/host/OS/architecture. L3 requires a separately recorded matching L2 manifest plus a real Orca transcript; the L2 record is not promoted.`;
  }
  return `GNOME Orca and speech-dispatcher are available on ${status.host}, but no explicitly authorized Orca navigation and spoken-output transcript was supplied. The producer does not synthesize navigation, speech, commands, or timestamps.`;
};

export const buildBlockedManifest = ({
  status,
  statusPath,
  reason,
  command,
  l2 = null,
  l2Reference = null,
  extraArtifacts = [],
  repoBase = repoRoot,
}) => {
  const statusArtifact = artifactRecordFor(repoBase, "orca-status", statusPath);
  const artifacts = [
    statusArtifact,
    ...extraArtifacts.map(item => artifactRecordFor(repoBase, item.kind, item.path)),
  ];
  const reference = l2Reference ?? l2Record(
    l2,
    status,
    defaultL2Manifest,
    defaultL2Probe,
  );
  if (reference.present && reference.sha256 && !artifacts.some(
    artifact => artifact.kind === "linux-l2-manifest",
  )) {
    artifacts.push({
      kind: "linux-l2-manifest",
      path: reference.path,
      sha256: reference.sha256,
      bytes: statSync(resolve(repoBase, reference.path)).size,
    });
  }
  if (reference.present && reference.probeSha256 && !artifacts.some(
    artifact => artifact.kind === "linux-l2-probe",
  )) {
    artifacts.push({
      kind: "linux-l2-probe",
      path: reference.probePath,
      sha256: reference.probeSha256,
      bytes: statSync(resolve(repoBase, reference.probePath)).size,
    });
  }
  const missing = missingPrerequisites(status, reference);
  return {
    schemaVersion: 1,
    level: "L3",
    commit: status.commit,
    host: status.host,
    os: status.os,
    osBuild: status.osBuild,
    architecture: status.architecture,
    window: LINUX_ORCA_ROUTE,
    backend: "linux",
    screenReader: LINUX_ORCA_READER,
    screenReaderActive: false,
    session: status.session,
    reader: status.reader,
    speech: status.speech,
    nativeTree: null,
    navigation: [],
    spokenOutput: [],
    spokenOutputObservations: [],
    structuralEvidence: [],
    permissions: {
      automationUsed: false,
      keyboardNavigationUsed: false,
      readerSpeechCaptured: false,
      audioRecordingUsed: false,
      screenReaderControlAutomationUsed: false,
    },
    l2: reference,
    environment: {
      platform: status.platformSupported ? "linux" : "unsupported",
      sessionType: status.session?.type ?? "",
      desktop: status.session?.desktop ?? "",
      display: status.session?.display ?? "",
      physicalDisplay: status.session?.physicalDisplay ?? false,
      l2Promoted: false,
    },
    result: "blocked",
    failures: [reason],
    blocked: {
      reason,
      observedAt: status.observedAt,
      host: status.host,
      os: status.os,
      architecture: status.architecture,
      missingPrerequisites: missing,
      runbook: LINUX_ORCA_RUNBOOK,
      command,
      l2Manifest: reference.path,
      l2MatchesCurrent: reference.matchesCurrent,
      l3PromotedFromL2: false,
    },
    provenance: {
      recordedAt: status.observedAt,
      command,
      statusPath: statusArtifact.path,
      l2ManifestPath: reference.path,
      l2ManifestSha256: reference.sha256,
    },
    timestamp: status.observedAt,
    command,
    artifactPath: statusArtifact.path,
    artifacts,
  };
};

const validateL2Envelope = (l2, l2Probe, status) => {
  const failures = l2IdentityFailures(l2, status);
  if (!l2Probe || !l2Probe.controls) {
    failures.push("the L2 probe controls artifact could not be loaded");
  }
  return failures;
};

export const validateSessionEnvelope = ({
  session,
  status,
  l2,
  l2Probe,
  statusStartPath,
  probe = null,
  repoBase = repoRoot,
}) => {
  const failures = [];
  if (session.schemaVersion !== 1 || session.kind !== "manual-orca-session") {
    failures.push("session is not a schemaVersion 1 manual-orca-session transcript");
  }
  for (const field of ["commit", "host", "os", "architecture"]) {
    if (session[field] !== status[field]) {
      failures.push(`session ${field} does not match the current matching host`);
    }
  }
  if (session.app !== LINUX_ORCA_APP || session.route !== LINUX_ORCA_ROUTE) {
    failures.push("session does not identify the MoUI Showcase Accessibility Probe");
  }
  if (session.consent?.explicit !== true ||
      !session.consent.authorizedBy?.trim() ||
      !session.consent.grantedAt ||
      Number.isNaN(Date.parse(session.consent.grantedAt)) ||
      !session.consent.scope?.trim()) {
    failures.push("explicit owner authorization and consent scope are missing");
  }
  if (status.reader?.running !== true ||
      status.reader?.pid !== session.reader?.pid ||
      session.reader?.runningAtBegin !== true) {
    failures.push("the same Orca process observed at session start is not running at finalize");
  }
  if (status.speech?.running !== true ||
      status.speech?.pid !== session.speech?.pid ||
      session.speech?.runningAtBegin !== true ||
      status.speech?.audioOutputAvailable !== true) {
    failures.push("the same speech-dispatcher process and audio output are not available at finalize");
  }
  if (status.reader?.atspiBusAddress !== session.reader?.atspiBusAddress) {
    failures.push("the Orca AT-SPI bus address changed during the session");
  }
  if (!isArtifactPath(session.statusStartPath) ||
      !existsSync(resolve(repoBase, session.statusStartPath)) ||
      sha256(resolve(repoBase, session.statusStartPath)) !== session.statusStartSha256) {
    failures.push("session-start status artifact is missing or modified");
  } else if (statusStartPath &&
      relative(repoBase, resolve(repoBase, session.statusStartPath))
        .split(sep).join("/") !== statusStartPath) {
    failures.push("session-start status path does not match the expected session path");
  }
  if (!isArtifactPath(session.l2Evidence?.path) ||
      !existsSync(resolve(repoBase, session.l2Evidence.path)) ||
      sha256(resolve(repoBase, session.l2Evidence.path)) !== session.l2Evidence.sha256) {
    failures.push("matching Linux AT-SPI L2 manifest artifact is missing or modified");
  }
  if (!isArtifactPath(session.l2Evidence?.probePath) ||
      !existsSync(resolve(repoBase, session.l2Evidence.probePath)) ||
      sha256(resolve(repoBase, session.l2Evidence.probePath)) !==
        session.l2Evidence.probeSha256) {
    failures.push("matching Linux AT-SPI L2 probe artifact is missing or modified");
  }
  failures.push(...validateL2Envelope(l2, l2Probe, status));
  if (!session.observations?.startedAt || !session.observations?.endedAt ||
      Number.isNaN(Date.parse(session.observations.startedAt)) ||
      Number.isNaN(Date.parse(session.observations.endedAt)) ||
      Date.parse(session.observations.endedAt) <= Date.parse(session.observations.startedAt)) {
    failures.push("observations require ordered startedAt/endedAt timestamps");
  }
  if (!session.observations?.recordedBy?.trim()) {
    failures.push("observations.recordedBy must identify the operator");
  }
  if (!TRANSCRIPTION_METHODS.has(session.observations?.transcriptionMethod)) {
    failures.push(
      `observations.transcriptionMethod must be one of ${[...TRANSCRIPTION_METHODS].join(", ")}`,
    );
  }
  if (!session.observations?.operatorAttestation?.trim()) {
    failures.push("observations.operatorAttestation must describe the observed session");
  }
  if (!Array.isArray(session.observations?.navigation) ||
      !Array.isArray(session.observations?.spokenOutput)) {
    failures.push("observations.navigation and observations.spokenOutput must be arrays");
  }
  const speechPath = session.observations?.audioRecordingPath ||
    session.observations?.speechLogPath ||
    session.observations?.orcaSpeechLogPath;
  if (!isArtifactPath(speechPath) || !existsSync(resolve(repoBase, speechPath))) {
    failures.push("observations require a hash-checked audio or speech-log artifact");
  }
  const knownIdentifiers = new Set(
    (probe?.controls ?? []).map(control => control.id),
  );
  for (const [index, event] of (session.observations?.navigation ?? []).entries()) {
    if (!knownIdentifiers.has(event?.identifier)) {
      failures.push(`observations.navigation[${index}] is not a canonical probe identifier`);
    }
    if (event?.observedBy !== "orca") {
      failures.push(`observations.navigation[${index}].observedBy must be orca`);
    }
  }
  return failures;
};

const speechEvidenceKindFor = transcriptionMethod => ({
  "listened-and-transcribed": "recorded-audio",
  "audio-recording-transcript": "recorded-audio",
  "speech-dispatcher-log": "speech-dispatcher-log",
  "orca-speech-log": "orca-speech-log",
})[transcriptionMethod];

const speechEvidencePathFor = (session, kind) => {
  if (kind === "recorded-audio") return session.observations.audioRecordingPath;
  if (kind === "speech-dispatcher-log") return session.observations.speechLogPath;
  return session.observations.orcaSpeechLogPath;
};

export const buildScreenReaderManifest = ({
  session,
  statusEnd,
  l2,
  l2Reference,
  l2Probe,
  probe,
  artifactPaths,
  command,
  recordedAt = new Date().toISOString(),
  repoBase = repoRoot,
}) => {
  const kind = speechEvidenceKindFor(session.observations.transcriptionMethod);
  const artifacts = [
    artifactRecordFor(repoBase, "orca-session-transcript", artifactPaths.transcript),
    artifactRecordFor(repoBase, "orca-status-start", artifactPaths.statusStart),
    artifactRecordFor(repoBase, "orca-status-end", artifactPaths.statusEnd),
    artifactRecordFor(repoBase, "linux-l2-manifest", artifactPaths.l2Manifest),
    artifactRecordFor(repoBase, "linux-l2-probe", artifactPaths.l2Probe),
  ];
  const speechEvidencePath = speechEvidencePathFor(session, kind);
  artifacts.push(artifactRecordFor(
    repoBase,
    kind === "recorded-audio" ? "audio-recording" : kind,
    speechEvidencePath,
  ));
  const controls = l2Probe.controls;
  const structuralEvidence = (probe.screenReaderCoverage?.structural ?? []).map(identifier => {
    const control = controls[identifier];
    return {
      identifier,
      nativeRole: control?.role ?? "",
      label: control?.name ?? "",
      navigable: false,
      reason: probe.screenReaderCoverage?.structuralPolicy?.[identifier] ?? "",
      result: "observed",
    };
  });
  const navigation = session.observations.navigation;
  const spokenOutputObservations = session.observations.spokenOutput;
  return {
    schemaVersion: 1,
    level: "L3",
    commit: l2.commit,
    host: l2.host,
    os: l2.os,
    osBuild: statusEnd.osBuild,
    architecture: l2.architecture,
    window: LINUX_ORCA_ROUTE,
    backend: "linux",
    screenReader: LINUX_ORCA_READER,
    screenReaderActive: true,
    session: statusEnd.session,
    reader: {
      ...session.reader,
      runningAtEnd: statusEnd.reader.running,
      pidAtEnd: statusEnd.reader.pid,
    },
    speech: {
      ...session.speech,
      runningAtEnd: statusEnd.speech.running,
      pidAtEnd: statusEnd.speech.pid,
      audioOutputAvailable: statusEnd.speech.audioOutputAvailable,
    },
    nativeTree: l2.nativeTree,
    navigation,
    spokenOutput: spokenOutputObservations.map(observation => observation.text),
    spokenOutputObservations,
    structuralEvidence,
    permissions: {
      automationUsed: session.permissions.automationUsed,
      keyboardNavigationUsed: true,
      keyboardShortcutsSent: session.permissions.keyboardShortcutsSent ?? false,
      readerSpeechCaptured: true,
      audioRecordingUsed: kind === "recorded-audio",
      screenReaderControlAutomationUsed: false,
    },
    screenReaderSession: {
      mode: session.mode,
      app: LINUX_ORCA_APP,
      route: LINUX_ORCA_ROUTE,
      startedAt: session.observations.startedAt,
      endedAt: session.observations.endedAt,
      readerPid: session.reader.pid,
      readerVersion: session.reader.version,
      speechPid: session.speech.pid,
      speechVersion: session.speech.version,
      recordedBy: session.observations.recordedBy,
      transcriptionMethod: session.observations.transcriptionMethod,
    },
    l2: l2Reference,
    environment: {
      platform: "linux",
      sessionType: statusEnd.session.type,
      desktop: statusEnd.session.desktop,
      display: statusEnd.session.display,
      physicalDisplay: statusEnd.session.physicalDisplay,
      speechEvidenceKind: kind,
      l2Promoted: false,
    },
    result: "passed",
    failures: [],
    commands: [
      ...(session.commands ?? []),
      command,
      "node scripts/validate-linux-orca-evidence.mjs --manifest " +
        `${artifactPaths.manifest} --require-passed`,
    ],
    provenance: {
      recordedAt,
      command,
      sessionCommand: session.command,
      recordedBy: session.observations.recordedBy,
      transcriptionMethod: session.observations.transcriptionMethod,
      operatorAttestation: session.observations.operatorAttestation,
      sessionPath: artifactPaths.transcript,
      statusStartPath: artifactPaths.statusStart,
      statusEndPath: artifactPaths.statusEnd,
      l2ManifestPath: artifactPaths.l2Manifest,
      l2ManifestSha256: l2Reference.sha256,
      speechEvidenceKind: kind,
      audioRecordingPath: kind === "recorded-audio" ? speechEvidencePath : "",
      speechLogPath: kind === "speech-dispatcher-log" ? speechEvidencePath : "",
      orcaSpeechLogPath: kind === "orca-speech-log" ? speechEvidencePath : "",
    },
    unverifiedCapabilities: ["exhaustive-control-parity", "future-desktop-versions"],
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

const artifactContentsForPaths = paths => {
  const contents = {};
  for (const path of paths) {
    if (path && existsSync(toAbsolute(path))) {
      contents[path] = readFileSync(toAbsolute(path));
    }
  }
  return contents;
};

const finishBlocked = ({
  status,
  manifestPath,
  command,
  reason,
  l2 = null,
  l2Reference = null,
  extraArtifacts = [],
  exitCode = 1,
}) => {
  const statusPath = requireArtifactPath(
    manifestPath === defaultManifest
      ? defaultStatus
      : resolve(dirname(toAbsolute(manifestPath)), "status.json"),
  );
  writeStatusArtifact(statusPath, status);
  const manifest = buildBlockedManifest({
    status,
    statusPath,
    reason,
    command,
    l2,
    l2Reference,
    extraArtifacts,
  });
  const probe = readJson(resolve(repoRoot, probeCatalogPath));
  const artifactContents = artifactContentsForPaths(
    manifest.artifacts.map(artifact => artifact.path),
  );
  const validation = validateLinuxOrcaEvidence(manifest, {
    probeCatalog: probe,
    artifactContents,
    repoRoot,
  });
  if (validation.length > 0) {
    manifest.failures.push(...validation);
  }
  writeJson(toAbsolute(manifestPath), manifest);
  console.log(`wrote blocked L3 Linux Orca manifest ${requireArtifactPath(manifestPath)}`);
  console.log(`reason: ${reason}`);
  for (const prerequisite of manifest.blocked.missingPrerequisites) {
    console.log(`missing: ${prerequisite}`);
  }
  if (validation.length > 0) {
    for (const failure of validation) console.error(`- ${failure}`);
  }
  return validation.length > 0 ? 2 : exitCode;
};

const loadL2 = options => {
  const l2Path = requireArtifactPath(options.l2Manifest);
  const l2ProbePath = requireArtifactPath(options.l2Probe);
  const l2 = existsSync(toAbsolute(l2Path)) ? readJson(toAbsolute(l2Path)) : null;
  const l2Probe = existsSync(toAbsolute(l2ProbePath))
    ? readJson(toAbsolute(l2ProbePath))
    : null;
  return { l2Path, l2ProbePath, l2, l2Probe };
};

const main = () => {
  const args = process.argv.slice(2);
  const options = parseArgs(args);
  const command = invocationCommand(args);
  if (options.mode === "status") {
    console.log(JSON.stringify(collectLinuxOrcaStatus({ command }), null, 2));
    return 0;
  }

  const status = collectLinuxOrcaStatus({ command });
  const probe = readJson(resolve(repoRoot, probeCatalogPath));
  const l2Paths = loadL2(options);
  const l2Reference = l2Record(
    l2Paths.l2,
    status,
    l2Paths.l2Path,
    l2Paths.l2ProbePath,
  );

  if (options.mode === "write-blocked") {
    return finishBlocked({
      status,
      manifestPath: options.manifest,
      command,
      reason: blockedReason(status, l2Reference),
      l2: l2Paths.l2,
      l2Reference,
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
    const prerequisites = missingPrerequisites(status, l2Reference, {
      includeTranscript: false,
    });
    if (prerequisites.length > 0) {
      return finishBlocked({
        status,
        manifestPath: options.manifest,
        command,
        reason: blockedReason(
          status,
          l2Reference,
          prerequisites.join("; "),
        ),
        l2: l2Paths.l2,
        l2Reference,
      });
    }
    const statusStartPath = requireArtifactPath(resolve(sessionDir, "status-start.json"));
    const statusEndPath = requireArtifactPath(resolve(sessionDir, "status-end.json"));
    writeStatusArtifact(statusStartPath, status);
    const session = {
      schemaVersion: 1,
      kind: "manual-orca-session",
      sessionId: randomUUID(),
      createdAt: status.observedAt,
      commit: status.commit,
      host: status.host,
      os: status.os,
      osBuild: status.osBuild,
      architecture: status.architecture,
      app: LINUX_ORCA_APP,
      route: LINUX_ORCA_ROUTE,
      mode: options.sessionMode,
      command,
      commands: [command],
      sessionPath,
      statusStartPath,
      statusStartSha256: sha256(toAbsolute(statusStartPath)),
      statusEndPath,
      l2Evidence: {
        path: l2Paths.l2Path,
        sha256: sha256(toAbsolute(l2Paths.l2Path)),
        probePath: l2Paths.l2ProbePath,
        probeSha256: sha256(toAbsolute(l2Paths.l2ProbePath)),
        commit: l2Paths.l2.commit,
        host: l2Paths.l2.host,
        result: l2Paths.l2.result,
      },
      consent: {
        explicit: true,
        grantedAt: status.observedAt,
        authorizedBy: options.authorizedBy,
        scope:
          "Orca navigation and spoken-output evidence for the MoUI Showcase Accessibility Probe",
      },
      session: status.session,
      reader: {
        ...status.reader,
        runningAtBegin: true,
      },
      speech: {
        ...status.speech,
        runningAtBegin: true,
      },
      permissions: {
        automationUsed: options.sessionMode === "owner-authorized-assisted",
        automationPermission: options.sessionMode === "manual"
          ? "not-required-for-manual-transcript"
          : "owner-authorized-keyboard-navigation-and-audio-capture",
        keyboardShortcutsSent: options.sessionMode === "owner-authorized-assisted",
        screenReaderControlAutomationUsed: false,
        readerRunningAtBegin: true,
        speechRunningAtBegin: true,
      },
      observations: {
        startedAt: "",
        endedAt: "",
        recordedBy: "",
        operatorAttestation: "",
        transcriptionMethod: "listened-and-transcribed",
        navigation: [],
        spokenOutput: [],
        audioRecordingPath: "",
        speechLogPath: "",
        orcaSpeechLogPath: "",
      },
      notes: "",
    };
    writeJson(sessionAbsolute, session);
    console.log(`wrote Linux Orca session transcript ${sessionPath}`);
    console.log(
      "Fill observations.navigation and observations.spokenOutput from real Orca navigation while it speaks.",
    );
    console.log(`Then run: node scripts/record-linux-orca-evidence.mjs --finalize --session ${sessionPath}`);
    return 0;
  }

  if (!existsSync(sessionAbsolute)) {
    throw new Error(`session transcript does not exist: ${sessionPath}`);
  }
  const session = readJson(sessionAbsolute);
  const statusEnd = collectLinuxOrcaStatus({
    command,
    observedAt: new Date().toISOString(),
  });
  const statusEndPath = requireArtifactPath(
    session.statusEndPath || resolve(sessionDir, "status-end.json"),
  );
  writeStatusArtifact(statusEndPath, statusEnd);
  const l2Path = requireArtifactPath(session.l2Evidence?.path ?? options.l2Manifest);
  const l2ProbePath = requireArtifactPath(
    session.l2Evidence?.probePath ?? options.l2Probe,
  );
  const l2 = existsSync(toAbsolute(l2Path)) ? readJson(toAbsolute(l2Path)) : null;
  const l2Probe = existsSync(toAbsolute(l2ProbePath))
    ? readJson(toAbsolute(l2ProbePath))
    : null;
  const reference = l2Record(l2, statusEnd, l2Path, l2ProbePath);
  const envelopeFailures = validateSessionEnvelope({
    session,
    status: statusEnd,
    l2,
    l2Probe,
    statusStartPath: session.statusStartPath,
    probe,
  });
  const manifestPath = requireArtifactPath(
    options.manifest === defaultManifest
      ? resolve(sessionDir, "manifest.json")
      : options.manifest,
  );
  if (envelopeFailures.length > 0) {
    return finishBlocked({
      status: statusEnd,
      manifestPath,
      command,
      reason: `The Linux Orca transcript did not pass L3 provenance checks: ${envelopeFailures.join("; ")}`,
      l2,
      l2Reference: reference,
      extraArtifacts: [{ kind: "orca-session-transcript", path: sessionPath }],
    });
  }
  const manifest = buildScreenReaderManifest({
    session,
    statusEnd,
    l2,
    l2Reference: reference,
    l2Probe,
    probe,
    artifactPaths: {
      manifest: manifestPath,
      transcript: sessionPath,
      statusStart: session.statusStartPath,
      statusEnd: statusEndPath,
      l2Manifest: l2Path,
      l2Probe: l2ProbePath,
    },
    command,
  });
  const artifactContents = artifactContentsForPaths(
    manifest.artifacts.map(artifact => artifact.path),
  );
  const validation = validateLinuxOrcaEvidence(manifest, {
    probeCatalog: probe,
    l2Manifest: l2,
    l2Probe,
    artifactContents,
    repoRoot,
    requirePassed: true,
  });
  if (validation.length > 0) {
    return finishBlocked({
      status: statusEnd,
      manifestPath,
      command,
      reason: `The Linux Orca transcript did not pass L3 validation: ${validation.join("; ")}`,
      l2,
      l2Reference: reference,
      extraArtifacts: [{ kind: "orca-session-transcript", path: sessionPath }],
    });
  }
  writeJson(toAbsolute(manifestPath), manifest);
  console.log(`wrote passed L3 Linux Orca manifest ${manifestPath}`);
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
