import { spawnSync } from "node:child_process";
import {
  mkdirSync,
  writeFileSync,
} from "node:fs";
import { dirname, relative, resolve } from "node:path";
import { hostname } from "node:os";
import {
  sha256File,
  WEB_ACCESSIBILITY_MATRIX_SOURCE,
  normalizeSafariAccessibilityNode,
  validateWebAccessibilityCanonicalNodes,
  validateWebAccessibilityDialog,
  webAccessibilityDialogId,
  webAccessibilityInitialIds,
} from "./web-accessibility-tree.mjs";
import { validateEvidenceManifest } from "../validate-accessibility-foundation.mjs";
import { inferBrowserIdentity } from "./web-browser-identity.mjs";

const sleep = ms => new Promise(resolvePromise => setTimeout(resolvePromise, ms));
const normalizeUrl = url => url.replace(/\/+$/, "");

const command = (name, args) => {
  const result = spawnSync(name, args, { encoding: "utf8" });
  return (result.stdout ?? "").trim() || (result.stderr ?? "").trim() || "unknown";
};

const presenterRouteFromLog = log => {
  if (`${log ?? ""}`.includes("WebGPU ready.")) return "browser-webgpu";
  if (`${log ?? ""}`.includes("switching to Canvas2D renderer")) return "browser-canvas2d";
  return "";
};

const webdriverFetch = async (
  baseUrl,
  path,
  { method = "GET", body, timeoutMs = 20000 } = {},
) => {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const response = await fetch(`${normalizeUrl(baseUrl)}${path}`, {
      method,
      headers: body === undefined ? undefined : { "content-type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: controller.signal,
    });
    const text = await response.text();
    const payload = text ? JSON.parse(text) : {};
    if (!response.ok || payload.value?.error) {
      const error = payload.value ?? payload;
      throw new Error(`${method} ${path} returned ${response.status}: ${error.message ?? text}`);
    }
    return payload.value;
  } finally {
    clearTimeout(timer);
  }
};

const execute = (webdriverUrl, sessionId, script, timeoutMs) =>
  webdriverFetch(
    webdriverUrl,
    `/session/${sessionId}/execute/sync`,
    { method: "POST", body: { script, args: [] }, timeoutMs },
  );

const findSafariPid = ({ repoRoot, timeoutMs, urlContains }) => {
  const result = spawnSync("ps", ["-axo", "pid=,command="], { encoding: "utf8" });
  const candidates = `${result.stdout ?? ""}`
    .split("\n")
    .map(line => line.trim())
    .filter(line =>
      line.includes("/Safari.app/Contents/MacOS/Safari") &&
      line.includes("--automation"),
    )
    .map(line => Number(line.split(/\s+/, 1)[0]))
    .filter(Number.isInteger);
  if (candidates.length === 0) {
    throw new Error("no Safari --automation process was found; pass --safari-pid");
  }
  const matches = [];
  for (const pid of candidates) {
    try {
      const dump = dumpTree({ repoRoot, pid, timeoutMs, urlContains });
      if (dump.webArea?.url?.includes(urlContains)) matches.push(pid);
    } catch (_) {
      // A stale Safari automation process may not expose the current AXWebArea.
    }
  }
  if (matches.length === 1) return matches[0];
  if (matches.length === 0) {
    throw new Error(
      `no Safari --automation process exposed an AXWebArea matching ${urlContains}; pass --safari-pid`,
    );
  }
  throw new Error(
    `multiple Safari --automation processes exposed the current AXWebArea (${matches.join(", ")}); pass --safari-pid`,
  );
};

const runSwift = ({ repoRoot, script, args, timeoutMs }) => {
  const result = spawnSync(
    "xcrun",
    ["swift", resolve(repoRoot, script), ...args],
    {
      cwd: repoRoot,
      encoding: "utf8",
      timeout: timeoutMs,
      maxBuffer: 16 * 1024 * 1024,
    },
  );
  if (result.error) throw result.error;
  if (result.status !== 0) {
    throw new Error(`${script} failed: ${(result.stderr || result.stdout || "").trim()}`);
  }
  const output = `${result.stdout ?? ""}`.trim();
  try {
    return JSON.parse(output);
  } catch (error) {
    throw new Error(`${script} returned invalid JSON: ${error.message}\n${output}`);
  }
};

const dumpTree = ({
  repoRoot,
  pid,
  timeoutMs,
  urlContains = "section=accessibility-probe",
}) =>
  runSwift({
    repoRoot,
    script: "scripts/web-accessibility-tree-dump.swift",
    args: ["--pid", `${pid}`, "--url-contains", urlContains],
    timeoutMs,
  });

