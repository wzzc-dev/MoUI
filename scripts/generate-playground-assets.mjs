#!/usr/bin/env node

import { createHash } from "node:crypto";
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, isAbsolute, join, relative, resolve } from "node:path";
import { execFileSync } from "node:child_process";
import {
  buildWebPackage,
  rewriteRuntimeForPackage,
  runtimeAssetPaths,
  wasmArtifactPath,
} from "./web-bundle-tools.mjs";
import { readPinnedToolchain, repoRoot, runCommand } from "./lib/moonbit-tool-runner.mjs";

const pinnedToolchain = readPinnedToolchain();
if (!pinnedToolchain.mooncWorker || !pinnedToolchain.mooncWorkerIntegrity) {
  throw new Error(".moonbit-toolchain must define moonc-worker and moonc-worker-integrity");
}
const COMPILER_VERSION = pinnedToolchain.mooncWorker;
const COMPILER_INTEGRITY = pinnedToolchain.mooncWorkerIntegrity;
const PLAYGROUND_MOONC = pinnedToolchain.playgroundMoonc;
if (!PLAYGROUND_MOONC) {
  throw new Error(
    ".moonbit-toolchain must define playground-moonc for the compiler embedded in the npm moonc-worker asset",
  );
}
const ALLOWED_IMPORTS = [
  "wzzc-dev/moui",
  "wzzc-dev/moui/views",
  "wzzc-dev/moui/core",
  "wzzc-dev/moui/geometry",
  "wzzc-dev/moui/graphics",
  "wzzc-dev/moui/state",
  "wzzc-dev/moui/text",
];

// Every package the in-browser compiler must be able to resolve. This is the
// Playground allowlist plus the packages the fixed Runner imports directly.
// It is intentionally a superset of the Playground runner's own wasm closure:
// e.g. wzzc-dev/moui/state is allowed for user code but is not referenced by
// the runner, so its release .mi/.core would otherwise be missing after a
// clean build.
const PLAYGROUND_REQUIRE_PACKAGES = [
  ...ALLOWED_IMPORTS,
  "wzzc-dev/moui/runtime",
  // The fixed Runner starts the preview app through the apphost facade
  // (compiler-worker.js RUNNER_SOURCE); without its prebuilt asset the
  // in-browser compile fails with "Value run_app not found in package
  // 'runtime'" after run_app moved out of the runtime package.
  "wzzc-dev/moui/apphost",
  "wzzc-dev/moui/backend/web",
  // The fixed Runner imports the web adapter directly
  // (compiler-worker.js RUNNER_SOURCE); without its prebuilt asset the
  // in-browser compile fails with "Package asset is unavailable".
  "wzzc-dev/moui_web_renderer",
];

function parseOut(argv) {
  const index = argv.indexOf("--out");
  if (index < 0 || !argv[index + 1]) throw new Error("Usage: node scripts/generate-playground-assets.mjs --out <dir>");
  return resolve(repoRoot, argv[index + 1]);
}

const defaultPlaygroundMoonHome = join(homedir(), ".moon-playground");
const playgroundMoonHome = process.env.MOONBIT_PLAYGROUND_MOON_HOME
  ? resolve(process.env.MOONBIT_PLAYGROUND_MOON_HOME)
  : existsSync(join(defaultPlaygroundMoonHome, "lib/core/moon.mod"))
    ? defaultPlaygroundMoonHome
    : null;
const coreModuleRoot = process.env.MOONBIT_PLAYGROUND_CORE_ROOT
  ? resolve(process.env.MOONBIT_PLAYGROUND_CORE_ROOT)
  : join(playgroundMoonHome ?? join(homedir(), ".moon"), "lib/core");
const coreVersionMatch = existsSync(join(coreModuleRoot, "moon.mod"))
  ? readFileSync(join(coreModuleRoot, "moon.mod"), "utf8").match(/^version\s*=\s*"([^"]+)"/m)
  : null;
const coreVersion = coreVersionMatch?.[1] ?? null;
if (coreVersion !== PLAYGROUND_MOONC) {
  throw new Error(
    `Playground core at ${coreModuleRoot} is ${coreVersion ?? "missing a versioned moon.mod"}; ` +
    `@moonbit/moonc-worker@${COMPILER_VERSION} embeds moonc ${PLAYGROUND_MOONC}. ` +
    "Install the matching compiler in a separate Moon home and set MOONBIT_PLAYGROUND_MOON_HOME, for example:\n" +
    `  curl -fsSL https://cli.moonbitlang.com/install/unix.sh | MOON_HOME="$HOME/.moon-playground" bash -s '${PLAYGROUND_MOONC}'\n` +
    '  MOONBIT_PLAYGROUND_MOON_HOME="$HOME/.moon-playground" node scripts/package-website-playground.mjs --out dist/playground',
  );
}

