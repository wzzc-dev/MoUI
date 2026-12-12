#!/usr/bin/env node

// Fail-closed guard for the TUI output-stack boundary.
//
// The ANSI renderer, POSIX terminal host, acceptance apps, and real-PTY gate
// live in the external wzzc-dev/MoUI-TUI repository. MoUI keeps the
// renderer-independent `moui_terminal` domain, the Skia `examples/terminal`
// emulator, and the public compatibility enum/labels. This guard rejects local
// copies, workspace membership, implementation imports, stale scripts, and
// release-catalog registration.

import {
  existsSync,
  readFileSync,
  readdirSync,
} from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const tuiModuleTokens = [
  "wzzc-dev/moui_tui_renderer",
  "wzzc-dev/moui_tui_host",
];
const tuiAliasTokens = ["@render_tui"];
const tuiWorkspaceTokens = [
  ...tuiModuleTokens,
  "moui_tui_renderer",
  "moui_tui_host",
  "examples/tui_layers",
  "examples/counter/terminal",
  "moui_tests/tui_pty_smoke",
  "moui_tests/tui_spike",
];
const staleTuiPaths = [
  "moui_tui_renderer",
  "moui_tui_host",
  "examples/tui_layers",
  "examples/counter/terminal",
  "moui_tests/tui_pty_smoke",
  "moui_tests/tui_spike",
  "scripts/tui-pty-smoke.sh",
];
const ignoredDirectories = new Set([
  ".git",
  ".mooncakes",
  "_build",
  "artifacts",
  "node_modules",
  "target",
  "vendor",
]);

const normalizedRelative = path => relative(repoRoot, path).split("\\").join("/");
const readText = path => readFileSync(path, "utf8");

export const parseWorkspaceMembers = text => {
  const match = text.match(/members\s*=\s*\[([\s\S]*?)\]/);
  if (!match) return [];
  return [...match[1].matchAll(/"([^"]+)"/g)].map(value => value[1]);
};

export const findForbiddenTuiTokens = (text, tokens = [...tuiModuleTokens, ...tuiAliasTokens]) => {
  const normalized = text.replaceAll("\\", "/");
  return tokens.filter(token => normalized.includes(token));
};

const walkFiles = (root, predicate) => {
  if (!existsSync(root)) return [];
  const files = [];
  const visit = directory => {
    for (const entry of readdirSync(directory, { withFileTypes: true })) {
      if (entry.isDirectory()) {
        if (ignoredDirectories.has(entry.name)) continue;
        visit(join(directory, entry.name));
      } else if (predicate(entry.name)) {
        files.push(join(directory, entry.name));
      }
    }
  };
  visit(root);
  return files.sort();
};

export const findTuiWorkspaceProblems = (root = repoRoot) => {
  const failures = [];
  const workspacePath = join(root, "moon.work");
  if (!existsSync(workspacePath)) {
    failures.push("moon.work is missing");
    return failures;
  }
  const members = parseWorkspaceMembers(readText(workspacePath));
  if (members.length === 0) {
    failures.push("moon.work has no members array");
  }
  for (const member of members) {
    if (findForbiddenTuiTokens(member, tuiWorkspaceTokens).length > 0) {
      failures.push(`moon.work member reintroduces the TUI output stack: ${member}`);
    }
  }
  return failures;
};

export const findTuiDependencyProblems = (root = repoRoot) => {
  const failures = [];
  const files = walkFiles(
    root,
    name => name === "moon.mod" || name === "moon.pkg" || name.endsWith(".mbt"),
  );
  for (const path of files) {
    const rel = normalizedRelative(path);
    const text = readText(path);
    for (const token of findForbiddenTuiTokens(text)) {
      failures.push(`${rel} reintroduces TUI implementation token: ${token}`);
    }
  }
  return failures;
};

export const findTuiReleaseCatalogProblems = (root = repoRoot) => {
  const failures = [];
  const catalogPath = join(root, "checks/release-modules.json");
  if (!existsSync(catalogPath)) {
    failures.push("checks/release-modules.json is missing");
    return failures;
  }
  let catalog;
  try {
    catalog = JSON.parse(readText(catalogPath));
  } catch (error) {
    failures.push(`checks/release-modules.json is invalid JSON: ${error.message}`);
    return failures;
  }
  const modules = Array.isArray(catalog.modules) ? catalog.modules : [];
  for (const module of modules) {
    if (!module || typeof module !== "object") continue;
    const fields = [module.name, module.directory].filter(value => typeof value === "string");
    for (const field of fields) {
      if (findForbiddenTuiTokens(field, [...tuiModuleTokens, "moui_tui_renderer", "moui_tui_host"]).length > 0) {
        failures.push(`release catalog re-registers TUI output module: ${field}`);
      }
    }
  }
  return failures;
};

export const findStaleTuiPaths = (root = repoRoot) => {
  const failures = [];
  for (const rel of staleTuiPaths) {
    if (existsSync(join(root, rel))) {
      failures.push(`stale main-workspace TUI path still exists: ${rel}`);
    }
  }
  return failures;
};

export const findIsolationFailures = (root = repoRoot) => {
  const failures = [];
  failures.push(...findTuiWorkspaceProblems(root));
  failures.push(...findTuiDependencyProblems(root));
  failures.push(...findTuiReleaseCatalogProblems(root));
  failures.push(...findStaleTuiPaths(root));
  return failures;
};

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const failures = findIsolationFailures();
  if (failures.length > 0) {
    console.error("TUI isolation guard: FAIL");
    for (const failure of failures) console.error(`  - ${failure}`);
    process.exit(1);
  }
  console.log("TUI isolation guard: main workspace is TUI-output-free and keeps the terminal domain");
}
