#!/usr/bin/env node

import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

const repoRoot = resolve(new URL("..", import.meta.url).pathname);

export const LINUX_EVIDENCE_ACTIONS = [
  ["a11y.button", "activate"],
  ["a11y.checkbox", "activate"],
  ["a11y.slider", "increment"],
  ["a11y.slider", "decrement"],
  ["a11y.slider", "set_numeric_value"],
  ["a11y.textfield", "focus"],
  ["a11y.textfield", "set_text"],
  ["a11y.textfield", "set_selection"],
  ["a11y.textfield", "submit"],
  ["a11y.dialog", "dismiss"],
  ["a11y.tree", "select"],
  ["a11y.tree", "expand"],
  ["a11y.tree", "collapse"],
  ["a11y.scroll", "scroll"],
];

export const LINUX_CANONICAL_IDS = [
  "a11y.button",
  "a11y.checkbox",
  "a11y.slider",
  "a11y.textfield",
  "a11y.dialog",
  "a11y.tree",
  "a11y.grid",
  "a11y.scroll",
  "a11y.status",
  "a11y.alert",
  "a11y.image",
  "a11y.separator",
];

export const LINUX_UNVERIFIED_BOUNDARIES = [
  "physical-desktop-session",
  "screen-reader-navigation",
  "spoken-output",
  "keyboard-focus-traversal",
  "libatspi-action-cache",
  "vulkan-gpu",
];

const isObject = value =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const isString = value => typeof value === "string" && value.length > 0;
const isSha256 = value => typeof value === "string" && /^[a-f0-9]{64}$/.test(value);

const push = (failures, path, message) => failures.push(`${path}: ${message}`);

export const parseAppEvidenceLog = text => {
  const document = {
    busAttached: false,
    busName: "",
    embedded: false,
    generations: new Set(),
    semanticsCommits: [],
    requests: [],
    receipts: [],
    rejected: [],
    focus: [],
    announcements: [],
    lifecycle: [],
  };
  for (const line of String(text ?? "").split(/\r?\n/)) {
    const body = line.replace(/^.*?moui-a11y\s+/, "");
    const bus = body.match(/^bus status=attached(?: name=([^ ]+))?$/);
    if (body !== line && bus) {
      document.busAttached = true;
      document.busName = bus[1] ?? "";
    }
    if (body !== line && body === "embed status=embedded") document.embedded = true;
    const commit = body.match(
      /^commit kind=(full|delta) generation=(\d+) nodes=(\d+) removed=(\d+) announcements=(\d+)$/,
    );
    if (commit) {
      document.generations.add(commit[2]);
      document.semanticsCommits.push({
        kind: commit[1],
        generation: commit[2],
        nodeCount: Number(commit[3]),
        removedCount: Number(commit[4]),
        announcementCount: Number(commit[5]),
      });
    }
    const request = body.match(
      /^action-request id=(a11y\.[a-z0-9_.-]+) node=(\d+) generation=(\d+) kind=([a-z0-9_]+) value=(.*)$/,
    );
    if (request) {
      document.requests.push({
        id: request[1],
        nodeId: request[2],
        generation: request[3],
        kind: request[4],
        value: request[5],
      });
    }
    const receipt = body.match(
      /^action-receipt node=(\d+) kind=([a-z0-9_]+) before=(\d+) after=(\d+) pending=(true|false)$/,
    );
    if (receipt) {
      document.generations.add(receipt[3]);
      document.generations.add(receipt[4]);
      document.receipts.push({
        nodeId: receipt[1],
        kind: receipt[2],
        before: receipt[3],
        after: receipt[4],
        pending: receipt[5] === "true",
      });
    }
    const rejected = body.match(/^action-rejected node=(\d+) kind=([a-z0-9_]+) error=(.*)$/);
    if (rejected) {
      document.rejected.push({
        nodeId: rejected[1],
        kind: rejected[2],
        error: rejected[3],
      });
    }
    const focus = body.match(
      /^focus generation=(\d+) previous=(\d+) current=(\d+) semantic=(\d+)$/,
    );
    if (focus) {
      document.focus.push({
        generation: focus[1],
        previous: focus[2],
        current: focus[3],
        semantic: focus[4],
      });
    }
    const announcement = body.match(
      /^announcement node=(\d+) live=(polite|assertive) atomic=(true|false) text=(.*)$/,
    );
    if (announcement) {
      document.announcements.push({
        nodeId: announcement[1],
        live: announcement[2],
        atomic: announcement[3] === "true",
        text: announcement[4],
      });
    }
    const lifecycle = body.match(/^lifecycle window=(\d+) status=(\w+) nodes_removed=(\d+)$/);
    if (lifecycle) {
      document.lifecycle.push({
        windowId: lifecycle[1],
        status: lifecycle[2],
        nodesRemoved: Number(lifecycle[3]),
      });
    }
  }
  return {
    ...document,
    generations: [...document.generations].sort((a, b) => BigInt(a) < BigInt(b) ? -1 : 1),
  };
};