function hashFile(filePath) {
  return `sha256-${createHash("sha256").update(readFileSync(filePath)).digest("hex")}`;
}

function copy(source, destination) {
  if (existsSync(source) && existsSync(destination) &&
      realpathSync.native(source) === realpathSync.native(destination)) {
    throw new Error(`refusing to copy ${source} onto itself`);
  }
  mkdirSync(dirname(destination), { recursive: true });
  cpSync(source, destination);
}

function collectFiles(root, prefix = "") {
  const result = [];
  for (const name of readdirSync(root).sort()) {
    const full = join(root, name);
    const rel = prefix ? join(prefix, name) : name;
    if (statSync(full).isDirectory()) result.push(...collectFiles(full, rel));
    else result.push({ full, rel });
  }
  return result;
}

function releaseBuildEnv() {
  return {
    ...process.env,
    MOUI_SKIA_DISABLE_PREBUILD_SKIA:
      process.env.MOUI_SKIA_DISABLE_PREBUILD_SKIA || "1",
  };
}

// Package id "wzzc-dev/<path>" maps to the repo-relative directory "<path>".
const requirePackagePaths = PLAYGROUND_REQUIRE_PACKAGES
  .filter(id => id.startsWith("wzzc-dev/"))
  .map(id => id.slice("wzzc-dev/".length));

function buildPlaygroundReleaseDependencies() {
  // Build every required package (allowlist + Runner imports) for wasm-gc
  // release so the generator is self-contained and works right after
  // `moon clean`, without relying on leftover release .mi/.core artifacts
  // produced by unrelated website builds.
  const env = releaseBuildEnv();
  for (const path of requirePackagePaths) {
    runCommand("moon", ["build", path, "--target", "wasm-gc", "--release", "--strip"], {
      cwd: repoRoot,
      env,
    });
  }
}

// Current Moon workspace graphs (`all_pkgs.json`) list packages without their
// dependency edges, so the link closure cannot be read from the graph file.
// `moon build --dry-run -v` prints the planned `moonc build-package` command
// for every package in the closure (even cache-fresh ones); each command lists
// the package's direct imports as `-i <build-dir>/<id>/<stem>.mi:<alias>`.
// Std-library imports point into `$MOON_HOME/.../bundle/...` and are skipped.
function miPathToPackageId(token) {
  const normalized = token.replaceAll("\\", "/");
  const match = normalized.match(
    /^(?:.*\/)?_build\/[^/]+\/(?:debug|release)\/(?:build|check)\/(.+)\/[^/]+\.mi$/,
  );
  return match ? match[1] : null;
}

function releaseDependencyEdges(env) {
  const edges = new Map();
  for (const path of requirePackagePaths) {
    const stdout = execFileSync(
      "moon",
      ["build", path, "--target", "wasm-gc", "--release", "--strip", "--dry-run", "-v"],
      {
        cwd: repoRoot,
        env,
        encoding: "utf8",
        maxBuffer: 128 * 1024 * 1024,
        stdio: ["ignore", "pipe", "pipe"],
      },
    );
    for (const line of stdout.split(/\r?\n/)) {
      if (!line.startsWith("moonc build-package")) continue;
      const pkg = line.match(/(?:^|\s)-pkg\s+(\S+)/);
      if (!pkg) continue;
      if (!edges.has(pkg[1])) edges.set(pkg[1], new Map());
      const record = edges.get(pkg[1]);
      for (const found of line.matchAll(/(?:^|\s)-i\s+'([^']+)'|(?:^|\s)-i\s+(\S+)/g)) {
        const token = (found[1] ?? found[2]).replaceAll("'", "");
        const colon = token.lastIndexOf(":");
        if (colon < 0) continue;
        const dependency = miPathToPackageId(token.slice(0, colon));
        if (!dependency) continue;
        if (!record.has(dependency)) record.set(dependency, token.slice(colon + 1));
      }
    }
  }
  return edges;
}

const outDir = parseOut(process.argv.slice(2));
rmSync(outDir, { recursive: true, force: true });
mkdirSync(outDir, { recursive: true });

buildWebPackage("website/playground/web_wasm");
buildPlaygroundReleaseDependencies();
const wasmPath = wasmArtifactPath("website/playground/web_wasm");
copy(wasmPath, join(outDir, "playground.wasm"));
const wasmRevision = hashFile(wasmPath).slice("sha256-".length, "sha256-".length + 16);
const compilerWorkerRevision = hashFile(
  join(repoRoot, "website/playground/host/compiler-worker.js"),
).slice("sha256-".length, "sha256-".length + 16);

