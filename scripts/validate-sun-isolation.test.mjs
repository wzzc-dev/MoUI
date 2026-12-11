#!/usr/bin/env node

import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import {
  findForbiddenSunTokens,
  findIsolationFailures,
  findLabWorkspaceProblems,
  findMainSunDependencies,
  parseWorkspaceMembers,
} from "./validate-sun-isolation.mjs";

const withTempRoot = fn => {
  const root = mkdtempSync(join(tmpdir(), "moui-sun-isolation-"));
  try {
    return fn(root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
};

const writeModule = (root, rel, manifest = "") => {
  mkdirSync(join(root, rel), { recursive: true });
  writeFileSync(join(root, rel, "moon.mod"), manifest);
};

test("workspace member parsing reads relative member strings", () => {
  assert.deepEqual(
    parseWorkspaceMembers('members = [\n  "./moui",\n  "../moui",\n]\n'),
    ["./moui", "../moui"],
  );
});

test("Sun tokens are detected in imports and members but not public enum labels", () => {
  assert.ok(
    findForbiddenSunTokens('import { "wzzc-dev/moui_sun_renderer" }')
      .includes("wzzc-dev/moui_sun_renderer"),
  );
  assert.deepEqual(findForbiddenSunTokens("pub(all) enum RendererFamily { Sun }"), []);
});

test("main dependency scan fails closed on a Sun module import", () => {
  withTempRoot(root => {
    writeFileSync(join(root, "moon.work"), 'members = [\n  "./moui",\n]\n');
    writeModule(root, "moui");
    writeModule(
      root,
      "broken",
      'import {\n  "wzzc-dev/moui_sun_renderer@0.10.7",\n}\n',
    );
    const failures = findMainSunDependencies(root);
    assert.ok(failures.some(value => value.includes("broken/moon.mod")));
  });
});

test("main dependency scan fails closed on a Sun workspace member", () => {
  withTempRoot(root => {
    writeFileSync(join(root, "moon.work"), 'members = [\n  "./moui_sun",\n]\n');
    writeModule(root, "moui_sun");
    const failures = findMainSunDependencies(root);
    assert.ok(failures.some(value => value.includes("moon.work member")));
  });
});

test("lab workspace rejects absolute and missing members", () => {
  withTempRoot(root => {
    mkdirSync(join(root, "sun"), { recursive: true });
    writeFileSync(
      join(root, "sun/moon.work"),
      'members = [\n  "/tmp/moui_sun",\n  "./moui_sun",\n]\n',
    );
    const failures = findLabWorkspaceProblems(root);
    assert.ok(failures.some(value => value.includes("absolute path")));
    assert.ok(failures.some(value => value.includes("not a module directory")));
  });
});

test("main repository guard rejects a reintroduced local Sun lab", () => {
  withTempRoot(root => {
    writeFileSync(join(root, "moon.work"), 'members = [\n  "./moui",\n]\n');
    writeModule(root, "moui");
    mkdirSync(join(root, "sun"), { recursive: true });
    const failures = findIsolationFailures(root);
    assert.ok(failures.some(value => value.includes("stale main-workspace Sun path")));
  });
});

test("the checked-in repository passes the isolation guard", () => {
  assert.deepEqual(findIsolationFailures(), []);
});