const controlRole = control => control?.canonicalRole ?? control?.role ?? "";

const expectedControlAction = (id, action) =>
  id === "a11y.scroll" && action === "scroll" ? "scroll_forward" : action;

const matchActions = (actions, parsed, controls) => {
  const failures = [];
  const matchedRequests = new Set();
  const matchedReceipts = new Set();
  for (const action of actions) {
    const runtimeKinds = action.kind === "scroll"
      ? ["scroll", "scroll_forward"]
      : [action.kind];
    const request = parsed.requests.find(candidate =>
      candidate.id === action.id &&
      runtimeKinds.includes(candidate.kind) &&
      !matchedRequests.has(candidate),
    );
    if (!request) {
      failures.push(`runtime action request missing: ${action.id} ${action.kind}`);
      continue;
    }
    matchedRequests.add(request);
    const observedNodeId = controls?.[action.id]?.nodeId;
    if (!isString(observedNodeId) || request.nodeId !== observedNodeId) {
      failures.push(
        `runtime action node mismatch: ${action.id} ${action.kind} ` +
        `(${request.nodeId} != ${observedNodeId || "<missing>"})`,
      );
      continue;
    }
    const receipt = parsed.receipts.find(candidate =>
      candidate.nodeId === request.nodeId &&
      runtimeKinds.includes(candidate.kind) &&
      candidate.pending &&
      Number(candidate.before) >= Number(request.generation) &&
      !matchedReceipts.has(candidate),
    );
    if (!receipt) {
      failures.push(`runtime action receipt missing or stale: ${action.id} ${action.kind}`);
      continue;
    }
    if (Number(receipt.after) < Number(receipt.before)) {
      failures.push(`runtime action receipt moved backwards: ${action.id} ${action.kind}`);
    }
    matchedReceipts.add(receipt);
  }
  return failures;
};

