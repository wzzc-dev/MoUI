#!/usr/bin/env node

import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  buildBlockedManifest,
  buildScreenReaderManifest,
  blockedReason,
  missingPrerequisites,
  validateSessionEnvelope,
} from "./record-linux-orca-evidence.mjs";
import {
  LINUX_ORCA_L2_ROOT,
  LINUX_ORCA_L3_ROOT,
  LINUX_ORCA_RUNBOOK,
  validateLinuxOrcaEvidence,
} from "./validate-linux-orca-evidence.mjs";
import {
  LINUX_CANONICAL_IDS,
  LINUX_EVIDENCE_ACTIONS,
  LINUX_UNVERIFIED_BOUNDARIES,
} from "./validate-linux-accessibility-evidence.mjs";
import {
  chooseActiveGraphicalSession,
  isGnomeShellLine,
  isSpeechDispatcherLine,
} from "./linux-orca-host-facts.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const probeCatalog = JSON.parse(
  readFileSync(resolve(repoRoot, "checks/accessibility-probe.json"), "utf8"),
);
const expected = {
  commit: "0123456789abcdef0123456789abcdef01234567",
  host: "orca-test-host",
  os: "Test Linux 1",
  architecture: "x86_64",
};
const tempRoots = [];

const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const writeJson = (path, value) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
};
const readArtifactContents = paths => {
  const contents = {};
  for (const path of paths) {
    if (existsSync(path)) contents[path] = readFileSync(path);
  }
  return contents;
};
const makeRoot = () => {
  const root = mkdtempSync(join(tmpdir(), "moui-linux-orca-"));
  tempRoots.push(root);
  mkdirSync(join(root, LINUX_ORCA_L3_ROOT), { recursive: true });
  mkdirSync(join(root, LINUX_ORCA_L2_ROOT), { recursive: true });
  mkdirSync(join(root, "scripts"), { recursive: true });
  writeFileSync(join(root, LINUX_ORCA_RUNBOOK), readFileSync(join(repoRoot, LINUX_ORCA_RUNBOOK)));
  return root;
};

const controls = Object.fromEntries(
  probeCatalog.controls.map(control => [
    control.id,
    {
      role: control.role,
      canonicalRole: control.role,
      name: control.id === "a11y.dialog"
        ? "Probe dialog"
        : control.id === "a11y.separator" ? "" : `Probe ${control.id}`,
      states: control.id === "a11y.dialog" ? { modal: true } : {},
      actions: control.actions ?? [],
      attributes: { "semantic-id": control.id },
      text: control.id === "a11y.textfield" ? { content: "probe text" } : null,
      value: control.id === "a11y.slider"
        ? { current: 0.5, minimum: 0, maximum: 1, increment: 0.1 }
        : null,
    },
  ]),
);

const status = {
  schemaVersion: 1,
  observedAt: "2026-12-06T10:00:00.000Z",
  commit: expected.commit,
  host: expected.host,
  os: expected.os,
  osBuild: "6.8.0-test",
  kernel: "6.8.0-test",
  architecture: expected.architecture,
  platformSupported: true,
  probe: {
    app: "MoUI Showcase",
    route: "showcase/accessibility-probe",
  },
  session: {
    type: "wayland",
    desktop: "GNOME",
    display: "wayland-0",
    x11Display: "",
    waylandDisplay: "wayland-0",
    sessionId: "42",
    sessionClass: "user",
    active: true,
    remote: false,
    ssh: false,
    gnomeShellRunning: true,
    interactive: true,
    headless: false,
    physicalDisplay: true,
    drmConnectors: [{ name: "card0-DP-1", status: "connected" }],
    loginctl: { Type: "wayland", Class: "user", Active: "yes", Remote: "no" },
  },
  reader: {
    kind: "gnome-orca",
    installed: true,
    running: true,
    binaryPath: "/usr/bin/orca",
    launcherPath: "/usr/bin/orca",
    packageVersion: "46.1-1ubuntu1",
    version: "46.1",
    pid: 4242,
    startedAt: "2026-12-06T09:59:00.000Z",
    cmdline: "python3 /usr/bin/orca",
    exePath: "/usr/bin/python3",
    atspiBusAddress: "unix:path=/run/user/1000/at-spi/bus",
    pythonAtspiVersion: "2.52.0",
    processes: [],
  },
  speech: {
    kind: "speech-dispatcher",
    installed: true,
    running: true,
    binaryPath: "/usr/bin/speech-dispatcher",
    spdSayPath: "/usr/bin/spd-say",
    packageVersion: "0.12.0~rc2-2build3",
    version: "0.12.0~rc2",
    pid: 4343,
    startedAt: "2026-12-06T09:58:00.000Z",
    socketPath: "/run/user/1000/speech-dispatcher/speechd.sock",
    pcmDevices: ["/dev/snd/pcmC0D0p"],
    alsaCards: 1,
    pulseServer: "PulseAudio test server",
    pulseSink: "alsa_output.test",
    pipewireRunning: false,
    audioServer: "pulseaudio",
    audioDevice: "alsa_output.test",
    audioOutputAvailable: true,
  },
  automation: {
    screenReaderLaunchedByProducer: false,
    screenReaderToggledByProducer: false,
    screenReaderControlAutomationUsed: false,
    speechDispatcherStartedByProducer: false,
  },
  command: "node scripts/record-linux-orca-evidence.mjs --status",
};

