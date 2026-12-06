#!/usr/bin/env node

import { createHash } from "node:crypto";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, relative, resolve } from "node:path";
import {
  LINUX_CANONICAL_IDS,
  LINUX_EVIDENCE_ACTIONS,
  LINUX_UNVERIFIED_BOUNDARIES,
  parseAppEvidenceLog,
  validateLinuxAccessibilityEvidence,
} from "./validate-linux-accessibility-evidence.mjs";

const repoRoot = resolve(new URL("..", import.meta.url).pathname);
const probeCatalog = JSON.parse(
  readFileSync(resolve(repoRoot, "checks/accessibility-probe.json"), "utf8"),
);
const expected = {
  commit: "0123456789abcdef0123456789abcdef01234567",
  host: "matching-linux-host",
  os: "Test Linux 1",
  architecture: "x86_64",
};

const assert = (condition, message) => {
  if (!condition) throw new Error(message);
};

const actionLines = (actions, receipts) => {
  const ids = {
    "a11y.button": 75,
    "a11y.checkbox": 76,
    "a11y.slider": 77,
    "a11y.textfield": 78,
    "a11y.dialog": 106,
    "a11y.tree": 87,
    "a11y.scroll": 92,
  };
  const lines = [];
  let generation = 1;
  for (const [index, action] of actions.entries()) {
    const node = ids[action[0]];
    const runtimeKind = action[1] === "scroll" ? "scroll_forward" : action[1];
    const requestGeneration = String(generation);
    const after = String(generation + (action[1] === "submit" ? 0 : 1));
    lines.push(
      `moui-a11y action-request id=${action[0]} node=${node} generation=${requestGeneration} ` +
      `kind=${runtimeKind} value=`,
      `moui-a11y action-receipt node=${node} kind=${runtimeKind === "scroll_forward" ? "scroll" : runtimeKind} ` +
      `before=${requestGeneration} after=${after} pending=true`,
    );
    receipts.push({
      id: action[0],
      node,
      generation: requestGeneration,
      kind: runtimeKind,
      after,
    });
    generation = Number(after) + 1;
    if (index < actions.length - 1) {
      lines.push(
        `moui-a11y commit kind=delta generation=${after} nodes=99 removed=0 announcements=1`,
      );
    }
  }
  return lines;
};

