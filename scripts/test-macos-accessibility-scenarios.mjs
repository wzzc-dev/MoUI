#!/usr/bin/env node

import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  validateScenarioManifest,
  validateVoiceOverManifest,
} from "./validate-macos-accessibility-scenarios.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const catalog = JSON.parse(
  readFileSync(join(repoRoot, "checks/accessibility-macos-scenarios.json"), "utf8"),
);
const roots = [];

const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const write = (root, path, text) => {
  const absolute = resolve(root, path);
  mkdirSync(dirname(absolute), { recursive: true });
  writeFileSync(absolute, text);
  return absolute;
};
const writeJson = (root, path, value) =>
  write(root, path, `${JSON.stringify(value, null, 2)}\n`);
const makeRoot = () => {
  const root = mkdtempSync(join(tmpdir(), "moui-macos-a11y-scenarios-"));
  roots.push(root);
  return root;
};
const copy = value => structuredClone(value);
const scenario = (value) => ({
  status: "passed",
  ax: {
    scenario: value.id,
    result: "passed",
    failures: [],
    actions: [],
    announcements: [],
    observations: {},
    nativeTree: { source: "ax-api", nodes: [] },
  },
  failures: [],
  ...value,
});

const makeAxManifest = root => {
  const apps = catalog.apps.map(app => {
    const logText =
      app.id === "showcase"
        ? "moui-a11y announcement generation=1 live=polite atomic=true text=Actions: 1\n"
        : "multi-window native app started\n";
    const logPath = `artifacts/accessibility/macos/scenarios/${app.id}.log`;
    write(root, logPath, logText);
    return {
      id: app.id,
      pid: app.id === "showcase" ? 4101 : 4102,
      route: app.route,
      binary: app.binary,
      log: logPath,
      logSha256: sha256(resolve(root, logPath)),
      launchEnv: app.launchEnv,
    };
  });
  const imePath = "artifacts/accessibility/macos/scenarios/ime.log";
  write(root, imePath, "macOS IME markers passed: app=text-input-fixture markers=8/8\n");
  const manifest = {
    schemaVersion: 1,
    kind: "macos-accessibility-scenario-matrix",
    level: "L2",
    commit: "0123456789abcdef0123456789abcdef01234567",
    host: "zcdeMac-mini.local",
    os: "macOS 26.3",
    architecture: "arm64",
    recordedAt: "2026-12-06T01:00:00.000Z",
    command: "node scripts/record-macos-accessibility-scenarios.mjs --require-passed",
    apps,
    scenarios: [
      scenario({
        id: "macos.menu.command",
        app: "showcase",
        route: catalog.apps[0].route,
        components: catalog.scenarios[0].components,
        probeIds: catalog.scenarios[0].probeIds,
        ax: {
          scenario: "macos.menu.command",
          result: "passed",
          failures: [],
          actions: [
            { id: "menu:Accessibility Probe", action: "AXPress", result: "passed" },
            { id: "menu-item:Probe menu action", action: "AXPress", result: "passed" },
          ],
          announcements: [{ text: "Actions: 1" }],
          observations: {
            menuBarItem: { role: "AXMenuBarItem", title: "Accessibility Probe" },
            menuItem: { role: "AXMenuItem", title: "Probe menu action" },
            statusBeforeCount: 0,
            statusAfter: "Actions: 1",
          },
          nativeTree: { source: "ax-api", nodes: [] },
        },
        runtimeAnnouncements: [{ text: "Actions: 1" }],
      }),
      scenario({
        id: "macos.dialog.modal",
        app: "showcase",
        route: catalog.apps[0].route,
        components: catalog.scenarios[1].components,
        probeIds: catalog.scenarios[1].probeIds,
        ax: {
          scenario: "macos.dialog.modal",
          result: "passed",
          failures: [],
          actions: [
            { id: "a11y.button", action: "AXPress", result: "passed" },
            { id: "a11y.dialog", action: "AXCancel", result: "passed" },
          ],
          announcements: [],
          observations: {
            dialog: { modal: true, role: "AXGroup", subrole: "AXDialog" },
            focusedElementWhileOpen: "a11y.dialog",
          },
          nativeTree: { source: "ax-api", nodes: [] },
        },
      }),
      scenario({
        id: "macos.text.ime",
        app: "showcase",
        route: catalog.apps[0].route,
        components: catalog.scenarios[2].components,
        probeIds: catalog.scenarios[2].probeIds,
        ax: {
          scenario: "macos.text.ime",
          result: "passed",
          failures: [],
          actions: [
            { id: "a11y.textfield", action: "AXFocus", result: "passed" },
            { id: "a11y.textfield", action: "AXSetValue(8)", result: "passed" },
            { id: "a11y.textfield", action: "AXSetSelection(0,8)", result: "passed" },
            { id: "a11y.textfield", action: "AXConfirm", result: "passed" },
          ],
          announcements: [],
          observations: {
            textfield: { value: "Probe text" },
            valueAfter: "Probe text",
            selectedTextRange: { location: 0, length: 8 },
          },
          nativeTree: { source: "ax-api", nodes: [] },
        },
      }),
      scenario({
        id: "macos.dynamic.live-region",
        app: "showcase",
        route: catalog.apps[0].route,
        components: catalog.scenarios[3].components,
        probeIds: catalog.scenarios[3].probeIds,
        ax: {
          scenario: "macos.dynamic.live-region",
          result: "passed",
          failures: [],
          actions: [{ id: "a11y.checkbox", action: "AXPress", result: "passed" }],
          announcements: [{ text: "Actions: 1" }],
          observations: {
            statusBeforeCount: 0,
            statusAfter: "Actions: 1",
            checkboxValueBefore: "false",
            checkboxValueAfter: "true",
          },
          nativeTree: {
            source: "ax-api",
            nodes: [
              { identifier: "a11y.status", role: "AXStaticText" },
              { identifier: "a11y.alert", role: "AXStaticText" },
            ],
          },
        },
      }),
      scenario({
        id: "macos.multiwindow",
        app: "multi-window",
        route: catalog.apps[1].route,
        components: catalog.scenarios[4].components,
        probeIds: catalog.scenarios[4].probeIds,
        ax: {
          scenario: "macos.multiwindow",
          result: "passed",
          failures: [],
          actions: [
            { id: "scenario.multiwindow.open", action: "AXPress", result: "passed" },
            { id: "scenario.multiwindow.focus", action: "AXPress", result: "passed" },
            { id: "scenario.multiwindow.close", action: "AXPress", result: "passed" },
            { id: "window:main", action: "AXRaise", result: "passed" },
          ],
          announcements: [],
          observations: {
            windowsBefore: 1,
            windowsAfterOpen: 2,
            windowTitlesAfterOpen: ["MoUI Multi-Window", "MoUI Inspector"],
            windowIdentifierSetsAfterOpen: [
              ["scenario.multiwindow.main.title", "scenario.multiwindow.open"],
              ["scenario.multiwindow.inspector.title"],
            ],
            mainWindowTitleAfterFocus: "MoUI Inspector",
            windowsAfterClose: 1,
          },
          nativeTree: { source: "ax-api", nodes: [] },
        },
      }),
    ],
    ime: {
      status: "passed",
      log: imePath,
      markers: "macOS IME markers passed: markers=8/8",
      artifact: { path: imePath, sha256: sha256(resolve(root, imePath)), markers: "markers=8/8" },
    },
    result: "passed",
    failures: [],
    unverifiedCapabilities: ["voiceover"],
  };
  return manifest;
};

