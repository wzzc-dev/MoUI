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
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  WEB_BROWSER_SUPPORT_MATRIX_PATH,
  validateWebBrowserSupportMatrix,
} from "./lib/web-browser-support-matrix.mjs";
import { inferBrowserIdentity } from "./lib/web-browser-identity.mjs";
import { sha256File } from "./lib/web-accessibility-tree.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const tempRoots = [];

const makeFixture = ({ withArtifacts = false } = {}) => {
  const root = mkdtempSync(join(tmpdir(), "moui-web-browser-matrix-"));
  tempRoots.push(root);
  mkdirSync(join(root, "checks/platforms"), { recursive: true });
  cpSync(
    join(repoRoot, WEB_BROWSER_SUPPORT_MATRIX_PATH),
    join(root, WEB_BROWSER_SUPPORT_MATRIX_PATH),
  );
  cpSync(
    join(repoRoot, "checks/platforms/web.json"),
    join(root, "checks/platforms/web.json"),
  );
  cpSync(
    join(repoRoot, "checks/accessibility-probe.json"),
    join(root, "checks/accessibility-probe.json"),
  );
  if (withArtifacts) writeFixtureArtifacts(root);
  return root;
};

const readJson = (root, relativePath) =>
  JSON.parse(readFileSync(join(root, relativePath), "utf8"));

const writeJson = (root, relativePath, value) => {
  writeFileSync(join(root, relativePath), `${JSON.stringify(value, null, 2)}\n`);
};

const family = (matrix, name) => matrix.families.find(entry => entry.family === name);
const a11yFamily = (matrix, name) =>
  matrix.accessibilityTree.families.find(entry => entry.family === name);

const chromeRawNode = node => ({
  backendDOMNodeId: node.backendDOMNodeId,
  role: { value: node.nativeRole },
  name: { value: node.name },
  ...(node.value === null ? {} : { value: { value: node.value } }),
  properties: [
    ...Object.entries(node.state ?? {}).map(([name, value]) => ({
      name,
      value: { value },
    })),
    ...(node.valueDescription
      ? [{ name: "valuetext", value: { value: node.valueDescription } }]
      : []),
    ...(node.numericRange
      ? [
          { name: "valuemin", value: { value: node.numericRange.min } },
          { name: "valuemax", value: { value: node.numericRange.max } },
        ]
      : []),
  ],
});

const safariRawNode = node => ({
  domIdentifier: node.domIdentifier,
  role: node.nativeRole,
  subrole: node.nativeSubrole,
  title: node.name,
  description: "",
  value: node.value,
  valueDescription: node.valueDescription,
  ...(node.numericRange
    ? { minValue: node.numericRange.min, maxValue: node.numericRange.max }
    : {}),
  actions: node.actions,
});

const writeFixtureArtifacts = root => {
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  for (const entry of matrix.accessibilityTree.families.filter(item => item.status === "passed")) {
    const chromiumCdp = entry.family === "chrome" || entry.family === "edge";
    const rawNode = chromiumCdp ? chromeRawNode : safariRawNode;
    const mappingKey = chromiumCdp
      ? "semanticIdByBackendNodeId"
      : "semanticIdByDomIdentifier";
    const nativeId = node =>
      chromiumCdp ? `${node.backendDOMNodeId}` : node.domIdentifier;
    const artifact = {
      schemaVersion: 1,
      mode: "web-accessibility-tree",
      source: "checks/accessibility-probe.json#webAccessibilityTree",
      capture: {
        method: entry.captureMethod,
        platformQuery: entry.platformQuery,
        activationKind: entry.activationKind,
        browser: entry.browser,
        host: entry.provenance.host,
        os: entry.provenance.os,
        architecture: entry.provenance.architecture,
        capturedAt: entry.provenance.capturedAt,
        url: "fixture",
        windowTitle: "fixture",
      },
      initial: {
        nodeCount: entry.nodes.length,
        nodes: entry.nodes.map(rawNode),
        mapping: {
          [mappingKey]: Object.fromEntries(
            entry.nodes.map(node => [nativeId(node), node.id]),
          ),
        },
      },
      dialogActivation: entry.dialogEvidence,
      dialog: {
        nodeCount: 1,
        nodes: [rawNode(entry.dialogEvidence.node)],
        mapping: {
          [mappingKey]: {
            [nativeId(entry.dialogEvidence.node)]: entry.dialogEvidence.node.id,
          },
        },
      },
    };
    const artifactPath = join(root, entry.provenance.artifact);
    mkdirSync(dirname(artifactPath), { recursive: true });
    writeFileSync(artifactPath, `${JSON.stringify(artifact, null, 2)}\n`);
    entry.provenance.artifactSha256 = sha256File(artifactPath);
    writeJson(root, entry.provenance.manifest, { matrixEvidence: entry });
  }
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
};

