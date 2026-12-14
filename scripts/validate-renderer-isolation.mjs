#!/usr/bin/env node

// Fail-closed renderer isolation guard.
//
// The root `moui` module must remain renderer-neutral, concrete renderers must
// depend only inward, and release-blocking composition roots must not import
// the Tier 3 WGPU renderer or the external Sun lab. Renderer identities and
// default roots are derived from the release and platform catalogs so adding a
// renderer does not silently bypass the gate.

import {
  existsSync,
  readFileSync,
  readdirSync,
} from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const rootModuleName = "wzzc-dev/moui";
const sunModulePrefix = "wzzc-dev/moui_sun";
const diagnosticRenderers = new Set(["wgpu", "sun"]);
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

const readJson = path => {
  try {
    return { value: JSON.parse(readText(path)), failure: undefined };
  } catch (error) {
    return { value: undefined, failure: `${path}: invalid JSON (${error.message})` };
  }
};

export const parseWorkspaceMembers = text => {
  const match = text.match(/members\s*=\s*\[([\s\S]*?)\]/);
  if (!match) return [];
  return [...match[1].matchAll(/"([^"]+)"/g)].map(value => value[1]);
};

const importSpecs = text => {
  const production = text.replace(
    /import\s*\{[\s\S]*?\}\s*for\s*"(?:test|wbtest)"/g,
    "",
  );
  const specs = [];
  for (const block of production.matchAll(/import\s*\{([\s\S]*?)\}/g)) {
    for (const value of block[1].matchAll(/"([^"]+)"/g)) {
      specs.push(value[1]);
    }
  }
  return specs;
};

export const moduleNameForSpec = spec => {
  const withoutVersion = spec.split("@")[0];
  const match = withoutVersion.match(/^([^/]+)\/([^/]+)/);
  return match ? `${match[1]}/${match[2]}` : withoutVersion;
};

export const importedModuleNames = (text, knownModules = []) => {
  const byLength = [...knownModules].sort((left, right) => right.length - left.length);
  const names = importSpecs(text).map(spec => {
    const withoutVersion = spec.split("@")[0];
    return (
      byLength.find(name => withoutVersion === name || withoutVersion.startsWith(`${name}/`)) ??
      moduleNameForSpec(spec)
    );
  });
  return [...new Set(names)];
};

const walkPackageFiles = (root, directory) => {
  const files = [];
  const visit = current => {
    if (!existsSync(current)) return;
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      if (entry.isDirectory()) {
        if (!ignoredDirectories.has(entry.name)) visit(join(current, entry.name));
      } else if (entry.name === "moon.pkg") {
        files.push(join(current, entry.name));
      }
    }
  };
  visit(join(root, directory));
  return files.sort();
};

const readModuleIndex = (root, releaseCatalog) => {
  const failures = [];
  const byName = new Map();
  for (const entry of releaseCatalog.modules ?? []) {
    if (typeof entry.name !== "string" || typeof entry.directory !== "string") continue;
    byName.set(entry.name, { directory: entry.directory, releaseRole: entry.role });
  }

  const workspacePath = join(root, "moon.work");
  if (!existsSync(workspacePath)) {
    failures.push("moon.work is missing");
    return { byName, failures };
  }
  const members = parseWorkspaceMembers(readText(workspacePath));
  if (members.length === 0) failures.push("moon.work has no members array");
  for (const member of members) {
    const directory = member.replace(/^\.\//, "").replace(/\/$/, "");
    const manifestPath = join(root, directory, "moon.mod");
    if (!existsSync(manifestPath)) {
      failures.push(`workspace member has no moon.mod: ${member}`);
      continue;
    }
    const nameMatch = readText(manifestPath).match(/^\s*name\s*=\s*"([^"]+)"/m);
    if (!nameMatch) {
      failures.push(`${directory}/moon.mod has no module name`);
      continue;
    }
    const existing = byName.get(nameMatch[1]);
    byName.set(nameMatch[1], {
      directory: existing?.directory ?? directory,
      releaseRole: existing?.releaseRole,
    });
  }
  return { byName, failures };
};

const isConcreteRendererName = name =>
  name.startsWith(sunModulePrefix) ||
  /^wzzc-dev\/moui_[a-z0-9_]+_renderer$/.test(name);

const moduleDependencies = (root, name, index) => {
  const entry = index.get(name);
  if (!entry) return [];
  const knownModules = [...index.keys()];
  const dependencies = new Set();
  const manifestPath = join(root, entry.directory, "moon.mod");
  if (existsSync(manifestPath)) {
    for (const dependency of importedModuleNames(readText(manifestPath), knownModules)) {
      dependencies.add(dependency);
    }
  }
  for (const packagePath of walkPackageFiles(root, entry.directory)) {
    for (const dependency of importedModuleNames(readText(packagePath), knownModules)) {
      dependencies.add(dependency);
    }
  }
  dependencies.delete(name);
  return [...dependencies].sort();
};

