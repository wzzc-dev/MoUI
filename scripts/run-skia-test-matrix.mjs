#!/usr/bin/env node

// Explicit test-execution matrix for the Skia-native and Web wasm-gc routes.
//
// `moon test <module path>` only tests that module's root package; it silently
// skips every subpackage. This runner therefore names every package and reports
// two independent numbers per group:
//   - declared: entries printed by `moon test ... --outline`
//   - executed: the `Total tests: N` line from the actual test run
// A successful run must have both numbers, and they must match.
import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  readdirSync,
  writeFileSync,
} from "node:fs";
import { delimiter, dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const defaultReportPath = join(repoRoot, "artifacts", "test-matrix", "report.json");
const defaultLogPath = join(repoRoot, "artifacts", "test-matrix", "logs");

const usage = () => {
  console.error(
    [
      "Usage: node scripts/run-skia-test-matrix.mjs [options]",
      "",
      "Options:",
      "  --stub-mode build|auto|prebuilt  Native Skia stub mode (default: build)",
      "  --native-only                    Run only native package groups",
      "  --web-only                       Run only Web wasm-gc groups",
      "  --report PATH                    Report JSON path (default: artifacts/test-matrix/report.json)",
      "  --no-report                      Do not write the JSON report",
      "  --list                           Print groups and packages without running",
      "  --verbose                        Stream captured Moon output to the terminal",
      "  -h, --help                       Show this help",
    ].join("\n"),
  );
};

let stubMode = "build";
let runNative = true;
let runWeb = true;
let reportPath = defaultReportPath;
let writeReport = true;
let listOnly = false;
let verbose = false;

const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (arg === "--stub-mode") {
    stubMode = args[index + 1] ?? "";
    index += 1;
  } else if (arg === "--native-only") {
    runWeb = false;
  } else if (arg === "--web-only") {
    runNative = false;
  } else if (arg === "--report") {
    reportPath = args[index + 1] ?? "";
    index += 1;
  } else if (arg === "--no-report") {
    writeReport = false;
  } else if (arg === "--list") {
    listOnly = true;
  } else if (arg === "--verbose") {
    verbose = true;
  } else if (arg === "--help" || arg === "-h") {
    usage();
    process.exit(0);
  } else {
    console.error(`Unknown argument: ${arg}`);
    usage();
    process.exit(2);
  }
}

if (!["build", "auto", "prebuilt"].includes(stubMode)) {
  console.error(`Unsupported --stub-mode: ${stubMode}`);
  usage();
  process.exit(2);
}
if (reportPath === "") {
  console.error("--report requires a path");
  process.exit(2);
}

const SKIP_DIRS = new Set([
  "_build",
  ".git",
  ".mooncakes",
  ".skia-cache",
  "artifacts",
  "dist",
  "node_modules",
  "target",
]);
const PACKAGE_MANIFESTS = ["moon.pkg", "moon.pkg.json"];
const MODULE_MANIFESTS = ["moon.mod", "moon.mod.json"];

const isPackageDir = dir => PACKAGE_MANIFESTS.some(name => existsSync(join(dir, name)));
const isModuleRoot = dir => MODULE_MANIFESTS.some(name => existsSync(join(dir, name)));

const collectPackages = root => {
  const rootPath = resolve(repoRoot, root);
  if (!existsSync(rootPath)) {
    throw new Error(`package root does not exist: ${root}`);
  }
  const found = [];
  const walk = dir => {
    if (isPackageDir(dir)) found.push(relative(repoRoot, dir));
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      if (!entry.isDirectory() || SKIP_DIRS.has(entry.name)) continue;
      const child = join(dir, entry.name);
      if (child !== rootPath && isModuleRoot(child)) continue;
      walk(child);
    }
  };
  walk(rootPath);
  return found.sort();
};

const unique = values => [...new Set(values)];

const host =
  process.platform === "linux"
    ? "linux"
    : process.platform === "darwin"
      ? "macos"
      : process.platform === "win32"
        ? "windows"
        : process.platform;

