#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import {
  CdpSession,
  evaluate,
  fetchJson,
} from "./lib/web-runtime-cdp.mjs";
import {
  inferBrowserIdentity,
  splitBrowserProduct,
} from "./lib/web-browser-identity.mjs";
import {
  normalizeCaptionOcr,
  validateWebScreenReaderL3Section,
} from "./lib/web-screen-reader-l3.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const probe = JSON.parse(readFileSync(resolve(repoRoot, "checks/accessibility-probe.json"), "utf8"));
const matrixPath = resolve(repoRoot, "checks/web-browser-support.json");
const axHelper = "scripts/macos-voiceover-ax.swift";
const ocrHelper = "scripts/macos-caption-ocr.swift";
const statusRecorder = "scripts/record-macos-voiceover-evidence.mjs";
const sessionArtifact = "artifacts/accessibility/web/voiceover/session.json";
const manifestArtifact = "artifacts/accessibility/web/voiceover/manifest.json";
const blockedArtifact = "artifacts/accessibility/web/voiceover/blocked.json";
const statusStartArtifact = "artifacts/accessibility/web/voiceover/status-start.json";
const statusEndArtifact = "artifacts/accessibility/web/voiceover/status-end.json";
const captionRoot = "artifacts/accessibility/web/voiceover/captions";
const dialogId = probe.webAccessibilityTree.dialogActivation.dialog;
const separatorId = probe.screenReaderCoverage.structural[0];
const labelFor = id => {
  const expected = probe.webAccessibilityTree.expected[id];
  return expected?.namePrefix?.trim() || expected?.name?.trim() || "";
};
const navigationOrder = [
  "a11y.button",
  "a11y.checkbox",
  "a11y.slider",
  "a11y.textfield",
  "a11y.tree",
  "a11y.grid",
  "a11y.scroll",
  "a11y.status",
  "a11y.alert",
  "a11y.image",
];
const queryFor = (id, state) => id === "a11y.status" ? state.statusText : labelFor(id);
const selectionDownsFor = id => id === "a11y.textfield" ? 3 : 1;

const usage = () => {
  console.error(
    "Usage: node scripts/capture-web-voiceover-session.mjs " +
    "--authorized-by NAME --authorization TEXT " +
    "[--browser chrome] [--base-url URL] [--cdp-url URL] " +
    "[--session PATH] [--manifest PATH] [--timeout-ms N] [--force]",
  );
};

