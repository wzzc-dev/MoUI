#!/usr/bin/env node

import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { validateEvidenceManifest } from "./validate-accessibility-foundation.mjs";

const EXPECTED_ROLES = {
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

const EXPECTED_CONTROL_TYPES = {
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

const REQUIRED_UNVERIFIED_CAPABILITIES = [
  "narrator",
  "nvda",
  "screen-reader-spoken-output",
  "uia-text-selection-pattern",
  "uia-slider-increment-decrement-pattern",
  "uia-tree-expand-collapse-select-patterns",
];

const isObject = value =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const isNonEmptyString = value =>
  typeof value === "string" && value.trim().length > 0;
const isSha256 = value =>
  typeof value === "string" && /^[a-f0-9]{64}$/i.test(value);
const isIsoTimestamp = value =>
  typeof value === "string" &&
  /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(value) &&
  !Number.isNaN(Date.parse(value));
const isBigIntString = value =>
  typeof value === "string" && /^\d+$/.test(value);
const push = (failures, path, message) => failures.push(`${path}: ${message}`);
const normalizeRequestKind = kind =>
  typeof kind === "string" && kind.startsWith("scroll_") ? "scroll" : kind;

export const validateWindowsUiaEvidence = (manifest, probe) => {
  const failures = [];
  if (!isObject(manifest)) return ["evidence: must be a JSON object"];
  if (!isObject(probe) || !Array.isArray(probe.controls)) {
    return ["probe: must be the canonical accessibility probe contract"];
  }

  failures.push(...validateEvidenceManifest(manifest, probe, false, true));

  if (manifest.level !== "L2") {
    push(failures, "evidence.level", "must be L2 for UIA client evidence");
  }
  if (manifest.backend !== "windows") {
    push(failures, "evidence.backend", "must be windows");
  }
  if (manifest.window !== probe.route) {
    push(
      failures,
      "evidence.window",
      `must be the canonical probe route ${JSON.stringify(probe.route)}`,
    );
  }
  if (manifest.result !== "passed") {
    push(failures, "evidence.result", "must be passed; a failed UIA run cannot promote Windows");
  }
  if (!Array.isArray(manifest.failures) || manifest.failures.length !== 0) {
    push(failures, "evidence.failures", "must be empty before Windows capability promotion");
  }
  if (!isNonEmptyString(manifest.host)) {
    push(failures, "evidence.host", "must identify the matching Windows host");
  }
  if (
    !isNonEmptyString(manifest.os) ||
    !/^Windows\b/i.test(manifest.os)
  ) {
    push(failures, "evidence.os", "must identify a Windows OS build");
  }
  if (!isNonEmptyString(manifest.architecture)) {
    push(failures, "evidence.architecture", "must identify the host architecture");
  }
  if (typeof manifest.commit !== "string" || !/^[0-9a-f]{7,40}$/i.test(manifest.commit)) {
    push(failures, "evidence.commit", "must be a concrete git commit");
  }

  const nativeTree = manifest.nativeTree;
  if (!isObject(nativeTree)) {
    push(failures, "evidence.nativeTree", "must be an object");
    return failures;
  }
  if (nativeTree.source !== "uia-client") {
    push(failures, "evidence.nativeTree.source", "must be uia-client");
  }
  if (nativeTree.probeSource !== "uia-client") {
    push(failures, "evidence.nativeTree.probeSource", "must record a uia-client probe");
  }
  if (nativeTree.probeResult !== "passed") {
    push(failures, "evidence.nativeTree.probeResult", "must be passed");
  }

  const contractIds = probe.controls.map(control => control.id);
  const requiredIdentifiers = Array.isArray(nativeTree.requiredIdentifiers)
    ? nativeTree.requiredIdentifiers
    : [];
  for (const id of contractIds) {
    if (!requiredIdentifiers.includes(id)) {
      push(failures, "evidence.nativeTree.requiredIdentifiers", `is missing ${id}`);
    }
  }
  if (!Array.isArray(nativeTree.missingIdentifiers) || nativeTree.missingIdentifiers.length !== 0) {
    push(failures, "evidence.nativeTree.missingIdentifiers", "must be empty");
  }
  if (!Array.isArray(nativeTree.nodes)) {
    push(failures, "evidence.nativeTree.nodes", "must be an array");
    return failures;
  }
  if (nativeTree.nodeCount !== contractIds.length) {
    push(
      failures,
      "evidence.nativeTree.nodeCount",
      `must be ${contractIds.length}, found ${nativeTree.nodeCount}`,
    );
  }

  const nodesById = new Map();
  for (const [index, node] of nativeTree.nodes.entries()) {
    const path = `evidence.nativeTree.nodes[${index}]`;
    if (!isObject(node)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (typeof node.id !== "string" || !node.id.startsWith("a11y.")) {
      push(failures, `${path}.id`, "must be a canonical a11y identifier");
      continue;
    }
    if (nodesById.has(node.id)) {
      push(failures, "evidence.nativeTree.nodes", `contains duplicate id ${node.id}`);
    }
    nodesById.set(node.id, node);
  }
  for (const control of probe.controls) {
    const node = nodesById.get(control.id);
    const path = `evidence.nativeTree.nodes.${control.id}`;
    if (!node) {
      push(failures, "evidence.nativeTree.nodes", `is missing ${control.id}`);
      continue;
    }
    if (node.role !== control.role) {
      push(failures, `${path}.role`, `must be ${control.role}`);
    }
    if (node.role !== EXPECTED_ROLES[control.id]) {
      push(failures, `${path}.role`, `must be ${EXPECTED_ROLES[control.id]}`);
    }
    if (node.controlType !== EXPECTED_CONTROL_TYPES[control.id]) {
      push(
        failures,
        `${path}.controlType`,
        `must be ${EXPECTED_CONTROL_TYPES[control.id]}, found ${node.controlType}`,
      );
    }
    if (typeof node.name !== "string") {
      push(failures, `${path}.name`, "must be recorded as a string");
    }
    if (!isObject(node.value)) {
      push(failures, `${path}.value`, "must be recorded as an object");
    }
    if (!isObject(node.state)) {
      push(failures, `${path}.state`, "must be recorded as an object");
    }
    if (!isObject(node.relations)) {
      push(failures, `${path}.relations`, "must be recorded as an object");
    }
    if (!Array.isArray(node.actions)) {
      push(failures, `${path}.actions`, "must be recorded as an array");
    }
  }

  const dialog = nativeTree.dialog;
  if (!isObject(dialog)) {
    push(failures, "evidence.nativeTree.dialog", "must observe a11y.dialog");
  } else {
    if (dialog.present !== true) {
      push(failures, "evidence.nativeTree.dialog.present", "must be true");
    }
    if (dialog.dismissed !== true) {
      push(failures, "evidence.nativeTree.dialog.dismissed", "must be dismissed by a real action");
    }
    if (dialog.isModal !== true) {
      push(failures, "evidence.nativeTree.dialog.isModal", "must be true");
    }
    if (typeof dialog.openedBy !== "string" || !dialog.openedBy.includes("InvokePattern.Invoke")) {
      push(failures, "evidence.nativeTree.dialog.openedBy", "must record the button InvokePattern action");
    }
    if (typeof dialog.dismissedBy !== "string" || !dialog.dismissedBy.includes("WindowPattern.Close")) {
      push(failures, "evidence.nativeTree.dialog.dismissedBy", "must record the dialog Close action");
    }
    if (!isObject(dialog.node) || dialog.node.controlType !== "ControlType.Window") {
      push(failures, "evidence.nativeTree.dialog.node", "must describe the observed Window control");
    }
  }

  const actions = Array.isArray(manifest.actions) ? manifest.actions : [];
  if (!Array.isArray(manifest.actions)) {
    push(failures, "evidence.actions", "must be an array");
  }
  const clientActions = actions.filter(action => isObject(action) && action.source === "uia-client");
  for (const [id, actionName] of REQUIRED_ACTIONS) {
    const matches = clientActions.filter(action =>
      action.id === id && action.action === actionName && action.result === "passed",
    );
    if (matches.length === 0) {
      push(
        failures,
        "evidence.actions",
        `is missing passed UIA action ${actionName} on ${id}`,
      );
    }
  }
  if (clientActions.length < REQUIRED_ACTIONS.length) {
    push(
      failures,
      "evidence.actions",
      `must contain at least ${REQUIRED_ACTIONS.length} native UIA actions, found ${clientActions.length}`,
    );
  }

  const requests = Array.isArray(nativeTree.runtimeActionRequests)
    ? nativeTree.runtimeActionRequests
    : [];
  const receipts = Array.isArray(nativeTree.runtimeReceipts)
    ? nativeTree.runtimeReceipts
    : [];
  const trace = Array.isArray(nativeTree.matchedActionTrace)
    ? nativeTree.matchedActionTrace
    : [];
  if (!Array.isArray(nativeTree.runtimeActionRequests)) {
    push(failures, "evidence.nativeTree.runtimeActionRequests", "must be an array");
  }
  if (!Array.isArray(nativeTree.runtimeReceipts)) {
    push(failures, "evidence.nativeTree.runtimeReceipts", "must be an array");
  }
  for (const [index, receipt] of receipts.entries()) {
    const path = `evidence.nativeTree.runtimeReceipts[${index}]`;
    if (!isObject(receipt) || receipt.result !== "passed") {
      push(failures, path, "must be a passed runtime receipt");
      continue;
    }
    if (!isBigIntString(receipt.before) || !isBigIntString(receipt.after)) {
      push(failures, path, "must carry decimal generation bounds");
    }
  }
  for (const [index, entry] of trace.entries()) {
    const path = `evidence.nativeTree.matchedActionTrace[${index}]`;
    if (!isObject(entry) || !isObject(entry.native) || !isObject(entry.request) || !isObject(entry.receipt)) {
      push(failures, path, "must contain native/request/receipt objects");
      continue;
    }
    if (entry.native.result !== "passed") {
      push(failures, `${path}.native.result`, "must be passed");
    }
    if (entry.native.id !== entry.request.id) {
      push(failures, path, "must pair the same semantic id");
    }
    if (normalizeRequestKind(entry.request.kind) !== entry.receipt.kind) {
      push(failures, path, "must pair the same runtime action kind");
    }
    if (!isBigIntString(entry.request.generation) || !isBigIntString(entry.receipt.before)) {
      push(failures, path, "must carry decimal generations");
    } else if (BigInt(entry.receipt.before) < BigInt(entry.request.generation)) {
      push(failures, path, "receipt.before must be at or after request.generation");
    }
  }
  if (trace.length < clientActions.length) {
    push(
      failures,
      "evidence.nativeTree.matchedActionTrace",
      "must pair every native UIA action with a request and receipt",
    );
  }
  if (requests.length < REQUIRED_ACTIONS.length) {
    push(
      failures,
      "evidence.nativeTree.runtimeActionRequests",
      `must contain at least ${REQUIRED_ACTIONS.length} requests`,
    );
  }

  const keyboardFocus = Array.isArray(manifest.keyboardFocus) ? manifest.keyboardFocus : [];
  if (!keyboardFocus.some(entry =>
    isObject(entry) &&
    entry.automationId === "a11y.textfield" &&
    entry.phase === "textfield-focus"
  )) {
    push(failures, "evidence.keyboardFocus", "must observe textfield focus");
  }
  const accessibilityFocus = Array.isArray(manifest.accessibilityFocus)
    ? manifest.accessibilityFocus
    : [];
  if (!accessibilityFocus.some(entry =>
    isObject(entry) && entry.phase === "dialog-open" && entry.automationId === "a11y.dialog"
  )) {
    push(failures, "evidence.accessibilityFocus", "must observe accessibility focus on a11y.dialog");
  }
  if (!accessibilityFocus.some(entry =>
    isObject(entry) && entry.phase === "checkbox-action" && entry.moved === true
  )) {
    push(failures, "evidence.accessibilityFocus", "must observe focus moving on the checkbox action");
  }

  const uiaEvents = Array.isArray(manifest.uiaEvents) ? manifest.uiaEvents : [];
  if (!Array.isArray(manifest.uiaEvents)) {
    push(failures, "evidence.uiaEvents", "must be an array of client-observed events");
  }
  for (const id of ["a11y.status", "a11y.alert"]) {
    const observed = uiaEvents.some(entry =>
      isObject(entry) &&
      entry.automationId === id &&
      typeof entry.event === "string" &&
      /Notification|LiveRegionChanged/i.test(entry.event),
    );
    if (!observed) {
      push(failures, "evidence.uiaEvents", `must observe live-region/notification event for ${id}`);
    }
  }
  if (!uiaEvents.some(entry =>
    isObject(entry) &&
    entry.automationId === "a11y.dialog" &&
    entry.event === "AutomationFocusChanged"
  )) {
    push(failures, "evidence.uiaEvents", "must observe UIA focus changed for a11y.dialog");
  }

  const announcements = Array.isArray(manifest.announcements) ? manifest.announcements : [];
  if (!announcements.some(entry =>
    isObject(entry) && typeof entry.text === "string" && entry.text.includes("Actions:")
  )) {
    push(failures, "evidence.announcements", "must observe the polite status announcement");
  }
  if (!announcements.some(entry =>
    isObject(entry) && typeof entry.text === "string" && entry.text.includes("Probe alert")
  )) {
    push(failures, "evidence.announcements", "must observe the assertive alert announcement");
  }

  if (!Array.isArray(manifest.generations) || manifest.generations.length < 2) {
    push(failures, "evidence.generations", "must contain at least two committed generations");
  }
  if (!Array.isArray(manifest.semanticsCommits) || manifest.semanticsCommits.length < 2) {
    push(failures, "evidence.semanticsCommits", "must contain at least two semantics commits");
  } else {
    const kinds = new Set(manifest.semanticsCommits.map(commit => commit.kind));
    if (!kinds.has("full") || !kinds.has("delta")) {
      push(failures, "evidence.semanticsCommits", "must include both full and delta commits");
    }
  }

  const environment = manifest.environment;
  if (!isObject(environment)) {
    push(failures, "evidence.environment", "must be an object");
  } else {
    if (environment.uiaClient !== "System.Windows.Automation") {
      push(failures, "evidence.environment.uiaClient", "must identify the real UIA client");
    }
    if (!isNonEmptyString(environment.windowsBuild)) {
      push(failures, "evidence.environment.windowsBuild", "must record the Windows build");
    }
    if (environment.interactive !== true) {
      push(failures, "evidence.environment.interactive", "must run in an interactive session");
    }
    if (!Number.isInteger(environment.session) || environment.session <= 0) {
      push(failures, "evidence.environment.session", "must be a non-zero Windows session");
    }
  }

  const provenance = manifest.provenance;
  if (!isObject(provenance)) {
    push(failures, "evidence.provenance", "must record matching-host evidence provenance");
  } else {
    if (provenance.kind !== "matching-host-artifact") {
      push(failures, "evidence.provenance.kind", "must be matching-host-artifact");
    }
    if (provenance.host !== manifest.host) {
      push(failures, "evidence.provenance.host", "must match evidence.host");
    }
    if (provenance.os !== manifest.os) {
      push(failures, "evidence.provenance.os", "must match evidence.os");
    }
    if (provenance.commit !== manifest.commit) {
      push(failures, "evidence.provenance.commit", "must match evidence.commit");
    }
    if (!isNonEmptyString(provenance.command)) {
      push(failures, "evidence.provenance.command", "must record the exact run command");
    }
    if (provenance.worktreeClean !== true) {
      push(failures, "evidence.provenance.worktreeClean", "must be true");
    }
    if (!isIsoTimestamp(provenance.observedAt)) {
      push(failures, "evidence.provenance.observedAt", "must be a UTC timestamp");
    }
    if (!isSha256(provenance.probeSha256)) {
      push(failures, "evidence.provenance.probeSha256", "must be a SHA-256 hash");
    }
    if (!isSha256(provenance.appLogSha256)) {
      push(failures, "evidence.provenance.appLogSha256", "must be a SHA-256 hash");
    }
  }

  if (!Array.isArray(manifest.artifacts) || manifest.artifacts.length < 2) {
    push(failures, "evidence.artifacts", "must include the UIA probe and app log artifacts");
  } else {
    for (const [index, artifact] of manifest.artifacts.entries()) {
      const path = `evidence.artifacts[${index}]`;
      if (!isObject(artifact)) {
        push(failures, path, "must be an object");
        continue;
      }
      if (
        typeof artifact.path !== "string" ||
        !artifact.path.startsWith("artifacts/accessibility/windows/")
      ) {
        push(failures, `${path}.path`, "must stay under artifacts/accessibility/windows/");
      }
      if (!isSha256(artifact.sha256)) {
        push(failures, `${path}.sha256`, "must be a SHA-256 hash");
      }
    }
  }

  const unverified = Array.isArray(manifest.unverifiedCapabilities)
    ? manifest.unverifiedCapabilities
    : [];
  for (const capability of REQUIRED_UNVERIFIED_CAPABILITIES) {
    if (!unverified.includes(capability)) {
      push(
        failures,
        "evidence.unverifiedCapabilities",
        `must retain unverified capability ${capability}`,
      );
    }
  }

  return failures;
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-windows-uia-accessibility-evidence.mjs " +
    "--manifest PATH [--probe PATH]",
  );
};

const main = () => {
  let manifestPath = "";
  let probePath = "checks/accessibility-probe.json";
  const args = process.argv.slice(2);
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (arg === "--manifest" || arg === "--probe") {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a path`);
      if (arg === "--manifest") manifestPath = resolve(value);
      if (arg === "--probe") probePath = resolve(value);
      index += 1;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  if (!manifestPath) {
    usage();
    process.exit(2);
  }
  const manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
  const probe = JSON.parse(readFileSync(probePath, "utf8"));
  const failures = validateWindowsUiaEvidence(manifest, probe);
  if (failures.length > 0) {
    console.error("Windows UIA accessibility evidence validation failed:");
    for (const failure of failures) console.error(`- ${failure}`);
    process.exit(1);
  }
  console.log(
    `Windows UIA accessibility evidence passed (${manifest.nativeTree.nodeCount} nodes, ` +
    `${manifest.actions.filter(action => action.source === "uia-client").length} actions).`,
  );
};

if (process.argv[1] &&
    pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  try {
    main();
  } catch (error) {
    console.error(error.message);
    process.exit(2);
  }
}