after(() => {
  for (const root of tempRoots) rmSync(root, { recursive: true, force: true });
});

test("current browser support matrix and accessibility matrix are valid", () => {
  const result = validateWebBrowserSupportMatrix(makeFixture());
  assert.equal(result.familyCount, 4);
  assert.equal(result.accessibilityFamilyCount, 4);
});

test("a Firefox user agent is not misclassified as Safari", () => {
  const identity = inferBrowserIdentity(
    "Mozilla Firefox",
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:151.0) Gecko/20100101 Firefox/151.0",
  );
  assert.deepEqual(identity, { family: "firefox", engine: "gecko" });
});

test("a blocked Firefox leg reported as passed fails closed", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const firefox = family(matrix, "firefox");
  firefox.status = "passed";
  delete firefox.blocker;
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root),
    /families\[2\]\.observed\.adapterAvailable must be true/,
  );
});

test("a Chrome artifact cannot satisfy the Safari family", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = family(matrix, "chrome");
  const safari = family(matrix, "safari");
  safari.provenance.browser = structuredClone(chrome.provenance.browser);
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root),
    /browser\.family chrome does not match safari/,
  );
});

test("platform browser identity must match its matrix provenance", () => {
  const root = makeFixture();
  const web = readJson(root, "checks/platforms/web.json");
  web.browser.family = "firefox";
  writeJson(root, "checks/platforms/web.json", web);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root),
    /does not match the recorded product\/userAgent|claims a passed browser family/,
  );
});

test("missing required browser family fails", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  matrix.families = matrix.families.filter(entry => entry.family !== "firefox");
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root),
    /families is missing required browser family firefox/,
  );
});

test("missing provenance fails", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  delete family(matrix, "edge").provenance;
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root),
    /families\[1\]\.provenance must be an object/,
  );
});

test("passed cells require browser route, artifact, and GitHub run identity", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = family(matrix, "chrome");
  delete chrome.provenance.browser.presenterRoute;
  delete chrome.provenance.artifact;
  delete chrome.provenance.runId;
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  let thrown;
  try {
    validateWebBrowserSupportMatrix(root);
  } catch (error) {
    thrown = error;
  }
  assert.ok(thrown instanceof Error);
  assert.match(thrown.message, /presenterRoute must not be empty/);
  assert.match(thrown.message, /artifact must not be empty/);
  assert.match(thrown.message, /runId must not be empty/);
});

test("missing or mismatched accessibility browser identity fails closed", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = a11yFamily(matrix, "chrome");
  delete chrome.browser.version;
  chrome.browser.engine = "webkit";
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root),
    /accessibilityTree\.families\[0\]\.browser\.version must not be empty/,
  );
});

test("a missing canonical accessibility id fails closed", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = a11yFamily(matrix, "chrome");
  chrome.nodes = chrome.nodes.filter(node => node.id !== "a11y.button");
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root),
    /nodes is missing a11y\.button|nodes must contain every canonical non-dialog id/,
  );
});

test("wrong accessibility role, name, value, or state fails closed", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = a11yFamily(matrix, "chrome");
  chrome.nodes.find(node => node.id === "a11y.button").nativeRole = "link";
  chrome.nodes.find(node => node.id === "a11y.status").name = "Wrong";
  chrome.nodes.find(node => node.id === "a11y.textfield").value = "wrong";
  chrome.nodes.find(node => node.id === "a11y.checkbox").state.checked = false;
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  let thrown;
  try {
    validateWebBrowserSupportMatrix(root);
  } catch (error) {
    thrown = error;
  }
  assert.ok(thrown instanceof Error);
  assert.match(
    thrown.message,
    /native role\/subrole link\/ is not the observed chrome pair button\//,
  );
  assert.match(thrown.message, /name must start with "Actions: "/);
  assert.match(thrown.message, /value "wrong" != "mobile-service-probe"/);
  assert.match(thrown.message, /state\.checked false != true/);
});

test("dialog evidence requires activation, isolation, and a generation receipt", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = a11yFamily(matrix, "chrome");
  chrome.dialogEvidence.dialogInitiallyPresent = true;
  chrome.dialogEvidence.backgroundIsolated = false;
  chrome.dialogEvidence.activationReceipt.status = "failed";
  chrome.dialogEvidence.activationReceipt.beforeGeneration =
    chrome.dialogEvidence.activationReceipt.afterGeneration;
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  let thrown;
  try {
    validateWebBrowserSupportMatrix(root);
  } catch (error) {
    thrown = error;
  }
  assert.ok(thrown instanceof Error);
  assert.match(thrown.message, /dialogInitiallyPresent must be false/);
  assert.match(thrown.message, /backgroundIsolated must be true/);
  assert.match(thrown.message, /activationReceipt\.status must be passed/);
  assert.match(thrown.message, /activationReceipt must advance a generation/);
});

