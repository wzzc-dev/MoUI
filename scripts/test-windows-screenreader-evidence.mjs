#!/usr/bin/env node

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  isPlaceholderSpeech,
  parseNvdaSpeakingLines,
  speechMatchesIdentifier,
} from "./windows-nvda-speech-log.mjs";
import { validateWindowsScreenReaderEvidence } from "./validate-windows-screenreader-evidence.mjs";

const readJson = path => JSON.parse(readFileSync(path, "utf8"));
const probe = readJson("checks/accessibility-probe.json");
const sha = character => character.repeat(64);
const commit = "0123456789abcdef0123456789abcdef01234567";
const host = "LAPTOP-9MQ4MLTN";
const os = "Windows 10.0.26300.0";
const startedAt = "2026-12-06T12:00:00.000Z";
const endedAt = "2026-12-06T12:05:00.000Z";

const ROLES = {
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

const NAMES = {
  "a11y.button": "Open probe dialog",
  "a11y.checkbox": "Enable feature",
  "a11y.slider": "Coverage",
  "a11y.textfield": "Probe text",
  "a11y.dialog": "Probe dialog",
  "a11y.tree": "Project tree",
  "a11y.grid": "Responsive grid",
  "a11y.scroll": "Probe scroll area",
  "a11y.status": "Actions: 0",
  "a11y.alert": "Probe alert",
  "a11y.image": "MoonBit logo",
  "a11y.separator": "Probe separator",
};

const SPEECH = {
  "a11y.button": "Open probe dialog 按钮",
  "a11y.checkbox": "Enable feature 复选框 已选中",
  "a11y.slider": "Coverage 滑块 1",
  "a11y.textfield": "Probe text 编辑框 mobile-service-probe",
  "a11y.dialog": "Probe dialog 窗口",
  "a11y.tree": "Project tree 树视图 已折叠",
  "a11y.grid": "Responsive grid 数据网格",
  "a11y.scroll": "Scrollable content",
  "a11y.status": "Actions: 0",
  "a11y.alert": "Probe alert",
  "a11y.image": "MoonBit logo 图形",
};

const UNVERIFIED = [
  "narrator",
  "narrator-spoken-output",
  "nvda-speech-viewer-screenshot",
  "screen-reader-exhaustive-controls-and-states",
  "screen-reader-keyboard-only-parity",
  "screen-reader-future-windows-builds",
];

const passingManifest = () => {
  const nodes = probe.controls.map(control => ({
    id: control.id,
    role: ROLES[control.id],
    name: NAMES[control.id],
    value: control.id === "a11y.textfield" ? { value: "mobile-service-probe" } : {},
  }));
  const navigable = probe.screenReaderCoverage.navigable;
  let logLine = 100;
  const navigation = navigable.map((identifier, index) => ({
    sequence: index + 1,
    at: `2026-12-06T12:0${index % 5}:${String(10 + index).padStart(2, "0")}.000Z`,
    action: "NVDA+numpad3",
    identifier,
    role: ROLES[identifier],
    focusTraversal: "probe window -> next flattened object",
    result: "observed",
  }));
  const observations = navigation.map(event => ({
    sequence: event.sequence,
    navigationSequence: event.sequence,
    identifier: event.identifier,
    at: event.at,
    text: SPEECH[event.identifier],
    source: "nvda-speech-log",
    logLine: (logLine += 2),
    logTime: `12:0${event.sequence % 5}:${String(10 + event.sequence).padStart(2, "0")}.000`,
    result: "observed",
  }));
  return {
    level: "L3",
    commit,
    host,
    os,
    architecture: "x86_64",
    window: probe.route,
    backend: "windows",
    screenReader: "NVDA",
    screenReaderActive: true,
    timestamp: endedAt,
    command: "powershell -File scripts/windows-screenreader-evidence.ps1",
    screenReaderSession: {
      reader: "NVDA",
      mode: "owner-authorized-assisted",
      app: "MoUI Showcase",
      route: probe.route,
      startedAt,
      endedAt,
      nvdaPid: 4321,
      nvdaVersion: "2026.3",
      nvdaInstallPath: "C:\\Program Files\\NVDA",
      nvdaLanguage: "zh-CN",
      nvdaLogPath: "artifacts/accessibility/windows/screenreader/runs/test/nvda.log",
      captureSession: 1,
      interactive: true,
      driveMethod: "uia-focus-plus-nvda-object-navigation",
      command: "nvda_noUIAccess.exe -l 10 -f nvda.log -m -d",
    },
    permissions: {
      accessibilityTrusted: true,
      automationUsed: true,
      nvdaRunningAtBegin: true,
      nvdaRunningAtEnd: true,
    },
    nativeTree: {
      source: "uia-client",
      nodeCount: nodes.length,
      nodes,
    },
    navigation,
    spokenOutput: observations.map(observation => observation.text),
    spokenOutputObservations: observations,
    structuralEvidence: [
      {
        identifier: "a11y.separator",
        nativeRole: "separator",
        label: "Probe separator",
        navigable: false,
        reason: "Decorative separator is outside linear screen-reader navigation in the Probe.",
        result: "observed",
      },
    ],
    result: "passed",
    failures: [],
    unverifiedCapabilities: [...UNVERIFIED],
    provenance: {
      kind: "matching-host-artifact",
      host,
      os,
      architecture: "x86_64",
      commit,
      worktreeClean: true,
      observedAt: endedAt,
      command: "powershell -File scripts/windows-screenreader-evidence.ps1",
      nvdaLogPath: "artifacts/accessibility/windows/screenreader/runs/test/nvda.log",
      sessionPath: "artifacts/accessibility/windows/screenreader/runs/test/session.json",
      l2ManifestPath: "artifacts/accessibility/windows/manifest.json",
      nvdaLogSha256: sha("a"),
      sessionSha256: sha("b"),
      l2ManifestSha256: sha("c"),
    },
    artifacts: [
      {
        kind: "windows-nvda-speech-log",
        path: "artifacts/accessibility/windows/screenreader/runs/test/nvda.log",
        sha256: sha("a"),
      },
      {
        kind: "windows-screenreader-session",
        path: "artifacts/accessibility/windows/screenreader/runs/test/session.json",
        sha256: sha("b"),
      },
      {
        kind: "windows-uia-l2-manifest",
        path: "artifacts/accessibility/windows/manifest.json",
        sha256: sha("c"),
      },
    ],
  };
};

const blockedManifest = () => ({
  level: "L3",
  commit,
  host,
  os,
  architecture: "x86_64",
  window: probe.route,
  backend: "windows",
  screenReader: "NVDA",
  screenReaderActive: false,
  timestamp: endedAt,
  command: "powershell -File scripts/windows-screenreader-evidence.ps1",
  navigation: [],
  spokenOutput: [],
  spokenOutputObservations: [],
  structuralEvidence: [],
  result: "blocked",
  blocked: {
    reason: "No real NVDA screen-reader session ran in the interactive desktop session.",
    observedAt: endedAt,
    host,
    readerState: { installed: true, running: false, interactive: false, session: 0 },
    missingPrerequisites: [
      "interactive Windows session with a desktop",
      "NVDA launched with debug speech logging",
      "a real Probe navigation session",
    ],
    command: "node scripts/record-windows-screenreader-evidence.mjs --write-blocked",
    runbook: "scripts/windows-screenreader-evidence.md",
  },
});

const failuresFor = (manifest, options = {}) =>
  validateWindowsScreenReaderEvidence(manifest, probe, options);
const expectFailure = (label, mutate, expected, options = {}) => {
  const manifest = passingManifest();
  mutate(manifest);
  const failures = failuresFor(manifest, options);
  assert(
    failures.some(failure => failure.includes(expected)),
    `${label} must fail closed (${expected}); got ${JSON.stringify(failures)}`,
  );
};

assert.deepEqual(failuresFor(passingManifest()), []);
assert.deepEqual(failuresFor(blockedManifest()), []);
assert.deepEqual(
  failuresFor(blockedManifest(), { requirePassed: true })
    .filter(failure => failure.includes("must be passed")),
  ["evidence.result: must be passed when screen-reader evidence is required"],
);

expectFailure("wrong level", manifest => { manifest.level = "L2"; }, "must be L3");
expectFailure("wrong reader", manifest => { manifest.screenReader = "Narrator"; }, "must be NVDA");
expectFailure("missing NVDA version", manifest => {
  manifest.screenReaderSession.nvdaVersion = "";
}, "must identify the NVDA version");
expectFailure("missing NVDA PID", manifest => {
  manifest.screenReaderSession.nvdaPid = 0;
}, "must identify the observed NVDA process");
expectFailure("session 0 capture", manifest => {
  manifest.screenReaderSession.captureSession = 0;
}, "must be a non-zero Windows session");
expectFailure("speech attributed to SAPI", manifest => {
  manifest.spokenOutputObservations[0].source = "sapi";
}, "nvda-speech-log");
expectFailure("missing log line", manifest => {
  manifest.spokenOutputObservations[0].logLine = 0;
}, "point at the NVDA debug log line");
expectFailure("placeholder speech", manifest => {
  manifest.spokenOutputObservations[0].text = "TBD";
}, "not a placeholder");
expectFailure("speech not matching control", manifest => {
  manifest.spokenOutputObservations[0].text = "something unrelated";
}, "must contain the Probe label");
expectFailure("dialog matched to button speech", manifest => {
  const dialog = manifest.spokenOutputObservations
    .find(observation => observation.identifier === "a11y.dialog");
  dialog.text = "Open probe dialog 按钮";
}, "must contain the Probe label");
expectFailure("missing navigation", manifest => {
  manifest.navigation = manifest.navigation.filter(event => event.identifier !== "a11y.tree");
}, "is missing observed navigation for a11y.tree");
expectFailure("missing speech observation", manifest => {
  manifest.spokenOutputObservations = manifest.spokenOutputObservations
    .filter(observation => observation.identifier !== "a11y.grid");
}, "is missing speech for navigation");
expectFailure("separator recorded as navigation", manifest => {
  manifest.navigation.push({
    sequence: manifest.navigation.length + 1,
    at: endedAt,
    action: "NVDA+numpad3",
    identifier: "a11y.separator",
    role: "separator",
    focusTraversal: "probe window -> separator",
    result: "observed",
  });
}, "structural evidence and must not be navigation");
expectFailure("missing structural separator", manifest => {
  manifest.structuralEvidence = [];
}, "is missing a11y.separator");
expectFailure("separator label mismatch", manifest => {
  manifest.structuralEvidence[0].label = "invented label";
}, "does not match the native UIA name/value");
expectFailure("missing artifact kind", manifest => {
  manifest.artifacts = manifest.artifacts
    .filter(artifact => artifact.kind !== "windows-nvda-speech-log");
}, "must match the windows-nvda-speech-log artifact path");
expectFailure("provenance host mismatch", manifest => {
  manifest.provenance.host = "OTHER-HOST";
}, "must match evidence.host");
expectFailure("dirty worktree", manifest => {
  manifest.provenance.worktreeClean = false;
}, "must be true");
expectFailure("missing unverified boundary", manifest => {
  manifest.unverifiedCapabilities = manifest.unverifiedCapabilities
    .filter(capability => capability !== "narrator");
}, "must retain unverified capability narrator");
expectFailure("failed evidence cannot pass", manifest => {
  manifest.result = "failed";
}, "must be passed when screen-reader evidence is required", { requirePassed: true });

const blockedWithSpeech = blockedManifest();
blockedWithSpeech.spokenOutput.push("fabricated");
assert(failuresFor(blockedWithSpeech).length > 0);

const blockedNoPrereqs = blockedManifest();
blockedNoPrereqs.blocked.missingPrerequisites = [];
assert(failuresFor(blockedNoPrereqs).some(failure => failure.includes("missingPrerequisites")));

const log = [
  "IO - speech.speech.speak (20:20:43.709) - MainThread (10184):",
  "Speaking [LangChangeCommand ('zh_CN'), 'Open probe dialog', '按钮', CancellableSpeech (still valid)]",
  "DEBUG - speech.speech.speak (20:20:44.001) - MainThread (10184):",
  "Speaking [LangChangeCommand ('zh_CN'), 'Probe dialog', '窗口', CancellableSpeech (still valid)]",
].join("\n");
const parsed = parseNvdaSpeakingLines(log);
assert.equal(parsed.length, 2);
assert.equal(parsed[0].lineNumber, 2);
assert.equal(parsed[0].time, "20:20:43.709");
assert.equal(parsed[0].text, "Open probe dialog 按钮");
assert.equal(parsed[1].text, "Probe dialog 窗口");
assert.equal(speechMatchesIdentifier(parsed[0].text, "a11y.button"), true);
assert.equal(speechMatchesIdentifier(parsed[0].text, "a11y.dialog"), false);
assert.equal(speechMatchesIdentifier(parsed[1].text, "a11y.dialog"), true);
assert.equal(isPlaceholderSpeech("TBD"), true);
assert.equal(isPlaceholderSpeech("Open probe dialog"), false);

console.log("Windows screen-reader L3 evidence validator tests passed.");