const parseArgs = args => {
  const options = {
    authorizedBy: "",
    authorization: "",
    browser: "chrome",
    baseUrl: "http://127.0.0.1:18082",
    cdpUrl: "http://127.0.0.1:9333",
    session: sessionArtifact,
    manifest: manifestArtifact,
    timeoutMs: 20000,
    force: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if ([
      "--authorized-by", "--authorization", "--browser", "--base-url",
      "--cdp-url", "--session", "--manifest", "--timeout-ms",
    ].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--authorized-by") options.authorizedBy = value;
      if (arg === "--authorization") options.authorization = value;
      if (arg === "--browser") options.browser = value;
      if (arg === "--base-url") options.baseUrl = value.replace(/\/+$/, "");
      if (arg === "--cdp-url") options.cdpUrl = value.replace(/\/+$/, "");
      if (arg === "--session") options.session = value;
      if (arg === "--manifest") options.manifest = value;
      if (arg === "--timeout-ms") options.timeoutMs = Number(value);
      index += 1;
    } else if (arg === "--force") {
      options.force = true;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  if (!options.authorizedBy.trim()) {
    throw new Error("--authorized-by is required");
  }
  if (!options.authorization.trim()) {
    throw new Error("--authorization is required; do not invent owner consent");
  }
  if (options.browser !== "chrome") {
    throw new Error("this capture path currently records Chrome VoiceOver only");
  }
  if (!/^http:\/\/(127\.0\.0\.1|localhost):\d+$/.test(options.baseUrl)) {
    throw new Error("--base-url must be a local HTTP URL");
  }
  if (!/^http:\/\/(127\.0\.0\.1|localhost):\d+$/.test(options.cdpUrl)) {
    throw new Error("--cdp-url must be a local HTTP URL");
  }
  if (!Number.isFinite(options.timeoutMs) || options.timeoutMs <= 0) {
    throw new Error("--timeout-ms must be positive");
  }
  return options;
};

const run = (command, args, { allowFailure = false, timeout = 120000 } = {}) => {
  const result = spawnSync(command, args, {
    cwd: repoRoot,
    encoding: "utf8",
    timeout,
  });
  if (result.status !== 0 && !allowFailure) {
    throw new Error(
      `${command} ${args.join(" ")} failed (exit ${result.status}): ` +
      `${(result.stderr || result.stdout || "").trim()}`,
    );
  }
  return {
    status: result.status,
    stdout: (result.stdout ?? "").trim(),
    stderr: (result.stderr ?? "").trim(),
  };
};

const sleep = milliseconds => new Promise(resolvePromise =>
  setTimeout(resolvePromise, milliseconds));
const ensureDir = path => mkdirSync(dirname(path), { recursive: true });
const readJson = path => JSON.parse(readFileSync(path, "utf8"));
const writeJson = (path, value) => {
  ensureDir(path);
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
};
const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const toRepoPath = path => relative(repoRoot, path).split(sep).join("/");
const isArtifactPath = path =>
  typeof path === "string" &&
  !path.startsWith("/") &&
  !path.includes("..") &&
  path.startsWith("artifacts/");
const requireArtifactPath = path => {
  const relativePath = toRepoPath(resolve(repoRoot, path));
  if (!isArtifactPath(relativePath)) {
    throw new Error(`artifact must stay under artifacts/: ${path}`);
  }
  return relativePath;
};
const artifactRecord = (path, kind = "file") => ({
  kind,
  path: requireArtifactPath(path),
  sha256: sha256(resolve(repoRoot, path)),
});
const hostFacts = () => ({
  host: run("uname", ["-n"]).stdout,
  os: `macOS ${run("sw_vers", ["-productVersion"]).stdout}`,
  osBuild: run("sw_vers", ["-buildVersion"]).stdout,
  architecture: run("uname", ["-m"]).stdout,
});
const shellCommand = args =>
  ["node", "scripts/capture-web-voiceover-session.mjs", ...args]
    .map(value => /\s/.test(value) ? JSON.stringify(value) : value)
    .join(" ");

const collectVoiceOverStatus = () => {
  const result = run("node", [statusRecorder, "--status"]);
  try {
    return JSON.parse(result.stdout);
  } catch (error) {
    throw new Error(`VoiceOver status JSON was invalid: ${error.message}`);
  }
};

const captionWindow = () => {
  const result = run("xcrun", ["swift", axHelper, "caption-window"], { timeout: 30000 });
  const lines = result.stdout.split("\n").map(line => line.trim()).filter(Boolean);
  const value = Number(lines.at(-1));
  if (!Number.isInteger(value) || value <= 0) {
    throw new Error(`VoiceOver caption window was not found; observed ${JSON.stringify(result.stdout)}`);
  }
  return value;
};

const osa = script => run("osascript", ["-e", script]);
const activateBrowser = () => osa('tell application "Google Chrome" to activate');
const sendKey = (keyCode, { shift = false } = {}) => {
  const modifiers = shift
    ? "{control down, option down, shift down}"
    : "{control down, option down}";
  osa(`tell application "System Events" to key code ${keyCode} using ${modifiers}`);
};
const typeText = text => osa(
  `tell application "System Events" to keystroke ${JSON.stringify(text)}`,
);
const shortcutRecord = (shortcut, keyCode, { shift = false } = {}) => ({
  kind: "voiceover-shortcut",
  shortcut,
  command: shift
    ? `osascript -e 'tell application "System Events" to key code ${keyCode} using {control down, option down, shift down}'`
    : `osascript -e 'tell application "System Events" to key code ${keyCode} using {control down, option down}'`,
});
const typeRecord = text => ({
  kind: "type",
  text,
  command: `osascript -e 'tell application "System Events" to keystroke ${JSON.stringify(text)}'`,
});

const canonicalAxNode = async (session, axNodes, semanticId) => {
  for (const axNode of axNodes) {
    if (!Number.isInteger(axNode.backendDOMNodeId)) continue;
    try {
      const described = await session.send("DOM.describeNode", {
        backendNodeId: axNode.backendDOMNodeId,
        depth: 0,
      });
      const attributes = described.node?.attributes ?? [];
      const attributeMap = {};
      for (let index = 0; index < attributes.length; index += 2) {
        attributeMap[attributes[index]] = attributes[index + 1] ?? "";
      }
      if (attributeMap["data-moui-semantic-id"] === semanticId) {
        return { axNode, attributes: attributeMap };
      }
    } catch (_) {
      // The AX node can disappear while a semantics transaction commits.
    }
  }
  return null;
};

const pageState = async session => evaluate(session, `(() => {
  const nodes = [...document.querySelectorAll("[data-moui-semantic-id]")];
  return {
    ids: nodes.map(node => node.getAttribute("data-moui-semantic-id")).filter(Boolean),
    generation: document.querySelector(".moui-semantics-layer")?.dataset?.mouiSemanticsGeneration ?? "",
    activeSemanticId: document.activeElement?.getAttribute?.("data-moui-semantic-id") ?? "",
    statusText: nodes.find(node => node.getAttribute("data-moui-semantic-id") === "a11y.status")?.textContent ?? "",
    runtimeLog: document.querySelector("#log")?.textContent ?? "",
    userAgent: navigator.userAgent,
    navigatorGpu: !!navigator.gpu,
    url: location.href,
  };
})()`);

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

const captureCaption = async ({
  basename,
  expectedLabel,
  allowUnlabeled = false,
}) => {
  const path = resolve(repoRoot, captionRoot, `${basename}.png`);
  ensureDir(path);
  let last = null;
  for (let attempt = 0; attempt < 6; attempt += 1) {
    await sleep(attempt === 0 ? 1000 : 450);
    const windowId = captionWindow();
    run("screencapture", ["-x", "-l", `${windowId}`, path]);
    const raw = run("xcrun", ["swift", ocrHelper, path], { timeout: 30000 }).stdout;
    const text = normalizeCaptionOcr(raw);
    if (!text || text === "×" || text === "X") continue;
    last = { raw, text, path, windowId };
    if (allowUnlabeled || !expectedLabel || text.includes(expectedLabel)) break;
  }
  if (!last) {
    throw new Error(`${basename}: VoiceOver caption was empty or unreadable`);
  }
  if (!allowUnlabeled && expectedLabel && !last.text.includes(expectedLabel)) {
    throw new Error(
      `${basename}: caption ${JSON.stringify(last.text)} does not contain ${JSON.stringify(expectedLabel)}`,
    );
  }
  return last;
};

const captionRecord = caption => ({
  path: requireArtifactPath(caption.path),
  sha256: sha256(caption.path),
  windowId: caption.windowId,
  rawOcrText: caption.raw,
  text: caption.text,
  captureCommand:
    `screencapture -x -l ${caption.windowId} ${requireArtifactPath(caption.path)}`,
  ocrCommand:
    `xcrun swift ${ocrHelper} ${requireArtifactPath(caption.path)}`,
});

const openItemChooser = async (
  query,
  downCount,
  expectedLabel,
  { allowSpokenUnlabeled = false } = {},
) => {
  await activateBrowser();
  await sleep(300);
  const navigation = [];
  sendKey(34);
  navigation.push(shortcutRecord("VO+I", 34));
  await sleep(950);
  typeText(query);
  navigation.push(typeRecord(query));
  await sleep(800);
  for (let index = 0; index < downCount; index += 1) {
    sendKey(125);
    navigation.push(shortcutRecord("Down", 125));
    await sleep(650);
  }
  const chooserCaption = await captureCaption({
    basename:
      `chooser-${query.replace(/[^a-zA-Z0-9]+/g, "-").toLowerCase()}-` +
      `${Math.max(downCount, 1)}`,
    expectedLabel,
  });
  sendKey(49);
  navigation.push(shortcutRecord("VO+Space", 49));
  await sleep(1150);
  const spoken = await captureCaption({
    basename: `spoken-${query.replace(/[^a-zA-Z0-9]+/g, "-").toLowerCase()}`,
    expectedLabel,
    allowUnlabeled: allowSpokenUnlabeled,
  });
  return {
    navigation,
    chooserCaption,
    spoken,
  };
};

const dismissDialog = async session => {
  const before = await pageState(session);
  await evaluate(session, `document.querySelector('[data-moui-semantic-id="${dialogId}"]')?.focus()`);
  for (const type of ["keyDown", "keyUp"]) {
    await session.send("Input.dispatchKeyEvent", {
      type,
      key: "Escape",
      code: "Escape",
      windowsVirtualKeyCode: 27,
      nativeVirtualKeyCode: 27,
    });
  }
  await sleep(900);
  const after = await waitFor(
    async () => {
      const state = await pageState(session);
      return state.ids.includes(separatorId) &&
        !state.ids.includes(dialogId) ? state : undefined;
    },
    "dialog dismissal",
    8000,
  );
  return {
    kind: "cdp-focus-and-escape",
    command: `Runtime.evaluate focus [data-moui-semantic-id="${dialogId}"]; Input.dispatchKeyEvent Escape`,
    generationBefore: before.generation,
    generationAfter: after.generation,
    idsAfter: after.ids.filter(id => id !== separatorId),
    status: "passed",
  };
};

const writeBlocked = async ({
  error,
  status,
  host,
  browser,
  command,
  kind = "host-prerequisite",
  missing = "a complete VoiceOver L3 capture",
}) => {
  const observedAt = new Date().toISOString();
  const blocked = {
    schemaVersion: 1,
    kind: "web-voiceover-blocked",
    level: "L3",
    family: "chrome",
    observedAt,
    error: `${error}`,
    host,
    browser,
    voiceOver: status?.voiceOver ?? null,
    accessibilityTrusted: status?.accessibilityTrusted ?? null,
    command,
  };
  writeJson(resolve(repoRoot, blockedArtifact), blocked);
  const matrix = readJson(matrixPath);
  const entry = {
    family: "chrome",
    label: "Google Chrome",
    engine: "chromium",
    status: "blocked",
    captureMethod: "not-captured",
    navigationKind: "not-run",
    activationKind: "not-run",
    reason:
      "The Chrome VoiceOver L3 session did not complete. No AX tree, DOM semantics, or typed label was promoted to screen-reader evidence.",
    browser,
    blocker: {
      kind,
      missing,
      detail: `${error}`,
    },
    provenance: {
      kind: "matching-host-artifact",
      verifiedOn: observedAt.slice(0, 10),
      observedAt,
      host: host.host,
      os: host.os,
      osBuild: host.osBuild,
      architecture: host.architecture,
      commit: run("git", ["rev-parse", "HEAD"]).stdout,
      tool: "scripts/capture-web-voiceover-session.mjs",
      commands: [command],
      artifact: blockedArtifact,
      artifactSha256: sha256(resolve(repoRoot, blockedArtifact)),
      manifest: blockedArtifact,
      reproduceCommand: command,
    },
  };
  const index = matrix.screenReaderL3.families.findIndex(item => item.family === "chrome");
  if (index >= 0) matrix.screenReaderL3.families[index] = entry;
  matrix.screenReaderL3.screenReaderEvidence = "not-claimed";
  matrix.screenReaderL3.evidenceBoundary =
    "No Web VoiceOver L3 session is currently claimed. Chrome L2 AX-tree evidence " +
    "and the blocked Chrome VoiceOver attempt are separate; AX trees, DOM roles/ARIA, " +
    "source labels, and typed strings are never promoted to L3 speech.";
  matrix.screenReaderL3.claim.scope =
    `No Web VoiceOver L3 session is claimed; the latest Chrome attempt was blocked: ${error}`;
  writeJson(matrixPath, matrix);
  console.error(`wrote blocked Web VoiceOver L3 record: ${error}`);
};

const main = async () => {
  const args = process.argv.slice(2);
  const options = parseArgs(args);
  const command = shellCommand(args);
  const host = hostFacts();
  const startedAt = new Date().toISOString();
  let session = null;
  let statusStart = null;
  let statusEnd = null;
  let browser = null;
  let voiceOver = null;
  let failure = null;
  try {
    if (process.platform !== "darwin") {
      throw new Error(`VoiceOver L3 requires macOS; observed ${process.platform}`);
    }
    if (run("git", ["status", "--porcelain", "--untracked-files=no"]).stdout) {
      throw new Error("tracked source changes are not committed; voice-over evidence must name a clean head");
    }
    if (!options.force &&
        [options.session, options.manifest].some(path =>
          existsSync(resolve(repoRoot, path)))) {
      throw new Error(
        "existing VoiceOver L3 artifacts are present; pass --force to replace them",
      );
    }
    const commit = run("git", ["rev-parse", "HEAD"]).stdout;
    statusStart = collectVoiceOverStatus();
    writeJson(resolve(repoRoot, statusStartArtifact), statusStart);
    if (statusStart.platformSupported !== true) {
      throw new Error("the host is not a supported macOS VoiceOver host");
    }
    if (statusStart.accessibilityTrusted !== true) {
      throw new Error(
        "Accessibility permission is not granted to the shell or agent host; " +
        "grant Accessibility permission and rerun",
      );
    }
    if (statusStart.voiceOver?.running !== true) {
      throw new Error(
        "VoiceOver is not running; launch VoiceOver explicitly before this capture",
      );
    }
    voiceOver = {
      version: statusStart.voiceOver.version,
      build: statusStart.voiceOver.build,
      pid: statusStart.voiceOver.pid,
      runningAtBegin: true,
      runningAtEnd: false,
      accessibilityTrusted: true,
    };
    const version = await fetchJson(`${options.cdpUrl}/json/version`);
    const product = splitBrowserProduct(version.Browser ?? "unknown");
    const targets = await fetchJson(`${options.cdpUrl}/json/list`);
    let target = targets.find(item =>
      item.type === "page" &&
      `${item.url ?? ""}`.includes("/examples/showcase/web_wasm/"),
    );
    if (!target) {
      target = await fetchJson(`${options.cdpUrl}/json/new?about:blank`, { method: "PUT" });
    }
    session = new CdpSession(target.webSocketDebuggerUrl, options.timeoutMs);
    await session.connect();
    for (const domain of ["Page", "Runtime", "DOM"]) {
      await session.send(`${domain}.enable`);
    }
    await session.send("Page.bringToFront");
    await session.send("Page.navigate", {
      url:
        `${options.baseUrl}/examples/showcase/web_wasm/index.html` +
        `?debug=1&section=accessibility-probe&observation=${Date.now()}`,
    });
    const initial = await waitFor(
      async () => {
        const state = await pageState(session);
        return state.ids.length === 11 &&
          state.ids.includes("a11y.button") &&
          state.ids.includes(separatorId) ? state : undefined;
      },
      "canonical Probe semantics",
      options.timeoutMs,
    );
    const route = `${initial.runtimeLog}`.includes("WebGPU ready.")
      ? "browser-webgpu"
      : `${initial.runtimeLog}`.includes("switching to Canvas2D renderer")
        ? "browser-canvas2d"
        : "";
    if (initial.navigatorGpu !== true || route !== "browser-webgpu") {
      throw new Error(
        `Chrome did not expose a WebGPU presenter route; navigator.gpu=${initial.navigatorGpu}, route=${route || "unobserved"}`,
      );
    }
    const identity = inferBrowserIdentity(product.product, initial.userAgent);
    if (identity.family !== "chrome" || identity.engine !== "chromium") {
      throw new Error(
        `CDP product ${product.product} and user agent did not identify Chrome/Chromium`,
      );
    }
    browser = {
      family: "chrome",
      engine: "chromium",
      product: product.product,
      version: product.version,
      userAgent: initial.userAgent,
      presenterRoute: route,
    };
    await session.send("Accessibility.enable");
    const axTree = await session.send("Accessibility.getFullAXTree");
    const mappedSeparator = await canonicalAxNode(
      session,
      axTree.nodes ?? [],
      separatorId,
    );
    if (!mappedSeparator ||
        (mappedSeparator.axNode.role?.value ??
          mappedSeparator.axNode.role) !== "separator") {
      throw new Error(
        `the canonical separator ${separatorId} was absent from the Chrome AX tree`,
      );
    }
    const separator = mappedSeparator.axNode;
    if (initial.ids.includes(dialogId)) {
      await dismissDialog(session);
    }
    await activateBrowser();
    await sleep(400);
    osa('tell application "System Events" to key code 53');
    await sleep(500);

    const observations = [];
    let dialogEvidence = null;
    for (const id of navigationOrder) {
      const state = await pageState(session);
      if (!state.ids.includes(id)) {
        throw new Error(`canonical id ${id} was absent before navigation`);
      }
      if (state.ids.includes(dialogId)) {
        throw new Error(`the modal dialog was open before ${id} navigation`);
      }
      const query = queryFor(id, state);
      const expectedLabel = labelFor(id);
      const downCount = selectionDownsFor(id);
      const result = await openItemChooser(query, downCount, expectedLabel);
      const observedAt = new Date().toISOString();
      const after = await pageState(session);
      observations.push({
        id,
        navigation: result.navigation,
        chooserCaption: {
          ...captionRecord(result.chooserCaption),
          text: result.chooserCaption.text,
        },
        spokenText: result.spoken.text,
        rawOcrText: result.spoken.raw,
        source: "voiceover-caption-ocr",
        result: "observed",
        observedAt,
        generation: after.generation,
        caption: captionRecord(result.spoken),
      });
      if (id === "a11y.button") {
        const beforeActivation = await pageState(session);
        sendKey(49);
        await sleep(1100);
        const activationCaption = await captureCaption({
          basename: "dialog-activation",
          allowUnlabeled: true,
        });
        const modal = await waitFor(
          async () => {
            const modalState = await pageState(session);
            return modalState.ids.length === 1 && modalState.ids[0] === dialogId
              ? modalState
              : undefined;
          },
          "dialog activation",
          8000,
        );
        const dialogNavigation = await openItemChooser(
          "Probe dialog",
          1,
          labelFor(dialogId),
          { allowSpokenUnlabeled: true },
        );
        const dialogObservedAt = new Date().toISOString();
        dialogEvidence = {
          activationTarget: "a11y.button",
          dialogId,
          dialogInitiallyPresent: initial.ids.includes(dialogId),
          backgroundIsolated: modal.ids.length === 1 && modal.ids[0] === dialogId,
          beforeGeneration: beforeActivation.generation,
          afterGeneration: modal.generation,
          beforeIds: beforeActivation.ids.filter(item => item !== separatorId),
          afterIds: modal.ids,
          activation: [
            shortcutRecord("VO+Space", 49),
          ],
          activationSpokenText: activationCaption.text,
          activationRawOcrText: activationCaption.raw,
          activationCaption: captionRecord(activationCaption),
          spokenOutput: {
            id: dialogId,
            navigation: dialogNavigation.navigation,
            chooserCaption: {
              ...captionRecord(dialogNavigation.chooserCaption),
              text: dialogNavigation.chooserCaption.text,
            },
            spokenText: dialogNavigation.spoken.text,
            rawOcrText: dialogNavigation.spoken.raw,
            source: "voiceover-caption-ocr",
            result: "observed",
            observedAt: dialogObservedAt,
            generation: modal.generation,
            caption: captionRecord(dialogNavigation.spoken),
          },
          dismissal: await dismissDialog(session),
        };
      }
    }
    if (!dialogEvidence) {
      throw new Error("the dialog activation was not captured");
    }
    const afterDismiss = await pageState(session);
    if (!afterDismiss.ids.includes(separatorId)) {
      throw new Error("the canonical separator was absent after dialog dismissal");
    }
    const structuralEvidence = [
      {
        id: separatorId,
        presentInAxTree: true,
        axRole: separator.role?.value ?? separator.role ?? "",
        navigable: false,
        linearTraversal: "excluded",
        reason: probe.screenReaderCoverage.structuralPolicy[separatorId],
        result: "observed",
      },
    ];
    statusEnd = collectVoiceOverStatus();
    writeJson(resolve(repoRoot, statusEndArtifact), statusEnd);
    if (statusEnd.voiceOver?.running !== true ||
        statusEnd.voiceOver?.pid !== voiceOver.pid) {
      throw new Error(
        "the same VoiceOver process observed at session start was not running at session end",
      );
    }
    if (statusEnd.accessibilityTrusted !== true) {
      throw new Error("Accessibility permission was not trusted at session end");
    }
    voiceOver.runningAtEnd = true;
    const observedAt = new Date().toISOString();
    const commands = [...new Set([
      command,
      `xcrun swift ${axHelper} caption-window`,
      `node ${statusRecorder} --status`,
      `osascript -e 'tell application "Google Chrome" to activate'`,
      `osascript -e 'tell application "System Events" to key code 53'`,
      ...observations.flatMap(item => item.navigation.map(step => step.command)),
      ...observations.flatMap(item => [
        item.chooserCaption.captureCommand,
        item.chooserCaption.ocrCommand,
        item.caption.captureCommand,
        item.caption.ocrCommand,
      ]),
      ...dialogEvidence.activation.map(step => step.command),
      dialogEvidence.activationCaption.captureCommand,
      dialogEvidence.activationCaption.ocrCommand,
      ...dialogEvidence.spokenOutput.navigation.map(step => step.command),
      dialogEvidence.spokenOutput.chooserCaption.captureCommand,
      dialogEvidence.spokenOutput.chooserCaption.ocrCommand,
      dialogEvidence.spokenOutput.caption.captureCommand,
      dialogEvidence.spokenOutput.caption.ocrCommand,
    ])];
    const sessionDocument = {
      schemaVersion: 1,
      kind: "web-voiceover-session",
      level: "L3",
      family: "chrome",
      startedAt,
      observedAt,
      commit,
      host: host.host,
      os: host.os,
      osBuild: host.osBuild,
      architecture: host.architecture,
      browser,
      voiceOver,
      statusStart: artifactRecord(statusStartArtifact, "voiceover-status-start"),
      statusEnd: artifactRecord(statusEndArtifact, "voiceover-status-end"),
      observations,
      structuralEvidence,
      dialogEvidence,
      permissions: {
        accessibilityTrusted: true,
        keyboardShortcutsSent: true,
        voiceOverControlAutomationUsed: false,
        captionCaptureAutomationUsed: true,
      },
      commands,
    };
    writeJson(resolve(repoRoot, options.session), sessionDocument);
    const sessionHash = sha256(resolve(repoRoot, options.session));
    const entry = {
      family: "chrome",
      label: "Google Chrome",
      engine: "chromium",
      status: "passed",
      captureMethod: "voiceover-caption-ocr",
      navigationKind: "voiceover-item-chooser",
      activationKind: "voiceover-vo-space",
      browser,
      voiceOver,
      reason:
        `Chrome ${browser.version} exposed all canonical Probe controls to VoiceOver ${voiceOver.version} ` +
        `(${voiceOver.build}) through a real macOS Item Chooser session. Ten non-dialog controls and the ` +
        `activated dialog produced OCR-decoded VoiceOver captions; the dialog opened from a real VO+Space ` +
        `activation and advanced semantics ${dialogEvidence.beforeGeneration} -> ${dialogEvidence.afterGeneration}. ` +
        `The separator is structural AX evidence only and is not claimed as speech.`,
      provenance: {
        kind: "matching-host-artifact",
        authorizedBy: options.authorizedBy,
        authorization: options.authorization,
        verifiedOn: observedAt.slice(0, 10),
        observedAt,
        host: host.host,
        os: host.os,
        osBuild: host.osBuild,
        architecture: host.architecture,
        commit,
        tool: "scripts/capture-web-voiceover-session.mjs",
        commands,
        artifact: requireArtifactPath(options.session),
        artifactSha256: sessionHash,
        manifest: requireArtifactPath(options.manifest),
        reproduceCommand: command,
      },
      observations: observations.map(item => ({
        id: item.id,
        navigation: item.navigation,
        chooserCaption: {
          path: item.chooserCaption.path,
          sha256: item.chooserCaption.sha256,
          windowId: item.chooserCaption.windowId,
          rawOcrText: item.chooserCaption.rawOcrText,
          text: item.chooserCaption.text,
        },
        spokenText: item.spokenText,
        rawOcrText: item.rawOcrText,
        source: item.source,
        result: item.result,
        observedAt: item.observedAt,
        caption: item.caption,
      })),
      structuralEvidence,
      dialogEvidence,
    };
    const manifestDocument = {
      schemaVersion: 1,
      kind: "web-voiceover-l3-manifest",
      level: "L3",
      family: "chrome",
      session: {
        path: requireArtifactPath(options.session),
        sha256: sessionHash,
      },
      evidence: entry,
    };
    writeJson(resolve(repoRoot, options.manifest), manifestDocument);
    const matrix = readJson(matrixPath);
    matrix.screenReaderL3.screenReaderEvidence = "claimed";
    matrix.screenReaderL3.screenReader = {
      name: "VoiceOver",
      version: voiceOver.version,
      build: voiceOver.build,
    };
    matrix.screenReaderL3.claim.scope =
      `${browser.product} ${browser.version} on ${host.os} (${host.osBuild}), ` +
      `${host.architecture}, with VoiceOver ${voiceOver.version} (${voiceOver.build})`;
    matrix.screenReaderL3.evidenceBoundary =
      "L3 is only the observed VoiceOver session over the matching-host Chrome Showcase " +
      "Probe: browser identity, live VoiceOver process, Accessibility permission, Item " +
      "Chooser navigation, OCR-decoded caption PNGs, and dialog generation receipts. " +
      "AX trees, DOM roles/ARIA, source labels, and typed strings are never promoted to " +
      "L3 speech. Safari, Edge, and Firefox L3 remain separate and unverified; Firefox " +
      "WebGPU remains blocked and Canvas2D is not a WebGPU pass.";
    const index = matrix.screenReaderL3.families.findIndex(item => item.family === "chrome");
    if (index < 0) throw new Error("screenReaderL3.families is missing chrome");
    matrix.screenReaderL3.families[index] = entry;
    writeJson(matrixPath, matrix);
    const errors = validateWebScreenReaderL3Section(
      repoRoot,
      matrix.screenReaderL3,
      probe,
      { requirePassed: true, requireArtifacts: true, requireFamily: "chrome" },
    );
    if (errors.length > 0) {
      throw new Error(`captured L3 evidence did not validate: ${errors.join("; ")}`);
    }
    console.log(`wrote Web VoiceOver L3 session: ${requireArtifactPath(options.session)}`);
    console.log(`wrote Web VoiceOver L3 manifest: ${requireArtifactPath(options.manifest)}`);
    console.log(`spoken observations: ${observations.length} + dialog`);
    return 0;
  } catch (error) {
    failure = error;
    try {
      await writeBlocked({
        error: error.message,
        status: statusEnd ?? statusStart,
        host,
        browser: browser ?? {
          family: "chrome",
          engine: "chromium",
          product: "Chrome",
          version: "unknown",
          userAgent: "unknown",
          presenterRoute: "browser-canvas2d",
        },
        command,
      });
    } catch (writeError) {
      console.error(`could not write blocked record: ${writeError.message}`);
    }
    console.error(error.stack || error.message);
    return 1;
  } finally {
    session?.close();
  }
};

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  main().then(code => process.exit(code)).catch(error => {
    console.error(error.stack || error.message);
    process.exit(1);
  });
}