test("missing dialog evidence and activation receipt fail closed", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = a11yFamily(matrix, "chrome");
  delete chrome.dialogEvidence.activationReceipt;
  delete chrome.dialogEvidence.node;
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  let thrown;
  try {
    validateWebBrowserSupportMatrix(root);
  } catch (error) {
    thrown = error;
  }
  assert.ok(thrown instanceof Error);
  assert.match(thrown.message, /activationReceipt must be an object/);
  assert.match(thrown.message, /dialogEvidence\.node must be an object/);
});

test("fabricated provenance fails closed", () => {
  const root = makeFixture();
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = a11yFamily(matrix, "chrome");
  chrome.provenance.kind = "assumed";
  chrome.provenance.artifactSha256 = "deadbeef";
  chrome.provenance.capturedAt = "not-a-date";
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  let thrown;
  try {
    validateWebBrowserSupportMatrix(root);
  } catch (error) {
    thrown = error;
  }
  assert.ok(thrown instanceof Error);
  assert.match(thrown.message, /provenance\.kind must be matching-host-artifact/);
  assert.match(thrown.message, /artifactSha256 must be a lowercase SHA-256 digest/);
  assert.match(thrown.message, /capturedAt must be an ISO-8601 UTC timestamp/);
});

test("Edge has independent AX evidence and Firefox stays blocked", () => {
  const matrix = readJson(makeFixture(), WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const edge = a11yFamily(matrix, "edge");
  const firefox = a11yFamily(matrix, "firefox");
  assert.equal(edge.status, "passed");
  assert.equal(edge.captureMethod, "edge-cdp-accessibility-tree");
  assert.match(edge.provenance.artifact, /edge-ax\.json$/);
  assert.equal(firefox.status, "blocked");
  assert.match(firefox.blocker.detail, /No WebGPU adapter available\./);
});

test("Edge cannot reuse Chrome's AX artifact or browser identity", () => {
  const root = makeFixture({ withArtifacts: true });
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const edge = a11yFamily(matrix, "edge");
  const chrome = a11yFamily(matrix, "chrome");
  edge.provenance.artifact = chrome.provenance.artifact;
  edge.provenance.artifactSha256 = chrome.provenance.artifactSha256;
  edge.provenance.manifest = chrome.provenance.manifest;
  edge.browser = structuredClone(chrome.browser);
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root, { requireArtifacts: true }),
    /browser\.family|nodes do not match the initial AX snapshot|capture\.browser|manifest/,
  );
});

test("a Safari artifact cannot satisfy the Chrome accessibility family", () => {
  const root = makeFixture({ withArtifacts: true });
  const matrix = readJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  const chrome = a11yFamily(matrix, "chrome");
  const safari = a11yFamily(matrix, "safari");
  chrome.provenance.artifact = safari.provenance.artifact;
  chrome.provenance.artifactSha256 = safari.provenance.artifactSha256;
  writeJson(root, WEB_BROWSER_SUPPORT_MATRIX_PATH, matrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(root, { requireArtifacts: true }),
    /capture\.browser does not match the matrix|initial is missing/,
  );
});

test("artifact SHA and node mismatches fail closed when artifacts are required", () => {
  const shaRoot = makeFixture({ withArtifacts: true });
  const shaMatrix = readJson(shaRoot, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  a11yFamily(shaMatrix, "chrome").provenance.artifactSha256 = "0".repeat(64);
  writeJson(shaRoot, WEB_BROWSER_SUPPORT_MATRIX_PATH, shaMatrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(shaRoot, { requireArtifacts: true }),
    /artifactSha256 does not match the AX snapshot/,
  );

  const nodeRoot = makeFixture({ withArtifacts: true });
  const nodeMatrix = readJson(nodeRoot, WEB_BROWSER_SUPPORT_MATRIX_PATH);
  a11yFamily(nodeMatrix, "chrome").nodes[0].name = "Fabricated";
  writeJson(nodeRoot, WEB_BROWSER_SUPPORT_MATRIX_PATH, nodeMatrix);
  assert.throws(
    () => validateWebBrowserSupportMatrix(nodeRoot, { requireArtifacts: true }),
    /nodes do not match the initial AX snapshot/,
  );
});