const validateArtifacts = (provenance, artifactContents, failures) => {
  if (!isObject(provenance) || !Array.isArray(provenance.artifacts) ||
      provenance.artifacts.length < 3) {
    push(failures, "provenance.artifacts", "must contain probe, cleanup, and app log hashes");
    return;
  }
  const seen = new Set();
  for (const [index, artifact] of provenance.artifacts.entries()) {
    const path = `provenance.artifacts[${index}]`;
    if (!isObject(artifact)) {
      push(failures, path, "must be an object");
      continue;
    }
    if (typeof artifact.path !== "string" || !artifact.path.startsWith("artifacts/accessibility/linux/")) {
      push(failures, `${path}.path`, "must be under artifacts/accessibility/linux/");
    } else if (seen.has(artifact.path)) {
      push(failures, path, `contains duplicate path ${artifact.path}`);
    } else {
      seen.add(artifact.path);
    }
    if (!isSha256(artifact.sha256)) push(failures, `${path}.sha256`, "must be a sha256 hex digest");
    if (!Number.isInteger(artifact.bytes) || artifact.bytes <= 0) {
      push(failures, `${path}.bytes`, "must be a positive integer");
    }
    if (artifactContents && typeof artifact.path === "string") {
      const content = artifactContents[artifact.path];
      if (content === undefined) {
        push(failures, `${path}.path`, "artifact file is missing");
      } else {
        const actual = createHash("sha256").update(content).digest("hex");
        if (actual !== artifact.sha256) {
          push(failures, `${path}.sha256`, "does not match the recorded artifact");
        }
        const bytes = Buffer.byteLength(content);
        if (bytes !== artifact.bytes) {
          push(failures, `${path}.bytes`, `does not match the recorded artifact (${bytes})`);
        }
      }
    }
  }
  for (const required of ["probe.json", "cleanup.json", "showcase.log"]) {
    if (![...seen].some(path => path.endsWith(required))) {
      push(failures, "provenance.artifacts", `is missing ${required}`);
    }
  }
};

