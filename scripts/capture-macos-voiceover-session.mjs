#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const axHelper = "scripts/macos-voiceover-ax.swift";
const ocrHelper = "scripts/macos-caption-ocr.swift";
const recorder = "scripts/record-macos-voiceover-evidence.mjs";
const validator = "scripts/validate-accessibility-foundation.mjs";
const defaultSession =
  "artifacts/accessibility/macos/voiceover-full/session.json";
const defaultL2 = "artifacts/accessibility/macos/manifest.json";

const usage = () => {
  console.error(
    "Usage:\n" +
    "  node scripts/capture-macos-voiceover-session.mjs " +
    "--authorized-by NAME [--session PATH] [--l2-manifest PATH] " +
    "[--pid SHOWCASE_PID] [--force]\n" +
    "\nThis is an owner-authorized assisted capture. It never launches or " +
    "toggles VoiceOver. It sends ordinary VO keyboard shortcuts, captures " +
    "VoiceOver's on-screen speech caption, decodes that caption with Vision, " +
    "and writes only the observed text.",
  );
};

const parseArgs = args => {
  const options = {
    authorizedBy: "",
    session: defaultSession,
    l2Manifest: defaultL2,
    pid: 0,
    force: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (["--authorized-by", "--session", "--l2-manifest", "--pid"].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--authorized-by") options.authorizedBy = value;
      if (arg === "--session") options.session = value;
      if (arg === "--l2-manifest") options.l2Manifest = value;
      if (arg === "--pid") options.pid = Number(value);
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
    throw new Error("--authorized-by is required for an owner-authorized session");
  }
  if (options.pid && (!Number.isInteger(options.pid) || options.pid <= 0)) {
    throw new Error("--pid must be a positive integer");
  }
  return options;
};

const run = (command, args, { allowFailure = false } = {}) => {
  const result = spawnSync(command, args, {
    cwd: repoRoot,
    encoding: "utf8",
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

const toRepoPath = path => relative(repoRoot, path).split(sep).join("/");
const ensureInsideArtifacts = path => {
  const repoPath = toRepoPath(path);
  if (!repoPath.startsWith("artifacts/") || repoPath.includes("..")) {
    throw new Error(`evidence path must stay under artifacts/: ${path}`);
  }
  return repoPath;
};
const writeJson = (path, value) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
};

const ax = (...args) => run("xcrun", ["swift", axHelper, ...args]);
const sendKey = (keyCode, { shift = false } = {}) => {
  const modifiers = shift
    ? "{control down, option down, shift down}"
    : "{control down, option down}";
  run("osascript", [
    "-e",
    `tell application "System Events" to key code ${keyCode} using ${modifiers}`,
  ]);
};
const inspect = (pid, identifier) => {
  const value = JSON.parse(ax("inspect", String(pid), identifier).stdout);
  return value;
};
const hasDialog = pid => ax("has-dialog", String(pid)).stdout === "true";
const focus = (pid, identifier) => ax("focus", String(pid), identifier);
const press = (pid, identifier, actionName) =>
  ax("press", String(pid), identifier, actionName);
const captionWindow = () => ax("caption-window").stdout;
const ocr = path =>
  run("xcrun", ["swift", ocrHelper, path]).stdout
    .split("\n")
    .map(line => line.trim())
    .filter(Boolean)
    .join(" ")
    .replace(/\s+/g, " ")
    .trim();

const findShowcasePid = () => {
  const result = run("pgrep", ["-f", "_build/.*/macos_skia.exe$"], {
    allowFailure: true,
  });
  const pids = result.stdout
    .split("\n")
    .map(value => Number(value.trim()))
    .filter(value => Number.isInteger(value) && value > 0);
  if (pids.length === 0) {
    throw new Error(
      "no running MoUI Showcase macOS process was found; start it with " +
      "MOUI_ACCESSIBILITY_PROBE=1 MOUI_ACCESSIBILITY_EVIDENCE=1",
    );
  }
  return pids[pids.length - 1];
};

const expectCaption = (step, text) => {
  const all = step.expect?.all ?? [];
  const any = step.expect?.any ?? [];
  for (const token of all) {
    if (!text.includes(token)) {
      throw new Error(
        `${step.identifier}: caption is missing ${JSON.stringify(token)}; observed ${JSON.stringify(text)}`,
      );
    }
  }
  if (any.length > 0 && !any.some(token => text.includes(token))) {
    throw new Error(
      `${step.identifier}: caption is missing one of ${JSON.stringify(any)}; observed ${JSON.stringify(text)}`,
    );
  }
};

const captureCurrentCaption = ({
  pid,
  step,
  index,
  captionDir,
  captionWindowNumber,
}) => {
  let lastText = "";
  for (let attempt = 0; attempt < 4; attempt += 1) {
    sleep(attempt === 0 ? 950 : 450);
    const filename =
      `${String(index).padStart(2, "0")}-` +
      `${step.identifier.replace(/^a11y\./, "")}.png`;
    const path = resolve(captionDir, filename);
    run("screencapture", ["-x", "-l", captionWindowNumber, path]);
    lastText = ocr(path);
    if (lastText && lastText !== "×" && lastText !== "X") {
      break;
    }
  }
  if (!lastText) {
    throw new Error(`${step.identifier}: VoiceOver caption was empty`);
  }
  expectCaption(step, lastText);
  return { text: lastText, path: ensureInsideArtifacts(
    resolve(captionDir, `${String(index).padStart(2, "0")}-${step.identifier.replace(/^a11y\./, "")}.png`),
  ) };
};

const steps = [
  {
    identifier: "a11y.button",
    action: "VO+Left",
    keyCode: 123,
    role: "button",
    traversal: "a11y.checkbox -> a11y.button",
    expect: { all: ["Open probe dialog"] },
  },
  {
    identifier: "a11y.checkbox",
    action: "VO+Right",
    keyCode: 124,
    role: "checkbox",
    traversal: "a11y.button -> a11y.checkbox",
    expect: { all: ["Enable feature"], any: ["checkbox"] },
  },
  {
    identifier: "a11y.slider",
    action: "VO+Right",
    keyCode: 124,
    role: "slider",
    traversal: "a11y.checkbox -> a11y.slider",
    expect: { all: ["Coverage"], any: ["slider"] },
  },
  {
    identifier: "a11y.textfield",
    action: "VO+Right",
    keyCode: 124,
    role: "text field",
    traversal: "a11y.slider -> a11y.textfield",
    expect: { all: ["Probe text"], any: ["text field"] },
  },
  {
    identifier: "a11y.tree",
    action: "VO+Right",
    keyCode: 124,
    role: "tree",
    traversal: "a11y.textfield -> a11y.tree",
    expect: { any: ["表格", "tree"] },
  },
  {
    identifier: "a11y.grid",
    action: "VO+Right",
    keyCode: 124,
    role: "grid",
    traversal: "a11y.tree -> a11y.grid",
    expect: { all: ["Responsive grid"], any: ["grid"] },
  },
  {
    identifier: "a11y.scroll",
    action: "VO+Right",
    keyCode: 124,
    role: "scroll view",
    traversal: "a11y.grid -> a11y.scroll",
    expect: { all: ["Scrollable content"] },
  },
  {
    identifier: "a11y.status",
    action: "VO+Right",
    keyCode: 124,
    role: "status",
    traversal: "a11y.scroll -> a11y.status",
    expect: { all: ["Actions:"] },
  },
  {
    identifier: "a11y.alert",
    action: "VO+Right",
    keyCode: 124,
    role: "alert",
    traversal: "a11y.status -> a11y.alert",
    expect: { all: ["Probe alert"] },
  },
  {
    identifier: "a11y.image",
    action: "VO+Right",
    keyCode: 124,
    role: "image",
    traversal: "a11y.alert -> a11y.image",
    expect: { all: ["MoonBit logo"], any: ["image", "图像"] },
  },
  {
    identifier: "a11y.dialog",
    action: "AXPress a11y.button -> modal VoiceOver focus",
    keyCode: null,
    role: "dialog",
    traversal: "a11y.button activation -> a11y.dialog",
    expect: { all: ["Probe dialog"], any: ["group"] },
  },
];

const main = () => {
  const options = parseArgs(process.argv.slice(2));
  const sessionPath = ensureInsideArtifacts(resolve(repoRoot, options.session));
  const sessionAbsolute = resolve(repoRoot, sessionPath);
  const sessionDir = dirname(sessionAbsolute);
  const captionDir = resolve(sessionDir, "captions");
  const l2Path = ensureInsideArtifacts(resolve(repoRoot, options.l2Manifest));
  const l2Absolute = resolve(repoRoot, l2Path);
  const manifestPath = resolve(sessionDir, "manifest.json");

  if (!existsSync(l2Absolute)) {
    throw new Error(`matching AX L2 manifest does not exist: ${l2Path}`);
  }
  const l2 = JSON.parse(readFileSync(l2Absolute, "utf8"));
  const head = run("git", ["rev-parse", "HEAD"]).stdout;
  if (l2.commit !== head) {
    throw new Error(
      `AX L2 commit ${l2.commit} does not match HEAD ${head}; record L2 at the implementation head first`,
    );
  }
  if (run("git", ["status", "--porcelain", "--untracked-files=no"]).stdout) {
    throw new Error("tracked source changes are not committed; evidence must name a committed head");
  }
  if (existsSync(sessionAbsolute) && !options.force) {
    throw new Error(`session already exists: ${sessionPath}; pass --force to replace it`);
  }

  const status = JSON.parse(
    run("node", [recorder, "--status"]).stdout,
  );
  if (status.accessibilityTrusted !== true) {
    throw new Error("Accessibility permission is not granted to the capture host");
  }
  if (status.voiceOver?.running !== true) {
    throw new Error("VoiceOver is not running; this capture never launches or toggles it");
  }

  const pid = options.pid || findShowcasePid();
  const button = inspect(pid, "a11y.button");
  if (!button.exists) {
    throw new Error(`Showcase probe control not found in process ${pid}`);
  }

  mkdirSync(captionDir, { recursive: true });
  run("node", [
    recorder,
    "--begin-session",
    "--session", sessionPath,
    "--l2-manifest", l2Path,
    "--authorized-by", options.authorizedBy,
    "--session-mode", "owner-authorized-assisted",
    "--force",
  ]);

  const session = JSON.parse(readFileSync(sessionAbsolute, "utf8"));
  const captionWindowNumber = captionWindow();

  if (hasDialog(pid)) {
    press(pid, "a11y.dialog", "AXCancel");
    if (hasDialog(pid)) {
      throw new Error("probe dialog could not be dismissed before capture");
    }
  }

  for (let attempt = 0; attempt < 3; attempt += 1) {
    sendKey(126, { shift: true });
    sleep(250);
  }
  sendKey(115);
  sleep(650);
  focus(pid, "a11y.checkbox");
  sleep(650);
  const anchorPath = resolve(captionDir, "00-anchor-checkbox.png");
  run("screencapture", ["-x", "-l", captionWindowNumber, anchorPath]);
  const anchorText = ocr(anchorPath);
  if (!anchorText.includes("Enable feature")) {
    throw new Error(
      `could not place VoiceOver on the checkbox anchor; observed ${JSON.stringify(anchorText)}`,
    );
  }

  const events = [];
  const spoken = [];
  const captions = [];

  for (const [index, step] of steps.entries()) {
    const at = new Date().toISOString();
    if (step.identifier === "a11y.dialog") {
      focus(pid, "a11y.button");
      sleep(350);
      press(pid, "a11y.button", "AXPress");
      sleep(700);
    } else {
      sendKey(step.keyCode);
    }
    const caption = captureCurrentCaption({
      pid,
      step,
      index: index + 1,
      captionDir,
      captionWindowNumber,
    });
    const sequence = events.length + 1;
    events.push({
      sequence,
      at,
      action: step.action,
      identifier: step.identifier,
      role: step.role,
      focusTraversal: step.traversal,
      result: "observed",
    });
    spoken.push({
      sequence,
      navigationSequence: sequence,
      at,
      text: caption.text,
      source: "voiceover-caption-ocr",
      result: "observed",
    });
    captions.push({ path: caption.path });
  }

  if (!hasDialog(pid)) {
    throw new Error("the modal dialog was not present after the real AXPress activation");
  }
  press(pid, "a11y.dialog", "AXCancel");
  if (hasDialog(pid)) {
    throw new Error("the probe dialog did not dismiss through AXCancel");
  }

  const separator = inspect(pid, "a11y.separator");
  if (!separator.exists || !separator.role) {
    throw new Error("the separator is absent from the live native accessibility tree");
  }
  if (!String(separator.description || separator.value || "").includes("Probe separator")) {
    throw new Error("the separator has no stable native description in the live tree");
  }

  session.observations.startedAt = events[0].at;
  session.observations.endedAt = events[events.length - 1].at;
  session.observations.recordedBy = options.authorizedBy;
  session.observations.transcriptionMethod = "voiceover-caption-ocr";
  session.observations.navigation = events;
  session.observations.spokenOutput = spoken;
  session.observations.captionEvidence = captions;
  session.observations.structuralEvidence = [
    {
      identifier: "a11y.separator",
      nativeRole: separator.role,
      label: separator.description || separator.value || "",
      navigable: false,
      reason: "Decorative separator; it is present in the native tree and excluded from linear VoiceOver navigation.",
      result: "observed",
    },
  ];
  session.notes =
    "Owner-authorized assisted VoiceOver session operated for zc. " +
    "Each recorded navigation sent an ordinary Control-Option+Left/Right " +
    "shortcut; VoiceOver itself was never launched, toggled, or driven through " +
    "VoiceOver automation APIs. The on-screen VoiceOver speech caption was " +
    "captured with screencapture and decoded with Vision OCR; the observed " +
    "text was not copied from source labels. The dialog was opened through the " +
    "real AXPress action and dismissed through AXCancel. The separator is " +
    "structural evidence only and is not recorded as speech.";
  writeJson(sessionAbsolute, session);

  run("node", [recorder, "--finalize", "--session", sessionPath]);
  const evidencePath = toRepoPath(manifestPath);
  run("node", [validator, "--evidence", evidencePath, "--require-screen-reader"]);
  console.log(`captured ${events.length} VoiceOver navigation/speech events`);
  console.log(`evidence: ${evidencePath}`);
  return 0;
};

try {
  process.exit(main());
} catch (error) {
  console.error(error.message);
  const options = (() => {
    try { return parseArgs(process.argv.slice(2)); } catch { return null; }
  })();
  if (options) {
    const sessionDir = dirname(resolve(repoRoot, options.session));
    run("node", [
      recorder,
      "--write-blocked",
      "--manifest", toRepoPath(resolve(sessionDir, "manifest.json")),
    ], { allowFailure: true });
  }
  process.exit(1);
}
