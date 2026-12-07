#!/usr/bin/env node

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  narratorSpeechToUtc,
  parseNarratorEtlXml,
  speechMatchesIdentifier,
} from "./windows-narrator-speech-log.mjs";
import { validateWindowsNarratorEvidence } from "./validate-windows-narrator-evidence.mjs";

const probe = JSON.parse(readFileSync("checks/accessibility-probe.json", "utf8"));
const sha = character => character.repeat(64);
const commit = "0123456789abcdef0123456789abcdef01234567";
const host = "LAPTOP-9MQ4MLTN";
const os = "Windows 10.0.26300.0";
const startedAt = "2026-12-07T12:00:00.000Z";
const endedAt = "2026-12-07T12:05:00.000Z";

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
  "a11y.button": "Open probe dialog, 按钮",
  "a11y.checkbox": "Enable feature 复选框 已选中",
  "a11y.slider": "Coverage, 滑块, 66%",
  "a11y.textfield": "Probe text, 编辑, mobile-service-probe",
  "a11y.dialog": "Probe dialog 对话框",
  "a11y.tree": "Project tree 树, 2 的 1, README, 按钮",
  "a11y.grid": "Responsive grid 数据网格",
  "a11y.scroll": "Probe scroll area, 窗格",
  "a11y.status": "Actions: 0",
  "a11y.alert": "Probe alert",
  "a11y.image": "MoonBit logo, 图像",
  "a11y.separator": "Probe separator, 分隔符",
};

const UNVERIFIED = [
  "narrator-exhaustive-controls-and-states",
  "narrator-keyboard-only-parity",
  "narrator-braille",
  "narrator-future-windows-builds",
  "narrator-speech-viewer-screenshot",
];

const etwTimeFor = index =>
  `2026-12-07T11:34:${String(10 + index).padStart(2, "0")}.${String(index).padStart(7, "0")}+07:59`;