let index = readFileSync(join(repoRoot, "website/playground/web_wasm/index.html"), "utf8");
index = index
  .replaceAll("../../../moui_web_renderer/runtime.js", "./runtime.js")
  .replaceAll(
    "../../../_build/wasm-gc/debug/build/website/playground/web_wasm/web_wasm.wasm",
    `./playground.wasm?v=${wasmRevision}`,
  )
  .replaceAll("../host/", "./host/")
  .replaceAll(
    "./host/compiler-worker.js",
    `./host/compiler-worker.js?v=${compilerWorkerRevision}`,
  );
writeFileSync(join(outDir, "index.html"), index);

for (const asset of runtimeAssetPaths) {
  const source = join(repoRoot, asset);
  const destination = join(outDir, basename(asset));
  if (basename(asset) === "runtime.js") {
    writeFileSync(destination, rewriteRuntimeForPackage(readFileSync(source, "utf8")));
  } else {
    copy(source, destination);
  }
}
for (const name of ["compiler-worker.js", "playground-bridge.js", "preview-host.js"]) {
  copy(join(repoRoot, "website/playground/host", name), join(outDir, "host", name));
}

// Only an explicit environment override may substitute the local compiler
// bundle. Silent lookups under `dist/` are banned on purpose: that directory
// is not versioned, so a stale checkout silently packages a moonc that
// cannot parse the current toolchain's core files and the in-browser link
// fails with opaque jsoo errors.
const localMooncCandidates = [process.env.MOONC_PLAYGROUND_MOONC].filter(Boolean);
const localMoonc = localMooncCandidates.find(path => existsSync(path));
if (localMoonc) {
  copy(localMoonc, join(outDir, "assets", "moonc-web.cjs"));
  copy(localMoonc, join(outDir, "assets", "moonc-worker.js"));
} else {
  const npmTemp = join(outDir, ".npm-tmp");
  mkdirSync(npmTemp, { recursive: true });
  execFileSync("npm", ["pack", `@moonbit/moonc-worker@${COMPILER_VERSION}`, "--pack-destination", npmTemp], {
    cwd: repoRoot,
    stdio: "ignore",
  });
  const tarball = join(npmTemp, readdirSync(npmTemp).find(name => name.endsWith(".tgz")));
  execFileSync("tar", ["-xzf", tarball, "-C", npmTemp], { cwd: repoRoot, stdio: "ignore" });
  copy(join(npmTemp, "package", "moonc-web.cjs"), join(outDir, "assets", "moonc-web.cjs"));
  copy(join(npmTemp, "package", "moonc-web.cjs"), join(outDir, "assets", "moonc-worker.js"));
  rmSync(npmTemp, { recursive: true, force: true });
}

const lessonRoot = join(repoRoot, "website/tutorial/lessons");
copy(join(lessonRoot, "catalog.json"), join(outDir, "lessons", "catalog.json"));
for (const lesson of readdirSync(lessonRoot).sort()) {
  const sourceRoot = join(lessonRoot, lesson);
  if (!statSync(sourceRoot).isDirectory()) continue;
  for (const file of collectFiles(sourceRoot)) copy(file.full, join(outDir, "lessons", lesson, file.rel));
}

const releaseRoot = join(repoRoot, "_build/wasm-gc/release/build");
const candidateGraphPaths = [
  join(repoRoot, "_build/wasm-gc/debug/build/all_pkgs.json"),
  join(repoRoot, "_build/wasm-gc/release/build/all_pkgs.json"),
  join(repoRoot, "_build/packages.json"),
];
const hasValidGraph = path => {
  if (!existsSync(path)) return false;
  try {
    const data = JSON.parse(readFileSync(path, "utf8"));
    return Array.isArray(data.packages) && data.packages.length > 0;
  } catch {
    return false;
  }
};
let packageGraphPath = candidateGraphPaths.find(hasValidGraph);
if (!packageGraphPath) {
  // Package graph is only materialized by a whole-workspace `moon check`,
  // not by per-package builds, so after `moon clean` it must be regenerated
  // explicitly. Newer Moon places it at `_build/<target>/debug/build/all_pkgs.json`.
  execFileSync("moon", ["check", "--target", "wasm-gc"], {
    cwd: repoRoot,
    stdio: "inherit",
    env: {
      ...process.env,
      MOUI_SKIA_DISABLE_PREBUILD_SKIA:
        process.env.MOUI_SKIA_DISABLE_PREBUILD_SKIA || "1",
    },
  });
  packageGraphPath = candidateGraphPaths.find(hasValidGraph);
  if (!packageGraphPath) {
    // Fallback to any existing candidate for error reporting
    packageGraphPath = candidateGraphPaths.find(path => existsSync(path));
    if (!packageGraphPath) {
      throw new Error("package graph not found after `moon check --target wasm-gc`");
    }
  }
}
const dependencyFiles = existsSync(releaseRoot)
  ? collectFiles(releaseRoot).filter(file => file.rel.endsWith(".mi") || file.rel.endsWith(".core"))
  : [];
