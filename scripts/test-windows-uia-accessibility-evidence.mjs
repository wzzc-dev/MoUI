#!/usr/bin/env node

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { validateWindowsUiaEvidence } from "./validate-windows-uia-accessibility-evidence.mjs";

const readJson = path => JSON.parse(readFileSync(path, "utf8"));
const clone = value => structuredClone(value);
const probe = readJson("checks/accessibility-probe.json");

const CONTROL_TYPES = {
  "a11y.button": "ControlType.Button",
  "a11y.checkbox": "ControlType.CheckBox",
  "a11y.slider": "ControlType.Slider",
  "a11y.textfield": "ControlType.Edit",
  "a11y.dialog": "ControlType.Window",
  "a11y.tree": "ControlType.Tree",
  "a11y.grid": "ControlType.DataGrid",
  "a11y.scroll": "ControlType.Pane",
  "a11y.status": "ControlType.Text",
  "a11y.alert": "ControlType.Text",
  "a11y.image": "ControlType.Image",
  "a11y.separator": "ControlType.Separator",
};

const REQUIRED_ACTIONS = [
  ["a11y.button", "activate"],
  ["a11y.dialog", "dismiss"],
  ["a11y.checkbox", "activate"],
  ["a11y.slider", "set_numeric_value"],
  ["a11y.textfield", "focus"],
  ["a11y.textfield", "set_text"],
  ["a11y.textfield", "submit"],
  ["a11y.scroll", "scroll"],
];

const UNVERIFIED = [
  "narrator",
  "nvda",
  "screen-reader-spoken-output",
  "uia-text-selection-pattern",
  "uia-slider-increment-decrement-pattern",
  "uia-tree-expand-collapse-select-patterns",
];

const sha256 = character => character.repeat(64);
const commit = "0123456789abcdef0123456789abcdef01234567";
const host = "MATCHING-WINDOWS-HOST";
const os = "Windows 10.0.26300.0";

const passingManifest = () => {
  const nodes = probe.controls.map(control => ({
    id: control.id,
    automationId: control.id,
    name: control.id,
    role: control.role,
    controlType: CONTROL_TYPES[control.id],
    className: "",
    frameworkId: "",
    value: {},
    state: { enabled: true, offscreen: false },
    relations: { parent: { automationId: "", controlType: "ControlType.Pane" }, children: [] },
    actions: [],
  }));

  const nativeActions = REQUIRED_ACTIONS.map(([id, action], index) => ({
    phase: `phase-${index}`,
    id,
    action,
    detail: `UIA ${action}`,
    result: "passed",
    source: "uia-client",
  }));
  const requests = REQUIRED_ACTIONS.map(([id, action], index) => ({
    id,
    nodeId: String(100 + index),
    generation: String(index + 1),
    kind: action === "scroll" ? "scroll_down" : action,
    value: action === "set_text" ? "native UIA probe" : "",
  }));
  const receipts = REQUIRED_ACTIONS.map(([_id, action], index) => ({
    nodeId: String(100 + index),
    kind: action,
    before: String(index + 1),
    after: String(index + 2),
    pending: true,
    result: "passed",
  }));
  const matchedActionTrace = nativeActions.map((native, index) => ({
    native,
    request: requests[index],
    receipt: receipts[index],
  }));

  return {
    level: "L2",
    commit,
    host,
    os,
    architecture: "x86_64",
    window: probe.route,
    backend: "windows",
    generations: ["1", "2", "3"],
    semanticsCommits: [
      { kind: "full", generation: "1", root: "1", nodeCount: 30, removedCount: 0, announcementCount: 0 },
      { kind: "delta", generation: "2", root: "2", nodeCount: 1, removedCount: 0, announcementCount: 1 },
    ],
    nativeTree: {
      source: "uia-client",
      probeSource: "uia-client",
      probeResult: "passed",
      requiredIdentifiers: probe.controls.map(control => control.id),
      missingIdentifiers: [],
      nodes,
      nodeCount: nodes.length,
      runtimeActionRequests: requests,
      runtimeReceipts: receipts,
      matchedActionTrace,
      dialog: {
        present: true,
        dismissed: true,
        isModal: true,
        openedBy: "a11y.button.InvokePattern.Invoke",
        dismissedBy: "a11y.dialog.WindowPattern.Close",
        node: { id: "a11y.dialog", controlType: "ControlType.Window" },
      },
    },
    actions: [
      ...nativeActions,
      ...receipts.map(receipt => ({ ...receipt, source: "runtime-receipt" })),
    ],
    keyboardFocus: [
      { phase: "textfield-focus", automationId: "a11y.textfield", controlType: "ControlType.Edit" },
    ],
    accessibilityFocus: [
      { phase: "dialog-open", automationId: "a11y.dialog", controlType: "ControlType.Window" },
      { phase: "checkbox-action", moved: true },
    ],
    announcements: [
      { nodeId: "25", generation: "4", live: "polite", text: "Actions: 1" },
      { nodeId: "26", generation: "4", live: "assertive", text: "Probe alert" },
    ],
    uiaEvents: [
      {
        source: "focus",
        event: "AutomationFocusChanged",
        automationId: "a11y.dialog",
      },
      {
        source: "Notification",
        event: "AutomationElementIdentifiers.NotificationEvent",
        automationId: "a11y.status",
      },
      {
        source: "LiveRegionChanged",
        event: "AutomationElementIdentifiers.LiveRegionChangedEvent",
        automationId: "a11y.alert",
      },
    ],
    environment: {
      uiaClient: "System.Windows.Automation",
      windowsBuild: "10.0.26300.0",
      interactive: true,
      session: 1,
    },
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
      observedAt: "2026-12-05T16:41:02.4849943Z",
      command: "powershell -File scripts/windows-accessibility-evidence.ps1",
      probe: "artifacts/accessibility/windows/uia-probe.json",
      appLog: "artifacts/accessibility/windows/showcase.stderr.log",
      probeSha256: sha256("a"),
      appLogSha256: sha256("b"),
    },
    artifacts: [
      { kind: "uia-client-probe", path: "artifacts/accessibility/windows/uia-probe.json", sha256: sha256("a") },
      { kind: "showcase-app-log", path: "artifacts/accessibility/windows/showcase.stderr.log", sha256: sha256("b") },
    ],
  };
};

