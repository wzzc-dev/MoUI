#!/usr/bin/env node

// Real-Skia gate for the packages whose tests assert against a linked Skia
// provider: `moui_skia_renderer`, `moui_skia/native`, and
// `moui_tests/text_conformance/native`.
//
// The generic check profiles force `MOUI_SKIA_DISABLE_PREBUILD_SKIA=1`, which
// links the no-Skia stub and makes `skia_available()` false. Those packages
// used to hide behind `guard skia_available() else { return }` and report
// "passed" without asserting anything; they now fail closed via
// `require_*` helpers. This runner is the counterpart: it removes the stub
// override, pins `MOUI_SKIA_STUB_MODE=build`, and requires the declared
// (`moon test --outline`) and executed (`Total tests: N`) counts to match,
// so a green run here means the render/text assertions actually executed
// against the locked Skia provider.
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { delimiter, dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const defaultReportPath = join(repoRoot, "artifacts", "real-skia-tests", "report.json");
const defaultLogPath = join(repoRoot, "artifacts", "real-skia-tests", "logs");

const usage = () => {
  console.error(
    [
      "Usage: node scripts/run-real-skia-tests.mjs [options]",
      "",
      "Options:",
      "  --report PATH       Report JSON path (default: artifacts/real-skia-tests/report.json)",
      "  --no-report         Do not write the JSON report",
      "  --verbose           Stream captured Moon output to the terminal",
      "  -h, --help          Show this help",
    ].join("\n"),
  );
};

let reportPath = defaultReportPath;
let writeReport = true;
let verbose = false;

const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (arg === "--report") {
    reportPath = args[index + 1] ?? "";
    index += 1;
  } else if (arg === "--no-report") {
    writeReport = false;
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

if (reportPath === "") {
  console.error("--report requires a path");
  process.exit(2);
}

const groups = [
  {
    name: "skia-renderer",
    description: "native Skia renderer (real provider)",
    packages: ["moui_skia_renderer"],
  },
  {
    name: "skia-native",
    description: "moui_skia native binding tests (real provider)",
    packages: ["moui_skia/native"],
  },
  {
    name: "text-conformance-native",
    description: "native text conformance, including Skia-backed engines",
    packages: ["moui_tests/text_conformance/native"],
  },
];

// The fontconfig FreeType regression only exists on Linux: the provider
// builds its real C path only there (non-Linux hosts compile a no-op stub
// whose `layout_run` returns None) and the test needs fonts-dejavu-core.
// MoonBit's `platform` cfg dimension does not match any OS name on native
// targets (probed: `platform="linux"`, `platform="darwin"`, and negation
// combinations are all false/true regardless of host), so the package is
// host-gated here instead of by `#cfg`. Declaring the group only on Linux
// keeps the declared-vs-executed accounting honest: non-Linux runs do not
// claim a test they never ran, and Linux runs fail closed without DejaVu.
if (process.platform === "linux") {
  groups.push({
    name: "text-conformance-fontconfig",
    description: "Linux fontconfig FreeType regression (fonts-dejavu-core)",
    packages: ["moui_tests/text_conformance/linux_fontconfig"],
  });
}

const childEnv = { ...process.env };
// Never inherit the generic stub override: these assertions only count when
// the locked Skia provider is linked.
delete childEnv.MOUI_SKIA_DISABLE_PREBUILD_SKIA;
childEnv.MOUI_SKIA_STUB_MODE = "build";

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
    ...(childEnv.LIBRARY_PATH ?? "").split(delimiter).filter(Boolean),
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

if (process.platform === "linux" && !vulkanRuntimeLoader()) {
  console.error(
    [
      "Native Skia links against `libvulkan.so.1`, but the Vulkan loader runtime was not found.",
      "Install the runtime package (Debian/Ubuntu: sudo apt-get install -y libvulkan1).",
      "If the loader lives in a nonstandard directory, point MOUI_SKIA_VULKAN_LIBRARY at",
      "the directory containing `libvulkan.so.1` or at the library file itself.",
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

const executeGroup = group => {
  console.log(`\n==> ${group.name} (native): ${group.packages.length} packages`);
  const commonArgs = ["test", ...group.packages, "--target", "native"];
  const outlineResult = runMoon([...commonArgs, "--outline"], `${group.name}.outline`);
  if (outlineResult.status !== 0) {
    if (!verbose) console.error(formatOutputTail(outlineResult.output));
    return {
      name: group.name,
      target: "native",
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
    target: "native",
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

const results = groups.map(executeGroup);
const summary = {
  groups: results.length,
  declared: results.reduce((sum, item) => sum + (item.declared ?? 0), 0),
  executed: results.reduce((sum, item) => sum + (item.executed ?? 0), 0),
  passed: results.reduce((sum, item) => sum + (item.passed ?? 0), 0),
  failed: results.reduce((sum, item) => sum + (item.failed ?? 0), 0),
  mismatches: results.filter(item => item.mismatch).length,
  failedGroups: results.filter(item => item.status !== "passed").length,
};

console.log("\nReal-Skia test summary:");
console.log(
  `  groups=${summary.groups} declared=${summary.declared} executed=${summary.executed} passed=${summary.passed} failed=${summary.failed} mismatches=${summary.mismatches}`,
);
if (summary.failedGroups > 0) {
  console.log(`  failures: groups=${summary.failedGroups}`);
}

if (writeReport) {
  const absoluteReportPath = resolve(repoRoot, reportPath);
  mkdirSync(dirname(absoluteReportPath), { recursive: true });
  writeFileSync(
    absoluteReportPath,
    `${JSON.stringify(
      {
        generatedAt: new Date().toISOString(),
        host:
          process.platform === "linux"
            ? "linux"
            : process.platform === "darwin"
              ? "macos"
              : process.platform === "win32"
                ? "windows"
                : process.platform,
        platform: process.platform,
        stubMode: "build",
        groups: results,
        summary,
      },
      null,
      2,
    )}\n`,
  );
  console.log(`  report: ${relative(repoRoot, absoluteReportPath)}`);
}

const failed =
  summary.failedGroups > 0 || summary.mismatches > 0 || summary.failed > 0;
process.exit(failed ? 1 : 0);
