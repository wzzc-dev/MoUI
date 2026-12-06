#!/usr/bin/env node

import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import {
  validateScenarioManifest,
  validateVoiceOverManifest,
} from "./validate-macos-accessibility-scenarios.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const catalogPath = "checks/accessibility-macos-scenarios.json";
const statusRecorder = "scripts/record-macos-voiceover-evidence.mjs";
const axHelper = "scripts/macos-voiceover-ax.swift";
const ocrHelper = "scripts/macos-caption-ocr.swift";
const defaultL2Manifest = "artifacts/accessibility/macos/scenarios/manifest.json";
const defaultVoiceOverManifest =
  "artifacts/accessibility/macos/scenarios/voiceover/manifest.json";
const captionRoot = "artifacts/accessibility/macos/scenarios/voiceover/captions";

const usage = () => {
  console.error(
    "Usage: node scripts/capture-macos-voiceover-scenarios.mjs " +
    "--authorized-by NAME [--l2-manifest PATH] [--manifest PATH] " +
    "[--timeout-ms N] [--force]\n" +
    "\nThis owner-authorized assisted capture launches the two matrix apps, " +
    "uses VoiceOver semantic-search commands to move its cursor, performs AX " +
    "actions, and records only the on-screen VoiceOver caption decoded with " +
    "Vision OCR. It never launches or toggles VoiceOver and never copies " +
    "source labels into caption evidence.",
  );
};

