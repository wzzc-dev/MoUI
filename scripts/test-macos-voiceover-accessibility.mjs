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
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  buildBlockedManifest,
  buildScreenReaderManifest,
  blockedReason,
  missingPrerequisites,
  validateSessionEnvelope,
} from "./record-macos-voiceover-evidence.mjs";
import { validateEvidenceManifest } from "./validate-accessibility-foundation.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const probe = JSON.parse(readFileSync(join(repoRoot, "checks/accessibility-probe.json"), "utf8"));
const runbook = "scripts/macos-voiceover-evidence.md";
const tempRoots = [];

const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const writeJson = (path, value) => {
  mkdirSync(join(path, ".."), { recursive: true });
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
};

const makeRoot = () => {
  const root = mkdtempSync(join(tmpdir(), "moui-voiceover-"));
  tempRoots.push(root);
  mkdirSync(join(root, "artifacts/accessibility/macos/voiceover"), { recursive: true });
  mkdirSync(join(root, "scripts"), { recursive: true });
  writeFileSync(join(root, runbook), readFileSync(join(repoRoot, runbook)));
  return root;
};

const status = {
  schemaVersion: 1,
  observedAt: "2026-12-05T15:20:00.000Z",
  commit: "0123456789abcdef0123456789abcdef01234567",
  host: "voiceover-test-host",
  os: "macOS 26.3",
  osBuild: "25D125",
  architecture: "arm64",
  platformSupported: true,
  probe: {
    app: "MoUI Showcase",
    route: "showcase/accessibility-probe",
  },
  accessibilityTrusted: true,
  accessibilityStatusSource: "AXIsProcessTrusted() via scripts/macos-accessibility-probe.swift --status",
  voiceOver: {
    installed: true,
    running: true,
    pid: 4242,
    launchDate: "2026-12-05T15:19:00.000Z",
    appPath: "/System/Library/CoreServices/VoiceOver.app",
    bundleIdentifier: "com.apple.VoiceOver",
    version: "10",
    build: "993",
  },
  automation: {
    globalKeyboardShortcutsSent: false,
    voiceOverToggled: false,
    appleScriptUiAutomationUsed: false,
  },
  probeError: null,
  command: "node scripts/record-macos-voiceover-evidence.mjs --status",
};

const l2Manifest = {
  level: "L2",
  commit: status.commit,
  host: status.host,
  os: status.os,
  architecture: status.architecture,
  window: "showcase/accessibility-probe",
  backend: "macos",
  generations: ["1", "2"],
  semanticsCommits: [{ kind: "full", generation: "1" }, { kind: "delta", generation: "2" }],
  nativeTree: {
    source: "ax-api",
    nodeCount: 12,
    nodes: [
      { identifier: "a11y.button", role: "AXButton", description: "Open probe dialog" },
      { identifier: "a11y.checkbox", role: "AXCheckBox", description: "Enable feature" },
      { identifier: "a11y.slider", role: "AXSlider", description: "Coverage" },
      { identifier: "a11y.textfield", role: "AXTextField", description: "Probe text" },
      { identifier: "a11y.tree", role: "AXOutline", description: "" },
      { identifier: "a11y.grid", role: "AXGrid", description: "Responsive grid" },
      { identifier: "a11y.scroll", role: "AXScrollArea", description: "Probe scroll area" },
      { identifier: "a11y.status", role: "AXStaticText", description: "Actions: 1" },
      { identifier: "a11y.alert", role: "AXStaticText", description: "Probe alert" },
      { identifier: "a11y.image", role: "AXImage", description: "MoonBit logo" },
      { identifier: "a11y.separator", role: "AXSplitter", description: "Probe separator" },
    ],
    dialog: {
      identifier: "a11y.dialog",
      role: "AXGroup",
      description: "Probe dialog Dismiss Dialog body Done",
    },
  },
  actions: [{ id: "a11y.button", action: "AXPress", result: "passed" }],
  keyboardFocus: [{ phase: "before-dialog", identifier: null }],
  accessibilityFocus: [{ phase: "dialog-open", identifier: "a11y.dialog" }],
  announcements: [{ text: "Actions: 1" }],
  environment: { source: "NSWorkspace" },
  result: "passed",
  failures: [],
  unverifiedCapabilities: ["voiceover", "narrator", "orca"],
};