const l2Manifest = {
  level: "L2",
  commit: expected.commit,
  host: expected.host,
  os: expected.os,
  architecture: expected.architecture,
  window: "showcase/accessibility-probe",
  backend: "linux",
  generations: ["1", "2"],
  semanticsCommits: [{ kind: "full", generation: "1" }, { kind: "delta", generation: "2" }],
  nativeTree: {
    source: "at-spi-client",
    requiredIdentifiers: [...LINUX_CANONICAL_IDS],
    observedIdentifiers: [...LINUX_CANONICAL_IDS],
    missingIdentifiers: [],
    nodeCount: 12,
  },
  actions: LINUX_EVIDENCE_ACTIONS.map(([id, kind]) => ({
    id,
    kind,
    source: "at-spi-client",
    advertised: true,
    result: "passed",
  })),
  failures: [],
  unverifiedCapabilities: [...LINUX_UNVERIFIED_BOUNDARIES],
  result: "passed",
};

const makeRootFiles = () => {
  const root = makeRoot();
  const l2Path = `${LINUX_ORCA_L2_ROOT}/manifest.json`;
  const l2ProbePath = `${LINUX_ORCA_L2_ROOT}/probe.json`;
  writeJson(join(root, l2Path), l2Manifest);
  writeJson(join(root, l2ProbePath), {
    schemaVersion: 1,
    client: "direct-gdbus-atspi",
    result: "passed",
    controls,
  });
  return { root, l2Path, l2ProbePath };
};

const l2Reference = (root, l2Path, l2ProbePath, overrides = {}) => ({
  level: "L2",
  result: "passed",
  commit: expected.commit,
  host: expected.host,
  os: expected.os,
  architecture: expected.architecture,
  path: l2Path,
  sha256: sha256(join(root, l2Path)),
  probePath: l2ProbePath,
  probeSha256: sha256(join(root, l2ProbePath)),
  present: true,
  matchesCurrent: true,
  promoted: false,
  failures: [],
  ...overrides,
});