const baseManifest = () => {
  const nodes = probe.controls.map(control => ({
    id: control.id,
    role: ROLES[control.id],
    name: NAMES[control.id],
    value: control.id === "a11y.textfield" ? { value: "mobile-service-probe" } : {},
  }));
  const navigable = probe.screenReaderCoverage.navigable;
  const navigation = navigable.map((identifier, index) => ({
    sequence: index + 1,
    at: `2026-12-07T12:0${Math.floor(index / 60)}:${String(10 + (index % 50)).padStart(2, "0")}.000Z`,
    action: "Narrator scan + UIA focus",
    identifier,
    role: ROLES[identifier],
    focusTraversal: "probe window -> Narrator scan -> control",
    result: "observed",
  }));
  const observations = navigation.map((event, index) => ({
    sequence: index + 1,
    navigationSequence: event.sequence,
    identifier: event.identifier,
    at: event.at,
    text: SPEECH[event.identifier],
    source: "narrator-etw",
    eventIndex: 10 + index,
    etwTime: etwTimeFor(index),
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
    screenReader: "Narrator",
    screenReaderActive: true,
    timestamp: endedAt,
    command: "powershell -File scripts/windows-narrator-evidence.ps1",
    screenReaderSession: {
      reader: "Narrator",
      mode: "owner-authorized-assisted",
      app: "MoUI Showcase",
      route: probe.route,
      startedAt,
      endedAt,
      narratorPid: 4321,
      narratorPids: [4321],
      narratorVersion: "10.0.26300.0",
      narratorFileVersion: "10.0.26300.0",
      narratorProductVersion: "10.0.26300.0",
      narratorInstallPath: "C:\\Windows\\System32\\Narrator.exe",
      narratorLanguage: "zh-CN",
      narratorXmlPath: "artifacts/accessibility/windows/narrator/runs/test/narrator.xml",
      captureSession: 1,
      interactive: true,
      driveMethod: "uia-focus-plus-invoke-plus-narrator-scan",
      command: "powershell -File scripts/windows-narrator-evidence.ps1",
    },
    permissions: {
      accessibilityTrusted: true,
      automationUsed: true,
      narratorRunningAtBegin: true,
      narratorRunningAtEnd: true,
    },
    nativeTree: {
      source: "uia-client",
      nodeCount: nodes.length,
      nodes,
    },
    navigation,
    spokenOutput: observations.map(observation => observation.text),
    spokenOutputObservations: observations,
    structuralEvidence: [{
      identifier: "a11y.separator",
      nativeRole: "separator",
      label: "Probe separator",
      navigable: false,
      reason: "Decorative separator is outside linear screen-reader navigation in the Probe.",
      result: "observed",
      spokenText: SPEECH["a11y.separator"],
      eventIndex: 30,
      etwTime: etwTimeFor(30),
    }],
    blockedIdentifiers: [],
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
      command: "powershell -File scripts/windows-narrator-evidence.ps1",
      etlPath: "artifacts/accessibility/windows/narrator/runs/test/narrator.etl",
      narratorXmlPath: "artifacts/accessibility/windows/narrator/runs/test/narrator.xml",
      sessionPath: "artifacts/accessibility/windows/narrator/runs/test/session.json",
      l2ManifestPath: "artifacts/accessibility/windows/manifest.json",
      etlSha256: sha("a"),
      narratorXmlSha256: sha("b"),
      sessionSha256: sha("c"),
      l2ManifestSha256: sha("d"),
    },
    artifacts: [
      {
        kind: "windows-narrator-etw-trace",
        path: "artifacts/accessibility/windows/narrator/runs/test/narrator.etl",
        sha256: sha("a"),
      },
      {
        kind: "windows-narrator-etw-xml",
        path: "artifacts/accessibility/windows/narrator/runs/test/narrator.xml",
        sha256: sha("b"),
      },
      {
        kind: "windows-narrator-session",
        path: "artifacts/accessibility/windows/narrator/runs/test/session.json",
        sha256: sha("c"),
      },
      {
        kind: "windows-uia-l2-manifest",
        path: "artifacts/accessibility/windows/manifest.json",
        sha256: sha("d"),
      },
    ],
  };
};

const partialManifest = () => {
  const manifest = baseManifest();
  const gridIndex = manifest.navigation.findIndex(event => event.identifier === "a11y.grid");
  manifest.navigation.splice(gridIndex, 1);
  manifest.navigation.forEach((event, index) => {
    event.sequence = index + 1;
  });
  manifest.spokenOutputObservations =
    manifest.spokenOutputObservations.filter(observation => observation.identifier !== "a11y.grid");
  manifest.spokenOutputObservations.forEach((observation, index) => {
    observation.sequence = index + 1;
    observation.navigationSequence = manifest.navigation[index].sequence;
  });
  manifest.spokenOutput = manifest.spokenOutputObservations.map(observation => observation.text);
  manifest.blockedIdentifiers = [{
    identifier: "a11y.grid",
    result: "blocked",
    reason: "Narrator scan and find did not announce the non-focusable DataGrid container.",
    missingPrerequisite:
      "Make a11y.grid or a labeled wrapper keyboard-focusable, or expose a labeled group, so Narrator announces the grid container.",
    boundary: "This is a per-identifier blocked record and is not full canonical coverage.",
    attemptedActions: [
      "Narrator scan next (Caps+Right)",
      "Narrator scan up (Caps+Up)",
      "Narrator scan down (Caps+Down)",
      "Narrator find (Ctrl+Caps+F) for Responsive grid",
    ],
    observedSpeech: ["A1", "B1"],
    observedSpeechEvents: [
      { eventIndex: 20, etwTime: etwTimeFor(20), at: "2026-12-07T12:01:00.000Z", text: "A1" },
      { eventIndex: 21, etwTime: etwTimeFor(21), at: "2026-12-07T12:01:01.000Z", text: "B1" },
    ],
  }];
  manifest.result = "partial";
  manifest.unverifiedCapabilities.push(
    "narrator-full-navigable-coverage",
    "a11y.grid-narrator-navigation",
  );
  return manifest;
};

const sampleXml = `<?xml version="1.0" encoding="UTF-8"?>
<Events>
  <Event>
    <System>
      <EventID>5</EventID>
      <TimeCreated SystemTime="2026-12-07T11:34:14.3303475+07:59" />
      <Execution ProcessID="23392" ThreadID="9520" />
      <RenderingInfo Culture="zh-CN" />
    </System>
    <EventData>
      <Data Name="SpokenText">Open probe dialog, &#25353;&#38062;, </Data>
    </EventData>
  </Event>
  <Event>
    <System>
      <EventID>5</EventID>
      <TimeCreated SystemTime="2026-12-07T11:34:23.9285592+07:59" />
      <Execution ProcessID="23392" ThreadID="9520" />
      <RenderingInfo Culture="zh-CN" />
    </System>
    <EventData>
      <Data Name="SpokenText">Project tree &lt;say-as interpret-as="spell"&gt;&#26641;&lt;/say-as&gt;, &lt;say-as interpret-as="spell"&gt;2&lt;/say-as&gt; &#30340; &lt;say-as interpret-as="spell"&gt;1&lt;/say-as&gt;, README, &#25353;&#38062;, </Data>
    </EventData>
  </Event>
</Events>`;

const parsed = parseNarratorEtlXml(sampleXml);
assert.equal(parsed.length, 2);
assert.equal(parsed[0].eventIndex, 1);
assert.equal(parsed[0].text, "Open probe dialog, 按钮");
assert.equal(parsed[0].processId, 23392);
assert.equal(parsed[1].text, "Project tree 树, 2 的 1, README, 按钮");
assert.equal(
  narratorSpeechToUtc(parsed[0].wallTime, 480),
  "2026-12-07T03:34:14.330Z",
);
assert.equal(speechMatchesIdentifier("Open probe dialog, 按钮", "a11y.button"), true);
assert.equal(speechMatchesIdentifier("Probe dialog 对话框", "a11y.dialog"), true);
assert.equal(speechMatchesIdentifier("Open probe dialog, 按钮", "a11y.dialog"), false);
assert.equal(speechMatchesIdentifier("Responsivegrid", "a11y.grid"), false);

const passed = baseManifest();
assert.deepEqual(validateWindowsNarratorEvidence(passed, probe), []);

const partial = partialManifest();
assert.deepEqual(validateWindowsNarratorEvidence(partial, probe), []);
assert.deepEqual(
  validateWindowsNarratorEvidence(partial, probe, { requireObserved: true }),
  [],
  "partial evidence with one blocked identifier is valid observed coverage",
);
assert.ok(
  validateWindowsNarratorEvidence(partial, probe, { requirePassed: true })
    .some(failure => failure.includes("evidence.result")),
  "partial evidence must fail --require-passed",
);

const globallyBlocked = partialManifest();
globallyBlocked.result = "blocked";
assert.ok(
  validateWindowsNarratorEvidence(globallyBlocked, probe, { requireObserved: true })
    .some(failure => failure.includes("must be observed")),
  "globally blocked evidence must fail --require-observed",
);

const falselyBlocked = partialManifest();
falselyBlocked.blockedIdentifiers[0].observedSpeechEvents[0].text =
  "Responsive grid 数据网格";
falselyBlocked.blockedIdentifiers[0].observedSpeech = [
  "Responsive grid 数据网格",
  "B1",
];
assert.ok(
  validateWindowsNarratorEvidence(falselyBlocked, probe)
    .some(failure => failure.includes("must be recorded as navigation")),
  "blocked grid must fail when Narrator actually announced it",
);

const missingStructural = baseManifest();
missingStructural.structuralEvidence = [];
assert.ok(
  validateWindowsNarratorEvidence(missingStructural, probe)
    .some(failure => failure.includes("a11y.separator")),
  "separator evidence is required",
);

const wrongReader = baseManifest();
wrongReader.screenReader = "NVDA";
assert.ok(
  validateWindowsNarratorEvidence(wrongReader, probe)
    .some(failure => failure.includes("must be Narrator")),
  "NVDA cannot satisfy the Narrator gate",
);

const placeholder = baseManifest();
placeholder.spokenOutputObservations[0].text = "TODO";
placeholder.spokenOutput[0] = "TODO";
assert.ok(
  validateWindowsNarratorEvidence(placeholder, probe)
    .some(failure => failure.includes("actual spoken text")),
  "placeholder speech is rejected",
);

console.log("Windows Narrator L3 evidence tests passed.");