const nativeGroups = [
  {
    name: "core",
    description: "core root and its diagnostics/unicode subpackages",
    packages: collectPackages("moui/core"),
  },
  {
    name: "runtime",
    description: "runtime root and test_support",
    packages: collectPackages("moui/runtime"),
  },
  {
    name: "views",
    description: "views root and every control/test subpackage",
    packages: collectPackages("moui/views"),
  },
  {
    name: "backend",
    description: "backend root, common services, and accesskit",
    packages: unique([
      "moui/backend",
      ...collectPackages("moui/backend/common"),
      ...collectPackages("moui/backend/accesskit"),
    ]),
  },
  {
    name: "render",
    description: "render root, common, and native_text",
    packages: collectPackages("moui/render"),
  },
  {
    name: "services",
    description: "host service contracts",
    packages: ["moui/services"],
  },
  {
    name: "apphost",
    description: "application composition root",
    packages: ["moui/apphost"],
  },
  {
    name: "skia-renderer",
    description: "native Skia renderer, including the stub text/font bridge",
    packages: ["moui_skia_renderer"],
  },
  {
    name: "richtext",
    description: "rich text root and code_editor",
    packages: collectPackages("moui_richtext"),
  },
];

const webGroups = [
  {
    name: "web-renderer",
    description: "WebGPU renderer wasm-gc tests",
    packages: collectPackages("moui_web_renderer"),
  },
  {
    name: "web-backend",
    description: "Web backend wasm-gc tests",
    packages: collectPackages("moui/backend/web"),
  },
];

const buildSteps = [
  {
    name: "showcase-web-build",
    description: "Showcase Web wasm-gc build",
    argv: ["build", "examples/showcase/web_wasm", "--target", "wasm-gc"],
  },
];

const validateGroups = groups => {
  for (const group of groups) {
    if (!Array.isArray(group.packages) || group.packages.length === 0) {
      throw new Error(`group ${group.name} has no packages`);
    }
    for (const packagePath of group.packages) {
      if (!isPackageDir(resolve(repoRoot, packagePath))) {
        throw new Error(`group ${group.name} has a non-package path: ${packagePath}`);
      }
    }
  }
};

validateGroups(nativeGroups);
validateGroups(webGroups);

if (listOnly) {
  console.log(`native groups (${nativeGroups.length}):`);
  for (const group of nativeGroups) {
    console.log(`  ${group.name}: ${group.description}`);
    for (const packagePath of group.packages) console.log(`    ${packagePath}`);
  }
  console.log(`web groups (${webGroups.length}):`);
  for (const group of webGroups) {
    console.log(`  ${group.name}: ${group.description}`);
    for (const packagePath of group.packages) console.log(`    ${packagePath}`);
  }
  console.log("build steps:");
  for (const step of buildSteps) {
    console.log(`  ${step.name}: ${step.description} (${step.argv.join(" ")})`);
  }
  process.exit(0);
}

const childEnv = { ...process.env };
// `scripts/check.sh` defaults this to 1; a matrix run must use the real Skia
// provider (or the requested stub mode), not the plain fallback stub.
delete childEnv.MOUI_SKIA_DISABLE_PREBUILD_SKIA;
childEnv.MOUI_SKIA_STUB_MODE = stubMode;

const vulkanRuntimeLoader = () => {
  if (process.platform !== "linux") return true;
  const override = (childEnv.MOUI_SKIA_VULKAN_LIBRARY ?? "").trim();
  if (override !== "") {
    if (override.endsWith("libvulkan.so.1")) return existsSync(override);
    return existsSync(join(override, "libvulkan.so.1"));
  }
  const compiler = childEnv.MOUI_SKIA_STUB_CC || "cc";
  const probe = spawnSync(compiler, ["-print-file-name=libvulkan.so.1"], {
    cwd: repoRoot,
    env: childEnv,
    encoding: "utf8",
  });
  const resolved = probe.status === 0 ? probe.stdout.trim() : "";
  if (resolved !== "" && resolved !== "libvulkan.so.1" && existsSync(resolved)) {
    return true;
  }
  const libraryDirs = [
    ...(childEnv.LIBRARY_PATH ?? "")
    .split(delimiter)
    .filter(Boolean),
    "/usr/lib/x86_64-linux-gnu",
    "/usr/lib/aarch64-linux-gnu",
    "/usr/lib/arm-linux-gnueabihf",
    "/usr/lib/riscv64-linux-gnu",
    "/usr/lib64",
    "/usr/lib",
    "/lib/x86_64-linux-gnu",
    "/lib/aarch64-linux-gnu",
    "/lib64",
  ];
  for (const dir of libraryDirs) {
    if (existsSync(join(dir, "libvulkan.so.1"))) return true;
  }
  return false;
};