const buildFixture = () => {
  const fixtureRoot = resolve(repoRoot, "artifacts/accessibility/linux");
  mkdirSync(fixtureRoot, { recursive: true });
  const directory = mkdtempSync(join(fixtureRoot, "test-"));
  const probePath = resolve(directory, "probe.json");
  const cleanupPath = resolve(directory, "cleanup.json");
  const appLogPath = resolve(directory, "showcase.log");
  const probeActions = LINUX_EVIDENCE_ACTIONS.map(([id, kind]) => ({
    id,
    kind,
    source: "at-spi-client",
    method: `org.a11y.atspi.Action.DoAction(${kind})`,
    advertised: true,
    result: "passed",
    observed: {},
  }));
  const controls = {};
  for (const control of probeCatalog.controls) {
    const index = probeCatalog.controls.indexOf(control);
    const nodeIds = {
      "a11y.button": 75,
      "a11y.checkbox": 76,
      "a11y.slider": 77,
      "a11y.textfield": 78,
      "a11y.dialog": 106,
      "a11y.tree": 87,
      "a11y.scroll": 92,
    };
    const nodeId = String(nodeIds[control.id] ?? 70 + index);
    const name = control.id === "a11y.dialog"
      ? "Probe dialog"
      : control.id === "a11y.separator" ? "" : `Probe ${control.id}`;
    controls[control.id] = {
      nodeId,
      path: `/org/moui/Accessibility/w1/n${nodeId}`,
      role: control.id === "a11y.dialog" ? "dialog" : control.role,
      canonicalRole: control.role,
      name,
      states: control.id === "a11y.dialog"
        ? { modal: true, focused: true }
        : control.id === "a11y.checkbox" ? { checkable: true }
        : control.id === "a11y.textfield" ? { focused: true } : {},
      actions: control.id === "a11y.scroll"
        ? ["scroll_forward"]
        : [...(control.actions ?? [])],
      interfaces: [],
      relations: [],
      attributes: {
        "semantic-id": control.id,
        name,
        ...(control.id === "a11y.tree" ? { "set-size": "2" } : {}),
        ...(control.id === "a11y.grid"
          ? { "row-count": "1", "column-count": "2" }
          : {}),
        ...(control.id === "a11y.status" ? { live: "polite" } : {}),
        ...(control.id === "a11y.alert" ? { live: "assertive" } : {}),
      },
      value: control.id === "a11y.slider"
        ? { current: 0.5, minimum: 0, maximum: 1, increment: 0.1 }
        : null,
      text: control.id === "a11y.textfield"
        ? { content: "atspi-client-text", characterCount: 17, caretOffset: 7 }
        : null,
      children: [],
    };
  }
  Object.assign(controls["a11y.dialog"], {
    observed: true,
    dismissed: true,
    openedBy: "a11y.button.activate",
  });
  controls["a11y.dialog"].actions = ["activate", "focus", "dismiss"];
  const initialIds = LINUX_CANONICAL_IDS.filter(id => id !== "a11y.dialog").sort();
  const probeDocument = {
    schemaVersion: 1,
    client: "direct-gdbus-atspi",
    result: "passed",
    failures: [],
    app: { name: "MoUI Showcase", busName: ":1.0" },
    environment: {
      sessionBus: "isolated dbus-run-session",
      accessibilityBus: "org.a11y.Bus",
      accessibilityBusAddress: "unix:path=/tmp/test-at-spi-bus",
      clientProtocol: "org.a11y.atspi 2.1",
      hostname: expected.host,
    },
    snapshots: {
      initial: { nodeCount: 99, semanticIds: initialIds },
      dialog: { node: controls["a11y.dialog"] },
      final: { nodeCount: 99, semanticIds: initialIds },
    },
    controls,
    dialog: {
      ...controls["a11y.dialog"],
      observed: true,
      dismissed: true,
      role: "dialog",
      canonicalRole: "dialog",
      states: { modal: true },
      actions: ["activate", "focus", "dismiss"],
    },
    actions: probeActions,
    signals: [],
    signalSummary: { textChanged: 10, focus: 3, polite: 9, assertive: 1 },
  };
  const cleanupDocument = {
    result: "passed",
    appPresent: false,
    failures: [],
  };
  const receipts = [];
  const lines = [
    "moui-a11y bus status=attached name=:1.0",
    "moui-a11y embed status=embedded",
    "moui-a11y commit kind=full generation=1 nodes=99 removed=0 announcements=0",
    ...actionLines(LINUX_EVIDENCE_ACTIONS, receipts),
    "moui-a11y focus generation=8 previous=0 current=78 semantic=0",
    "moui-a11y announcement node=93 live=polite atomic=true text=Actions: 1",
    "moui-a11y announcement node=94 live=assertive atomic=true text=Probe alert",
    "moui-a11y lifecycle window=1 status=disposed nodes_removed=99",
  ];
  const appLogText = `${lines.join("\n")}\n`;
  const parsed = parseAppEvidenceLog(appLogText);
  writeFileSync(probePath, `${JSON.stringify(probeDocument, null, 2)}\n`);
  writeFileSync(cleanupPath, `${JSON.stringify(cleanupDocument, null, 2)}\n`);
  writeFileSync(appLogPath, appLogText);
  const artifactContents = {
    [relative(repoRoot, probePath)]: readFileSync(probePath),
    [relative(repoRoot, cleanupPath)]: readFileSync(cleanupPath),
    [relative(repoRoot, appLogPath)]: readFileSync(appLogPath),
  };
  const artifacts = [
    { path: relative(repoRoot, probePath), sha256: sha256(probePath), bytes: readFileSync(probePath).length },
    { path: relative(repoRoot, cleanupPath), sha256: sha256(cleanupPath), bytes: readFileSync(cleanupPath).length },
    { path: relative(repoRoot, appLogPath), sha256: sha256(appLogPath), bytes: readFileSync(appLogPath).length },
  ];
  const manifest = {
    level: "L2",
    ...expected,
    window: "showcase/accessibility-probe",
    backend: "linux",
    generations: parsed.generations,
    semanticsCommits: parsed.semanticsCommits,
    nativeTree: {
      source: "at-spi-client",
      appBusName: ":1.0",
      requiredIdentifiers: [...LINUX_CANONICAL_IDS],
      observedIdentifiers: [...LINUX_CANONICAL_IDS],
      missingIdentifiers: [],
      nodeCount: 99,
    },
    actions: probeActions,
    keyboardFocus: [],
    accessibilityFocus: parsed.focus.map(item => ({ source: "runtime", ...item })),
    announcements: parsed.announcements,
    environment: {
      sessionBus: "isolated dbus-run-session",
      accessibilityBus: "org.a11y.Bus",
      displayMode: "weston-headless",
      physicalDisplay: false,
      hostname: expected.host,
      libatspiVersion: "2.52.0",
    },
    result: "passed",
    failures: [],
    unverifiedCapabilities: [...LINUX_UNVERIFIED_BOUNDARIES],
    provenance: {
      kind: "matching-host",
      command: "dbus-run-session -- node scripts/record-linux-accessibility-evidence.mjs --require-passed",
      recordedAt: "2026-12-06T00:00:00.000Z",
      commit: expected.commit,
      host: expected.host,
      artifacts,
    },
  };
  return {
    directory,
    manifest,
    probeDocument,
    cleanupDocument,
    appLogText,
    artifactContents,
    probePath,
    cleanupPath,
    appLogPath,
  };
};