const captions = {
  "macos.menu.command": {
    "menu-summary": "Accessibility Probe, menu,1个项目",
    "menu-item": "Probe menu action",
  },
  "macos.dialog.modal": {
    button: "Open probe dialog，已折叠，button",
    dialog: "Probe dialog Dialog body, Probe dialog Dismiss Dialog body Done，已折叠，group",
  },
  "macos.text.ime": {
    textfield: "Probe text, text field",
  },
  "macos.dynamic.live-region": {
    checkbox: "已勾选，Enable feature,checkbox",
    "live-announcement": "Actions: 13",
  },
  "macos.multiwindow": {
    "main-window": "application, MoUI Multi-Window，窗口 MoUI Multi-Window",
    "open-button": "Open Inspector，已折叠，button",
    inspector: "Inspector",
  },
};

const makeVoiceOver = (root, axManifest) => {
  const l2Path = "artifacts/accessibility/macos/scenarios/manifest.json";
  writeJson(root, l2Path, axManifest);
  const scenarios = [];
  for (const catalogScenario of catalog.scenarios) {
    const events = [];
    for (const [expectation, caption] of Object.entries(captions[catalogScenario.id])) {
      const screenshot = `artifacts/accessibility/macos/scenarios/voiceover/captions/${catalogScenario.id}-${expectation}.png`;
      write(root, screenshot, `caption fixture: ${caption}\n`);
      events.push({
        identifier: expectation,
        action: "observed VoiceOver navigation",
        expectation,
        at: "2026-12-06T01:10:00.000Z",
        caption,
        screenshot,
        screenshotSha256: sha256(resolve(root, screenshot)),
        source: "voiceover-caption-ocr",
        result: "observed",
      });
    }
    scenarios.push({
      id: catalogScenario.id,
      title: catalogScenario.title,
      status: "passed",
      events,
    });
  }
  return {
    schemaVersion: 1,
    kind: "macos-accessibility-scenario-voiceover",
    level: "L3",
    screenReader: "VoiceOver",
    commit: axManifest.commit,
    host: axManifest.host,
    os: axManifest.os,
    architecture: axManifest.architecture,
    recordedAt: "2026-12-06T01:10:00.000Z",
    authorizedBy: "zc",
    session: {
      startedAt: "2026-12-06T01:00:01.000Z",
      endedAt: "2026-12-06T01:09:59.000Z",
      mode: "owner-authorized-assisted",
      transcriptionMethod: "voiceover-caption-ocr",
      voiceOverPid: 4242,
      operator: "zc",
    },
    voiceOver: { running: true, pid: 4242, version: "10", build: "993" },
    l2Evidence: {
      path: l2Path,
      sha256: sha256(resolve(root, l2Path)),
      commit: axManifest.commit,
      host: axManifest.host,
      result: axManifest.result,
    },
    scenarios,
    result: "passed",
    failures: [],
    unverifiedCapabilities: ["other screen readers"],
  };
};

