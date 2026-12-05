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
import { join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  WEB_BROWSER_SUPPORT_MATRIX_PATH,
  validateWebBrowserSupportMatrix,
} from "./lib/web-browser-support-matrix.mjs";
import { inferBrowserIdentity } from "./lib/web-browser-identity.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const tempRoots = [];

const makeFixture = () => {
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
  return root;
};

const readJson = (root, relativePath) =>
  JSON.parse(readFileSync(join(root, relativePath), "utf8"));

const writeJson = (root, relativePath, value) => {
  writeFileSync(join(root, relativePath), `${JSON.stringify(value, null, 2)}\n`);
};

const family = (matrix, name) => matrix.families.find(entry => entry.family === name);

after(() => {
  for (const root of tempRoots) rmSync(root, { recursive: true, force: true });
});

test("current browser support matrix is valid", () => {
  const result = validateWebBrowserSupportMatrix(makeFixture());
  assert.equal(result.familyCount, 4);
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
