#!/usr/bin/env node

import assert from "node:assert/strict";
import {
  cpSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, relative, resolve, sep } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";
import { sha256File } from "./lib/web-accessibility-tree.mjs";
import {
  normalizeCaptionOcr,
  validateWebScreenReaderL3Section,
} from "./lib/web-screen-reader-l3.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const probePath = "checks/accessibility-probe.json";
const matrixPath = "checks/web-browser-support.json";
const tempRoots = [];

const readJson = path => JSON.parse(readFileSync(path, "utf8"));
const readRootJson = (root, path) => readJson(join(root, path));
const writeJson = (root, path, value) => {
  const absolute = join(root, path);
  mkdirSync(dirname(absolute), { recursive: true });
  writeFileSync(absolute, `${JSON.stringify(value, null, 2)}\n`);
};
const toRepoPath = (root, path) =>
  relative(root, path).split(sep).join("/");
const writeArtifact = (root, name, contents) => {
  const path = join(root, "artifacts/test-web-l3", name);
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, contents);
  return {
    path: toRepoPath(root, path),
    sha256: sha256File(path),
  };
};
const caption = (root, name, rawOcrText) => {
  const record = writeArtifact(root, `${name}.png`, `caption:${name}`);
  return {
    ...record,
    windowId: 10658,
    rawOcrText,
    text: normalizeCaptionOcr(rawOcrText),
  };
};
const finalCaption = (root, name, rawOcrText) => {
  const record = writeArtifact(root, `${name}.png`, `caption:${name}`);
  return {
    path: record.path,
    sha256: record.sha256,
  };
};
const navigation = label => [
  {
    kind: "voiceover-shortcut",
    shortcut: "VO+I",
    command: "osascript -e 'tell application \"System Events\" to key code 34 using {control down, option down}'",
  },
  {
    kind: "type",
    text: label,
    command: `osascript -e 'tell application "System Events" to keystroke "${label}"'`,
  },
  {
    kind: "voiceover-shortcut",
    shortcut: "Down",
    command: "osascript -e 'tell application \"System Events\" to key code 125 using {control down, option down}'",
  },
  {
    kind: "voiceover-shortcut",
    shortcut: "VO+Space",
    command: "osascript -e 'tell application \"System Events\" to key code 49 using {control down, option down}'",
  },
];

const makeFixture = () => {
  const root = mkdtempSync(join(repoRoot, ".tmp-web-screen-reader-l3-"));
  tempRoots.push(root);
  mkdirSync(join(root, "checks"), { recursive: true });
  cpSync(join(repoRoot, probePath), join(root, probePath));
  const probe = readRootJson(root, probePath);
  const matrix = readJson(join(repoRoot, matrixPath));
  const section = structuredClone(matrix.screenReaderL3);
  const entry = makeEntry(root, probe);
  const chromeIndex = section.families.findIndex(item => item.family === "chrome");
  assert.ok(chromeIndex >= 0);
  section.families[chromeIndex] = entry;
  section.screenReader = {
    name: "VoiceOver",
    version: "10",
    build: "993",
  };
  section.screenReaderEvidence = "claimed";
  section.requiredPassedFamilies = ["chrome"];
  section.claim.webAccessibilityMature = false;
  writeJson(root, matrixPath, matrix);
  return { root, probe, section, entry };
};

const labelById = {
  "a11y.button": "Open probe dialog",
  "a11y.checkbox": "Enable feature",
  "a11y.slider": "Coverage",
  "a11y.textfield": "Probe text",
  "a11y.tree": "Project tree",
  "a11y.grid": "Responsive grid",
  "a11y.scroll": "Probe scroll area",
  "a11y.status": "Actions: 0",
  "a11y.alert": "Probe alert",
  "a11y.image": "MoonBit logo",
  "a11y.dialog": "Probe dialog",
};

const withoutPassedChrome = section => {
  const chromeIndex = section.families.findIndex(entry => entry.family === "chrome");
  assert.ok(chromeIndex >= 0);
  const chrome = section.families[chromeIndex];
  section.families[chromeIndex] = {
    family: "chrome",
    label: chrome.label,
    engine: "chromium",
    status: "unverified",
    captureMethod: "not-captured",
    navigationKind: "not-run",
    activationKind: "not-run",
    browser: chrome.browser,
    reason: "No matching-host Chrome VoiceOver L3 session.",
    blocker: {
      kind: "evidence-boundary",
      missing: "a matching-host Chrome VoiceOver L3 session",
      detail: "No live VoiceOver navigation or OCR-decoded caption was recorded.",
    },
  };
  return section;
};

