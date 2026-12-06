#!/usr/bin/env node

import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, relative, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import {
  CdpSession,
  closePageTarget,
  createPageTarget,
  evaluate,
  fetchJson,
} from "./lib/web-runtime-cdp.mjs";
import { validateEvidenceManifest } from "./validate-accessibility-foundation.mjs";
import {
  sha256File,
  WEB_ACCESSIBILITY_MATRIX_SOURCE,
  normalizeChromeAccessibilityNode,
  validateWebAccessibilityCanonicalNodes,
  validateWebAccessibilityDialog,
  webAccessibilityDialogId,
  webAccessibilityInitialIds,
} from "./lib/web-accessibility-tree.mjs";
import { runSafariWebAccessibilityProbe } from "./lib/web-safari-accessibility.mjs";
import {
  inferBrowserIdentity,
  splitBrowserProduct,
} from "./lib/web-browser-identity.mjs";

const repoRoot = resolve(new URL("..", import.meta.url).pathname);
const probe = JSON.parse(readFileSync(resolve(repoRoot, "checks/accessibility-probe.json"), "utf8"));
const CHROMIUM_CDP_BROWSERS = new Set(["chrome", "edge"]);
const BROWSER_META = {
  chrome: {
    label: "Google Chrome",
    runtimeLabel: "Chrome",
    engineDistinctRole: "reference-engine",
    manifest: "artifacts/accessibility/web/manifest.json",
    axArtifact: "artifacts/accessibility/web/chrome-ax.json",
    reproduceCommand: "sh scripts/web-accessibility-probe.sh",
  },
  edge: {
    label: "Microsoft Edge",
    runtimeLabel: "Edge",
    engineDistinctRole: "same-engine-product",
    manifest: "artifacts/accessibility/web/edge-manifest.json",
    axArtifact: "artifacts/accessibility/web/edge-ax.json",
    reproduceCommand: "sh scripts/web-edge-accessibility-probe.sh",
  },
  safari: {
    label: "Safari / WebKit",
    engineDistinctRole: "distinct-engine",
    manifest: "artifacts/accessibility/web/safari-manifest.json",
    axArtifact: "artifacts/accessibility/web/safari-ax.json",
    reproduceCommand: "sh scripts/web-safari-accessibility-probe.sh",
  },
};
const stableIds = probe.controls.map(control => control.id);
const expectedRoles = new Map([
  ["a11y.button", "button"],
  ["a11y.checkbox", "checkbox"],
  ["a11y.slider", "slider"],
  ["a11y.textfield", "textbox"],
  ["a11y.dialog", "dialog"],
  ["a11y.tree", "tree"],
  ["a11y.grid", "grid"],
  ["a11y.scroll", "region"],
  ["a11y.status", "status"],
  ["a11y.alert", "alert"],
  ["a11y.image", "image"],
  ["a11y.separator", "separator"],
]);