for (const file of dependencyFiles) copy(file.full, join(outDir, "assets/core", file.rel));

const packageGraph = JSON.parse(readFileSync(packageGraphPath, "utf8"));
const allPackages = {};
for (const pkg of packageGraph.packages) {
  const id = pkg.rel ? `${pkg.root}/${pkg.rel}` : pkg.root;
  const stem = id.split("/").at(-1);
  const mi = join(releaseRoot, id, `${stem}.mi`);
  const core = join(releaseRoot, id, `${stem}.core`);
  if (!existsSync(mi) || !existsSync(core)) continue;
  allPackages[id] = {
    mi: `assets/core/${id}/${stem}.mi`,
    core: `assets/core/${id}/${stem}.core`,
  };
}

const dependencyEdges = releaseDependencyEdges(releaseBuildEnv());
const packageIds = new Set();
const collectPackage = id => {
  if (id.startsWith("moonbitlang/core/") || packageIds.has(id)) return;
  const item = allPackages[id];
  if (!item) throw new Error(`Missing prebuilt Playground dependency: ${id}`);
  const edges = dependencyEdges.get(id);
  if (!edges) {
    throw new Error(
      `No planned dependency edges for ${id}; \`moon build --dry-run -v\` did not cover it (toolchain mismatch?).`,
    );
  }
  packageIds.add(id);
  for (const dependency of edges.keys()) collectPackage(dependency);
};
for (const id of [
  ...ALLOWED_IMPORTS,
  "wzzc-dev/moui/runtime",
  "wzzc-dev/moui/apphost",
  "wzzc-dev/moui/backend/web",
  // The fixed Runner imports the web adapter directly
  // (compiler-worker.js RUNNER_SOURCE); without it the in-browser compile
  // fails with "Package asset is unavailable for wzzc-dev/moui_web_renderer".
  "wzzc-dev/moui_web_renderer",
]) {
  collectPackage(id);
}
const packages = Object.fromEntries([...packageIds].sort().map(id => [id, {
  deps: [...dependencyEdges.get(id)].map(([path, alias]) => ({ path, alias })),
  mi: allPackages[id].mi,
  core: allPackages[id].core,
}]));

// Current toolchains bundle the standard library as one artifact per package
// plus `all_pkgs.json`; older ones emitted a single monolithic `core.core`.
// Support both so local checkouts on an older pinned toolchain still package.
const rawCoreBundleRoot = join(coreModuleRoot, "_build/wasm-gc/release/bundle");
const coreBundleRoot = existsSync(rawCoreBundleRoot)
  ? realpathSync.native(rawCoreBundleRoot)
  : rawCoreBundleRoot;