const failuresFor = mutate => {
  const manifest = passingManifest();
  mutate(manifest, probe);
  return validateWindowsUiaEvidence(manifest, probe);
};
const expectFailure = (label, mutate, expected) => {
  const failures = failuresFor(mutate);
  assert(
    failures.some(failure => failure.includes(expected)),
    `${label} must fail closed (${expected}); got ${JSON.stringify(failures)}`,
  );
};

assert.deepEqual(validateWindowsUiaEvidence(passingManifest(), probe), []);

expectFailure("missing UIA tree node", manifest => {
  manifest.nativeTree.nodes.pop();
  manifest.nativeTree.nodeCount -= 1;
}, "is missing a11y.separator");

expectFailure("mismatched UIA role", manifest => {
  manifest.nativeTree.nodes[0].role = "link";
}, ".role: must be button");

expectFailure("mismatched UIA control type", manifest => {
  manifest.nativeTree.nodes[0].controlType = "ControlType.Hyperlink";
}, "ControlType.Button");

expectFailure("missing native UIA action", manifest => {
  manifest.actions = manifest.actions.filter(action =>
    !(action.source === "uia-client" && action.action === "submit"),
  );
}, "submit");

expectFailure("failed native UIA action", manifest => {
  manifest.actions.find(action => action.source === "uia-client").result = "failed";
}, "must contain only passed native-client actions");

expectFailure("missing keyboard focus", manifest => {
  manifest.keyboardFocus = [];
}, "must observe textfield focus");

expectFailure("missing accessibility focus", manifest => {
  manifest.accessibilityFocus = [];
}, "must observe accessibility focus");

expectFailure("dialog not dismissed", manifest => {
  manifest.nativeTree.dialog.dismissed = false;
}, "must be dismissed by a real action");

expectFailure("dialog not opened through Invoke", manifest => {
  manifest.nativeTree.dialog.openedBy = "fabricated";
}, "must record the button InvokePattern action");

expectFailure("mismatched host", manifest => {
  manifest.host = "OTHER-HOST";
}, "must match evidence.host");

expectFailure("missing commit", manifest => {
  manifest.commit = "";
}, "must be a concrete git commit");

expectFailure("mismatched commit provenance", manifest => {
  manifest.provenance.commit = "fedcba9876543210fedcba9876543210fedcba98";
}, "must match evidence.commit");

expectFailure("non-matching-host provenance", manifest => {
  manifest.provenance.kind = "github-actions";
}, "must be matching-host-artifact");

expectFailure("fabricated native source", manifest => {
  manifest.nativeTree.source = "accesskit";
}, "must be uia-client");

expectFailure("wrong evidence level", manifest => {
  manifest.level = "L1";
}, "must be L2");

expectFailure("failed evidence result", manifest => {
  manifest.result = "failed";
}, "must be passed");

expectFailure("receipt predates request", manifest => {
  manifest.nativeTree.matchedActionTrace[0].receipt.before = "0";
}, "receipt.before must be at or after request.generation");

expectFailure("missing live-region event", manifest => {
  manifest.uiaEvents = manifest.uiaEvents.filter(event => event.automationId !== "a11y.alert");
}, "must observe live-region/notification event for a11y.alert");

expectFailure("missing dialog focus event", manifest => {
  manifest.uiaEvents = manifest.uiaEvents.filter(event => event.automationId !== "a11y.dialog");
}, "must observe UIA focus changed for a11y.dialog");

expectFailure("missing unverified boundary", manifest => {
  manifest.unverifiedCapabilities = manifest.unverifiedCapabilities.filter(
    capability => capability !== "uia-tree-expand-collapse-select-patterns",
  );
}, "must retain unverified capability uia-tree-expand-collapse-select-patterns");

console.log("Windows UIA accessibility evidence validator tests passed.");