const args = process.argv.slice(2);
const options = {
  browser: "chrome",
  baseUrl: "",
  cdpUrl: "",
  webdriverUrl: "",
  safariPid: 0,
  manifest: "",
  axArtifact: "",
  timeoutMs: 20000,
  requirePassed: false,
  reproduceCommand: "",
  updateMatrix: false,
};
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if ([
    "--browser", "--base-url", "--cdp-url", "--webdriver-url", "--safari-pid",
    "--manifest", "--ax-artifact", "--timeout-ms", "--reproduce-command",
  ].includes(arg)) {
    const value = args[index + 1];
    if (!value) throw new Error(`${arg} requires a value`);
    if (arg === "--browser") options.browser = value;
    if (arg === "--base-url") options.baseUrl = value.replace(/\/+$/, "");
    if (arg === "--cdp-url") options.cdpUrl = value.replace(/\/+$/, "");
    if (arg === "--webdriver-url") options.webdriverUrl = value.replace(/\/+$/, "");
    if (arg === "--safari-pid") options.safariPid = Number(value);
    if (arg === "--manifest") options.manifest = resolve(repoRoot, value);
    if (arg === "--ax-artifact") options.axArtifact = resolve(repoRoot, value);
    if (arg === "--timeout-ms") options.timeoutMs = Number(value);
    if (arg === "--reproduce-command") options.reproduceCommand = value;
    index += 1;
  } else if (arg === "--require-passed") {
    options.requirePassed = true;
  } else if (arg === "--update-matrix") {
    options.updateMatrix = true;
  } else if (arg === "--help" || arg === "-h") {
    console.error(
      "Usage: node scripts/record-web-accessibility-evidence.mjs " +
      "--browser <chrome|edge|safari> --base-url URL " +
      "[--cdp-url URL | --webdriver-url URL --safari-pid PID] " +
      "[--manifest PATH] [--ax-artifact PATH] [--timeout-ms N] " +
      "[--reproduce-command CMD] [--update-matrix] [--require-passed]",
    );
    process.exit(0);
  } else {
    throw new Error(`unknown argument: ${arg}`);
  }
}
if (!new Set(["chrome", "edge", "safari"]).has(options.browser)) {
  throw new Error("--browser must be chrome, edge, or safari");
}
if (!/^http:\/\/(127\.0\.0\.1|localhost):\d+$/.test(options.baseUrl)) {
  throw new Error("--base-url must be a local HTTP URL");
}
if (CHROMIUM_CDP_BROWSERS.has(options.browser) &&
    !/^http:\/\/(127\.0\.0\.1|localhost):\d+$/.test(options.cdpUrl)) {
  throw new Error(`--cdp-url must be a local HTTP URL for ${options.browser}`);
}
if (options.browser === "safari" &&
    !/^http:\/\/(127\.0\.0\.1|localhost):\d+$/.test(options.webdriverUrl)) {
  throw new Error("--webdriver-url must be a local HTTP URL for Safari");
}
if (!Number.isFinite(options.timeoutMs) || options.timeoutMs <= 0) {
  throw new Error("--timeout-ms must be positive");
}
if (options.browser === "safari" && options.safariPid < 0) {
  throw new Error("--safari-pid must be positive when provided");
}
if (!options.manifest) {
  options.manifest = resolve(repoRoot, BROWSER_META[options.browser].manifest);
}
if (!options.axArtifact) {
  options.axArtifact = resolve(repoRoot, BROWSER_META[options.browser].axArtifact);
}
if (!options.reproduceCommand) {
  options.reproduceCommand = BROWSER_META[options.browser].reproduceCommand;
}
const isChromiumCdp = CHROMIUM_CDP_BROWSERS.has(options.browser);
const capture = probe.webAccessibilityTree.captureMethods[options.browser] ?? null;
if (isChromiumCdp && !capture) {
  throw new Error(`checks/accessibility-probe.json has no capture method for ${options.browser}`);
}

const sleep = ms => new Promise(resolvePromise => setTimeout(resolvePromise, ms));
const ensureDir = path => mkdirSync(dirname(path), { recursive: true });
const writeManifest = manifest => {
  ensureDir(options.manifest);
  writeFileSync(options.manifest, `${JSON.stringify(manifest, null, 2)}\n`);
};
const updateAccessibilityMatrix = entry => {
  const matrixPath = resolve(repoRoot, "checks/web-browser-support.json");
  const matrix = JSON.parse(readFileSync(matrixPath, "utf8"));
  const families = matrix.accessibilityTree?.families;
  if (!Array.isArray(families)) {
    throw new Error("checks/web-browser-support.json has no accessibilityTree.families");
  }
  const index = families.findIndex(item => item.family === entry.family);
  if (index < 0) {
    throw new Error(`accessibilityTree.families is missing ${entry.family}`);
  }
  families[index] = entry;
  writeFileSync(matrixPath, `${JSON.stringify(matrix, null, 2)}\n`);
  console.log(`updated checks/web-browser-support.json accessibilityTree.${entry.family}`);
};
const command = (name, commandArgs) => {
  const result = spawnSync(name, commandArgs, { cwd: repoRoot, encoding: "utf8" });
  return (result.stdout ?? "").trim() || (result.stderr ?? "").trim() || "unknown";
};
const attrMap = attributes => {
  const result = {};
  for (let index = 0; index < (attributes?.length ?? 0); index += 2) {
    result[attributes[index]] = attributes[index + 1] ?? "";
  }
  return result;
};
const propertyMap = properties => Object.fromEntries(
  (properties ?? []).map(property => [property.name, property.value?.value ?? null]),
);
const semanticSelector = id => `[data-moui-semantic-id="${id}"]`;
const presenterRouteFromLog = log => {
  if (`${log ?? ""}`.includes("WebGPU ready.")) return "browser-webgpu";
  if (`${log ?? ""}`.includes("switching to Canvas2D renderer")) return "browser-canvas2d";
  return "";
};