const sha256 = path =>
  createHash("sha256").update(readFileSync(path)).digest("hex");

const validate = fixture => validateLinuxAccessibilityEvidence(fixture.manifest, {
  probeDocument: fixture.probeDocument,
  cleanupDocument: fixture.cleanupDocument,
  appLogText: fixture.appLogText,
  probeCatalog,
  expectedCommit: expected.commit,
  expectedHost: expected.host,
  expectedOs: expected.os,
  expectedArchitecture: expected.architecture,
  artifactContents: fixture.artifactContents,
});

const cases = [];
const addCase = (name, mutate, expectedFailure) => cases.push({ name, mutate, expectedFailure });

addCase("positive evidence passes", () => {}, "");
addCase("missing canonical id fails", fixture => {
  delete fixture.probeDocument.controls["a11y.image"];
}, "is missing a11y.image");
addCase("wrong canonical role fails", fixture => {
  fixture.probeDocument.controls["a11y.grid"].canonicalRole = "table";
}, "canonicalRole");
addCase("missing native action fails", fixture => {
  fixture.manifest.actions = fixture.manifest.actions.filter(
    action => !(action.id === "a11y.slider" && action.kind === "set_numeric_value"),
  );
}, "is missing a11y.slider set_numeric_value");
addCase("unadvertised action fails", fixture => {
  fixture.manifest.actions[0].advertised = false;
}, "advertised");
addCase("stale runtime receipt fails", fixture => {
  fixture.appLogText = fixture.appLogText.replace(
    "moui-a11y action-receipt node=77 kind=increment before=5 after=6 pending=true",
    "moui-a11y action-receipt node=77 kind=increment before=0 after=3 pending=true",
  );
}, "receipt missing or stale");
addCase("host mismatch fails", fixture => {
  fixture.manifest.host = "other-host";
}, "must match the matching host");
addCase("commit mismatch fails", fixture => {
  fixture.manifest.commit = "fedcba9876543210fedcba9876543210fedcba98";
  fixture.manifest.provenance.commit = fixture.manifest.commit;
}, "must match the matching-host commit");
addCase("dialog not opened or dismissed fails", fixture => {
  fixture.probeDocument.dialog.observed = false;
  fixture.probeDocument.dialog.dismissed = false;
}, "must be opened and dismissed");
addCase("missing lifecycle cleanup fails", fixture => {
  fixture.appLogText = fixture.appLogText.replace(
    /moui-a11y lifecycle[^\n]*\n?/,
    "",
  );
}, "appLog.lifecycle");
addCase("missing provenance fails", fixture => {
  delete fixture.manifest.provenance;
}, "evidence.provenance");
addCase("artifact hash mismatch fails", fixture => {
  const path = Object.keys(fixture.artifactContents)[0];
  fixture.artifactContents[path] = Buffer.from("tampered");
}, "does not match the recorded artifact");
addCase("missing accessibility focus fails", fixture => {
  fixture.appLogText = fixture.appLogText.replace(/moui-a11y focus[^\n]*\n?/, "");
  fixture.manifest.accessibilityFocus = [];
}, "evidence.accessibilityFocus");
addCase("missing live signal summary fails", fixture => {
  fixture.probeDocument.signalSummary.textChanged = 0;
}, "probe.signalSummary");
addCase("missing unverified boundary fails", fixture => {
  fixture.manifest.unverifiedCapabilities = fixture.manifest.unverifiedCapabilities.filter(
    boundary => boundary !== "spoken-output",
  );
}, "is missing spoken-output");
addCase("wrong native source fails", fixture => {
  fixture.manifest.nativeTree.source = "ax-api";
}, "must be at-spi-client");
addCase("probe host mismatch fails", fixture => {
  fixture.probeDocument.environment.hostname = "other-host";
}, "probe.environment.hostname");
addCase("non-direct probe client fails", fixture => {
  fixture.probeDocument.client = "atspi-library";
}, "must be a direct-gdbus-atspi client");
addCase("native tree count mismatch fails", fixture => {
  fixture.manifest.nativeTree.nodeCount = 98;
}, "must match the final AT-SPI tree node count");
addCase("runtime action node mismatch fails", fixture => {
  fixture.appLogText = fixture.appLogText.replace(
    "moui-a11y action-request id=a11y.button node=75 generation=1 kind=activate value=",
    "moui-a11y action-request id=a11y.button node=999 generation=1 kind=activate value=",
  );
}, "runtime action node mismatch");
addCase("missing runtime focus match fails", fixture => {
  fixture.manifest.accessibilityFocus = fixture.manifest.accessibilityFocus.filter(
    item => item.source !== "runtime",
  );
}, "is missing runtime focus generation");
addCase("mismatched announcements fail", fixture => {
  fixture.manifest.announcements[0].text = "forged announcement";
}, "evidence.announcements: must match the runtime evidence log");
addCase("missing collection metadata fails", fixture => {
  fixture.probeDocument.controls["a11y.grid"].attributes = {};
}, "must record collection size");
addCase("app bus mismatch fails", fixture => {
  fixture.probeDocument.app.busName = ":1.99";
}, "must match the launched app bus name");