const pressTree = ({ repoRoot, pid, domIdentifier, timeoutMs }) =>
  runSwift({
    repoRoot,
    script: "scripts/web-accessibility-press.swift",
    args: [
      "--pid", `${pid}`,
      "--dom-identifier", domIdentifier,
      "--action", "AXPress",
    ],
    timeoutMs,
  });

const pageState = async (webdriverUrl, sessionId, timeoutMs) =>
  execute(
    webdriverUrl,
    sessionId,
    `return (() => {
      const nodes = [...document.querySelectorAll("[data-moui-semantic-id]")];
      const active = document.activeElement;
      const layer = document.querySelector(".moui-semantics-layer");
      return {
        url: location.href,
        title: document.title,
        generation: layer?.dataset?.mouiSemanticsGeneration ?? "",
        ids: nodes.map(node => node.getAttribute("data-moui-semantic-id")).filter(Boolean),
        domIds: Object.fromEntries(nodes.map(node => [
          node.getAttribute("data-moui-semantic-id"),
          node.id,
        ])),
        nodeIds: Object.fromEntries(nodes.map(node => [
          node.getAttribute("data-moui-semantic-id"),
          node.getAttribute("data-moui-semantics-node-id") ?? "",
        ])),
        activeSemanticId: active?.getAttribute?.("data-moui-semantic-id") ?? "",
        activeTag: active?.tagName?.toLowerCase?.() ?? "",
        statusText: nodes.find(node =>
          node.getAttribute("data-moui-semantic-id") === "a11y.status"
        )?.textContent ?? "",
        alertText: nodes.find(node =>
          node.getAttribute("data-moui-semantic-id") === "a11y.alert"
        )?.textContent ?? "",
        runtimeLog: document.querySelector("#log")?.textContent ?? "",
        userAgent: navigator.userAgent,
      };
    })()`,
    timeoutMs,
  );

const semanticsEvidence = (webdriverUrl, sessionId, timeoutMs) =>
  execute(
    webdriverUrl,
    sessionId,
    `return (globalThis.__mouiAccessibilitySemanticsEvidence ?? []).map(commit => ({
      kind: commit.kind,
      generation: \`\${commit.generation}\`,
      root: \`\${commit.root ?? ""}\`,
      focused: \`\${commit.focused ?? ""}\`,
      upsertedNodeIds: (commit.nodes ?? []).map(node => \`\${node.node_id}\`),
      semanticIds: (commit.nodes ?? []).map(node => node.semantic_id).filter(Boolean),
      removedNodeIds: (commit.removed ?? []).map(id => \`\${id}\`),
    }))`,
    timeoutMs,
  );

const actionEvidence = (webdriverUrl, sessionId, timeoutMs) =>
  execute(
    webdriverUrl,
    sessionId,
    `return (globalThis.__mouiAccessibilityActionEvidence ?? []).map(event => ({
      name: event.name,
      status: event.status,
      action: event.action,
      node_id: \`\${event.node_id}\`,
      request_generation: \`\${event.request_generation ?? ""}\`,
      before: \`\${event.before ?? ""}\`,
      after: \`\${event.after ?? ""}\`,
      error: event.error ?? "",
    }))`,
    timeoutMs,
  );

const waitFor = async (predicate, label, timeoutMs) => {
  const deadline = Date.now() + timeoutMs;
  let last;
  while (Date.now() < deadline) {
    last = await predicate();
    if (last) return last;
    await sleep(150);
  }
  throw new Error(`timed out waiting for ${label}`);
};

const writeJson = path => {
  mkdirSync(dirname(path), { recursive: true });
  const write = value => writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
  return write;
};

const failedManifest = error => ({
  level: "L2",
  commit: command("git", ["rev-parse", "HEAD"]),
  host: hostname(),
  os: `${process.platform} ${command("uname", ["-r"])}`,
  architecture: command("uname", ["-m"]),
  window: "showcase/accessibility-probe",
  backend: "web",
  generations: [],
  semanticsCommits: [],
  nativeTree: {
    source: "macos-axuiElement-webarea",
    requiredIdentifiers: [],
    missingIdentifiers: [],
    nodes: [],
    nodeCount: 0,
  },
  actions: [],
  keyboardFocus: [],
  accessibilityFocus: [],
  announcements: [],
  environment: {},
  result: "failed",
  failures: [`Safari AX probe did not start: ${error.message}`],
  unverifiedCapabilities: ["voiceover", "narrator", "orca"],
});