const pageState = async session => evaluate(session, `(() => {
  const nodes = [...document.querySelectorAll('[data-moui-semantic-id]')];
  const active = document.activeElement;
  return {
    generation: document.querySelector('.moui-semantics-layer')?.dataset?.mouiSemanticsGeneration ?? '',
    ids: nodes.map(node => node.getAttribute('data-moui-semantic-id')).filter(Boolean),
    nodeIds: Object.fromEntries(nodes.map(node => [
      node.getAttribute('data-moui-semantic-id'),
      node.getAttribute('data-moui-semantics-node-id') ?? '',
    ])),
    activeSemanticId: active?.getAttribute?.('data-moui-semantic-id') ?? '',
    activeTag: active?.tagName?.toLowerCase?.() ?? '',
    statusText: nodes.find(node => node.getAttribute('data-moui-semantic-id') === 'a11y.status')?.textContent ?? '',
    alertText: nodes.find(node => node.getAttribute('data-moui-semantic-id') === 'a11y.alert')?.textContent ?? '',
    runtimeLog: document.querySelector('#log')?.textContent ?? '',
    userAgent: navigator.userAgent,
    attributes: Object.fromEntries(nodes.map(node => [
      node.getAttribute('data-moui-semantic-id'),
      Object.fromEntries([...node.attributes].map(attribute => [attribute.name, attribute.value])),
    ])),
  };
})()`);

const waitFor = async (predicate, session, label) => {
  const deadline = Date.now() + options.timeoutMs;
  let value;
  while (Date.now() < deadline) {
    value = await predicate();
    if (value) return value;
    await sleep(120);
  }
  throw new Error(`timed out waiting for ${label}`);
};

const waitForIds = (session, ids) => waitFor(
  async () => {
    const state = await pageState(session);
    return ids.every(id => state.ids.includes(id)) ? state : undefined;
  },
  session,
  `semantic ids ${ids.join(", ")}`,
);

const observeEvents = session => evaluate(session, "globalThis.__mouiAccessibilityActionEvidence ?? []");
const observeSemantics = session => evaluate(session, "globalThis.__mouiAccessibilitySemanticsEvidence ?? []");
const waitForActionEvent = async (session, nodeId, action, startIndex) => waitFor(
  async () => (await observeEvents(session)).slice(startIndex).find(event =>
    event?.name === "accessibility_action" &&
    `${event.node_id}` === `${nodeId}` &&
    event.action === action,
  ),
  session,
  `${action} receipt for ${nodeId}`,
);

const nativeDomTree = async (session, axNodes) => {
  const nodes = [];
  for (const axNode of axNodes) {
    if (!Number.isInteger(axNode.backendDOMNodeId)) continue;
    try {
      const described = await session.send("DOM.describeNode", {
        backendNodeId: axNode.backendDOMNodeId,
        depth: 0,
      });
      const attributes = attrMap(described.node?.attributes);
      const semanticId = attributes["data-moui-semantic-id"];
      if (!semanticId) continue;
      nodes.push({
        semanticId,
        role: axNode.role?.value ?? "",
        name: axNode.name?.value ?? "",
        value: axNode.value?.value ?? null,
        properties: propertyMap(axNode.properties),
        attributes,
        backendDOMNodeId: axNode.backendDOMNodeId,
      });
    } catch (_) {
      // AX nodes can disappear between tree and DOM queries during a commit.
    }
  }
  return nodes;
};

const collectRawTree = async session => {
  const tree = await session.send("Accessibility.getFullAXTree");
  const rawNodes = tree.nodes ?? [];
  return {
    source: capture.platformQuery,
    rawNodes,
    nodeCount: rawNodes.length,
  };
};