const makeSession = (root, l2Path, l2ProbePath, options = {}) => {
  const statusStartPath = `${LINUX_ORCA_L3_ROOT}/status-start.json`;
  const statusEndPath = `${LINUX_ORCA_L3_ROOT}/status-end.json`;
  const transcript = `${LINUX_ORCA_L3_ROOT}/session.json`;
  const audioPath = `${LINUX_ORCA_L3_ROOT}/orca-speech.wav`;
  writeJson(join(root, statusStartPath), status);
  const statusEnd = { ...status, observedAt: "2026-12-06T10:20:00.000Z" };
  writeJson(join(root, statusEndPath), statusEnd);
  writeFileSync(join(root, audioPath), Buffer.from("RIFF-test-audio-recording"));
  const navigation = probeCatalog.screenReaderCoverage.navigable.map((identifier, index) => {
    const control = controls[identifier];
    const at = new Date(Date.parse("2026-12-06T10:05:00.000Z") + index * 3000).toISOString();
    return {
      sequence: index + 1,
      at,
      identifier,
      action: `Orca navigate to ${identifier}`,
      screenReaderCommand: index === 0 ? "Insert+Right" : "Insert+Right",
      focusTraversal: `Probe window -> ${identifier}`,
      focusedNode: { identifier, role: control.role },
      observedBy: "orca",
      readerPid: status.reader.pid,
      result: "observed",
    };
  });
  const spokenOutput = navigation.map((event, index) => ({
    sequence: index + 1,
    navigationSequence: event.sequence,
    at: new Date(Date.parse(event.at) + 1200).toISOString(),
    text: `${controls[event.identifier].name || "Probe separator"}, ${controls[event.identifier].role}`,
    source: "recorded-audio",
    result: "observed",
  }));
  const session = {
    schemaVersion: 1,
    kind: "manual-orca-session",
    sessionId: "test-session",
    createdAt: status.observedAt,
    commit: expected.commit,
    host: expected.host,
    os: expected.os,
    osBuild: status.osBuild,
    architecture: expected.architecture,
    app: "MoUI Showcase",
    route: "showcase/accessibility-probe",
    mode: "manual",
    command:
      "node scripts/record-linux-orca-evidence.mjs --begin-session --session " +
      "artifacts/accessibility/linux/orca-full/session.json --authorized-by Test",
    commands: [
      "node scripts/record-linux-orca-evidence.mjs --begin-session --session " +
        "artifacts/accessibility/linux/orca-full/session.json --authorized-by Test",
    ],
    sessionPath: transcript,
    statusStartPath,
    statusStartSha256: sha256(join(root, statusStartPath)),
    statusEndPath,
    l2Evidence: {
      path: l2Path,
      sha256: sha256(join(root, l2Path)),
      probePath: l2ProbePath,
      probeSha256: sha256(join(root, l2ProbePath)),
      commit: expected.commit,
      host: expected.host,
      result: "passed",
    },
    consent: {
      explicit: true,
      grantedAt: "2026-12-06T10:00:00.000Z",
      authorizedBy: "Test Owner",
      scope:
        "Orca navigation and spoken-output evidence for the MoUI Showcase Accessibility Probe",
    },
    session: status.session,
    reader: { ...status.reader, runningAtBegin: true },
    speech: { ...status.speech, runningAtBegin: true },
    permissions: {
      automationUsed: false,
      automationPermission: "not-required-for-manual-transcript",
      keyboardShortcutsSent: false,
      screenReaderControlAutomationUsed: false,
      readerRunningAtBegin: true,
      speechRunningAtBegin: true,
    },
    observations: {
      startedAt: navigation[0].at,
      endedAt: new Date(Date.parse(navigation.at(-1).at) + 5000).toISOString(),
      recordedBy: "Test Owner",
      operatorAttestation:
        "The operator navigated the live Probe with Orca and transcribed the recorded speech.",
      transcriptionMethod: "audio-recording-transcript",
      navigation,
      spokenOutput,
      audioRecordingPath: audioPath,
      speechLogPath: "",
      orcaSpeechLogPath: "",
      ...options.observations,
    },
    notes: "",
  };
  writeJson(join(root, transcript), session);
  return {
    session,
    statusEnd,
    artifactPaths: {
      manifest: `${LINUX_ORCA_L3_ROOT}/manifest.json`,
      transcript,
      statusStart: statusStartPath,
      statusEnd: statusEndPath,
      l2Manifest: l2Path,
      l2Probe: l2ProbePath,
    },
    l2Reference: l2Reference(root, l2Path, l2ProbePath),
  };
};