const makeAccepted = () => {
  const root = makeRoot();
  const manifest = makeAxManifest(root);
  const voiceOver = makeVoiceOver(root, manifest);
  return {
    root,
    manifest,
    voiceOver,
    scenarioFailures: () => validateScenarioManifest(manifest, catalog, {
      requirePassed: true,
      repoRoot: root,
    }),
    voiceOverFailures: () => validateVoiceOverManifest(voiceOver, catalog, manifest, {
      repoRoot: root,
    }),
  };
};

const failuresFor = (value, root) =>
  validateScenarioManifest(value, catalog, { requirePassed: true, repoRoot: root });

test("accepted AX scenario manifest passes with artifacts rooted at repoRoot", () => {
  const fixture = makeAccepted();
  assert.deepEqual(fixture.scenarioFailures(), []);
});

test("missing scenario fails closed", () => {
  const fixture = makeAccepted();
  fixture.manifest.scenarios = fixture.manifest.scenarios.filter(
    item => item.id !== "macos.multiwindow",
  );
  assert(
    fixture.scenarioFailures().some(failure => failure.includes("is missing macos.multiwindow")),
  );
});

test("blocked or failed AX scenario fails closed", () => {
  const fixture = makeAccepted();
  fixture.manifest.scenarios[0].status = "blocked";
  fixture.manifest.scenarios[0].ax.result = "failed";
  const failures = fixture.scenarioFailures();
  assert(failures.some(failure => failure.includes("status: must be passed")));
  assert(failures.some(failure => failure.includes("ax.result: must be passed")));
});

test("AX result must identify the scenario it recorded", () => {
  const fixture = makeAccepted();
  fixture.manifest.scenarios[0].ax.scenario = "macos.dialog.modal";
  assert(
    fixture.scenarioFailures().some(
      failure => failure.includes("ax.scenario: must match scenario id"),
    ),
  );
});

test("a missing IME artifact fails with an actionable path", () => {
  const fixture = makeAccepted();
  fixture.manifest.ime.artifact.path = "artifacts/accessibility/macos/scenarios/missing-ime.log";
  assert(
    fixture.scenarioFailures().some(
      failure => failure.includes("ime.artifact.path: artifact is missing"),
    ),
  );
});

test("incomplete IME markers fail closed", () => {
  const fixture = makeAccepted();
  fixture.manifest.ime.markers = "markers=7/8";
  assert(
    fixture.scenarioFailures().some(
      failure => failure.includes("ime.markers: must record a complete native IME marker set"),
    ),
  );
});

test("menu evidence rejects the wrong menu item", () => {
  const fixture = makeAccepted();
  fixture.manifest.scenarios[0].ax.observations.menuItem.title = "Wrong item";
  assert(
    fixture.scenarioFailures().some(
      failure => failure.includes("ax.observations.menuItem: must identify the AXMenuItem"),
    ),
  );
});

test("menu evidence rejects a missing live status increment", () => {
  const fixture = makeAccepted();
  fixture.manifest.scenarios[0].ax.observations.statusAfter = "Actions: 0";
  assert(
    fixture.scenarioFailures().some(
      failure => failure.includes("must observe the live Action status increment"),
    ),
  );
});