if (runNative && process.platform === "linux" && !vulkanRuntimeLoader()) {
  console.error(
    [
      "Native Skia links against `libvulkan.so.1`, but the Vulkan loader runtime was not found.",
      "Install the runtime package (Debian/Ubuntu: sudo apt-get install -y libvulkan1).",
      "If the loader lives in a nonstandard directory, point MOUI_SKIA_VULKAN_LIBRARY at",
      "the directory containing `libvulkan.so.1` or at the library file itself.",
      "An unversioned `libvulkan.so` symlink and LIBRARY_PATH are not required.",
      "See docs/testing.md for the reproducible setup.",
    ].join("\n"),
  );
  process.exit(1);
}

const runMoon = (moonArgs, logName) => {
  const started = Date.now();
  const result = spawnSync("moon", moonArgs, {
    cwd: repoRoot,
    env: childEnv,
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  });
  const output = `${result.stdout ?? ""}${result.stderr ?? ""}`;
  const durationMs = Date.now() - started;
  if (verbose) process.stdout.write(output);
  mkdirSync(defaultLogPath, { recursive: true });
  writeFileSync(join(defaultLogPath, `${logName}.log`), output);
  return {
    status: result.error ? 1 : (result.status ?? 1),
    error: result.error,
    output,
    durationMs,
  };
};

const parseOutline = output => {
  const entries = [];
  for (const line of output.split("\n")) {
    if (!/^\s+\d+\.\s/.test(line)) continue;
    const packageMatch = line.match(/^\s+\d+\.\s+(\S+)\s+/);
    if (packageMatch) entries.push(packageMatch[1]);
  }
  const byPackage = {};
  for (const packageName of entries) {
    byPackage[packageName] = (byPackage[packageName] ?? 0) + 1;
  }
  return { declared: entries.length, byPackage };
};

const parseTotal = output => {
  const match = output.match(/Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)/);
  if (!match) return null;
  return {
    executed: Number(match[1]),
    passed: Number(match[2]),
    failed: Number(match[3]),
  };
};

const formatOutputTail = output => {
  const lines = output.trim().split("\n");
  if (lines.length <= 200) return output.trim();
  return lines.slice(-200).join("\n");
};

const executeTestGroup = (group, target) => {
  console.log(`\n==> ${group.name} (${target}): ${group.packages.length} packages`);
  const commonArgs = ["test", ...group.packages, "--target", target];
  const outlineResult = runMoon([...commonArgs, "--outline"], `${group.name}.outline`);
  if (outlineResult.status !== 0) {
    if (!verbose) console.error(formatOutputTail(outlineResult.output));
    return {
      name: group.name,
      target,
      status: "outline-failed",
      packages: group.packages,
      declared: null,
      executed: null,
      passed: null,
      failed: null,
      mismatch: false,
    };
  }
  const outline = parseOutline(outlineResult.output);

  const runResult = runMoon(commonArgs, `${group.name}.run`);
  const totals = parseTotal(runResult.output);
  const executed = totals?.executed ?? (runResult.status === 0 ? 0 : null);
  const passed = totals?.passed ?? (runResult.status === 0 ? 0 : null);
  const failed = totals?.failed ?? (runResult.status === 0 ? 0 : null);
  const mismatch = executed !== null && outline.declared !== executed;
  const status =
    runResult.status === 0 && !mismatch
      ? "passed"
      : mismatch
        ? "count-mismatch"
        : "failed";
  if (runResult.status !== 0 && !verbose) {
    console.error(formatOutputTail(runResult.output));
  }
  if (!totals && runResult.status === 0) {
    console.error(
      `${group.name}: MoonBit did not print a Total tests line; treating it as a count mismatch.`,
    );
  }
  console.log(
    `    declared=${outline.declared} executed=${executed ?? "unknown"} passed=${
      passed ?? "unknown"
    } failed=${failed ?? "unknown"}${mismatch ? " MISMATCH" : ""}`,
  );
  return {
    name: group.name,
    target,
    status,
    packages: group.packages,
    declared: outline.declared,
    declaredByPackage: outline.byPackage,
    executed,
    passed,
    failed,
    mismatch,
    durationMs: outlineResult.durationMs + runResult.durationMs,
  };
};