const collectTree = async (session, requiredIds = []) => {
  const deadline = Date.now() + options.timeoutMs;
  let lastTree = {
    source: capture.platformQuery,
    rawNodes: [],
    nodes: [],
    nodeCount: 0,
  };
  while (Date.now() < deadline) {
    const tree = await collectRawTree(session);
    if (tree.rawNodes.length > 0) {
      lastTree = { ...tree, nodes: await nativeDomTree(session, tree.rawNodes) };
      if (requiredIds.length === 0 ||
          requiredIds.every(id => lastTree.nodes.some(node => node.semanticId === id))) {
        return lastTree;
      }
    } else {
      lastTree = { ...tree, nodes: [] };
    }
    await sleep(150);
  }
  throw new Error(
    requiredIds.length > 0
      ? `timed out waiting for AX nodes ${requiredIds.join(", ")}`
      : `timed out waiting for the ${BROWSER_META[options.browser].runtimeLabel} accessibility tree`,
  );
};

const runAction = async (session, id, action, operation, actions, focusLog) => {
  const beforeState = await pageState(session);
  const nodeId = beforeState.nodeIds[id];
  if (!nodeId) throw new Error(`DOM node id is missing for ${id}`);
  const beforeEvents = await observeEvents(session);
  const startIndex = beforeEvents.length;
  await operation();
  const event = await waitForActionEvent(session, nodeId, action, startIndex);
  const afterState = await pageState(session);
  actions.push({
    id,
    action,
    source: `${options.browser}-cdp`,
    result: event.status === "passed" ? "passed" : "failed",
    requestGeneration: event.request_generation ?? beforeState.generation,
    before: event.before ?? "",
    after: event.after ?? "",
    pendingWork: event.pending_work ?? false,
    error: event.error ?? "",
  });
  focusLog.push({
    action,
    id,
    generation: afterState.generation,
    semanticId: afterState.activeSemanticId,
    tag: afterState.activeTag,
  });
  if (event.status !== "passed") throw new Error(`${action} for ${id} was rejected: ${event.error}`);
  return afterState;
};

const key = async (session, keyValue, code = keyValue) => {
  const virtualKeyCode = {
    Enter: 13,
    Escape: 27,
    ArrowLeft: 37,
    ArrowUp: 38,
    ArrowRight: 39,
    ArrowDown: 40,
  }[keyValue] ?? 0;
  await session.send("Input.dispatchKeyEvent", {
    type: "keyDown",
    key: keyValue,
    code,
    windowsVirtualKeyCode: virtualKeyCode,
    nativeVirtualKeyCode: virtualKeyCode,
  });
  await session.send("Input.dispatchKeyEvent", {
    type: "keyUp",
    key: keyValue,
    code,
    windowsVirtualKeyCode: virtualKeyCode,
    nativeVirtualKeyCode: virtualKeyCode,
  });
};
const focus = session => evaluate(session, "document.activeElement?.blur();");
const focusSemantic = (session, id) => evaluate(session, `document.querySelector(${JSON.stringify(semanticSelector(id))})?.focus()`);
const clickSemantic = (session, id) => evaluate(session, `document.querySelector(${JSON.stringify(semanticSelector(id))})?.click()`);
const activateSemantic = async (session, id) => {
  await focusSemantic(session, id);
  const state = await pageState(session);
  if (state.activeSemanticId !== id) {
    throw new Error(`semantic button ${id} did not receive focus before activation`);
  }
  await key(session, "Enter");
};