const describePath = path => path.join(" -> ");

export const findRootClosureFailures = (root, index) => {
  if (!index.has(rootModuleName)) {
    return [`root module ${rootModuleName} is missing from the workspace`];
  }
  const failures = [];
  const seen = new Set([rootModuleName]);
  const queue = [{ name: rootModuleName, path: [rootModuleName] }];
  while (queue.length > 0) {
    const current = queue.shift();
    for (const dependency of moduleDependencies(root, current.name, index)) {
      const path = [...current.path, dependency];
      if (isConcreteRendererName(dependency)) {
        failures.push(
          `root ${rootModuleName} dependency closure reaches concrete renderer ${dependency} via ${describePath(path)}`,
        );
        continue;
      }
      if (index.has(dependency) && !seen.has(dependency)) {
        seen.add(dependency);
        queue.push({ name: dependency, path });
      }
    }
  }
  return failures;
};

export const findRendererHorizontalFailures = (root, index, rendererNames) => {
  const failures = [];
  for (const renderer of rendererNames) {
    if (!index.has(renderer)) continue;
    const seen = new Set([renderer]);
    const queue = [{ name: renderer, path: [renderer] }];
    while (queue.length > 0) {
      const current = queue.shift();
      for (const dependency of moduleDependencies(root, current.name, index)) {
        const path = [...current.path, dependency];
        if (dependency !== renderer && isConcreteRendererName(dependency)) {
          failures.push(
            `renderer ${renderer} has a horizontal renderer dependency on ${dependency} via ${describePath(path)}`,
          );
          continue;
        }
        if (index.has(dependency) && !seen.has(dependency)) {
          seen.add(dependency);
          queue.push({ name: dependency, path });
        }
      }
    }
  }
  return failures;
};

const isDiagnosticRendererName = name =>
  name === "wzzc-dev/moui_wgpu_renderer" ||
  name.startsWith(sunModulePrefix);

export const findDefaultRootFailures = (root, matrix, index) => {
  const failures = [];
  const knownModules = [...index.keys()];
  for (const route of matrix.routes ?? []) {
    if (route.releaseBlocking !== true) continue;
    if (diagnosticRenderers.has(route.renderer)) {
      failures.push(
        `release-blocking route ${route.id} selects diagnostic renderer ${route.renderer}`,
      );
    }
    if (typeof route.showcasePackage !== "string") {
      failures.push(`release-blocking route ${route.id} has no showcasePackage`);
      continue;
    }
    const packagePath = join(root, route.showcasePackage, "moon.pkg");
    if (!existsSync(packagePath)) {
      failures.push(
        `default composition root ${route.showcasePackage}/moon.pkg is missing (${route.id})`,
      );
      continue;
    }
    for (const dependency of importedModuleNames(readText(packagePath), knownModules)) {
      if (isDiagnosticRendererName(dependency)) {
        failures.push(
          `default composition root ${route.showcasePackage} imports diagnostic renderer ${dependency} (${route.id})`,
        );
      }
    }
  }
  return failures;
};

export const findRendererIsolationFailures = (root = repoRoot) => {
  const failures = [];
  const releasePath = join(root, "checks", "release-modules.json");
  const matrixPath = join(root, "checks", "platform-matrix.json");
  if (!existsSync(releasePath)) failures.push("checks/release-modules.json is missing");
  if (!existsSync(matrixPath)) failures.push("checks/platform-matrix.json is missing");
  if (failures.length > 0) return failures;

  const release = readJson(releasePath);
  const matrix = readJson(matrixPath);
  if (release.failure) failures.push(release.failure);
  if (matrix.failure) failures.push(matrix.failure);
  if (failures.length > 0) return failures;

  const indexResult = readModuleIndex(root, release.value);
  failures.push(...indexResult.failures);
  const rendererNames = [...indexResult.byName.keys()]
    .filter(
      name =>
        isConcreteRendererName(name) ||
        indexResult.byName.get(name)?.releaseRole === "renderer",
    )
    .sort();
  failures.push(...findRootClosureFailures(root, indexResult.byName));
  failures.push(...findRendererHorizontalFailures(root, indexResult.byName, rendererNames));
  failures.push(...findDefaultRootFailures(root, matrix.value, indexResult.byName));
  return [...new Set(failures)];
};

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const failures = findRendererIsolationFailures();
  if (failures.length > 0) {
    console.error("Renderer isolation guard: FAIL");
    for (const failure of failures) console.error(`  - ${failure}`);
    process.exit(1);
  }
  console.log(
    "Renderer isolation guard: root module renderer-neutral, renderers independent, default roots diagnostic-free",
  );
}