const makeEntry = (root, probe) => {
  const observedAt = "2026-12-06T15:00:00.000Z";
  const nonDialogIds = probe.screenReaderCoverage.navigable.filter(
    id => id !== probe.webAccessibilityTree.dialogActivation.dialog,
  );
  const observations = nonDialogIds.map((id, index) => {
    const spokenText = labelById[id];
    const chooserText = `${spokenText}，控件`;
    const chooserCaption = caption(root, `chooser-${index}`, chooserText);
    return {
      id,
      navigation: navigation(spokenText),
      chooserCaption,
      spokenText,
      rawOcrText: spokenText,
      source: "voiceover-caption-ocr",
      result: "observed",
      observedAt,
      caption: finalCaption(root, `spoken-${index}`, spokenText),
    };
  });
  const dialogCaption = caption(root, "chooser-dialog", "Probe dialog，对话框");
  const dialogSpokenCaption = finalCaption(root, "spoken-dialog", "Probe dialog");
  const activationCaption = finalCaption(root, "dialog-activation", "Probe dialog");
  const dialogId = probe.webAccessibilityTree.dialogActivation.dialog;
  const initialIds = probe.screenReaderCoverage.navigable.filter(
    id => id !== dialogId,
  );
  const sessionPath = "artifacts/test-web-l3/session.json";
  const session = {
    schemaVersion: 1,
    kind: "web-voiceover-session",
    family: "chrome",
    observedAt,
  };
  writeJson(root, sessionPath, session);
  const sessionArtifact = {
    path: sessionPath,
    sha256: sha256File(join(root, sessionPath)),
  };
  const manifestPath = "artifacts/test-web-l3/manifest.json";
  const dialogEvidence = {
    activationTarget: "a11y.button",
    dialogId,
    dialogInitiallyPresent: false,
    backgroundIsolated: true,
    beforeGeneration: "2",
    afterGeneration: "3",
    beforeIds: initialIds,
    afterIds: [dialogId],
    activation: navigation("Probe dialog").filter(
      step => step.shortcut === "VO+Space",
    ),
    activationSpokenText: "Probe dialog",
    activationRawOcrText: "Probe dialog",
    activationCaption,
    spokenOutput: {
      id: dialogId,
      navigation: navigation("Probe dialog"),
      chooserCaption: dialogCaption,
      spokenText: "Probe dialog",
      rawOcrText: "Probe dialog",
      source: "voiceover-caption-ocr",
      result: "observed",
      observedAt,
      caption: dialogSpokenCaption,
    },
    dismissal: {
      kind: "cdp-focus-and-escape",
      generationBefore: "3",
      generationAfter: "4",
      idsAfter: initialIds,
      status: "passed",
    },
  };
  const entry = {
    family: "chrome",
    label: "Google Chrome",
    engine: "chromium",
    status: "passed",
    captureMethod: "voiceover-caption-ocr",
    navigationKind: "voiceover-item-chooser",
    activationKind: "voiceover-vo-space",
    browser: {
      family: "chrome",
      engine: "chromium",
      product: "Chrome",
      version: "157.0.8103.38",
      userAgent:
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Safari/537.36",
      presenterRoute: "browser-webgpu",
    },
    voiceOver: {
      version: "10",
      build: "993",
      pid: 68722,
      runningAtBegin: true,
      runningAtEnd: true,
      accessibilityTrusted: true,
    },
    reason: "Synthetic fixture for the L3 validator tests.",
    provenance: {
      kind: "matching-host-artifact",
      authorizedBy: "zc",
      authorization: "authorized test fixture",
      verifiedOn: "2026-12-06",
      observedAt,
      host: "fixture-host",
      os: "macOS 26.3",
      osBuild: "25D125",
      architecture: "arm64",
      commit: "0123456789abcdef0123456789abcdef01234567",
      tool: "scripts/capture-web-voiceover-session.mjs",
      commands: [
        "node scripts/capture-web-voiceover-session.mjs",
      ],
      artifact: sessionArtifact.path,
      artifactSha256: sessionArtifact.sha256,
      manifest: manifestPath,
      reproduceCommand: "node scripts/capture-web-voiceover-session.mjs",
    },
    observations,
    structuralEvidence: [
      {
        id: "a11y.separator",
        presentInAxTree: true,
        axRole: "separator",
        navigable: false,
        linearTraversal: "excluded",
        reason: probe.screenReaderCoverage.structuralPolicy["a11y.separator"],
        result: "observed",
      },
    ],
    dialogEvidence,
  };
  const manifest = {
    schemaVersion: 1,
    kind: "web-voiceover-l3-manifest",
    level: "L3",
    family: "chrome",
    session: sessionArtifact,
    evidence: entry,
  };
  writeJson(root, manifestPath, manifest);
  return entry;
};

