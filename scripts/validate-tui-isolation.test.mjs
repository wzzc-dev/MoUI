#!/usr/bin/env node

import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import {
  findForbiddenTuiTokens,
  findIsolationFailures,
  findStaleTuiPaths,
  findTuiDependencyProblems,
  findTuiReleaseCatalogProblems,
  findTuiWorkspaceProblems,
  parseWorkspaceMembers,
} from "./validate-tui-isolation.mjs";

const withTempRoot = fn => {
  const root = mkdtempSync(join(tmpdir(), "moui-tui-isolation-"));
  try {
    return fn(root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
};

const writeWorkspace = (root, members = ["./moui"]) => {
  writeFileSync(
    join(root, "moon.work"),
    `members = [\n${members.map(member => `  "${member}",`).join("\n")}\n]\n`,
  );
};

const writeModule = (root, rel, manifest = "") => {
  mkdirSync(join(root, rel), { recursive: true });
  writeFileSync(join(root, rel, "moon.mod"), manifest);
};

const writeReleaseCatalog = (root, modules = []) => {
  mkdirSync(join(root, "checks"), { recursive: true });
  writeFileSync(
    join(root, "checks/release-modules.json"),
    `${JSON.stringify({ schemaVersion: 1, modules }, null, 2)}\n`,
  );
};

test("workspace member parsing reads relative member strings", () => {
  assert.deepEqual(
    parseWorkspaceMembers('members = [\n  "./moui",\n  "../moui_terminal",\n]\n'),
    ["./moui", "../moui_terminal"],
  );
});

test("TUI implementation tokens are detected but public labels are not", () => {
  assert.ok(
    findForbiddenTuiTokens('import { "wzzc-dev/moui_tui_renderer@0.10.7" }')
      .includes("wzzc-dev/moui_tui_renderer"),
  );
  assert.ok(findForbiddenTuiTokens("let provider = @render_tui.ansi()").includes("@render_tui"));
  assert.deepEqual(
    findForbiddenTuiTokens("RendererBackendKind::TerminalAnsiNative terminal-ansi-native tui"),
    [],
  );
});

test("workspace scan rejects TUI modules and acceptance apps", () => {
  withTempRoot(root => {
    writeWorkspace(root, ["./moui", "./moui_tui_renderer", "./examples/tui_layers"]);
    writeReleaseCatalog(root);
    const failures = findTuiWorkspaceProblems(root);
    assert.ok(failures.some(value => value.includes("./moui_tui_renderer")));
    assert.ok(failures.some(value => value.includes("./examples/tui_layers")));
  });
});

test("dependency scan rejects module imports and stale @render_tui references", () => {
  withTempRoot(root => {
    writeWorkspace(root);
    writeReleaseCatalog(root);
    writeModule(root, "broken", 'import {\n  "wzzc-dev/moui_tui_host@0.10.7",\n}\n');
    writeModule(root, "render_alias");
    writeFileSync(join(root, "render_alias/use.mbt"), "let provider = @render_tui.ansi()\n");
    const failures = findTuiDependencyProblems(root);
    assert.ok(failures.some(value => value.includes("broken/moon.mod")));
    assert.ok(failures.some(value => value.includes("render_alias/use.mbt")));
  });
});

test("release catalog scan rejects either TUI output module", () => {
  withTempRoot(root => {
    writeWorkspace(root);
    writeReleaseCatalog(root, [
      { name: "wzzc-dev/moui", directory: "moui" },
      { name: "wzzc-dev/moui_tui_renderer", directory: "moui_tui_renderer" },
      { name: "wzzc-dev/moui_tui_host", directory: "moui_tui_host" },
    ]);
    const failures = findTuiReleaseCatalogProblems(root);
    assert.ok(failures.some(value => value.includes("wzzc-dev/moui_tui_renderer")));
    assert.ok(failures.some(value => value.includes("wzzc-dev/moui_tui_host")));
  });
});

test("stale path scan rejects a synthetic local output-stack reintroduction", () => {
  withTempRoot(root => {
    writeWorkspace(root);
    writeReleaseCatalog(root);
    mkdirSync(join(root, "moui_tui_renderer"), { recursive: true });
    mkdirSync(join(root, "examples/tui_layers"), { recursive: true });
    writeFileSync(join(root, "scripts-tui-pty-smoke.sh"), "");
    mkdirSync(join(root, "scripts"), { recursive: true });
    writeFileSync(join(root, "scripts/tui-pty-smoke.sh"), "");
    const failures = findStaleTuiPaths(root);
    assert.ok(failures.some(value => value.includes("moui_tui_renderer")));
    assert.ok(failures.some(value => value.includes("examples/tui_layers")));
    assert.ok(failures.some(value => value.includes("scripts/tui-pty-smoke.sh")));
  });
});

test("the combined guard fails closed on a synthetic reintroduction", () => {
  withTempRoot(root => {
    writeWorkspace(root, ["./moui", "./moui_tui_host"]);
    writeReleaseCatalog(root, [
      { name: "wzzc-dev/moui_tui_renderer", directory: "moui_tui_renderer" },
    ]);
    writeModule(root, "moui_tui_host");
    mkdirSync(join(root, "examples/tui_layers"), { recursive: true });
    const failures = findIsolationFailures(root);
    assert.ok(failures.some(value => value.includes("moon.work member")));
    assert.ok(failures.some(value => value.includes("release catalog")));
    assert.ok(failures.some(value => value.includes("stale main-workspace TUI path")));
  });
});

test("the checked-in repository passes the TUI isolation guard", () => {
  assert.deepEqual(findIsolationFailures(), []);
});
