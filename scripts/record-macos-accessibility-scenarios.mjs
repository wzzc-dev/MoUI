#!/usr/bin/env node

import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { validateScenarioManifest } from "./validate-macos-accessibility-scenarios.mjs";

const repoRoot = resolve(new URL("..", import.meta.url).pathname);
const catalogPath = resolve(repoRoot, "checks/accessibility-macos-scenarios.json");
const helper = "scripts/macos-accessibility-scenarios.swift";
const statusHelper = "scripts/macos-accessibility-probe.swift";
const imeVerifier = "scripts/verify-macos-ime-markers.mjs";
const defaultManifest = resolve(repoRoot, "artifacts/accessibility/macos/scenarios/manifest.json");
const defaultImeLog = resolve(repoRoot, "artifacts/accessibility/macos/scenarios/ime.log");

const usage = () => {
  console.error(
    "Usage: node scripts/record-macos-accessibility-scenarios.mjs " +
    "[--manifest PATH] [--ime-log PATH] [--timeout-ms N] " +
    "[--skip-build] [--skip-ime] [--require-passed]",
  );
};

const args = process.argv.slice(2);
const options = {
  manifest: defaultManifest,
  imeLog: defaultImeLog,
  timeoutMs: 20000,
  skipBuild: false,
  skipIme: false,
  requirePassed: false,
};
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (["--manifest", "--ime-log", "--timeout-ms"].includes(arg)) {
    const value = args[index + 1];
    if (!value) throw new Error(`${arg} requires a value`);
    if (arg === "--manifest") options.manifest = resolve(repoRoot, value);
    if (arg === "--ime-log") options.imeLog = resolve(repoRoot, value);
    if (arg === "--timeout-ms") options.timeoutMs = Number(value);
    index += 1;
  } else if (arg === "--skip-build") {
    options.skipBuild = true;
  } else if (arg === "--skip-ime") {
    options.skipIme = true;
  } else if (arg === "--require-passed") {
    options.requirePassed = true;
  } else if (arg === "--help" || arg === "-h") {
    usage();
    process.exit(0);
  } else {
    throw new Error(`unknown argument: ${arg}`);
  }
}
if (!Number.isFinite(options.timeoutMs) || options.timeoutMs <= 0) {
  throw new Error("--timeout-ms must be positive");
}

const catalog = JSON.parse(readFileSync(catalogPath, "utf8"));
const ensureDir = path => mkdirSync(dirname(path), { recursive: true });
const write = (path, content) => {
  ensureDir(path);
  writeFileSync(path, content);
};
const writeJson = (path, value) => {
  ensureDir(path);
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
};
const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const run = (command, commandArgs, env = {}) => spawnSync(command, commandArgs, {
  cwd: repoRoot,
  env: { ...process.env, ...env },
  encoding: "utf8",
});
const sleep = milliseconds =>
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, milliseconds);
const sleepAsync = milliseconds =>
  new Promise(resolvePromise => setTimeout(resolvePromise, milliseconds));
const toRepoPath = path => relative(repoRoot, path).split(sep).join("/");
const parseEvidenceLines = lines => {
  const announcements = [];
  const receipts = [];
  const requests = [];
  const commits = [];
  for (const line of lines) {
    const text = line.replace(/^.*moui-a11y\s+/, "");
    const announcement = text.match(/^announcement generation=(\d+) live=([^ ]+) atomic=(true|false) text=(.*)$/);
    if (announcement) announcements.push({
      generation: announcement[1],
      live: announcement[2],
      atomic: announcement[3] === "true",
      text: announcement[4],
    });
    const request = text.match(/^action-request id=([^ ]+) node=(\d+) generation=(\d+) kind=([^ ]+) value=(.*)$/);
    if (request) requests.push({
      id: request[1],
      nodeId: request[2],
      generation: request[3],
      kind: request[4],
      value: request[5],
    });
    const receipt = text.match(/^action-receipt node=(\d+) kind=([^ ]+) before=(\d+) after=(\d+) pending=(true|false)$/);
    if (receipt) receipts.push({
      nodeId: receipt[1],
      kind: receipt[2],
      before: receipt[3],
      after: receipt[4],
      pending: receipt[5] === "true",
    });
    const commit = text.match(/^commit kind=(\w+) generation=(\d+)/);
    if (commit) commits.push({ kind: commit[1], generation: commit[2] });
  }
  return { announcements, receipts, requests, commits };
};

