#!/usr/bin/env node

// Fail-closed guard for the Sun isolation boundary.
//
// The main workspace must not depend on the experimental Sun renderer. The
// renderer implementation and lab-only packages live in the external
// wzzc-dev/MoUI-Sun repository; this repository retains only the public
// compatibility surface. This is a structural check, not a string mention
// check: it parses workspace members and module/package dependency
// declarations, and fails if a local `sun/` copy reappears.

import {
  existsSync,
  readFileSync,
  readdirSync,
  statSync,
} from "node:fs";
import { dirname, isAbsolute, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const sunModuleTokens = [
  "wzzc-dev/moui_sun",
  "wzzc-dev/moui_sun_renderer",
];
const sunMemberTokens = ["./moui_sun", "./moui_sun_renderer", "moui_sun", "moui_sun_renderer"];
const ignoredDirectories = new Set([
  ".git",
  ".mooncakes",
  "_build",
  "artifacts",
  "node_modules",
  "sun",
  "target",
  "vendor",
]);

const normalizedRelative = path => relative(repoRoot, path).split("\\").join("/");

const readText = path => readFileSync(path, "utf8");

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

export const parseWorkspaceMembers = text => {
  const match = text.match(/members\s*=\s*\[([\s\S]*?)\]/);
  if (!match) return [];
  return [...match[1].matchAll(/"([^"]+)"/g)].map(value => value[1]);
};

export const findForbiddenSunTokens = (text, tokens = [...sunModuleTokens, ...sunMemberTokens]) => {
  const normalized = text.replaceAll("\\", "/");
  return tokens.filter(token => normalized.includes(token));
};

export const findMainSunDependencies = (root = repoRoot) => {
  const failures = [];
  const workspacePath = join(root, "moon.work");
  if (!existsSync(workspacePath)) {
    failures.push("moon.work is missing");
  } else {
    const members = parseWorkspaceMembers(readText(workspacePath));
    if (members.length === 0) {
      failures.push("moon.work has no members array");
    }
    for (const member of members) {
      if (findForbiddenSunTokens(member).length > 0) {
        failures.push(`moon.work member reintroduces Sun: ${member}`);
      }
    }
  }

  const manifests = walkFiles(
    root,
    name => name === "moon.mod" || name === "moon.pkg",
  );
  for (const path of manifests) {
    const rel = normalizedRelative(path);
    const text = readText(path);
    for (const token of findForbiddenSunTokens(text)) {
      failures.push(`${rel} reintroduces Sun dependency token: ${token}`);
    }
  }
  return failures;
};

export const findStaleSunPaths = (root = repoRoot) => {
  const failures = [];
  const stalePaths = [
    "sun",
    "moui_sun",
    "moui_sun_renderer",
    "examples/showcase/macos_sun",
    "examples/showcase/windows_sun",
    "examples/showcase/linux_sun",
    "examples/chrome_demo/linux_sun",
    "moui_tests/tester/macos_sun_drag_smoke",
    "moui_tests/tester/macos_sun_ime_smoke",
    "scripts/visual-parity-gate.mjs",
    "scripts/capture-showcase-sun.sh",
    ".github/workflows/sun-lab.yml",
  ];
  for (const rel of stalePaths) {
    if (existsSync(join(root, rel))) {
      failures.push(`stale main-workspace Sun path still exists: ${rel}`);
    }
  }
  return failures;
};

export const findLabWorkspaceProblems = (root = repoRoot) => {
  const failures = [];
  const labRoot = join(root, "sun");
  const workspacePath = join(labRoot, "moon.work");
  if (!existsSync(workspacePath)) return ["sun/moon.work is missing"];
  const members = parseWorkspaceMembers(readText(workspacePath));
  if (members.length === 0) return ["sun/moon.work has no members array"];
  const required = [
    "./moui_sun",
    "./moui_sun_renderer",
    "./examples/showcase",
    "./examples/chrome_demo",
    "./benchmarks/performance_budget",
    "./moui_tests",
    "../moui",
    "../examples/showcase",
  ];
  for (const member of required) {
    if (!members.includes(member)) {
      failures.push(`sun/moon.work is missing relative member: ${member}`);
    }
  }
  for (const member of members) {
    if (isAbsolute(member) || /^[A-Za-z]:[\\/]/.test(member)) {
      failures.push(`sun/moon.work contains an absolute path: ${member}`);
      continue;
    }
    if (member.includes(".mooncakes") || member.includes("vendor") || member === "../moui_sun") {
      failures.push(`sun/moon.work contains a disallowed member: ${member}`);
      continue;
    }
    const resolved = resolve(labRoot, member);
    if (
      !existsSync(resolved) ||
      !statSync(resolved).isDirectory() ||
      !existsSync(join(resolved, "moon.mod"))
    ) {
      failures.push(`sun/moon.work member is not a module directory: ${member}`);
    }
  }
  const readmePath = join(labRoot, "README.md");
  if (!existsSync(readmePath)) {
    failures.push("sun/README.md is missing");
  } else {
    const readme = readText(readmePath);
    if (!readme.includes("cd sun") || !readme.includes("moon fmt --check")) {
      failures.push("sun/README.md must document cd sun and moon fmt --check");
    }
    if (!readme.includes("not physical-desktop L3")) {
      failures.push("sun/README.md must state the headless evidence boundary");
    }
  }
  return failures;
};

export const findIsolationFailures = (root = repoRoot) => {
  const failures = [];
  failures.push(...findMainSunDependencies(root));
  failures.push(...findStaleSunPaths(root));
  return failures;
};

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const failures = findIsolationFailures();
  if (failures.length > 0) {
    console.error("Sun isolation guard: FAIL");
    for (const failure of failures) console.error(`  - ${failure}`);
    process.exit(1);
  }
  console.log("Sun isolation guard: main workspace is Sun-free and the external Sun lab is not checked in");
}
