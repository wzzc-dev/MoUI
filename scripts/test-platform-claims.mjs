#!/usr/bin/env node

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  mkdirSync,
  mkdtempSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const validator = join(repoRoot, "scripts/validate-platform-claims.mjs");
const tempRoots = [];

const makeFixture = () => {
  const root = mkdtempSync(join(tmpdir(), "moui-platform-claims-"));
  tempRoots.push(root);
  mkdirSync(join(root, "docs/releases"), { recursive: true });
  return root;
};

const writeDoc = (root, relativePath, content) => {
  writeFileSync(join(root, relativePath), `${content}\n`);
};

const runValidator = root =>
  spawnSync(process.execPath, [validator, "--repo-root", root], {
    encoding: "utf8",
  });

after(() => {
  for (const root of tempRoots) {
    rmSync(root, { recursive: true, force: true });
  }
});

test("product route document and historical release note pass", () => {
  const root = makeFixture();
  writeDoc(
    root,
    "docs/platforms.md",
    "macOS product route: skia-hybrid on the metal-gpu surface.",
  );
  writeDoc(
    root,
    "docs/releases/0.5.0.md",
    "The old macOS build used metal-direct before the Skia route landed.",
  );
  const result = runValidator(root);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /1 live docs scanned/);
});

test("experimental metal-direct presented as a product route fails", () => {
  const root = makeFixture();
  writeDoc(
    root,
    "docs/platforms.md",
    "macOS product route: skia-hybrid on the metal-gpu surface.",
  );
  writeDoc(root, "docs/bad-fixture.md", "macOS product route: metal-direct");
  const result = runValidator(root);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /docs\/bad-fixture\.md:1/);
  assert.match(result.stderr, /metal-direct/);
});

test("negated experimental mention passes", () => {
  const root = makeFixture();
  writeDoc(
    root,
    "docs/platforms.md",
    "metal-direct is an experimental renderer and is not claimed as the macOS product route.",
  );
  const result = runValidator(root);
  assert.equal(result.status, 0, result.stderr);
});