const makeManifest = (root, fixture, options = {}) => {
  const manifest = buildScreenReaderManifest({
    session: fixture.session,
    statusEnd: options.statusEnd ?? fixture.statusEnd,
    l2: options.l2Manifest ?? l2Manifest,
    l2Reference: options.l2Reference ?? fixture.l2Reference,
    l2Probe: options.l2Probe ?? { controls },
    probe: probeCatalog,
    artifactPaths: fixture.artifactPaths,
    command:
      "node scripts/record-linux-orca-evidence.mjs --finalize --session " +
      "artifacts/accessibility/linux/orca-full/session.json",
    recordedAt: "2026-12-06T10:20:00.000Z",
    repoBase: root,
  });
  return options.mutate ? options.mutate(manifest) : manifest;
};

const failuresFor = (root, manifest, options = {}) => {
  const l2Path = manifest.l2?.path ?? `${LINUX_ORCA_L2_ROOT}/manifest.json`;
  const l2ProbePath = manifest.l2?.probePath ?? `${LINUX_ORCA_L2_ROOT}/probe.json`;
  const contents = readArtifactContents(
    (manifest.artifacts ?? []).map(artifact => join(root, artifact.path)),
  );
  return validateLinuxOrcaEvidence(manifest, {
    probeCatalog,
    l2Manifest: options.l2Manifest ?? l2Manifest,
    l2Probe: options.l2Probe ?? { controls },
    artifactContents: Object.fromEntries(
      (manifest.artifacts ?? []).map(artifact => [
        artifact.path,
        contents[join(root, artifact.path)],
      ]),
    ),
    expectedCommit: expected.commit,
    expectedHost: expected.host,
    expectedOs: expected.os,
    expectedArchitecture: expected.architecture,
    requirePassed: options.requirePassed ?? false,
    repoRoot: root,
  });
};

