#!/usr/bin/env node

// Workspace test sweep for the main repo. Members come from moon.work, and
// packages are enumerated explicitly: `moon test` with no paths would also run
// nested modules, while module paths alone only test the module root package
// and silently drop the rest of the tree.
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { join, resolve } from "node:path";
import { repoRoot } from "./lib/moonbit-tool-runner.mjs";
import { selectHostPackages } from "./lib/workspace-test-packages.mjs";

const SKIP_DIRS = new Set(["_build", ".git", ".repos", "node_modules", "dist", "target", "artifacts"]);
const MANIFESTS = ["moon.pkg", "moon.pkg.json"];
const MODULE_MANIFESTS = ["moon.mod", "moon.mod.json"];

const workText = readFileSync(resolve(repoRoot, "moon.work"), "utf8");
const membersBlock = workText.match(/members\s*=\s*\[([\s\S]*?)\]/);
if (!membersBlock) {
  console.error("moon.work does not define a members array");
  process.exit(1);
}
const members = [...membersBlock[1].matchAll(/"([^"]+)"/g)].map(match =>
  match[1].replace(/^\.\//, ""),
);
const targets = members;
if (targets.length === 0) {
  console.error("moon.work members array is empty");
  process.exit(1);
}

const isPackageDir = dir => MANIFESTS.some(name => existsSync(join(dir, name)));
const isModuleRoot = dir => MODULE_MANIFESTS.some(name => existsSync(join(dir, name)));
const readPackageManifest = dir => {
  for (const name of MANIFESTS) {
    const path = join(dir, name);
    if (existsSync(path)) return readFileSync(path, "utf8");
  }
  return null;
};
const workspacePackages = [];
const packageManifests = new Map();
const walk = dir => {
  if (!existsSync(dir)) return;
  if (isPackageDir(dir)) {
    workspacePackages.push(dir);
    packageManifests.set(dir, readPackageManifest(dir));
  }
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (!entry.isDirectory() || SKIP_DIRS.has(entry.name)) continue;
    const child = join(dir, entry.name);
    // Nested module roots are their own member (or the excluded subrepo), so the
    // outer walk stops here instead of re-testing them under this member.
    if (isModuleRoot(child)) continue;
    walk(child);
  }
};
for (const member of targets) walk(member);
if (workspacePackages.length === 0) {
  console.error("no package directories found under the workspace members");
  process.exit(1);
}

const {
  hostTag,
  selected: packages,
  skipped,
} = selectHostPackages(workspacePackages, process.platform, packageManifests);
const hostLabel = hostTag ?? process.platform;
if (packages.length === 0) {
  console.error(`no packages match the ${hostLabel} host`);
  process.exit(1);
}

// The golden package is host-keyed and must use the real Skia provider. Keep
// it out of the parallel package sweep and run it serially through its
// dedicated wrapper, which pins MOUI_GOLDEN_HOST and removes stub overrides.
const goldenPackage = join("moui_tests", "golden");
const runGoldenSeparately = packages.includes(goldenPackage);
const sweepPackages = runGoldenSeparately
  ? packages.filter(pkg => pkg !== goldenPackage)
  : packages;
if (sweepPackages.length === 0) {
  console.error("no packages remain after separating the golden package");
  process.exit(1);
}
console.log(
  `workspace tests: ${sweepPackages.length} packages in ${targets.length} members` +
    (runGoldenSeparately ? " (golden runs separately with real Skia)" : "") +
    `; skipped ${skipped.length} host-mismatched packages for ${hostLabel}`,
);
if (skipped.length > 0) {
  console.log(`workspace tests skipped on ${hostLabel}:`);
  for (const { packagePath, hostTags } of skipped) {
    console.log(`  ${packagePath} [${hostTags.join(", ")}]`);
  }
}

const result = spawnSync("moon", ["test", ...sweepPackages, ...process.argv.slice(2)], {
  cwd: repoRoot,
  stdio: "inherit",
});
if (result.error) {
  console.error(result.error.message);
  process.exit(1);
}
if (result.status !== 0) {
  process.exit(result.status ?? 1);
}

if (runGoldenSeparately) {
  console.log("workspace golden: running serially with real Skia");
  const golden = spawnSync(
    process.execPath,
    [resolve(repoRoot, "scripts/run-golden-skia.mjs")],
    { cwd: repoRoot, stdio: "inherit" },
  );
  if (golden.error) {
    console.error(golden.error.message);
    process.exit(1);
  }
  process.exit(golden.status ?? 1);
}

process.exit(0);