const parseArgs = args => {
  const options = {
    authorizedBy: "",
    l2Manifest: defaultL2Manifest,
    manifest: defaultVoiceOverManifest,
    timeoutMs: 20000,
    force: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (["--authorized-by", "--l2-manifest", "--manifest", "--timeout-ms"].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--authorized-by") options.authorizedBy = value.trim();
      if (arg === "--l2-manifest") options.l2Manifest = value;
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
  if (!options.authorizedBy) {
    throw new Error("--authorized-by is required for an owner-authorized VoiceOver session");
  }
  if (!Number.isFinite(options.timeoutMs) || options.timeoutMs <= 0) {
    throw new Error("--timeout-ms must be positive");
  }
  return options;
};

const run = (command, args, { allowFailure = false, timeout } = {}) => {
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

const sleep = milliseconds =>
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, milliseconds);
const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const ensureDir = path => mkdirSync(dirname(path), { recursive: true });
const toRepoPath = path => relative(repoRoot, path).split(sep).join("/");
const ensureInsideArtifacts = path => {
  const repoPath = toRepoPath(path);
  if (!repoPath.startsWith("artifacts/") || repoPath.includes("..")) {
    throw new Error(`evidence path must stay under artifacts/: ${path}`);
  }
  return repoPath;
};
const writeJson = (path, value) => {
  ensureDir(path);
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
};
const readJson = path => JSON.parse(readFileSync(path, "utf8"));

const ax = (...args) => run("xcrun", ["swift", axHelper, ...args]);
const ocr = path =>
  run("xcrun", ["swift", ocrHelper, path]).stdout
    .split("\n")
    .map(line => line.trim())
    .filter(Boolean)
    .join(" ")
    .replace(/\s+/g, " ")
    .trim();
const captionWindowNumber = () => ax("caption-window").stdout;
const press = (pid, identifier, action) =>
  ax("press", String(pid), identifier, action);
const menuOpen = (pid, title) => ax("menu-open", String(pid), title);
const hasDialog = pid => ax("has-dialog", String(pid)).stdout === "true";
const windowState = pid => JSON.parse(ax("windows", String(pid)).stdout);

const osascript = (script, args = []) =>
  run("osascript", ["-e", script, ...(args.length > 0 ? ["--", ...args] : [])]).stdout;
const voiceOverReset = () => osascript(
  "tell application \"VoiceOver\"\n" +
  "  tell vo cursor to move to first item\n" +
  "  delay 0.2\n" +
  "  return text under cursor of vo cursor\n" +
  "end tell",
);
const voiceOverFind = (command, target, maxSteps = 100) => {
  const script =
    "on run argv\n" +
    "set theCommand to item 1 of argv\n" +
    "set targetText to item 2 of argv\n" +
    "set maxSteps to item 3 of argv as integer\n" +
    "tell application \"VoiceOver\"\n" +
    "  tell vo cursor to move to first item\n" +
    "  repeat with step from 1 to maxSteps\n" +
    "    tell commander to perform command theCommand\n" +
    "    delay 0.12\n" +
    "    set currentText to text under cursor of vo cursor\n" +
    "    if currentText contains targetText then return currentText\n" +
    "  end repeat\n" +
    "end tell\n" +
    "error \"VoiceOver target not found: \" & targetText\n" +
    "end run";
  return osascript(script, [command, target, String(maxSteps)]);
};
const activateAndKey = (pid, keyCode, { shift = false } = {}) => {
  const args = ["key", String(pid), String(keyCode), "--vo", "--no-activate"];
  if (shift) args.push("--shift");
  ax(...args);
};
const activateApp = pid => {
  run("osascript", [
    "-e",
    "tell application \"System Events\" to set frontmost of " +
    `first process whose unix id is ${pid} to true`,
  ]);
};
const scenarioFor = (catalog, id) => {
  const scenario = catalog.scenarios.find(item => item.id === id);
  if (!scenario) throw new Error(`catalog is missing ${id}`);
  return scenario;
};
const contextFor = (scenario, captionWindow) => ({ scenario, captionWindow });

const captionMatches = (caption, expect) => {
  const all = expect?.all ?? [];
  const any = expect?.any ?? [];
  if (all.some(token => !caption.includes(token))) return false;
  return any.length === 0 || any.some(token => caption.includes(token));
};

const captionFailure = (expect, caption) => {
  for (const token of expect?.all ?? []) {
    if (!caption.includes(token)) {
      return `caption is missing ${JSON.stringify(token)}; observed ${JSON.stringify(caption)}`;
    }
  }
  const any = expect?.any ?? [];
  if (any.length > 0 && !any.some(token => caption.includes(token))) {
    return `caption is missing one of ${JSON.stringify(any)}; observed ${JSON.stringify(caption)}`;
  }
  return "";
};

const captureCaption = ({
  scenario,
  expectation,
  expect,
  captionWindow,
  initialDelayMs = 900,
  attempts = 8,
}) => {
  const screenshotPath = resolve(
    repoRoot,
    captionRoot,
    `${scenario}-${expectation}.png`,
  );
  ensureDir(screenshotPath);
  sleep(initialDelayMs);
  let last = "";
  let failure = "";
  for (let attempt = 0; attempt < attempts; attempt += 1) {
    run("screencapture", ["-x", "-l", captionWindow, screenshotPath]);
    last = ocr(screenshotPath);
    if (last && captionMatches(last, expect)) {
      return {
        caption: last,
        screenshot: ensureInsideArtifacts(screenshotPath),
        screenshotSha256: sha256(screenshotPath),
      };
    }
    failure = captionFailure(expect, last);
    sleep(450);
  }
  throw new Error(`${scenario}/${expectation}: ${failure || "VoiceOver caption was empty"}`);
};

const appById = (catalog, id) => {
  const app = catalog.apps.find(item => item.id === id);
  if (!app) throw new Error(`catalog is missing app ${id}`);
  return app;
};
const launchApp = app => {
  const executable = resolve(repoRoot, app.executable);
  if (!existsSync(executable)) {
    throw new Error(`missing app binary: ${app.executable}; build the matrix apps first`);
  }
  const child = spawn(executable, [], {
    cwd: repoRoot,
    env: { ...process.env, ...(app.launchEnv ?? {}) },
    stdio: ["ignore", "ignore", "ignore"],
  });
  return child;
};
const waitForWindow = (pid, timeoutMs) => {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const state = windowState(pid);
    if (state.count > 0) return state;
    sleep(150);
  }
  throw new Error(`app pid ${pid} did not expose an AX window within ${timeoutMs}ms`);
};
const stopApp = child => {
  if (!child || child.exitCode !== null) return;
  child.kill("SIGTERM");
  const deadline = Date.now() + 4000;
  while (child.exitCode === null && Date.now() < deadline) sleep(100);
  if (child.exitCode === null) child.kill("SIGKILL");
};

const scenarioEvents = new Map();
const addEvent = (scenario, event) => {
  if (!scenarioEvents.has(scenario)) scenarioEvents.set(scenario, []);
  scenarioEvents.get(scenario).push({
    at: new Date().toISOString(),
    source: "voiceover-caption-ocr",
    result: "observed",
    ...event,
  });
};

const observed = (context, {
  identifier,
  action,
  expectation,
  expect,
  cursorText,
  ...captureOptions
}) => {
  const evidence = captureCaption({ ...context, expectation, expect, ...captureOptions });
  addEvent(context.scenario, {
    identifier,
    action,
    expectation,
    caption: evidence.caption,
    screenshot: evidence.screenshot,
    screenshotSha256: evidence.screenshotSha256,
    ...(cursorText ? { cursorText } : {}),
  });
  return evidence;
};

const captureMenuScenario = (pid, captionWindow, catalog) => {
  const menu = scenarioFor(catalog, "macos.menu.command");
  activateApp(pid);
  sleep(300);
  voiceOverReset();
  menuOpen(pid, "Accessibility Probe");
  observed(contextFor("macos.menu.command", captionWindow), {
    identifier: "menu:Accessibility Probe",
    action: "AXPress opened the Accessibility Probe application menu",
    expectation: "menu-summary",
    expect: menu.voiceOverExpect["menu-summary"],
  });
  activateAndKey(pid, 125);
  observed(contextFor("macos.menu.command", captionWindow), {
    identifier: "menu-item:Probe menu action",
    action: "VO+Down moved to the Probe menu action",
    expectation: "menu-item",
    expect: menu.voiceOverExpect["menu-item"],
  });
};

const captureDialogScenario = (pid, captionWindow, catalog) => {
  const dialog = scenarioFor(catalog, "macos.dialog.modal");
  activateApp(pid);
  sleep(300);
  const cursorText = voiceOverFind("find next button", "Open probe dialog");
  observed(contextFor("macos.dialog.modal", captionWindow), {
    identifier: "a11y.button",
    action: "VoiceOver find next button reached a11y.button",
    expectation: "button",
    expect: dialog.voiceOverExpect.button,
    cursorText,
  });
  press(pid, "a11y.button", "AXPress");
  if (!hasDialog(pid)) throw new Error("AXPress on a11y.button did not open a11y.dialog");
  observed(contextFor("macos.dialog.modal", captionWindow), {
    identifier: "a11y.dialog",
    action: "AXPress opened the modal a11y.dialog and VoiceOver announced it",
    expectation: "dialog",
    expect: dialog.voiceOverExpect.dialog,
    initialDelayMs: 1200,
  });
  press(pid, "a11y.dialog", "AXCancel");
  if (hasDialog(pid)) throw new Error("AXCancel did not dismiss a11y.dialog");
};

const captureTextScenario = (pid, captionWindow, catalog) => {
  const text = scenarioFor(catalog, "macos.text.ime");
  activateApp(pid);
  sleep(300);
  const cursorText = voiceOverFind("find next text field", "Probe text");
  observed(contextFor("macos.text.ime", captionWindow), {
    identifier: "a11y.textfield",
    action: "VoiceOver find next text field reached a11y.textfield",
    expectation: "textfield",
    expect: text.voiceOverExpect.textfield,
    cursorText,
  });
};

const captureDynamicScenario = (pid, captionWindow, catalog) => {
  const dynamic = scenarioFor(catalog, "macos.dynamic.live-region");
  activateApp(pid);
  sleep(300);
  const cursorText = voiceOverFind("find next checkbox", "Enable feature");
  observed(contextFor("macos.dynamic.live-region", captionWindow), {
    identifier: "a11y.checkbox",
    action: "VoiceOver find next checkbox reached a11y.checkbox",
    expectation: "checkbox",
    expect: dynamic.voiceOverExpect.checkbox,
    cursorText,
  });
  press(pid, "a11y.checkbox", "AXPress");
  observed(contextFor("macos.dynamic.live-region", captionWindow), {
    identifier: "a11y.status",
    action: "AXPress changed the checkbox and VoiceOver announced the live status",
    expectation: "live-announcement",
    expect: dynamic.voiceOverExpect["live-announcement"],
    initialDelayMs: 1200,
    attempts: 16,
  });
};

const captureMultiWindowScenario = (pid, captionWindow, catalog) => {
  const scenario = scenarioFor(catalog, "macos.multiwindow");
  const context = contextFor("macos.multiwindow", captionWindow);
  activateApp(pid);
  sleep(300);
  const before = windowState(pid);
  if (before.count !== 1) {
    throw new Error(`multi-window app must start with one window; observed ${before.count}`);
  }
  const mainCursorText = voiceOverReset();
  observed(context, {
    identifier: "scenario.multiwindow.main.title",
    action: "VoiceOver moved to the first item in the main window",
    expectation: "main-window",
    expect: scenario.voiceOverExpect["main-window"],
    cursorText: mainCursorText,
  });
  const openCursorText = voiceOverFind("find next button", "Open Inspector", 20);
  observed(context, {
    identifier: "scenario.multiwindow.open",
    action: "VoiceOver find next button reached Open Inspector",
    expectation: "open-button",
    expect: scenario.voiceOverExpect["open-button"],
    cursorText: openCursorText,
  });
  press(pid, "scenario.multiwindow.open", "AXPress");
  const deadline = Date.now() + 5000;
  while (windowState(pid).count !== 2 && Date.now() < deadline) sleep(120);
  if (windowState(pid).count !== 2) {
    throw new Error("Open Inspector did not create a second AX window");
  }
  sleep(700);
  const inspectorCursorText = voiceOverReset();
  observed(context, {
    identifier: "scenario.multiwindow.inspector.title",
    action: "VoiceOver moved to the first item in the Inspector window",
    expectation: "inspector",
    expect: scenario.voiceOverExpect.inspector,
    cursorText: inspectorCursorText,
  });
  press(pid, "scenario.multiwindow.close", "AXPress");
  const closeDeadline = Date.now() + 5000;
  while (windowState(pid).count !== 1 && Date.now() < closeDeadline) sleep(120);
  if (windowState(pid).count !== 1) {
    throw new Error("Close Inspector did not restore one AX window");
  }
};

const buildVoiceOverManifest = ({
  options,
  l2,
  l2Path,
  status,
  apps,
  startedAt,
  endedAt,
  catalog,
}) => {
  const scenarios = catalog.scenarios.map(scenario => {
    const events = scenarioEvents.get(scenario.id) ?? [];
    return {
      id: scenario.id,
      title: scenario.title,
      status: events.length > 0 ? "passed" : "failed",
      events,
    };
  });
  const command = [
    "node",
    "scripts/capture-macos-voiceover-scenarios.mjs",
    ...process.argv.slice(2),
  ].map(value => /\s/.test(value) ? JSON.stringify(value) : value).join(" ");
  return {
    schemaVersion: 1,
    kind: "macos-accessibility-scenario-voiceover",
    level: "L3",
    screenReader: "VoiceOver",
    commit: l2.commit,
    host: l2.host,
    os: l2.os,
    architecture: l2.architecture,
    recordedAt: new Date().toISOString(),
    authorizedBy: options.authorizedBy,
    session: {
      startedAt,
      endedAt,
      mode: "owner-authorized-assisted",
      transcriptionMethod: "voiceover-caption-ocr",
      navigationMethod: "voiceover-applescript-semantic-search",
      voiceOverPid: status.voiceOver.pid,
      operator: options.authorizedBy,
    },
    voiceOver: {
      running: status.voiceOver.running === true,
      pid: status.voiceOver.pid,
      version: status.voiceOver.version,
      build: status.voiceOver.build,
    },
    l2Evidence: {
      path: l2Path,
      sha256: sha256(resolve(repoRoot, l2Path)),
      commit: l2.commit,
      host: l2.host,
      result: l2.result,
    },
    apps,
    scenarios,
    command,
    result: "passed",
    failures: [],
    unverifiedCapabilities: [
      "other screen readers",
      "audio-level VoiceOver speech capture",
      "typed-character speech; native IME and AX text actions are validated separately",
      "scenarios outside the canonical five-scenario matrix",
    ],
  };
};

const main = async () => {
  const options = parseArgs(process.argv.slice(2));
  const catalog = readJson(resolve(repoRoot, catalogPath));
  const l2Path = ensureInsideArtifacts(resolve(repoRoot, options.l2Manifest));
  const l2Absolute = resolve(repoRoot, l2Path);
  const manifestAbsolute = resolve(repoRoot, options.manifest);
  const manifestPath = ensureInsideArtifacts(manifestAbsolute);
  if (!existsSync(l2Absolute)) {
    throw new Error(`AX L2 manifest does not exist: ${l2Path}`);
  }
  if (existsSync(manifestAbsolute) && !options.force) {
    throw new Error(`VoiceOver manifest already exists: ${manifestPath}; pass --force to replace it`);
  }
  const l2 = readJson(l2Absolute);
  const head = run("git", ["rev-parse", "HEAD"]).stdout;
  if (!/^[0-9a-f]{40}$/.test(head)) throw new Error("cannot determine the current git HEAD");
  if (l2.commit !== head) {
    throw new Error(`AX L2 commit ${l2.commit} does not match HEAD ${head}`);
  }
  const dirty = run("git", ["status", "--porcelain", "--untracked-files=normal"]).stdout;
  if (dirty) {
    throw new Error("source changes are present; commit the matrix before recording final evidence");
  }
  const l2Failures = validateScenarioManifest(l2, catalog, {
    requirePassed: true,
    repoRoot,
  });
  if (l2Failures.length > 0) {
    throw new Error(`AX L2 manifest is not valid: ${l2Failures.join("; ")}`);
  }

  const status = JSON.parse(
    run("node", [statusRecorder, "--status"]).stdout,
  );
  if (status.accessibilityTrusted !== true) {
    throw new Error("Accessibility permission is not granted to the capture host");
  }
  if (status.voiceOver?.running !== true) {
    throw new Error("VoiceOver is not running; this capture never launches or toggles it");
  }
  if (!status.voiceOver?.version || !status.voiceOver?.build) {
    throw new Error("VoiceOver version/build could not be observed");
  }

  const captionWindow = captionWindowNumber();
  const apps = [];
  let currentApp = null;
  try {
    for (const scenario of catalog.scenarios) {
      const app = appById(catalog, scenario.app);
      currentApp = launchApp(app);
      const state = waitForWindow(currentApp.pid, options.timeoutMs);
      let appEntry = apps.find(item => item.id === app.id);
      if (!appEntry) {
        appEntry = {
          id: app.id,
          route: app.route,
          binary: app.binary,
          pid: currentApp.pid,
          windows: state.count,
          launches: 0,
          pids: [],
          windowCounts: [],
        };
        apps.push(appEntry);
      }
      appEntry.pid = currentApp.pid;
      appEntry.windows = state.count;
      appEntry.launches += 1;
      appEntry.pids.push(currentApp.pid);
      appEntry.windowCounts.push(state.count);

      if (scenario.id === "macos.menu.command") {
        captureMenuScenario(currentApp.pid, captionWindow, catalog);
      } else if (scenario.id === "macos.dialog.modal") {
        captureDialogScenario(currentApp.pid, captionWindow, catalog);
      } else if (scenario.id === "macos.text.ime") {
        captureTextScenario(currentApp.pid, captionWindow, catalog);
      } else if (scenario.id === "macos.dynamic.live-region") {
        captureDynamicScenario(currentApp.pid, captionWindow, catalog);
      } else if (scenario.id === "macos.multiwindow") {
        captureMultiWindowScenario(currentApp.pid, captionWindow, catalog);
      } else {
        throw new Error(`no VoiceOver capture for ${scenario.id}`);
      }
      stopApp(currentApp);
      currentApp = null;
    }
  } finally {
    stopApp(currentApp);
  }

  const startedAt = [...scenarioEvents.values()]
    .flat()
    .map(event => event.at)
    .sort()[0];
  const endedAt = new Date().toISOString();
  if (!startedAt || Date.parse(endedAt) <= Date.parse(startedAt)) {
    throw new Error("VoiceOver session did not produce ordered event timestamps");
  }
  const manifest = buildVoiceOverManifest({
    options,
    l2,
    l2Path,
    status,
    apps,
    startedAt,
    endedAt,
    catalog,
  });
  const failures = validateVoiceOverManifest(manifest, catalog, l2, { repoRoot });
  if (failures.length > 0) {
    manifest.result = "failed";
    manifest.failures.push(...failures);
  }
  writeJson(manifestAbsolute, manifest);
  if (failures.length > 0) {
    throw new Error(`VoiceOver scenario validation failed: ${failures.join("; ")}`);
  }
  console.log(`wrote ${manifestPath}`);
  console.log(`captured ${[...scenarioEvents.values()].flat().length} caption events`);
};

try {
  await main();
} catch (error) {
  console.error(error.stack ?? error.message);
  process.exit(1);
}