test("multi-window tree ordering is not significant", () => {
  const fixture = makeAccepted();
  fixture.manifest.scenarios
    .find(item => item.id === "macos.multiwindow")
    .ax.observations.windowIdentifierSetsAfterOpen.reverse();
  assert.deepEqual(fixture.scenarioFailures(), []);
});

test("a failed scenario action is not accepted as evidence", () => {
  const fixture = makeAccepted();
  fixture.manifest.scenarios[0].ax.actions[0].result = "failed";
  assert(
    fixture.scenarioFailures().some(
      failure => failure.includes("must record a real AXPress on the Accessibility Probe menu bar item"),
    ),
  );
});

test("a non-canonical scenario id is rejected", () => {
  const fixture = makeAccepted();
  fixture.manifest.scenarios[0].id = "macos.unlisted";
  fixture.manifest.scenarios[0].ax.scenario = "macos.unlisted";
  assert(
    fixture.scenarioFailures().some(
      failure => failure.includes("is not a canonical macOS accessibility scenario"),
    ),
  );
});

test("accepted VoiceOver scenario manifest passes", () => {
  const fixture = makeAccepted();
  assert.deepEqual(fixture.voiceOverFailures(), []);
});

test("VoiceOver accepts the observed I/l OCR ambiguity in the window title", () => {
  const fixture = makeAccepted();
  const scenario = fixture.voiceOver.scenarios.find(
    item => item.id === "macos.multiwindow",
  );
  scenario.events.find(event => event.expectation === "main-window").caption =
    "application, MoUl Multi-Window，窗口 MoUl Multi-Window";
  assert.deepEqual(fixture.voiceOverFailures(), []);
});

test("VoiceOver caption expectations are enforced", () => {
  const fixture = makeAccepted();
  const scenario = fixture.voiceOver.scenarios.find(
    item => item.id === "macos.dynamic.live-region",
  );
  scenario.events.find(event => event.expectation === "live-announcement").caption =
    "No live region was read";
  assert(
    fixture.voiceOverFailures().some(
      failure => failure.includes("caption is missing \"Actions:\""),
    ),
  );
});

test("VoiceOver screenshot hashes are enforced", () => {
  const fixture = makeAccepted();
  fixture.voiceOver.scenarios[0].events[0].screenshotSha256 = "not-the-hash";
  assert(
    fixture.voiceOverFailures().some(
      failure => failure.includes("screenshotSha256: does not match the recorded screenshot"),
    ),
  );
});

test("VoiceOver evidence must match the AX commit and host", () => {
  const fixture = makeAccepted();
  fixture.voiceOver.commit = "fedcba9876543210fedcba9876543210fedcba98";
  fixture.voiceOver.host = "other-host";
  fixture.voiceOver.os = "macOS 27";
  fixture.voiceOver.architecture = "x86_64";
  const failures = fixture.voiceOverFailures();
  assert(failures.some(failure => failure.includes("voiceover.commit: must match the AX manifest commit")));
  assert(failures.some(failure => failure.includes("voiceover.host: must match the AX manifest host")));
  assert(failures.some(failure => failure.includes("voiceover.os: must match the AX manifest OS")));
  assert(failures.some(failure => failure.includes("voiceover.architecture: must match the AX manifest architecture")));
});

test("blocked VoiceOver evidence fails closed", () => {
  const fixture = makeAccepted();
  fixture.voiceOver.result = "blocked";
  fixture.voiceOver.voiceOver.running = false;
  fixture.voiceOver.session.voiceOverPid = 0;
  fixture.voiceOver.scenarios = [];
  const failures = fixture.voiceOverFailures();
  assert(failures.some(failure => failure.includes("voiceover.result: must be passed")));
  assert(failures.some(failure => failure.includes("voiceover.scenarios")));
  assert(failures.some(failure => failure.includes("voiceover.voiceOver.running: must be observed running")));
});

test("VoiceOver manifest cannot invent an unlisted caption expectation", () => {
  const fixture = makeAccepted();
  fixture.voiceOver.scenarios[0].events[0].expectation = "made-up";
  assert(
    fixture.voiceOverFailures().some(
      failure => failure.includes("has unexpected expectation"),
    ),
  );
});

test("documented evidence paths stay under artifacts", () => {
  const fixture = makeAccepted();
  fixture.manifest.apps[0].log = "scripts/not-an-artifact.log";
  assert(
    failuresFor(fixture.manifest, fixture.root).some(
      failure => failure.includes("manifest.apps[0].log: must point under artifacts/"),
    ),
  );
});

test.after(() => {
  for (const root of roots) {
    if (existsSync(root)) rmSync(root, { recursive: true, force: true });
  }
});