try {
  const { root, l2Path, l2ProbePath } = makeRootFiles();
  const fixture = makeSession(root, l2Path, l2ProbePath);
  const manifest = makeManifest(root, fixture);
  assert.deepEqual(failuresFor(root, manifest), [], "passed fixture must validate");
  assert.deepEqual(
    validateSessionEnvelope({
      session: fixture.session,
      status: fixture.statusEnd,
      l2: l2Manifest,
      l2Probe: { controls },
      statusStartPath: fixture.session.statusStartPath,
      probe: probeCatalog,
      repoBase: root,
    }),
    [],
    "passed session envelope must validate",
  );

  const l2Only = structuredClone(l2Manifest);
  assert(
    failuresFor(root, l2Only).some(failure => failure.includes("evidence.level")),
    "L2 must fail L3 validation",
  );

  const missingImage = makeManifest(root, fixture, {
    mutate: value => {
      value.navigation = value.navigation.filter(event => event.identifier !== "a11y.image");
      value.spokenOutput = value.spokenOutput.filter((_, index) => index !== 10);
      value.spokenOutputObservations = value.spokenOutputObservations
        .filter((_, index) => index !== 10)
        .map((item, index) => ({
          ...item,
          sequence: index + 1,
          navigationSequence: index + 1,
        }));
      value.navigation = value.navigation.map((item, index) => ({
        ...item,
        sequence: index + 1,
      }));
      return value;
    },
  });
  assert(
    failuresFor(root, missingImage).some(failure =>
      failure.includes("observed navigation for a11y.image"),
    ),
    "missing navigable control must fail",
  );

  const placeholderSpeech = makeManifest(root, fixture, {
    mutate: value => {
      value.spokenOutputObservations[0].text = "tbd";
      value.spokenOutput[0] = "tbd";
      return value;
    },
  });
  assert(
    failuresFor(root, placeholderSpeech).some(failure =>
      failure.includes("actual spoken text"),
    ),
    "placeholder speech must fail",
  );

  const structuralNavigation = makeManifest(root, fixture, {
    mutate: value => {
      value.navigation.push({
        sequence: value.navigation.length + 1,
        at: fixture.session.observations.endedAt,
        identifier: "a11y.separator",
        action: "Orca navigate",
        screenReaderCommand: "Insert+Right",
        focusTraversal: "Probe window -> a11y.separator",
        focusedNode: { identifier: "a11y.separator", role: "separator" },
        observedBy: "orca",
        readerPid: status.reader.pid,
        result: "observed",
      });
      return value;
    },
  });
  assert(
    failuresFor(root, structuralNavigation).some(failure =>
      failure.includes("structural evidence must not be a navigation event"),
    ),
    "separator navigation must fail",
  );

  const missingStructural = makeManifest(root, fixture, {
    mutate: value => {
      value.structuralEvidence = [];
      return value;
    },
  });
  assert(
    failuresFor(root, missingStructural).some(failure =>
      failure.includes("must record every structural canonical Probe control"),
    ),
    "missing structural separator must fail",
  );

  const headless = makeManifest(root, fixture, {
    statusEnd: {
      ...fixture.statusEnd,
      session: {
        ...fixture.statusEnd.session,
        type: "tty",
        interactive: false,
        headless: true,
        gnomeShellRunning: false,
      },
    },
  });
  assert(
    failuresFor(root, headless).some(failure =>
      failure.includes("headless runs cannot be L3") ||
      failure.includes("must be an interactive Wayland or X11 session"),
    ),
    "headless session must fail",
  );

  const noAudio = makeManifest(root, fixture, {
    statusEnd: {
      ...fixture.statusEnd,
      speech: {
        ...fixture.statusEnd.speech,
        audioOutputAvailable: false,
      },
    },
  });
  assert(
    failuresFor(root, noAudio).some(failure =>
      failure.includes("audio output is not available") ||
      failure.includes("audioOutputAvailable"),
    ),
    "missing audio output must fail",
  );

  const changedReader = makeManifest(root, fixture, {
    mutate: value => {
      value.screenReaderSession.readerPid = 9999;
      return value;
    },
  });
  assert(
    failuresFor(root, changedReader).some(failure =>
      failure.includes("same Orca process"),
    ),
    "changed reader process must fail",
  );

  const wrongL2Manifest = { ...l2Manifest, commit: "f".repeat(40) };
  const wrongL2 = makeManifest(root, fixture, {
    l2Manifest: { ...l2Manifest, commit: "f".repeat(40) },
    l2Reference: { ...fixture.l2Reference, commit: "f".repeat(40) },
  });
  assert(
    failuresFor(root, wrongL2, { l2Manifest: wrongL2Manifest }).some(failure =>
      failure.includes("evidence.commit") || failure.includes("evidence.l2.commit"),
    ),
    "mismatched L2 commit must fail",
  );

  const tampered = makeManifest(root, fixture, {
    mutate: value => {
      value.artifacts[0].sha256 = "0".repeat(64);
      return value;
    },
  });
  assert(
    failuresFor(root, tampered).some(failure =>
      failure.includes("does not match the artifact file"),
    ),
    "artifact hash tamper must fail",
  );

  const orcaCli = makeManifest(root, fixture, {
    mutate: value => {
      value.reader.kind = "orca-coding-cli";
      value.reader.binaryPath = "/home/test/.orca/cli/bin/orca";
      return value;
    },
  });
  assert(
    failuresFor(root, orcaCli).some(failure =>
      failure.includes("must be gnome-orca"),
    ),
    "Orca coding CLI must not satisfy the screen reader",
  );

  const blockedStatus = {
    ...status,
    observedAt: "2026-12-06T11:00:00.000Z",
    session: {
      ...status.session,
      type: "tty",
      desktop: "",
      display: "",
      x11Display: "",
      waylandDisplay: "",
      remote: true,
      ssh: true,
      gnomeShellRunning: false,
      interactive: false,
      headless: true,
      physicalDisplay: false,
      drmConnectors: [],
      loginctl: { Type: "tty", Class: "user", Active: "yes", Remote: "yes" },
    },
    reader: {
      ...status.reader,
      installed: false,
      running: false,
      binaryPath: "",
      launcherPath: "/home/test/.orca/cli/bin/orca",
      packageVersion: null,
      version: null,
      pid: null,
      startedAt: null,
      atspiBusAddress: null,
      pythonAtspiVersion: null,
    },
    speech: {
      ...status.speech,
      installed: false,
      running: false,
      binaryPath: "",
      spdSayPath: "",
      packageVersion: null,
      version: null,
      pid: null,
      startedAt: null,
      socketPath: "",
      pcmDevices: [],
      alsaCards: 0,
      pulseServer: null,
      pulseSink: null,
      pipewireRunning: false,
      audioServer: "unavailable",
      audioDevice: "",
      audioOutputAvailable: false,
    },
  };
  const blockedStatusPath = `${LINUX_ORCA_L3_ROOT}/status.json`;
  writeJson(join(root, blockedStatusPath), blockedStatus);
  const blockedRef = l2Reference(root, l2Path, l2ProbePath);
  const blocked = buildBlockedManifest({
    status: blockedStatus,
    statusPath: blockedStatusPath,
    reason: blockedReason(blockedStatus, blockedRef),
    command: "node scripts/record-linux-orca-evidence.mjs --write-blocked",
    l2: l2Manifest,
    l2Reference: blockedRef,
    repoBase: root,
  });
  assert.deepEqual(failuresFor(root, blocked), [], "blocked evidence must validate fail-closed");
  assert(
    failuresFor(root, blocked, { requirePassed: true }).some(failure =>
      failure.includes("must be passed"),
    ),
    "blocked evidence must fail --require-passed",
  );
  assert(
    blocked.blocked.missingPrerequisites.some(prerequisite =>
      prerequisite.includes("interactive GNOME desktop session"),
    ),
    "blocked evidence must name the missing desktop session",
  );
  assert(
    blocked.blocked.missingPrerequisites.some(prerequisite =>
      prerequisite.includes("GNOME Orca installed"),
    ),
    "blocked evidence must name missing Orca",
  );
  assert(
    blocked.blocked.missingPrerequisites.some(prerequisite =>
      prerequisite.includes("audio output device"),
    ),
    "blocked evidence must name missing audio output",
  );

  const fabricatedBlocked = structuredClone(blocked);
  fabricatedBlocked.navigation = [fixture.session.observations.navigation[0]];
  assert(
    failuresFor(root, fabricatedBlocked).some(failure =>
      failure.includes("must not contain fabricated navigation"),
    ),
    "blocked evidence must reject navigation",
  );

  const noPrerequisites = structuredClone(blocked);
  noPrerequisites.blocked.missingPrerequisites = [];
  assert(
    failuresFor(root, noPrerequisites).some(failure =>
      failure.includes("must list exact missing prerequisites"),
    ),
    "blocked evidence must list prerequisites",
  );

  assert(
    missingPrerequisites(
      status,
      l2Reference(root, l2Path, l2ProbePath),
      { includeTranscript: false },
    ).length === 0,
    "passed prerequisites must be empty before transcript",
  );
  assert(
    missingPrerequisites(status, l2Reference(root, l2Path, l2ProbePath)).some(prerequisite =>
      prerequisite.includes("real Orca navigation"),
    ),
    "blocked status must name the real transcript prerequisite",
  );

  assert(
    isGnomeShellLine("  85866 /usr/bin/gnome-shell"),
    "host facts must recognize the system gnome-shell path",
  );
  assert(
    !isGnomeShellLine("  85945 /usr/libexec/gnome-shell-calendar-server"),
    "host facts must not treat helper processes as gnome-shell",
  );
  assert(
    isSpeechDispatcherLine("  86548 /usr/bin/speech-dispatcher -s -t 0"),
    "host facts must recognize the system speech-dispatcher path",
  );
  assert(
    !isSpeechDispatcherLine(
      "  86569 /usr/lib/speech-dispatcher-modules/sd_espeak-ng /etc/speech-dispatcher/modules/espeak-ng.conf",
    ),
    "host facts must not treat speech modules as the speech-dispatcher service",
  );
  assert.equal(
    chooseActiveGraphicalSession([
      { id: "7", Type: "tty", Class: "user", Active: "yes", Remote: "no" },
      { id: "74", Type: "x11", Class: "user", Active: "yes", Remote: "no" },
      { id: "88", Type: "wayland", Class: "user", Active: "no", Remote: "no" },
    ]),
    "74",
    "host facts must infer the active graphical session when XDG_SESSION_ID is absent",
  );

  console.log("Linux Orca L3 accessibility evidence tests: ok");
} finally {
  for (const root of tempRoots) {
    if (existsSync(root)) rmSync(root, { recursive: true, force: true });
  }
}