after(() => {
  for (const root of tempRoots) rmSync(root, { recursive: true, force: true });
});

test("L3 normalization removes caption chrome and collapses whitespace", () => {
  assert.equal(
    normalizeCaptionOcr("  ×  Open probe dialog  \n按钮  "),
    "Open probe dialog 按钮",
  );
});

test("an AX tree level cannot satisfy the L3 section", () => {
  const { root, probe, section } = makeFixture();
  section.level = "L2";
  assert.match(
    validateWebScreenReaderL3Section(root, section, probe, {
      requirePassed: true,
    }).join("\n"),
    /level must be L3/,
  );
});

test("--require-passed fails closed with no observed VoiceOver session", () => {
  const probe = readJson(join(repoRoot, probePath));
  const matrix = readJson(join(repoRoot, matrixPath));
  const section = withoutPassedChrome(structuredClone(matrix.screenReaderL3));
  section.screenReaderEvidence = "not-claimed";
  assert.match(
    validateWebScreenReaderL3Section(
      repoRoot,
      section,
      probe,
      { requirePassed: true, requireFamily: "chrome" },
    ).join("\n"),
    /requires a passed chrome VoiceOver session/,
  );
});

test("claimed evidence cannot exist without a passed VoiceOver family", () => {
  const probe = readJson(join(repoRoot, probePath));
  const section = structuredClone(readJson(join(repoRoot, matrixPath)).screenReaderL3);
  withoutPassedChrome(section);
  section.screenReaderEvidence = "claimed";
  assert.match(
    validateWebScreenReaderL3Section(repoRoot, section, probe).join("\n"),
    /cannot be claimed without a passed VoiceOver session/,
  );
});

test("a structurally complete L3 fixture passes with artifact checks", () => {
  const { root, probe, section } = makeFixture();
  const errors = validateWebScreenReaderL3Section(root, section, probe, {
    requirePassed: true,
    requireArtifacts: true,
    requireFamily: "chrome",
  });
  assert.deepEqual(errors, []);
});

test("dialog speech may be the observed VoiceOver group instruction", () => {
  const { root, probe, section, entry } = makeFixture();
  const actualSpeech =
    "你当前在对话框内部的可选择文本上。若要退出此群组，请按下 Control-Option-Shift-上箭头。";
  entry.dialogEvidence.spokenOutput.spokenText = actualSpeech;
  entry.dialogEvidence.spokenOutput.rawOcrText = actualSpeech;
  const errors = validateWebScreenReaderL3Section(root, section, probe, {
    requirePassed: true,
    requireFamily: "chrome",
  });
  assert.deepEqual(errors, []);
});

test("a typed label cannot replace the normalized OCR caption", () => {
  const { root, probe, section, entry } = makeFixture();
  entry.observations[0].spokenText = "Open probe dialog";
  entry.observations[0].rawOcrText = "unrelated typed string";
  assert.match(
    validateWebScreenReaderL3Section(root, section, probe, {
      requireArtifacts: true,
    }).join("\n"),
    /spokenText must be the normalized OCR text, not a typed label/,
  );
});

test("the chooser receipt must name the claimed canonical control", () => {
  const { root, probe, section, entry } = makeFixture();
  entry.observations[0].chooserCaption.text = "another control";
  entry.observations[0].chooserCaption.rawOcrText = "another control";
  assert.match(
    validateWebScreenReaderL3Section(root, section, probe).join("\n"),
    /chooserCaption\.text must contain the canonical label/,
  );
});

test("AX/DOM text cannot be promoted to an L3 observation", () => {
  const { root, probe, section, entry } = makeFixture();
  entry.observations[0].source = "accessibility-tree";
  entry.observations[0].spokenText = "Open probe dialog";
  entry.observations[0].rawOcrText = "Open probe dialog";
  assert.match(
    validateWebScreenReaderL3Section(root, section, probe).join("\n"),
    /AX\/DOM text is not L3 speech/,
  );
});

test("chooser and dialog captions are hash-checked, not only final speech", () => {
  const { root, probe, section, entry } = makeFixture();
  const chooserPath = join(root, entry.observations[0].chooserCaption.path);
  writeFileSync(chooserPath, "tampered chooser caption");
  assert.match(
    validateWebScreenReaderL3Section(root, section, probe, {
      requireArtifacts: true,
    }).join("\n"),
    /chooserCaption|sha256 does not match the PNG/,
  );
});

test("dialog activation must record a real VO+Space receipt", () => {
  const { root, probe, section, entry } = makeFixture();
  entry.dialogEvidence.activation = [];
  assert.match(
    validateWebScreenReaderL3Section(root, section, probe).join("\n"),
    /dialogEvidence\.activation must be a non-empty array/,
  );
});