const coreBundleIndex = join(coreBundleRoot, "all_pkgs.json");
const monolithicCore = join(coreBundleRoot, "core.core");
if (!existsSync(monolithicCore) && !existsSync(coreBundleIndex)) {
  const coreMoonHome = playgroundMoonHome ?? resolve(coreModuleRoot, "../..");
  const coreMoon = process.env.MOONBIT_PLAYGROUND_MOON_BIN
    ? resolve(process.env.MOONBIT_PLAYGROUND_MOON_BIN)
    : join(coreMoonHome, "bin", "moon");
  if (!existsSync(coreMoon)) {
    throw new Error(
      `The matching Playground compiler is missing at ${coreMoon}; install moonc ${PLAYGROUND_MOONC} ` +
      "under MOONBIT_PLAYGROUND_MOON_HOME before generating assets",
    );
  }
  execFileSync(coreMoon, ["bundle", "--target", "wasm-gc", "--release", "--strip"], {
    cwd: coreModuleRoot,
    stdio: "inherit",
    env: {
      ...process.env,
      MOON_HOME: coreMoonHome,
      PATH: `${dirname(coreMoon)}:${process.env.PATH ?? ""}`,
    },
  });
}
const coreInterfaces = [];
const coreFiles = [];
if (existsSync(coreBundleIndex)) {
  const bundle = JSON.parse(readFileSync(coreBundleIndex, "utf8"));
  if (!Array.isArray(bundle.packages) || bundle.packages.length === 0) {
    throw new Error(`core bundle index is empty: ${coreBundleIndex}`);
  }
  const entries = bundle.packages
    .map(entry => {
      const packagePath = String(entry.rel || "").replaceAll("\\", "/");
      const artifact = String(entry.artifact || "").replaceAll("\\", "/");
      const resolvedMiPath = artifact
        ? isAbsolute(artifact)
          ? artifact
          : resolve(coreBundleRoot, artifact)
        : "";
      const miPath = resolvedMiPath && existsSync(resolvedMiPath)
        ? realpathSync.native(resolvedMiPath)
        : resolvedMiPath;
      return { packagePath, miPath };
    })
    .filter(entry => entry.packagePath && entry.miPath.endsWith(".mi"))
    .sort((a, b) => a.packagePath.localeCompare(b.packagePath));
  for (const { packagePath, miPath } of entries) {
    if (!existsSync(miPath)) continue;
    const miRel = relative(coreBundleRoot, miPath).replaceAll("\\", "/");
    copy(miPath, join(outDir, "assets/moonbit-core", miRel));
    coreInterfaces.push({
      path: `moonbitlang/core/${packagePath}`,
      spec: `/lib/core/${packagePath}:${packagePath.split("/").at(-1)}`,
      url: `assets/moonbit-core/${miRel}`,
    });
    const corePath = miPath.slice(0, -".mi".length) + ".core";
    if (existsSync(corePath)) {
      const coreRel = relative(coreBundleRoot, corePath).replaceAll("\\", "/");
      copy(corePath, join(outDir, "assets/moonbit-core", coreRel));
      coreFiles.push(`assets/moonbit-core/${coreRel}`);
    }
  }
} else if (existsSync(monolithicCore)) {
  const abortCore = join(coreBundleRoot, "abort/abort.core");
  if (existsSync(abortCore)) {
    copy(abortCore, join(outDir, "assets/moonbit-core/abort/abort.core"));
    coreFiles.push("assets/moonbit-core/abort/abort.core");
  }
  copy(monolithicCore, join(outDir, "assets/moonbit-core/core.core"));
  coreFiles.push("assets/moonbit-core/core.core");
  for (const file of collectFiles(coreBundleRoot).filter(file => file.rel.endsWith(".mi"))) {
    copy(file.full, join(outDir, "assets/moonbit-core", file.rel));
    const packagePath = dirname(file.rel).replaceAll("\\", "/");
    coreInterfaces.push({
      path: `moonbitlang/core/${packagePath}`,
      spec: `/lib/core/${packagePath}:${packagePath.split("/").at(-1)}`,
      url: `assets/moonbit-core/${file.rel.replaceAll("\\", "/")}`,
    });
  }
} else {
  throw new Error(
    `core bundle has neither all_pkgs.json nor core.core: ${coreBundleRoot}`,
  );
}

const pkgSources = [
  "moonbitlang/core:moonbit-core:/lib/core",
  ...Object.keys(packages).sort().map(id => `${id}:moui:/packages/${id}`),
  "wzzc-dev/moui_playground/user:playground:/main",
  "wzzc-dev/moui_playground/runner:playground:/runner",
];

const trackedAssets = collectFiles(outDir)
  .filter(file => !file.rel.startsWith(".npm-tmp/"))
  .map(file => ({ path: file.rel, hash: hashFile(file.full), bytes: statSync(file.full).size }));
const manifest = {
  schemaVersion: 3,
  target: "wasm-gc",
  compiler: {
    package: "@moonbit/moonc-worker",
    version: COMPILER_VERSION,
    integrity: COMPILER_INTEGRITY,
    moonc: PLAYGROUND_MOONC,
  },
  userPackage: "wzzc-dev/moui_playground/user",
  runnerPackage: "wzzc-dev/moui_playground/runner",
  pkgSources,
  core: {
    cores: coreFiles,
    interfaces: coreInterfaces,
  },
  packages,
  allowedImports: ALLOWED_IMPORTS,
  lessons: JSON.parse(readFileSync(join(lessonRoot, "catalog.json"), "utf8")),
  assets: trackedAssets,
};
mkdirSync(join(outDir, "assets"), { recursive: true });
writeFileSync(join(outDir, "assets", "manifest.json"), `${JSON.stringify(manifest, null, 2)}\n`);
console.log(`Playground assets written to ${relative(repoRoot, outDir)}`);