const navigation = [
  ["a11y.button", "VO+Left", "Open probe dialog, button"],
  ["a11y.checkbox", "VO+Right", "Enable feature, checked, checkbox"],
  ["a11y.slider", "VO+Right", "Coverage, 50 percent, slider"],
  ["a11y.textfield", "VO+Right", "Probe text, text field"],
  ["a11y.tree", "VO+Right", "Project, tree"],
  ["a11y.grid", "VO+Right", "Responsive grid, grid, 1 row, 2 columns"],
  ["a11y.scroll", "VO+Right", "Scrollable content"],
  ["a11y.status", "VO+Right", "Actions: 1"],
  ["a11y.alert", "VO+Right", "Probe alert"],
  ["a11y.image", "VO+Right", "MoonBit logo, image"],
  ["a11y.dialog", "AXPress a11y.button -> modal focus", "Probe dialog, group"],
].map(([identifier, action, text], index) => {
  const at = new Date(Date.parse("2026-12-05T15:30:00.000Z") + index * 3000)
    .toISOString();
  return {
    sequence: index + 1,
    at,
    action,
    identifier,
    role: "probe control",
    focusTraversal: `probe window -> ${identifier}`,
    result: "observed",
    spoken: text,
  };
});

const makeSession = (root, options = {}) => {
  const statusStart = "artifacts/accessibility/macos/voiceover/status-start.json";
  const statusEnd = "artifacts/accessibility/macos/voiceover/status-end.json";
  const l2Path = "artifacts/accessibility/macos/manifest.json";
  const transcript = "artifacts/accessibility/macos/voiceover/session.json";
  writeJson(join(root, statusStart), status);
  writeJson(join(root, statusEnd), { ...status, observedAt: "2026-12-05T15:40:00.000Z" });
  writeJson(join(root, l2Path), l2Manifest);
  const session = {
    schemaVersion: 1,
    kind: "manual-voiceover-session",
    sessionId: "test-session",
    createdAt: "2026-12-05T15:29:00.000Z",
    commit: status.commit,
    host: status.host,
    os: status.os,
    osBuild: status.osBuild,
    architecture: status.architecture,
    app: "MoUI Showcase",
    route: "showcase/accessibility-probe",
    command: "node scripts/record-macos-voiceover-evidence.mjs --begin-session --session ...",
    statusStartPath: statusStart,
    statusStartSha256: sha256(join(root, statusStart)),
    statusEndPath: statusEnd,
    l2Evidence: {
      path: l2Path,
      sha256: sha256(join(root, l2Path)),
      commit: l2Manifest.commit,
      host: l2Manifest.host,
      result: l2Manifest.result,
    },
    consent: {
      explicit: true,
      grantedAt: "2026-12-05T15:20:00.000Z",
      authorizedBy: "Test Owner",
      scope: "VoiceOver navigation and spoken-output evidence for the Showcase Accessibility Probe",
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
      accessibilityTrusted: true,
      automationUsed: false,
      automationPermission: "not-required-for-manual-transcript",
      voiceOverRunningAtBegin: true,
    },
    observations: {
      startedAt: "2026-12-05T15:30:00.000Z",
      endedAt: "2026-12-05T15:40:00.000Z",
      recordedBy: "Test Owner",
      transcriptionMethod: "listened-and-transcribed",
      navigation: options.navigation ?? navigation,
      spokenOutput: (options.navigation ?? navigation).map((event, index) => ({
        sequence: index + 1,
        navigationSequence: index + 1,
        at: new Date(Date.parse(event.at) + 1500).toISOString(),
        text: event.spoken ?? event.text,
        source: "listened",
        result: "observed",
      })),
      captionEvidence: [],
    },
    notes: "",
  };
  writeJson(join(root, transcript), session);
  return {
    session,
    statusEnd: { ...status, observedAt: "2026-12-05T15:40:00.000Z" },
    artifactPaths: {
      transcript,
      statusStart,
      statusEnd,
      l2Manifest: l2Path,
    },
  };
};