const main = async () => {
  const browserMeta = BROWSER_META[options.browser];
  const common = {
    level: "L2",
    commit: command("git", ["rev-parse", "HEAD"]),
    host: command("uname", ["-n"]),
    os: `${process.platform} ${command("uname", ["-r"])}`,
    architecture: command("uname", ["-m"]),
    window: "showcase/accessibility-probe",
    backend: "web",
    generations: [],
    nativeTree: { source: capture.platformQuery, requiredIdentifiers: stableIds, missingIdentifiers: [], nodes: [], nodeCount: 0 },
    semanticsCommits: [],
    actions: [],
    keyboardFocus: [],
    accessibilityFocus: [],
    announcements: [],
    environment: {},
    result: "failed",
    failures: [],
    unverifiedCapabilities: ["voiceover", "narrator", "orca"],
  };
  if (!options.baseUrl || !options.cdpUrl) throw new Error("CDP arguments are required");
  const dialogId = webAccessibilityDialogId(probe);
  const initialIds = webAccessibilityInitialIds(probe);
  let target;
  let session;
  try {
    const version = await fetchJson(`${options.cdpUrl}/json/version`);
    const browserProduct = splitBrowserProduct(version.Browser ?? "unknown");
    target = await createPageTarget(options.cdpUrl);
    session = new CdpSession(target.webSocketDebuggerUrl, options.timeoutMs);
    await session.connect();
    for (const domain of ["Page", "Runtime", "DOM"]) await session.send(`${domain}.enable`);
    await session.send("Page.navigate", {
      url: `${options.baseUrl}/examples/showcase/web_wasm/index.html?section=accessibility-probe&debug=1&observation=${Date.now()}`,
    });
    await waitForIds(session, initialIds);
    await waitFor(
      async () => presenterRouteFromLog((await pageState(session)).runtimeLog),
      session,
      `${browserMeta.runtimeLabel} runtime presenter route`,
    );
    await session.send("Accessibility.enable");
    const generations = new Set();
    const focusLog = [];
    const semanticsCommits = [];
    const recordSemanticsCommits = async () => {
      const observed = await observeSemantics(session);
      while (semanticsCommits.length < observed.length) {
        const commit = observed[semanticsCommits.length];
        semanticsCommits.push({
          kind: commit.kind,
          generation: `${commit.generation}`,
          root: `${commit.root ?? ""}`,
          focused: `${commit.focused ?? ""}`,
          upsertedNodeIds: (commit.nodes ?? []).map(node => `${node.node_id}`),
          semanticIds: (commit.nodes ?? []).map(node => node.semantic_id).filter(Boolean),
          removedNodeIds: (commit.removed ?? []).map(id => `${id}`),
        });
        generations.add(`${commit.generation}`);
      }
    };
    const initial = await pageState(session);
    await recordSemanticsCommits();
    generations.add(initial.generation);
    const initialTree = await collectTree(session, initialIds);
    const initialById = new Map(initialTree.nodes.map(node => [node.semanticId, node]));
    for (const id of initialIds) {
      const node = initialById.get(id);
      if (!node) common.failures.push(`AX tree is missing ${id}`);
      else if (expectedRoles.get(id) !== node.role) common.failures.push(`${id} AX role ${node.role} != ${expectedRoles.get(id)}`);
    }
    const initialCanonicalNodes = initialIds.map(id => {
      const node = initialById.get(id);
      return node
        ? normalizeChromeAccessibilityNode(probe, node, options.browser)
        : normalizeChromeAccessibilityNode(probe, {
            semanticId: id,
            backendDOMNodeId: null,
            role: "",
            name: "",
            value: null,
            properties: [],
            actions: [],
          }, options.browser);
    });
    common.failures.push(
      ...validateWebAccessibilityCanonicalNodes(
        probe,
        options.browser,
        initialCanonicalNodes,
      ),
    );
    if (initialById.get("a11y.checkbox")?.properties?.checked !== "true") {
      common.failures.push("AX checkbox did not expose checked=true");
    }
    const sliderAttributes = initialById.get("a11y.slider")?.attributes ?? {};
    for (const [name, expected] of [["aria-valuemin", "0"], ["aria-valuemax", "1"]]) {
      if (sliderAttributes[name] !== expected) common.failures.push(`slider ${name} was not ${expected}`);
    }
    const statusAttributes = initialById.get("a11y.status")?.attributes ?? {};
    const alertAttributes = initialById.get("a11y.alert")?.attributes ?? {};
    if (statusAttributes["aria-live"] !== "polite" || statusAttributes["aria-atomic"] !== "true") common.failures.push("status live attributes are incomplete");
    if (alertAttributes["aria-live"] !== "assertive" || alertAttributes["aria-atomic"] !== "true") common.failures.push("alert live attributes are incomplete");

    await runAction(
      session,
      "a11y.button",
      "activate",
      () => activateSemantic(session, "a11y.button"),
      common.actions,
      focusLog,
    );
    const buttonAction = common.actions.at(-1);
    const modalState = await waitForIds(session, [dialogId]);
    for (const id of initialIds) {
      if (modalState.ids.includes(id)) common.failures.push(`modal semantics did not isolate background node ${id}`);
    }
    const dialogTree = await collectTree(session, [dialogId]);
    const dialog = dialogTree.nodes.find(node => node.semanticId === dialogId);
    if (!dialog) common.failures.push(`opened dialog is missing from the ${browserMeta.runtimeLabel} AX tree`);
    const dialogCanonicalNode = normalizeChromeAccessibilityNode(probe, dialog ?? {
      semanticId: dialogId,
      backendDOMNodeId: null,
      role: "",
      name: "",
      value: null,
      properties: [],
      actions: [],
    }, options.browser);
    const dialogEvidence = {
      dialogInitiallyPresent: initial.ids.includes(dialogId),
      backgroundIsolated:
        modalState.ids.length === 1 && modalState.ids[0] === dialogId,
      initialSemanticIds: initial.ids,
      afterSemanticIds: modalState.ids,
      activationTarget: probe.webAccessibilityTree.dialogActivation.target,
      activationKind: capture.activationKind,
      activationReceipt: {
        kind: "runtime-accessibility-action",
        nativeAction: "Input.dispatchKeyEvent(Enter)",
        status: buttonAction?.result ?? "failed",
        beforeGeneration: buttonAction?.before ?? "",
        afterGeneration: buttonAction?.after ?? "",
      },
      node: dialogCanonicalNode,
    };
    common.failures.push(
      ...validateWebAccessibilityDialog(probe, options.browser, dialogEvidence),
    );
    generations.add((await pageState(session)).generation);

    await runAction(session, "a11y.dialog", "dismiss", async () => {
      await focusSemantic(session, "a11y.dialog");
      await key(session, "Escape");
    }, common.actions, focusLog);
    await waitFor(
      async () => !(await pageState(session)).ids.includes("a11y.dialog"),
      session,
      "dialog removal",
    );
    const closedState = await waitForIds(session, stableIds.filter(id => id !== "a11y.dialog"));
    generations.add(closedState.generation);

    await runAction(session, "a11y.checkbox", "activate", () => clickSemantic(session, "a11y.checkbox"), common.actions, focusLog);
    const checkboxTree = await collectTree(session, ["a11y.checkbox"]);
    if (checkboxTree.nodes.find(node => node.semanticId === "a11y.checkbox")?.properties?.checked !== "false") common.failures.push("checkbox action did not expose checked=false");
    await runAction(session, "a11y.slider", "increment", async () => { await focusSemantic(session, "a11y.slider"); await key(session, "ArrowRight", "ArrowRight"); }, common.actions, focusLog);
    await runAction(session, "a11y.slider", "decrement", async () => { await focusSemantic(session, "a11y.slider"); await key(session, "ArrowLeft", "ArrowLeft"); }, common.actions, focusLog);
    await runAction(session, "a11y.slider", "set-numeric-value", async () => evaluate(session, `(() => { const node = document.querySelector(${JSON.stringify(semanticSelector("a11y.slider"))}); node.focus(); node.value = "0.7"; node.dispatchEvent(new Event("input", { bubbles: true })); })()`), common.actions, focusLog);
    const sliderAfter = (await collectTree(session, ["a11y.slider"])).nodes.find(node => node.semanticId === "a11y.slider");
    if (sliderAfter?.attributes?.["aria-valuenow"] !== "0.7") common.failures.push("slider set numeric value was not reflected in AX DOM attributes");

    await runAction(session, "a11y.textfield", "focus", () => focusSemantic(session, "a11y.textfield"), common.actions, focusLog);
    await runAction(session, "a11y.textfield", "set-text", async () => {
      await evaluate(session, `(() => { const node = document.querySelector(${JSON.stringify(semanticSelector("a11y.textfield"))}); node.focus(); node.value = "agent evidence"; node.dispatchEvent(new Event("input", { bubbles: true })); })()`);
    }, common.actions, focusLog);
    await runAction(session, "a11y.textfield", "set-selection", () => evaluate(session, `(() => { const node = document.querySelector(${JSON.stringify(semanticSelector("a11y.textfield"))}); node.focus(); node.setSelectionRange(0, 5); node.dispatchEvent(new Event("select", { bubbles: true })); })()`), common.actions, focusLog);
    await runAction(session, "a11y.textfield", "submit", async () => { await focusSemantic(session, "a11y.textfield"); await key(session, "Enter"); }, common.actions, focusLog);

    const finalState = await pageState(session);
    await recordSemanticsCommits();
    const finalTree = await collectTree(session, stableIds.filter(id => id !== "a11y.dialog"));
    common.generations = [...generations, ...common.actions.flatMap(action => [action.requestGeneration, action.before, action.after])]
      .filter(Boolean)
      .filter((value, index, values) => values.indexOf(value) === index)
      .sort((a, b) => BigInt(a) < BigInt(b) ? -1 : 1);
    const observedNodes = [...new Map(
      [...initialTree.nodes, ...dialogTree.nodes, ...finalTree.nodes]
        .map(node => [node.semanticId, node]),
    ).values()];
    const presenterRoute = presenterRouteFromLog(finalState.runtimeLog);
    const browserIdentity = inferBrowserIdentity(
      browserProduct.product,
      finalState.userAgent,
    );
    const capturedAt = new Date().toISOString();
    const browser = {
      family: browserIdentity.family,
      engine: browserIdentity.engine,
      product: browserProduct.product,
      version: browserProduct.version,
      userAgent: finalState.userAgent,
      presenterRoute,
    };
    if (browser.family !== options.browser || browser.engine !== "chromium") {
      common.failures.push(
        `${browserMeta.runtimeLabel} session product/user-agent did not identify ` +
        `${options.browser}/Chromium`,
      );
    }
    if (!["browser-webgpu", "browser-canvas2d"].includes(presenterRoute)) {
      common.failures.push(
        `${browserMeta.runtimeLabel} runtime log did not expose an observed presenter route`,
      );
    }
    const initialMapping = Object.fromEntries(
      initialTree.nodes
        .filter(node => node.semanticId && Number.isInteger(node.backendDOMNodeId))
        .map(node => [`${node.backendDOMNodeId}`, node.semanticId]),
    );
    const dialogMapping = Object.fromEntries(
      dialogTree.nodes
        .filter(node => node.semanticId && Number.isInteger(node.backendDOMNodeId))
        .map(node => [`${node.backendDOMNodeId}`, node.semanticId]),
    );
    const axArtifact = {
      schemaVersion: 1,
      mode: "web-accessibility-tree",
      source: WEB_ACCESSIBILITY_MATRIX_SOURCE,
      capture: {
        method: capture.method,
        platformQuery: capture.platformQuery,
        activationKind: capture.activationKind,
        browser,
        host: common.host,
        os: common.os,
        architecture: common.architecture,
        capturedAt,
        url: await evaluate(session, "location.href"),
        windowTitle: await evaluate(session, "document.title"),
      },
      initial: {
        nodeCount: initialTree.nodeCount,
        nodes: initialTree.rawNodes,
        mapping: { semanticIdByBackendNodeId: initialMapping },
      },
      dialogActivation: dialogEvidence,
      dialog: {
        nodeCount: dialogTree.nodeCount,
        nodes: dialogTree.rawNodes,
        mapping: { semanticIdByBackendNodeId: dialogMapping },
      },
    };
    mkdirSync(dirname(options.axArtifact), { recursive: true });
    writeFileSync(options.axArtifact, `${JSON.stringify(axArtifact, null, 2)}\n`);
    const matrixEntry = {
      family: options.browser,
      label: browserMeta.label,
      engine: "chromium",
      engineDistinctRole: browserMeta.engineDistinctRole,
      status: common.failures.length === 0 ? "passed" : "failed",
      captureMethod: capture.method,
      platformQuery: capture.platformQuery,
      activationKind: capture.activationKind,
      idMapping:
        "CDP DOM.describeNode maps backendDOMNodeId -> data-moui-semantic-id; roles/names/values/properties come only from Accessibility.getFullAXTree",
      reason:
        `${browserMeta.runtimeLabel} ${browser.version} exposed the canonical Probe nodes in a real CDP AX tree and opened the dialog by keyboard-activating the focused semantic button with a trusted CDP Enter event.`,
      browser,
      provenance: {
        kind: "matching-host-artifact",
        verifiedOn: capturedAt.slice(0, 10),
        capturedAt,
        host: common.host,
        os: common.os,
        architecture: common.architecture,
        tool: `scripts/record-web-accessibility-evidence.mjs --browser ${options.browser}`,
        artifact: relative(repoRoot, options.axArtifact),
        artifactSha256: sha256File(options.axArtifact),
        manifest: relative(repoRoot, options.manifest),
        reproduceCommand: options.reproduceCommand,
      },
      nodes: initialCanonicalNodes,
      dialogEvidence,
    };
    common.matrixEvidence = matrixEntry;
    common.nativeTree = {
      source: capture.platformQuery,
      requiredIdentifiers: stableIds,
      missingIdentifiers: stableIds.filter(id => !observedNodes.some(node => node.semanticId === id)),
      nodes: observedNodes,
      nodeCount: finalTree.nodeCount,
      modalSubtree: dialogTree.nodes.filter(node => node.semanticId === "a11y.dialog"),
      deletedIdentifiers: ["a11y.dialog"],
    };
    common.semanticsCommits = semanticsCommits;
    common.keyboardFocus = focusLog;
    common.accessibilityFocus = common.actions.map(action => ({
      generation: action.after,
      semanticId: action.id,
      source: capture.platformQuery,
    }));
    common.announcements = [
      { semanticId: "a11y.status", live: "polite", atomic: true, text: finalState.statusText },
      { semanticId: "a11y.alert", live: "assertive", atomic: true, text: finalState.alertText },
    ];
    common.environment = await evaluate(session, `({ textScale: window.devicePixelRatio, accessibilityContrast: window.matchMedia('(prefers-contrast: more)').matches ? 'more' : 'no-preference', reducedMotion: window.matchMedia('(prefers-reduced-motion: reduce)').matches })`);
    if (common.nativeTree.missingIdentifiers.length > 0) common.failures.push(`AX tree is missing ${common.nativeTree.missingIdentifiers.join(", ")}`);
    if (common.actions.some(action => action.result !== "passed")) {
      common.failures.push(
        `one or more ${browserMeta.runtimeLabel} actions did not receive a passed runtime receipt`,
      );
    }
    if (common.failures.length === 0) common.result = "passed";
  } catch (error) {
    common.failures.push(error.message);
  } finally {
    session?.close();
    if (target) await closePageTarget({ cdpUrl: options.cdpUrl, id: target.id, timeoutMs: 2000, sleep });
  }
  const validation = validateEvidenceManifest(common, probe, false, options.requirePassed);
  common.failures.push(...validation);
  writeManifest(common);
  if (options.updateMatrix && common.matrixEvidence && common.failures.length === 0) {
    updateAccessibilityMatrix(common.matrixEvidence);
  }
  console.log(`wrote ${options.manifest}`);
  for (const failure of common.failures) console.error(`- ${failure}`);
  if (options.requirePassed && common.failures.length > 0) process.exit(1);
};

if (options.browser === "safari") {
  runSafariWebAccessibilityProbe({
    repoRoot,
    probe,
    webdriverUrl: options.webdriverUrl,
    safariPid: options.safariPid,
    manifest: options.manifest,
    axArtifact: options.axArtifact,
    timeoutMs: options.timeoutMs,
    requirePassed: options.requirePassed,
    reproduceCommand: options.reproduceCommand,
    baseUrl: options.baseUrl,
  }).catch(error => {
    console.error(error.stack || error.message);
    process.exit(1);
  });
} else {
  main().catch(error => {
    console.error(error.stack || error.message);
    process.exit(1);
  });
}