const launch = (app) => {
  const binary = resolve(repoRoot, app.executable);
  if (!existsSync(binary)) throw new Error(`missing app binary: ${app.executable}`);
  const child = spawn(binary, [], {
    cwd: repoRoot,
    env: { ...process.env, ...(app.launchEnv ?? {}) },
    stdio: ["ignore", "pipe", "pipe"],
  });
  const output = [];
  child.stdout.on("data", chunk => output.push(chunk.toString()));
  child.stderr.on("data", chunk => output.push(chunk.toString()));
  return { child, output };
};

const stop = async (child) => {
  if (!child || child.exitCode !== null) return;
  child.kill("SIGTERM");
  await new Promise(resolvePromise => {
    const timer = setTimeout(() => {
      if (child.exitCode === null) child.kill("SIGKILL");
      resolvePromise();
    }, 3000);
    child.once("close", () => {
      clearTimeout(timer);
      resolvePromise();
    });
  });
};

const scenarioApp = id => catalog.apps.find(app => app.id === id);

const runScenario = (pid, scenario, label) => {
  const result = run("xcrun", [
    "swift", helper,
    "--pid", String(pid),
    "--scenario", scenario.id,
    "--timeout", String(options.timeoutMs / 1000),
  ]);
  let parsed;
  try {
    parsed = JSON.parse(result.stdout);
  } catch (error) {
    parsed = {
      scenario: scenario.id,
      result: "failed",
      failures: [`${label} scenario helper returned invalid JSON: ${error.message}`],
      observations: {},
      actions: [],
      announcements: [],
      nativeTree: { source: "ax-api", nodes: [] },
    };
  }
  if (result.status !== 0 && parsed.result !== "failed") {
    parsed.result = "failed";
    parsed.failures = parsed.failures ?? [];
    parsed.failures.push(`${label} scenario helper exited ${result.status}`);
  }
  return parsed;
};

const buildApps = () => {
  if (options.skipBuild) return [];
  const failures = [];
  const seen = new Set();
  for (const app of catalog.apps) {
    if (seen.has(app.binary)) continue;
    seen.add(app.binary);
    const build = run("moon", ["build", app.binary, "--target", "native"], {
      MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM: "1",
    });
    if (build.status !== 0) {
      failures.push(`build failed for ${app.binary}: ${(build.stderr || build.stdout || "").trim()}`);
    }
  }
  return failures;
};

const runIme = () => {
  if (options.skipIme) {
    return {
      status: "skipped",
      log: null,
      reason: "IME verification skipped by --skip-ime",
      markers: null,
    };
  }
  const build = run("moon", ["build", "moui_tests/tester/macos_skia_ime_smoke", "--target", "native"], {
    MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM: "1",
  });
  if (build.status !== 0) {
    return {
      status: "failed",
      log: null,
      reason: `native IME fixture build failed: ${(build.stderr || build.stdout || "").trim()}`,
      markers: null,
    };
  }
  const executable = resolve(
    repoRoot,
    "_build/native/debug/build/wzzc-dev/moui_tests/tester/macos_skia_ime_smoke/macos_skia_ime_smoke.exe",
  );
  const result = run(executable, [], {});
  write(options.imeLog, `${result.stdout ?? ""}${result.stderr ?? ""}`);
  const verify = run("node", [
    imeVerifier,
    "--log", options.imeLog,
    "--app", "text-input-fixture",
  ]);
  const passed = result.status === 0 && verify.status === 0;
  const logPath = toRepoPath(options.imeLog);
  return {
    status: passed ? "passed" : "failed",
    log: logPath,
    reason: passed ? "" : (verify.stderr || verify.stdout || "native IME markers failed").trim(),
    markers: verify.stdout?.trim() ?? "",
    exitStatus: result.status,
  };
};