let passed = 0;
for (const testCase of cases) {
  const fixture = buildFixture();
  try {
    testCase.mutate(fixture);
    const failures = validate(fixture);
    if (testCase.expectedFailure === "") {
      assert(
        failures.length === 0,
        `expected positive fixture to pass, got:\n${failures.join("\n")}`,
      );
    } else {
      assert(
        failures.some(failure => failure.includes(testCase.expectedFailure)),
        `expected a failure containing ${JSON.stringify(testCase.expectedFailure)}, ` +
        `got:\n${failures.join("\n") || "<none>"}`,
      );
    }
    passed += 1;
  } finally {
    rmSync(fixture.directory, { recursive: true, force: true });
  }
}

const atspiContract = readFileSync(
  resolve(repoRoot, "moui/backend/linux/linux_atspi_host.c"),
  "utf8",
);
for (const required of [
  "<property name='NActions' type='i' access='read'/>",
  "<method name='GetActions'><arg type='a(sss)' direction='out'/></method>",
  "<method name='GetDescription'><arg type='i' direction='in'/>",
  "<method name='GetName'><arg type='i' direction='in'/>",
  "<method name='GetLocalizedName'><arg type='i' direction='in'/>",
  "<signal name='StateChanged'><arg type='s'/><arg type='i'/><arg type='i'/><arg type='v'/><arg type='a{sv}'/></signal>",
  'g_variant_new("(siiva{sv})"',
  'G_VARIANT_TYPE("a(sss)")',
]) {
  assert(
    atspiContract.includes(required),
    `Linux AT-SPI contract is missing ${JSON.stringify(required)}`,
  );
}
assert(
  !atspiContract.includes("a(ssss)"),
  "Linux AT-SPI Action must not advertise the non-standard a(ssss) tuple",
);
assert(
  !atspiContract.includes('g_variant_new("(siiv(so))"'),
  "Linux AT-SPI StateChanged must use the standard a{sv} event properties map",
);
const atspiProbe = readFileSync(
  resolve(repoRoot, "scripts/linux-accessibility-probe.py"),
  "utf8",
);
assert(
  atspiProbe.includes('signal["name"] == "StateChanged"') &&
    atspiProbe.includes('signal["arguments"][0] == "focused"'),
  "Linux AT-SPI probe must consume standard focused StateChanged signals",
);

console.log(`Linux accessibility evidence validator tests passed (${passed} cases).`);