const executeBuildStep = step => {
  console.log(`\n==> ${step.name}: ${step.argv.join(" ")}`);
  const result = runMoon(step.argv, `${step.name}.build`);
  if (result.status !== 0) {
    if (!verbose) console.error(formatOutputTail(result.output));
    console.error(`    build failed in ${result.durationMs}ms`);
  } else {
    console.log(`    build passed in ${result.durationMs}ms`);
  }
  return {
    name: step.name,
    description: step.description,
    status: result.status === 0 ? "passed" : "failed",
    command: `moon ${step.argv.join(" ")}`,
    durationMs: result.durationMs,
  };
};

const results = [];
const nativeResults = runNative
  ? nativeGroups.map(group => executeTestGroup(group, "native"))
  : [];
const webResults = runWeb
  ? webGroups.map(group => executeTestGroup(group, "wasm-gc"))
  : [];
const buildResults = runWeb ? buildSteps.map(executeBuildStep) : [];
results.push(...nativeResults, ...webResults, ...buildResults);

const countedResults = [...nativeResults, ...webResults];
const summary = {
  groups: countedResults.length,
  declared: countedResults.reduce((sum, item) => sum + (item.declared ?? 0), 0),
  executed: countedResults.reduce((sum, item) => sum + (item.executed ?? 0), 0),
  passed: countedResults.reduce((sum, item) => sum + (item.passed ?? 0), 0),
  failed: countedResults.reduce((sum, item) => sum + (item.failed ?? 0), 0),
  mismatches: countedResults.filter(item => item.mismatch).length,
  failedGroups: countedResults.filter(item => item.status !== "passed").length,
  failedBuilds: buildResults.filter(item => item.status !== "passed").length,
};

console.log("\nTest matrix summary:");
console.log(
  `  groups=${summary.groups} declared=${summary.declared} executed=${summary.executed} passed=${summary.passed} failed=${summary.failed} mismatches=${summary.mismatches}`,
);
console.log(
  `  native-groups=${nativeResults.length} web-groups=${webResults.length} builds=${buildResults.length}`,
);
if (summary.failedGroups > 0 || summary.failedBuilds > 0) {
  console.log(
    `  failures: groups=${summary.failedGroups} builds=${summary.failedBuilds}`,
  );
}

if (writeReport) {
  const absoluteReportPath = resolve(repoRoot, reportPath);
  mkdirSync(dirname(absoluteReportPath), { recursive: true });
  writeFileSync(
    absoluteReportPath,
    `${JSON.stringify(
      {
        generatedAt: new Date().toISOString(),
        host,
        platform: process.platform,
        stubMode,
        nativeGroups: nativeResults,
        webGroups: webResults,
        buildSteps: buildResults,
        summary,
      },
      null,
      2,
    )}\n`,
  );
  console.log(`  report: ${relative(repoRoot, absoluteReportPath)}`);
}

const failed =
  summary.failedGroups > 0 ||
  summary.failedBuilds > 0 ||
  summary.mismatches > 0 ||
  summary.failed > 0;
process.exit(failed ? 1 : 0);