const main = async () => {
  const commit = run("git", ["rev-parse", "HEAD"]).stdout.trim();
  const dirty = run("git", ["status", "--porcelain", "--untracked-files=normal"]).stdout.trim();
  const status = JSON.parse(
    run("xcrun", ["swift", statusHelper, "--status"]).stdout || "{}",
  );
  const failures = [];
  if (process.platform !== "darwin") failures.push("macOS scenario evidence requires a macOS matching host");
  if (!/^[0-9a-f]{40}$/.test(commit)) {
    failures.push("cannot record evidence without a full git commit id");
  }
  if (dirty) {
    failures.push(
      "tracked or untracked source changes are present; commit the scenario matrix before recording evidence",
    );
  }
  if (status.accessibilityTrusted !== true) {
    failures.push("Accessibility permission is not trusted for the scenario recorder");
  }
  failures.push(...buildApps());

  const host = run("uname", ["-n"]).stdout.trim();
  const os = run("sw_vers", ["-productVersion"]).stdout.trim();
  const architecture = run("uname", ["-m"]).stdout.trim();
  const formatter = new Date().toISOString();
  const apps = [];
  const scenarios = [];

  if (failures.length === 0) {
    for (const appId of ["showcase", "multi-window"]) {
      const app = scenarioApp(appId);
      if (!app) continue;
      const { child, output } = launch(app);
      const pid = child.pid;
      await sleepAsync(1200);
      const appScenarios = catalog.scenarios.filter(scenario => scenario.app === appId);
      for (const scenario of appScenarios) {
        const logStart = output.join("").length;
        const result = runScenario(pid, scenario, appId);
        await sleepAsync(300);
        const parsed = parseEvidenceLines(output.join("").slice(logStart).split(/\r?\n/));
        scenarios.push({
          id: scenario.id,
          app: appId,
          route: app.route,
          components: scenario.components,
          probeIds: scenario.probeIds,
          status: result.result === "passed" ? "passed" : "failed",
          ax: result,
          failures: result.failures ?? [],
          runtimeAnnouncements: parsed.announcements,
          runtimeActionReceipts: parsed.receipts,
          runtimeActionRequests: parsed.requests,
          voiceOver: {
            status: "unverified",
            reason: "No owner-authorized VoiceOver scenario transcript was attached to this AX manifest; validate the separate voiceover manifest.",
          },
        });
        if (result.result !== "passed") {
          failures.push(`${scenario.id}: ${(result.failures ?? []).join("; ") || "AX scenario failed"}`);
        }
      }
      await stop(child);
      const log = output.join("");
      const logPath = resolve(
        repoRoot,
        `artifacts/accessibility/macos/scenarios/${appId}.log`,
      );
      write(logPath, log);
      apps.push({
        id: appId,
        pid,
        route: app.route,
        binary: app.binary,
        log: toRepoPath(logPath),
        logSha256: sha256(logPath),
        launchEnv: app.launchEnv ?? {},
      });
    }
  }

  const ime = failures.length === 0 ? runIme() : {
    status: "skipped",
    log: null,
    reason: "IME fixture skipped because the AX phase did not complete",
    markers: null,
  };
  if (ime.status !== "passed") {
    failures.push(`native IME markers ${ime.status}: ${ime.reason}`);
  }
  const imeArtifact = ime.log && existsSync(resolve(repoRoot, ime.log))
    ? { path: ime.log, sha256: sha256(resolve(repoRoot, ime.log)), markers: ime.markers }
    : null;

  const manifest = {
    schemaVersion: 1,
    kind: "macos-accessibility-scenario-matrix",
    level: "L2",
    commit,
    host,
    os: `macOS ${os}`,
    architecture,
    recordedAt: formatter,
    command:
      "node scripts/record-macos-accessibility-scenarios.mjs " +
      "--manifest artifacts/accessibility/macos/scenarios/manifest.json " +
      "--ime-log artifacts/accessibility/macos/scenarios/ime.log --require-passed",
    apps,
    scenarios,
    ime: {
      ...ime,
      artifact: imeArtifact,
    },
    result: failures.length === 0 ? "passed" : "failed",
    failures,
    unverifiedCapabilities: [
      "voiceover (validated by the separate owner-authorized L3 scenario manifest)",
    ],
  };

  const validation = validateScenarioManifest(manifest, catalog, {
    requirePassed: options.requirePassed,
    repoRoot,
  });
  if (validation.length > 0) {
    manifest.failures.push(...validation);
    manifest.result = "failed";
  }
  writeJson(options.manifest, manifest);
  console.log(`wrote ${options.manifest}`);
  if (manifest.failures.length > 0) {
    for (const failure of manifest.failures) console.error(`- ${failure}`);
    if (options.requirePassed) process.exit(1);
  }
};

try {
  await main();
} catch (error) {
  console.error(error.stack ?? error.message);
  process.exit(1);
}