export const validateLinuxAccessibilityEvidence = (
  manifest,
  {
    probeDocument,
    cleanupDocument,
    appLogText,
    probeCatalog,
    expectedCommit,
    expectedHost,
    expectedOs,
    expectedArchitecture,
    artifactContents,
  } = {},
) => {
  const failures = [];
  if (!isObject(manifest)) return ["evidence: must be an object"];

  const requiredStrings = ["commit", "host", "os", "architecture", "window", "backend"];
  for (const field of requiredStrings) {
    if (!isString(manifest[field])) push(failures, `evidence.${field}`, "must be a non-empty string");
  }
  if (manifest.level !== "L2") push(failures, "evidence.level", "must be L2 for AT-SPI client evidence");
  if (manifest.window !== "showcase/accessibility-probe") {
    push(failures, "evidence.window", "must identify showcase/accessibility-probe");
  }
  if (manifest.backend !== "linux") push(failures, "evidence.backend", "must be linux");
  if (manifest.result !== "passed") push(failures, "evidence.result", "must be passed");
  if (!Array.isArray(manifest.failures) || manifest.failures.length > 0) {
    push(failures, "evidence.failures", "must be an empty array");
  }
  if (expectedCommit && manifest.commit !== expectedCommit) {
    push(failures, "evidence.commit", `must match the matching-host commit ${expectedCommit}`);
  }
  if (expectedHost && manifest.host !== expectedHost) {
    push(failures, "evidence.host", `must match the matching host ${expectedHost}`);
  }
  if (expectedOs && manifest.os !== expectedOs) {
    push(failures, "evidence.os", `must match the matching host OS ${expectedOs}`);
  }
  if (expectedArchitecture && manifest.architecture !== expectedArchitecture) {
    push(
      failures,
      "evidence.architecture",
      `must match the matching host architecture ${expectedArchitecture}`,
    );
  }

  if (!Array.isArray(manifest.generations) || manifest.generations.length < 2) {
    push(failures, "evidence.generations", "must contain at least two committed generations");
  }
  if (!Array.isArray(manifest.semanticsCommits) || manifest.semanticsCommits.length < 2) {
    push(failures, "evidence.semanticsCommits", "must contain at least two semantics commits");
  }

  if (!isObject(manifest.nativeTree)) {
    push(failures, "evidence.nativeTree", "must be an object");
  } else {
    if (manifest.nativeTree.source !== "at-spi-client") {
      push(failures, "evidence.nativeTree.source", "must be at-spi-client");
    }
    if (!Number.isInteger(manifest.nativeTree.nodeCount) || manifest.nativeTree.nodeCount <= 0) {
      push(failures, "evidence.nativeTree.nodeCount", "must be a positive integer");
    }
    if (JSON.stringify(manifest.nativeTree.requiredIdentifiers) !==
        JSON.stringify(LINUX_CANONICAL_IDS)) {
      push(failures, "evidence.nativeTree.requiredIdentifiers", "must list all canonical Probe IDs");
    }
    if (!Array.isArray(manifest.nativeTree.missingIdentifiers) ||
        manifest.nativeTree.missingIdentifiers.length > 0) {
      push(failures, "evidence.nativeTree.missingIdentifiers", "must be empty");
    }
    if (JSON.stringify(manifest.nativeTree.observedIdentifiers) !==
        JSON.stringify(LINUX_CANONICAL_IDS)) {
      push(failures, "evidence.nativeTree.observedIdentifiers", "must list all canonical Probe IDs");
    }
  }

  if (!Array.isArray(manifest.actions)) {
    push(failures, "evidence.actions", "must be an array");
  } else {
    const observed = new Set(manifest.actions.map(action => `${action.id}/${action.kind}`));
    for (const [id, kind] of LINUX_EVIDENCE_ACTIONS) {
      if (!observed.has(`${id}/${kind}`)) {
        push(failures, "evidence.actions", `is missing ${id} ${kind}`);
      }
    }
    for (const [index, action] of manifest.actions.entries()) {
      if (!isObject(action) || action.result !== "passed" || action.source !== "at-spi-client") {
        push(failures, `evidence.actions[${index}]`, "must be a passed at-spi-client action");
      }
      if (action.advertised !== true) {
        push(failures, `evidence.actions[${index}].advertised`, "must be true");
      }
    }
  }
  if (!Array.isArray(manifest.accessibilityFocus) || manifest.accessibilityFocus.length === 0) {
    push(failures, "evidence.accessibilityFocus", "must contain observed focus changes");
  }
  if (!Array.isArray(manifest.keyboardFocus)) {
    push(failures, "evidence.keyboardFocus", "must be an array");
  }
  if (!Array.isArray(manifest.announcements) || manifest.announcements.length < 2) {
    push(failures, "evidence.announcements", "must contain polite and assertive announcements");
  } else {
    const live = new Set(manifest.announcements.map(item => item.live));
    if (!live.has("polite") || !live.has("assertive")) {
      push(failures, "evidence.announcements", "must include polite and assertive live regions");
    }
  }
  if (!Array.isArray(manifest.unverifiedCapabilities)) {
    push(failures, "evidence.unverifiedCapabilities", "must be an array");
  } else {
    for (const boundary of LINUX_UNVERIFIED_BOUNDARIES) {
      if (!manifest.unverifiedCapabilities.includes(boundary)) {
        push(failures, "evidence.unverifiedCapabilities", `is missing ${boundary}`);
      }
    }
  }
  if (!isObject(manifest.environment)) {
    push(failures, "evidence.environment", "must be an object");
  } else {
    const environment = manifest.environment;
    if (environment.sessionBus !== "isolated dbus-run-session") {
      push(failures, "evidence.environment.sessionBus", "must be an isolated dbus-run-session");
    }
    if (environment.accessibilityBus !== "org.a11y.Bus") {
      push(failures, "evidence.environment.accessibilityBus", "must be org.a11y.Bus");
    }
    if (environment.displayMode !== "weston-headless") {
      push(failures, "evidence.environment.displayMode", "must be weston-headless");
    }
    if (environment.physicalDisplay !== false) {
      push(failures, "evidence.environment.physicalDisplay", "must be false");
    }
    if (environment.hostname !== manifest.host) {
      push(failures, "evidence.environment.hostname", "must match evidence.host");
    }
    if (typeof environment.libatspiVersion !== "string" ||
        !/^2\.\d+/.test(environment.libatspiVersion)) {
      push(failures, "evidence.environment.libatspiVersion", "must record libatspi 2.x");
    }
  }

  if (!isObject(manifest.provenance)) {
    push(failures, "evidence.provenance", "must be an object");
  } else {
    if (manifest.provenance.kind !== "matching-host") {
      push(failures, "evidence.provenance.kind", "must be matching-host");
    }
    if (!isString(manifest.provenance.command)) {
      push(failures, "evidence.provenance.command", "must record the evidence command");
    } else if (!manifest.provenance.command.startsWith(
      "dbus-run-session -- node scripts/record-linux-accessibility-evidence.mjs",
    ) || !manifest.provenance.command.includes("--require-passed")) {
      push(
        failures,
        "evidence.provenance.command",
        "must use the isolated strict recorder command",
      );
    }
    if (!isString(manifest.provenance.recordedAt)) {
      push(failures, "evidence.provenance.recordedAt", "must record a timestamp");
    }
    if (manifest.provenance.commit !== manifest.commit) {
      push(failures, "evidence.provenance.commit", "must match evidence.commit");
    }
    if (manifest.provenance.host !== manifest.host) {
      push(failures, "evidence.provenance.host", "must match evidence.host");
    }
    validateArtifacts(manifest.provenance, artifactContents, failures);
  }

  if (!isObject(probeDocument)) {
    push(failures, "probe", "must be an object");
  } else {
    if (probeDocument.result !== "passed") push(failures, "probe.result", "must be passed");
    if (!Array.isArray(probeDocument.failures) || probeDocument.failures.length > 0) {
      push(failures, "probe.failures", "must be empty");
    }
    if (probeDocument.client !== "direct-gdbus-atspi") {
      push(failures, "probe.client", "must be a direct-gdbus-atspi client");
    }
    if (!isObject(probeDocument.environment)) {
      push(failures, "probe.environment", "must be an object");
    } else {
      if (probeDocument.environment.accessibilityBus !== "org.a11y.Bus") {
        push(failures, "probe.environment.accessibilityBus", "must be org.a11y.Bus");
      }
      if (!isString(probeDocument.environment.accessibilityBusAddress)) {
        push(failures, "probe.environment.accessibilityBusAddress", "must record the bus address");
      }
      if (probeDocument.environment.hostname !== manifest.host) {
        push(
          failures,
          "probe.environment.hostname",
          `must match evidence.host ${manifest.host}`,
        );
      }
    }
    const initial = probeDocument.snapshots?.initial;
    const final = probeDocument.snapshots?.final;
    if (!isObject(initial) || !Number.isInteger(initial.nodeCount) || initial.nodeCount <= 0) {
      push(failures, "probe.snapshots.initial", "must record a non-empty initial tree");
    }
    if (!isObject(final) || !Number.isInteger(final.nodeCount) || final.nodeCount <= 0) {
      push(failures, "probe.snapshots.final", "must record a non-empty final tree");
    }
    if (isObject(manifest.nativeTree) && isObject(final) &&
        manifest.nativeTree.nodeCount !== final.nodeCount) {
      push(
        failures,
        "evidence.nativeTree.nodeCount",
        "must match the final AT-SPI tree node count",
      );
    }
    const initialIds = new Set(initial?.semanticIds ?? []);
    const finalIds = new Set(final?.semanticIds ?? []);
    for (const id of LINUX_CANONICAL_IDS) {
      if (id === "a11y.dialog") continue;
      if (!initialIds.has(id)) push(failures, "probe.snapshots.initial", `is missing ${id}`);
      if (!finalIds.has(id)) push(failures, "probe.snapshots.final", `is missing ${id}`);
    }
    if (initialIds.has("a11y.dialog")) {
      push(failures, "probe.snapshots.initial", "must not contain a11y.dialog before opening");
    }
    if (finalIds.has("a11y.dialog")) {
      push(failures, "probe.snapshots.final", "must not contain a11y.dialog after dismissal");
    }
    const dialog = probeDocument.dialog;
    if (!isObject(dialog) || dialog.observed !== true || dialog.dismissed !== true) {
      push(failures, "probe.dialog", "must be opened and dismissed");
    } else {
      if (dialog.role !== "dialog") push(failures, "probe.dialog.role", "must be dialog");
      if (!dialog.states?.modal) push(failures, "probe.dialog.states.modal", "must be true");
      if (!Array.isArray(dialog.actions) || !dialog.actions.includes("dismiss")) {
        push(failures, "probe.dialog.actions", "must advertise dismiss");
      }
    }
    if (!Array.isArray(probeDocument.actions)) {
      push(failures, "probe.actions", "must be an array");
    } else {
      for (const [id, kind] of LINUX_EVIDENCE_ACTIONS) {
        const action = probeDocument.actions.find(item => item.id === id && item.kind === kind);
        if (!action) push(failures, "probe.actions", `is missing ${id} ${kind}`);
        else if (action.result !== "passed") push(failures, "probe.actions", `${id} ${kind} did not pass`);
      }
    }
    const signalSummary = probeDocument.signalSummary;
    if (!isObject(signalSummary) || signalSummary.textChanged < 2 ||
        signalSummary.focus < 1 || signalSummary.polite < 1 || signalSummary.assertive < 1) {
      push(failures, "probe.signalSummary", "must record focus and polite/assertive live signals");
    }
    if (!isObject(probeDocument.controls)) {
      push(failures, "probe.controls", "must be an object");
    } else {
      for (const control of probeCatalog?.controls ?? []) {
        const observed = probeDocument.controls[control.id];
        if (!isObject(observed)) {
          push(failures, "probe.controls", `is missing ${control.id}`);
          continue;
        }
        const canonical = controlRole(observed);
        if (canonical !== control.role) {
          push(
            failures,
            `probe.controls.${control.id}.canonicalRole`,
            `is ${JSON.stringify(canonical)}, expected ${control.role}`,
          );
        }
        if (!Array.isArray(observed.actions)) {
          push(failures, `probe.controls.${control.id}.actions`, "must be an array");
        }
        if (!isObject(observed.states)) {
          push(failures, `probe.controls.${control.id}.states`, "must record an object");
        }
        if (!Array.isArray(observed.relations)) {
          push(failures, `probe.controls.${control.id}.relations`, "must record an array");
        }
        if (!isObject(observed.attributes)) {
          push(failures, `probe.controls.${control.id}.attributes`, "must record an object");
        }
        for (const expectedAction of control.actions ?? []) {
          const actionName = expectedControlAction(control.id, expectedAction);
          if (!observed.actions?.includes(actionName)) {
            push(
              failures,
              `probe.controls.${control.id}.actions`,
              `is missing ${actionName}`,
            );
          }
        }
        for (const field of control.requiredFields ?? []) {
          if (field === "label" && control.id !== "a11y.separator" &&
              !isString(observed.name)) {
            push(failures, `probe.controls.${control.id}.name`, "must record a label");
          }
          if (field === "checked" && observed.states?.checkable !== true) {
            push(
              failures,
              `probe.controls.${control.id}.states.checkable`,
              "must be true",
            );
          }
          if (field === "numeric" &&
              (!isObject(observed.value) ||
               !Number.isFinite(observed.value.current) ||
               !Number.isFinite(observed.value.minimum) ||
               !Number.isFinite(observed.value.maximum) ||
               !Number.isFinite(observed.value.increment))) {
            push(failures, `probe.controls.${control.id}.value`, "must record numeric value");
          }
          if (field === "text" &&
              (!isObject(observed.text) || !isString(observed.text.content))) {
            push(failures, `probe.controls.${control.id}.text`, "must record text content");
          }
          if (field === "modal" && observed.states?.modal !== true) {
            push(failures, `probe.controls.${control.id}.states.modal`, "must be true");
          }
          if (field === "collection") {
            const rowCount = Number(observed.attributes?.["row-count"]);
            const columnCount = Number(observed.attributes?.["column-count"]);
            const setSize = Number(observed.attributes?.["set-size"]);
            if (!(rowCount > 0 || columnCount > 0 || setSize > 0)) {
              push(
                failures,
                `probe.controls.${control.id}.attributes`,
                "must record collection size",
              );
            }
          }
          if (field === "live" &&
              !["polite", "assertive"].includes(observed.attributes?.live)) {
            push(
              failures,
              `probe.controls.${control.id}.attributes.live`,
              "must be polite or assertive",
            );
          }
        }
      }
    }
  }

  if (!isObject(cleanupDocument)) {
    push(failures, "cleanup", "must be an object");
  } else {
    if (cleanupDocument.result !== "passed") push(failures, "cleanup.result", "must be passed");
    if (cleanupDocument.appPresent !== false) {
      push(failures, "cleanup.appPresent", "must be false after shutdown");
    }
    if (!Array.isArray(cleanupDocument.failures) || cleanupDocument.failures.length > 0) {
      push(failures, "cleanup.failures", "must be empty");
    }
  }

  const parsed = parseAppEvidenceLog(appLogText);
  if (!parsed.busAttached) push(failures, "appLog", "is missing moui-a11y bus status=attached");
  if (!isString(parsed.busName)) {
    push(failures, "appLog.busName", "is missing the launched AT-SPI bus name");
  }
  if (probeDocument?.app?.busName !== parsed.busName) {
    push(
      failures,
      "probe.app.busName",
      `must match the launched app bus name ${parsed.busName || "<missing>"}`,
    );
  }
  if (manifest.nativeTree?.appBusName !== parsed.busName) {
    push(
      failures,
      "evidence.nativeTree.appBusName",
      `must match the launched app bus name ${parsed.busName || "<missing>"}`,
    );
  }
  if (!parsed.embedded) push(failures, "appLog", "is missing moui-a11y embed status=embedded");
  if (parsed.semanticsCommits.length < 2) {
    push(failures, "appLog.semanticsCommits", "must record at least two full/delta commits");
  }
  if (parsed.generations.length < 2) {
    push(failures, "appLog.generations", "must record at least two generations");
  }
  if (parsed.rejected.length > 0) {
    push(failures, "appLog.actionRejected", `contains ${parsed.rejected.length} rejected actions`);
  }
  if (parsed.focus.length === 0) push(failures, "appLog.focus", "must record a focus change");
  const runtimeFocus = manifest.accessibilityFocus?.filter(
    item => item?.source === "runtime",
  ) ?? [];
  for (const observed of parsed.focus) {
    if (!runtimeFocus.some(item =>
      item.generation === observed.generation &&
      item.previous === observed.previous &&
      item.current === observed.current &&
      item.semantic === observed.semantic)) {
      push(
        failures,
        "evidence.accessibilityFocus",
        `is missing runtime focus generation ${observed.generation}`,
      );
    }
  }
  const polite = parsed.announcements.filter(item => item.live === "polite").length;
  const assertive = parsed.announcements.filter(item => item.live === "assertive").length;
  if (polite === 0 || assertive === 0) {
    push(failures, "appLog.announcements", "must record polite and assertive announcements");
  }
  if (JSON.stringify(manifest.announcements) !== JSON.stringify(parsed.announcements)) {
    push(failures, "evidence.announcements", "must match the runtime evidence log");
  }
  if (parsed.lifecycle.length === 0 ||
      !parsed.lifecycle.some(item => item.status === "disposed" && item.nodesRemoved > 0)) {
    push(failures, "appLog.lifecycle", "must record disposed nodes_removed > 0");
  }
  if (manifest.result === "passed") {
    failures.push(...matchActions(manifest.actions ?? [], parsed, probeDocument?.controls));
    if (JSON.stringify(manifest.generations) !== JSON.stringify(parsed.generations)) {
      push(failures, "evidence.generations", "must match the runtime evidence log");
    }
    if (JSON.stringify(manifest.semanticsCommits) !==
        JSON.stringify(parsed.semanticsCommits)) {
      push(failures, "evidence.semanticsCommits", "must match the runtime evidence log");
    }
  }
  return failures;
};