export const runSafariWebAccessibilityProbe = async ({
  repoRoot,
  probe,
  webdriverUrl,
  safariPid,
  manifest,
  axArtifact,
  timeoutMs,
  requirePassed,
  reproduceCommand,
  baseUrl,
}) => {
  const writeManifest = writeJson(manifest);
  let sessionId = "";
  let common;
  try {
    const session = await webdriverFetch(
      webdriverUrl,
      "/session",
      {
        method: "POST",
        body: { capabilities: { alwaysMatch: { browserName: "safari" } } },
        timeoutMs: Math.max(timeoutMs, 30000),
      },
    );
    sessionId = session.sessionId;
    const observation = `${Date.now()}-${process.pid}`;
    await webdriverFetch(
      webdriverUrl,
      `/session/${sessionId}/url`,
      {
        method: "POST",
        body: {
          url: `${normalizeUrl(baseUrl)}/examples/showcase/web_wasm/index.html` +
            `?debug=1&section=accessibility-probe&observation=${observation}`,
        },
        timeoutMs: Math.max(timeoutMs, 30000),
      },
    );
    const initialIds = webAccessibilityInitialIds(probe);
    const dialogId = webAccessibilityDialogId(probe);
    const initialState = await waitFor(
      async () => {
        const state = await pageState(webdriverUrl, sessionId, timeoutMs);
        return presenterRouteFromLog(state.runtimeLog) &&
          initialIds.every(id => state.ids.includes(id)) &&
          !state.ids.includes(dialogId)
          ? state
          : undefined;
      },
      "Safari Showcase accessibility ids",
      timeoutMs,
    );
    const axUrlContains = `observation=${observation}`;
    const pid = safariPid || findSafariPid({ repoRoot, timeoutMs, urlContains: axUrlContains });
    const initialAx = await dumpTree({ repoRoot, pid, timeoutMs, urlContains: axUrlContains });
    if (!initialAx.webArea?.url?.includes(axUrlContains)) {
      throw new Error(`Safari AXWebArea URL does not contain ${axUrlContains}`);
    }
    const initialNodes = initialIds.map(id => {
      const domIdentifier = initialState.domIds[id];
      const raw = initialAx.nodes.find(node => node.domIdentifier === domIdentifier);
      if (!raw) throw new Error(`Safari AX tree is missing ${id} (${domIdentifier})`);
      return normalizeSafariAccessibilityNode(probe, { ...raw, semanticId: id });
    });
    const nodeFailures = validateWebAccessibilityCanonicalNodes(
      probe,
      "safari",
      initialNodes,
    );
    const semanticsCommits = await semanticsEvidence(webdriverUrl, sessionId, timeoutMs);
    const beforeEvents = await actionEvidence(webdriverUrl, sessionId, timeoutMs);
    const buttonDomIdentifier = initialState.domIds[
      probe.webAccessibilityTree.dialogActivation.target
    ];
    if (!buttonDomIdentifier) {
      throw new Error("Safari did not expose a DOM id for a11y.button");
    }
    const pressReceipt = await pressTree({
      repoRoot,
      pid,
      domIdentifier: buttonDomIdentifier,
      timeoutMs,
    });
    if (pressReceipt.action !== "AXPress" || pressReceipt.status !== "passed" ||
        pressReceipt.target?.role !== "AXButton") {
      throw new Error("Safari AXPress receipt is not a passed AXButton action");
    }
    const dialogState = await waitFor(
      async () => {
        const state = await pageState(webdriverUrl, sessionId, timeoutMs);
        return state.ids.includes(dialogId) ? state : undefined;
      },
      "Safari dialog semantics",
      timeoutMs,
    );
    const activationEvent = await waitFor(
      async () => {
        const events = await actionEvidence(webdriverUrl, sessionId, timeoutMs);
        return events.slice(beforeEvents.length).find(event =>
          event.name === "accessibility_action" &&
          event.action === "activate" &&
          event.status === "passed",
        );
      },
      "Safari AXPress runtime receipt",
      timeoutMs,
    );
    const dialogDomIdentifier = dialogState.domIds[dialogId];
    if (!dialogDomIdentifier) {
      throw new Error("Safari did not expose a DOM id for a11y.dialog");
    }
    const dialogAx = await waitFor(
      async () => {
        const dump = await dumpTree({ repoRoot, pid, timeoutMs, urlContains: axUrlContains });
        const raw = dump.nodes.find(node => node.domIdentifier === dialogDomIdentifier);
        return raw?.subrole === "AXApplicationDialog" ? dump : undefined;
      },
      "Safari AXApplicationDialog",
      timeoutMs,
    );
    const rawDialog = dialogAx.nodes.find(
      node => node.domIdentifier === dialogDomIdentifier,
    );
    const dialogNode = normalizeSafariAccessibilityNode(
      probe,
      { ...rawDialog, semanticId: dialogId },
    );
    const dialogEvidence = {
      dialogInitiallyPresent: initialState.ids.includes(dialogId),
      backgroundIsolated:
        dialogState.ids.length === 1 && dialogState.ids[0] === dialogId,
      initialSemanticIds: initialState.ids,
      afterSemanticIds: dialogState.ids,
      activationTarget: probe.webAccessibilityTree.dialogActivation.target,
      activationKind: probe.webAccessibilityTree.captureMethods.safari.activationKind,
      activationReceipt: {
        kind: "runtime-accessibility-action",
        nativeAction: pressReceipt.action,
        status: activationEvent.status,
        beforeGeneration: activationEvent.before,
        afterGeneration: activationEvent.after,
      },
      node: dialogNode,
    };
    const dialogFailures = validateWebAccessibilityDialog(
      probe,
      "safari",
      dialogEvidence,
    );
    const afterDismissEvents = await actionEvidence(webdriverUrl, sessionId, timeoutMs);
    const dismissStart = afterDismissEvents.length;
    const dismissReceipt = await pressTree({
      repoRoot,
      pid,
      domIdentifier: dialogDomIdentifier,
      timeoutMs,
    });
    const dismissEvent = await waitFor(
      async () => {
        const events = await actionEvidence(webdriverUrl, sessionId, timeoutMs);
        return events.slice(dismissStart).find(event =>
          event.name === "accessibility_action" &&
          event.action === "activate" &&
          event.status === "passed",
        );
      },
      "Safari dialog AXPress dismissal receipt",
      timeoutMs,
    );
    await waitFor(
      async () => {
        const state = await pageState(webdriverUrl, sessionId, timeoutMs);
        return initialIds.every(id => state.ids.includes(id)) &&
          !state.ids.includes(dialogId)
          ? state
          : undefined;
      },
      "Safari dialog removal",
      timeoutMs,
    );
    const finalState = await pageState(webdriverUrl, sessionId, timeoutMs);
    const finalCommits = await semanticsEvidence(webdriverUrl, sessionId, timeoutMs);
    const browserIdentity = inferBrowserIdentity("Safari", finalState.userAgent);
    const presenterRoute = presenterRouteFromLog(finalState.runtimeLog);
    const capturedAt = new Date().toISOString();
    const host = hostname();
    const os = `${process.platform} ${command("uname", ["-r"])}`;
    const architecture = command("uname", ["-m"]);
    const browser = {
      family: browserIdentity.family,
      engine: browserIdentity.engine,
      product: "Safari",
      version: session.capabilities?.browserVersion ?? "unknown",
      userAgent: finalState.userAgent,
      presenterRoute,
    };
    const artifact = {
      schemaVersion: 1,
      mode: "web-accessibility-tree",
      source: WEB_ACCESSIBILITY_MATRIX_SOURCE,
      capture: {
        method: probe.webAccessibilityTree.captureMethods.safari.method,
        platformQuery: probe.webAccessibilityTree.captureMethods.safari.platformQuery,
        activationKind: probe.webAccessibilityTree.captureMethods.safari.activationKind,
        browser,
        host,
        os,
        architecture,
        capturedAt,
        url: initialState.url,
        windowTitle: initialAx.webArea.windowTitle,
      },
      initial: {
        nodeCount: initialAx.nodeCount,
        nodes: initialAx.nodes,
        mapping: {
          semanticIdByDomIdentifier: Object.fromEntries(
            webAccessibilityInitialIds(probe).map(id => [initialState.domIds[id], id]),
          ),
        },
      },
      dialogActivation: dialogEvidence,
      dialog: {
        nodeCount: dialogAx.nodeCount,
        nodes: dialogAx.nodes,
        mapping: { semanticIdByDomIdentifier: { [dialogDomIdentifier]: dialogId } },
      },
    };
    mkdirSync(dirname(axArtifact), { recursive: true });
    writeFileSync(axArtifact, `${JSON.stringify(artifact, null, 2)}\n`);
    const artifactSha256 = sha256File(axArtifact);
    const matrixEntry = {
      family: "safari",
      label: "Safari / WebKit",
      engine: "webkit",
      engineDistinctRole: "distinct-engine",
      status: "passed",
      captureMethod: probe.webAccessibilityTree.captureMethods.safari.method,
      platformQuery: probe.webAccessibilityTree.captureMethods.safari.platformQuery,
      activationKind: probe.webAccessibilityTree.captureMethods.safari.activationKind,
      idMapping:
        "WebDriver element.id from data-moui-semantic-id -> macOS AXDOMIdentifier; roles/names/values/states come only from AX",
      reason:
        "Safari 26.3 exposed the canonical Probe nodes in a real macOS AXWebArea and opened the dialog through AXPress on the AXButton.",
      browser,
      provenance: {
        kind: "matching-host-artifact",
        verifiedOn: capturedAt.slice(0, 10),
        capturedAt,
        host,
        os,
        architecture,
        tool: "scripts/record-web-accessibility-evidence.mjs --browser safari",
        artifact: relative(repoRoot, axArtifact),
        artifactSha256,
        manifest: relative(repoRoot, manifest),
        reproduceCommand,
      },
      nodes: initialNodes,
      dialogEvidence,
    };
    common = {
      level: "L2",
      commit: command("git", ["rev-parse", "HEAD"]),
      host,
      os,
      architecture,
      window: "showcase/accessibility-probe",
      backend: "web",
      generations: [...new Set(
        [
          initialState.generation,
          ...semanticsCommits.map(commit => commit.generation),
          dialogState.generation,
          finalState.generation,
          activationEvent.before,
          activationEvent.after,
          dismissEvent.before,
          dismissEvent.after,
        ].filter(Boolean),
      )].sort((left, right) => BigInt(left) < BigInt(right) ? -1 : 1),
      semanticsCommits: finalCommits,
      nativeTree: {
        source: probe.webAccessibilityTree.captureMethods.safari.method,
        requiredIdentifiers: [...webAccessibilityInitialIds(probe), dialogId],
        missingIdentifiers: [],
        nodes: [...initialNodes, dialogNode],
        nodeCount: initialAx.nodeCount + dialogAx.nodeCount,
        modalSubtree: [dialogNode],
        deletedIdentifiers: [dialogId],
      },
      actions: [
        {
          id: probe.webAccessibilityTree.dialogActivation.target,
          action: "activate",
          nativeAction: pressReceipt.action,
          source: pressReceipt.source,
          result: activationEvent.status,
          requestGeneration: activationEvent.request_generation,
          before: activationEvent.before,
          after: activationEvent.after,
          pendingWork: true,
          error: activationEvent.error,
        },
        {
          id: dialogId,
          action: "dismiss",
          nativeAction: dismissReceipt.action,
          source: dismissReceipt.source,
          result: dismissEvent.status,
          requestGeneration: dismissEvent.request_generation,
          before: dismissEvent.before,
          after: dismissEvent.after,
          pendingWork: true,
          error: dismissEvent.error,
        },
      ],
      keyboardFocus: [],
      accessibilityFocus: [
        {
          generation: activationEvent.after,
          semanticId: probe.webAccessibilityTree.dialogActivation.target,
          source: pressReceipt.source,
        },
      ],
      announcements: [
        {
          semanticId: "a11y.status",
          live: "polite",
          source: "AXApplicationStatus",
          text: finalState.statusText,
        },
        {
          semanticId: "a11y.alert",
          live: "assertive",
          source: "AXApplicationAlert",
          text: finalState.alertText,
        },
      ],
      environment: {
        textScale: await execute(
          webdriverUrl,
          sessionId,
          "return window.devicePixelRatio",
          timeoutMs,
        ),
        accessibilityContrast: await execute(
          webdriverUrl,
          sessionId,
          "return window.matchMedia('(prefers-contrast: more)').matches ? 'more' : 'no-preference'",
          timeoutMs,
        ),
        reducedMotion: await execute(
          webdriverUrl,
          sessionId,
          "return window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'reduce' : 'no-preference'",
          timeoutMs,
        ),
        webdriver: session.capabilities,
      },
      result: "passed",
      failures: [...nodeFailures, ...dialogFailures],
      unverifiedCapabilities: [
        "voiceover",
        "narrator",
        "orca",
        "screen-reader-spoken-output",
      ],
      matrixEvidence: matrixEntry,
    };
    if (common.failures.length > 0) {
      common.result = "failed";
      common.matrixEvidence.status = "failed";
    }
  } catch (error) {
    common = failedManifest(error);
  } finally {
    if (sessionId) {
      try {
        await webdriverFetch(
          webdriverUrl,
          `/session/${sessionId}`,
          { method: "DELETE", timeoutMs: 5000 },
        );
      } catch (_) {
        // Safari may have already closed the session.
      }
    }
  }
  const validation = validateEvidenceManifest(common, probe, false, requirePassed);
  common.failures.push(...validation);
  writeManifest(common);
  console.log(`wrote ${manifest}`);
  for (const failure of common.failures) console.error(`- ${failure}`);
  if (requirePassed && common.failures.length > 0) process.exitCode = 1;
};