const makeManifestFixture = () => {
  const root = makeRoot();
  const fixture = makeSession(root);
  const manifest = buildScreenReaderManifest({
    session: fixture.session,
    l2: l2Manifest,
    statusEnd: fixture.statusEnd,
    probe,
    artifactPaths: fixture.artifactPaths,
    command: "node scripts/record-macos-voiceover-evidence.mjs --finalize --session ...",
    recordedAt: "2026-12-05T15:40:00.000Z",
    repoBase: root,
  });
  return { root, manifest, fixture };
};

const failuresFor = (root, manifest, requireScreenReader = true) =>
  validateEvidenceManifest(manifest, probe, requireScreenReader, false, { repoRoot: root });

try {
  const { root, manifest, fixture } = makeManifestFixture();
  assert.deepEqual(failuresFor(root, manifest), []);
  assert.deepEqual(
    validateSessionEnvelope({
      session: fixture.session,
      status: fixture.statusEnd,
      l2: l2Manifest,
      statusStartPath: fixture.session.statusStartPath,
      probe,
      repoBase: root,
    }),
    [],
  );

  const missingScreenReader = structuredClone(manifest);
  delete missingScreenReader.screenReader;
  assert(
    failuresFor(root, missingScreenReader).some(failure =>
      failure.includes("screen-reader field screenReader"),
    ),
    "missing screenReader must fail",
  );

  const missingNavigation = structuredClone(manifest);
  delete missingNavigation.navigation;
  assert(
    failuresFor(root, missingNavigation).some(failure =>
      failure.includes("screen-reader field navigation"),
    ),
    "missing navigation must fail",
  );

  const missingSpokenOutput = structuredClone(manifest);
  delete missingSpokenOutput.spokenOutput;
  assert(
    failuresFor(root, missingSpokenOutput).some(failure =>
      failure.includes("screen-reader field spokenOutput"),
    ),
    "missing spokenOutput must fail",
  );

  const emptyNavigation = structuredClone(manifest);
  emptyNavigation.navigation = [];
  assert(
    failuresFor(root, emptyNavigation).some(failure =>
      failure.includes("observed navigation for every navigable canonical Probe control"),
    ),
    "empty navigation must fail",
  );

  const emptySpoken = structuredClone(manifest);
  emptySpoken.spokenOutput = [];
  assert(
    failuresFor(root, emptySpoken).some(failure =>
      failure.includes("actual spoken output for every navigable canonical Probe control"),
    ),
    "empty spokenOutput must fail",
  );

  const failedNavigation = structuredClone(manifest);
  failedNavigation.navigation[0].result = "failed";
  assert(
    failuresFor(root, failedNavigation).some(failure =>
      failure.includes("failed navigation cannot pass L3"),
    ),
    "failed navigation must fail",
  );

  const missingProvenance = structuredClone(manifest);
  delete missingProvenance.provenance;
  assert(
    failuresFor(root, missingProvenance).some(failure =>
      failure.includes("missing-screen-reader field provenance") ||
      failure.includes("screen-reader field provenance"),
    ),
    "missing provenance must fail",
  );

  const modifiedArtifact = structuredClone(manifest);
  modifiedArtifact.artifacts[0].sha256 = "0".repeat(64);
  assert(
    failuresFor(root, modifiedArtifact).some(failure =>
      failure.includes("does not match the artifact file"),
    ),
    "artifact hash mismatch must fail",
  );

  const missingArtifacts = structuredClone(manifest);
  missingArtifacts.artifacts = [];
  assert(
    failuresFor(root, missingArtifacts).some(failure =>
      failure.includes("must contain at least one artifact"),
    ),
    "missing artifacts must fail",
  );

  const inactiveScreenReader = structuredClone(manifest);
  inactiveScreenReader.screenReaderActive = false;
  assert(
    failuresFor(root, inactiveScreenReader, false).some(failure =>
      failure.includes("must be true for passed L3 evidence"),
    ),
    "a passed manifest must record an active screen reader",
  );

  const l2Only = structuredClone(l2Manifest);
  assert(
    failuresFor(root, l2Only).some(failure =>
      failure.includes("screen-reader field screenReader"),
    ),
    "an L2 manifest passed to --require-screen-reader must fail",
  );

  const blockedStatus = {
    ...status,
    observedAt: "2026-12-05T16:00:00.000Z",
    accessibilityTrusted: false,
    voiceOver: {
      ...status.voiceOver,
      running: false,
      pid: null,
      launchDate: null,
    },
  };
  const blockedStatusPath = "artifacts/accessibility/macos/voiceover/status.json";
  writeJson(join(root, blockedStatusPath), blockedStatus);
  const blocked = buildBlockedManifest({
    status: blockedStatus,
    statusPath: blockedStatusPath,
    reason:
      "VoiceOver was not running on the matching host, so no screen-reader navigation or spoken output was observed.",
    command: "node scripts/record-macos-voiceover-evidence.mjs --write-blocked",
    l2: l2Manifest,
    repoBase: root,
  });
  assert.deepEqual(failuresFor(root, blocked, false), []);
  assert(
    failuresFor(root, blocked, true).some(failure =>
      failure.includes("must be passed when screen-reader evidence is required"),
    ),
    "blocked evidence must fail the passed screen-reader gate",
  );

  assert.deepEqual(
    missingPrerequisites(status, l2Manifest, { includeTranscript: false }),
    [],
    "begin-session must not treat the not-yet-created transcript as a missing prerequisite",
  );
  assert(
    missingPrerequisites(status, l2Manifest).some(prerequisite =>
      prerequisite.includes("authorized VoiceOver transcript"),
    ),
    "blocked evidence must still name the transcript prerequisite",
  );

  const brokenProbeStatus = {
    ...status,
    probeError: "xcrun swift status probe failed",
    accessibilityTrusted: null,
    voiceOver: {
      ...status.voiceOver,
      running: null,
      pid: null,
      launchDate: null,
    },
  };
  assert(
    missingPrerequisites(brokenProbeStatus, l2Manifest, {
      includeTranscript: false,
    }).some(prerequisite => prerequisite.includes("working VoiceOver status probe")),
    "a broken status probe must be recorded as a concrete missing prerequisite",
  );
  assert(
    blockedReason(brokenProbeStatus, l2Manifest).includes("could not be determined"),
    "an unreadable status probe must not be reported as VoiceOver not running",
  );

  const noTranscriptStatusPath =
    "artifacts/accessibility/macos/voiceover/status-no-transcript.json";
  writeJson(join(root, noTranscriptStatusPath), status);
  const noTranscript = buildBlockedManifest({
    status,
    statusPath: noTranscriptStatusPath,
    reason:
      "VoiceOver is running, but no explicitly authorized manual transcript was supplied.",
    command: "node scripts/record-macos-voiceover-evidence.mjs --finalize --session ...",
    l2: l2Manifest,
    repoBase: root,
  });
  assert(
    noTranscript.blocked.missingPrerequisites.some(prerequisite =>
      prerequisite.includes("authorized VoiceOver transcript"),
    ),
    "a blocked finalize without a transcript must name the missing transcript",
  );
  assert.deepEqual(failuresFor(root, noTranscript, false), []);

  const revokedConsent = structuredClone(fixture.session);
  revokedConsent.consent.explicit = false;
  assert(
    validateSessionEnvelope({
      session: revokedConsent,
      status: fixture.statusEnd,
      l2: l2Manifest,
      statusStartPath: revokedConsent.statusStartPath,
      probe,
      repoBase: root,
    }).some(failure => failure.includes("explicit owner authorization")),
    "missing consent must fail session validation",
  );

  const wrongVoiceOver = structuredClone(fixture.session);
  wrongVoiceOver.voiceOver.pid = 9999;
  assert(
    validateSessionEnvelope({
      session: wrongVoiceOver,
      status: fixture.statusEnd,
      l2: l2Manifest,
      statusStartPath: wrongVoiceOver.statusStartPath,
      probe,
      repoBase: root,
    }).some(failure => failure.includes("same VoiceOver process")),
    "a changed VoiceOver process must fail session validation",
  );

  console.log("macOS VoiceOver accessibility evidence tests: ok");
} finally {
  for (const root of tempRoots) {
    if (existsSync(root)) rmSync(root, { recursive: true, force: true });
  }
}