const readJson = path => JSON.parse(readFileSync(resolve(path), "utf8"));

const shellText = (command, args) =>
  execFileSync(command, args, { encoding: "utf8" }).trim();

const currentOs = () => {
  const content = readFileSync("/etc/os-release", "utf8");
  return content.split(/\r?\n/).find(line => line.startsWith("PRETTY_NAME="))
    ?.replace(/^PRETTY_NAME=/, "").replace(/^"|"$/g, "") ?? "Linux";
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-linux-accessibility-evidence.mjs " +
    "[--manifest PATH] [--probe-json PATH] [--cleanup-json PATH] [--app-log PATH] " +
    "[--probe-catalog PATH] [--expected-commit SHA] [--expected-host HOST] " +
    "[--expected-os OS] [--expected-architecture ARCH]",
  );
};

const parseArgs = args => {
  const root = "artifacts/accessibility/linux";
  const options = {
    manifest: `${root}/manifest.json`,
    probeJson: `${root}/probe.json`,
    cleanupJson: `${root}/cleanup.json`,
    appLog: `${root}/showcase.log`,
    probeCatalog: "checks/accessibility-probe.json",
    expectedCommit: "",
    expectedHost: "",
    expectedOs: "",
    expectedArchitecture: "",
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if ([
      "--manifest", "--probe-json", "--cleanup-json", "--app-log", "--probe-catalog",
      "--expected-commit", "--expected-host", "--expected-os", "--expected-architecture",
    ].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--manifest") options.manifest = value;
      if (arg === "--probe-json") options.probeJson = value;
      if (arg === "--cleanup-json") options.cleanupJson = value;
      if (arg === "--app-log") options.appLog = value;
      if (arg === "--probe-catalog") options.probeCatalog = value;
      if (arg === "--expected-commit") options.expectedCommit = value;
      if (arg === "--expected-host") options.expectedHost = value;
      if (arg === "--expected-os") options.expectedOs = value;
      if (arg === "--expected-architecture") options.expectedArchitecture = value;
      index += 1;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  return options;
};

const main = () => {
  let options;
  try {
    options = parseArgs(process.argv.slice(2));
  } catch (error) {
    console.error(error.message);
    usage();
    process.exit(2);
  }
  options.expectedCommit ||= shellText("git", ["rev-parse", "HEAD"]);
  options.expectedHost ||= shellText("uname", ["-n"]);
  options.expectedOs ||= currentOs();
  options.expectedArchitecture ||= shellText("uname", ["-m"]);

  const artifactContents = {};
  const manifest = readJson(options.manifest);
  const paths = [
    options.probeJson,
    options.cleanupJson,
    options.appLog,
    ...(manifest?.provenance?.artifacts ?? []).map(artifact => artifact.path),
  ];
  for (const path of paths) {
    const relative = resolve(path).replace(`${repoRoot}/`, "");
    artifactContents[relative] = readFileSync(resolve(path));
  }
  const failures = validateLinuxAccessibilityEvidence(manifest, {
    probeDocument: readJson(options.probeJson),
    cleanupDocument: readJson(options.cleanupJson),
    appLogText: readFileSync(resolve(options.appLog), "utf8"),
    probeCatalog: readJson(options.probeCatalog),
    expectedCommit: options.expectedCommit,
    expectedHost: options.expectedHost,
    expectedOs: options.expectedOs,
    expectedArchitecture: options.expectedArchitecture,
    artifactContents,
  });
  if (failures.length > 0) {
    console.error("Linux AT-SPI accessibility evidence validation failed:");
    for (const failure of failures) console.error(`- ${failure}`);
    process.exit(1);
  }
  console.log("Linux AT-SPI accessibility evidence validation passed.");
};

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main();
}
