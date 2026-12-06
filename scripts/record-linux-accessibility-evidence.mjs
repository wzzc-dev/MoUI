#!/usr/bin/env node

import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  LINUX_CANONICAL_IDS,
  LINUX_UNVERIFIED_BOUNDARIES,
  parseAppEvidenceLog,
  validateLinuxAccessibilityEvidence,
} from "./validate-linux-accessibility-evidence.mjs";

const repoRoot = resolve(new URL("..", import.meta.url).pathname);
const selfPath = fileURLToPath(import.meta.url);
const artifactRoot = resolve(repoRoot, "artifacts/accessibility/linux");
const childMarker = "MOUI_LINUX_ACCESSIBILITY_RECORDER_CHILD";

const usage = () => {
  console.error(
    "Usage: node scripts/record-linux-accessibility-evidence.mjs " +
    "[--manifest PATH] [--app-log PATH] [--probe-json PATH] [--cleanup-json PATH] " +
    "[--build-log PATH] [--probe-run-log PATH] [--timeout-ms N] [--probe-exit-ms N] " +
    "[--skip-build] [--require-passed] [--no-wrap]",
  );
};

const parseArgs = args => {
  const options = {
    manifest: resolve(artifactRoot, "manifest.json"),
    appLog: resolve(artifactRoot, "showcase.log"),
    probeJson: resolve(artifactRoot, "probe.json"),
    cleanupJson: resolve(artifactRoot, "cleanup.json"),
    buildLog: resolve(artifactRoot, "build.log"),
    probeRunLog: resolve(artifactRoot, "probe-run.log"),
    timeoutMs: 45000,
    probeExitMs: 45000,
    skipBuild: false,
    requirePassed: false,
    noWrap: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if ([
      "--manifest", "--app-log", "--probe-json", "--cleanup-json", "--build-log",
      "--probe-run-log", "--timeout-ms", "--probe-exit-ms",
    ].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--manifest") options.manifest = resolve(repoRoot, value);
      if (arg === "--app-log") options.appLog = resolve(repoRoot, value);
      if (arg === "--probe-json") options.probeJson = resolve(repoRoot, value);
      if (arg === "--cleanup-json") options.cleanupJson = resolve(repoRoot, value);
      if (arg === "--build-log") options.buildLog = resolve(repoRoot, value);
      if (arg === "--probe-run-log") options.probeRunLog = resolve(repoRoot, value);
      if (arg === "--timeout-ms") options.timeoutMs = Number(value);
      if (arg === "--probe-exit-ms") options.probeExitMs = Number(value);
      index += 1;
    } else if (arg === "--skip-build") {
      options.skipBuild = true;
    } else if (arg === "--require-passed") {
      options.requirePassed = true;
    } else if (arg === "--no-wrap") {
      options.noWrap = true;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  for (const field of ["timeoutMs", "probeExitMs"]) {
    if (!Number.isFinite(options[field]) || options[field] <= 0) {
      throw new Error(`--${field.replace(/[A-Z]/g, value => `-${value.toLowerCase()}`)} must be positive`);
    }
  }
  if (options.probeExitMs < 20000) {
    throw new Error("--probe-exit-ms must leave enough time for the full AT-SPI probe");
  }
  return options;
};

let options;
try {
  options = parseArgs(process.argv.slice(2));
} catch (error) {
  console.error(error.message);
  usage();
  process.exit(2);
}

if (!options.noWrap && process.env[childMarker] !== "1") {
  const probe = spawnSync(
    "dbus-run-session",
    ["--", process.execPath, selfPath, ...process.argv.slice(2), "--no-wrap"],
    {
      cwd: repoRoot,
      env: { ...process.env, [childMarker]: "1" },
      stdio: "inherit",
    },
  );
  if (probe.error) {
    console.error(`dbus-run-session failed: ${probe.error.message}`);
    process.exit(1);
  }
  process.exit(probe.status ?? 1);
}
if (process.env[childMarker] !== "1" || !process.env.DBUS_SESSION_BUS_ADDRESS) {
  console.error(
    "The Linux accessibility recorder must run through its isolated " +
    "dbus-run-session wrapper; --no-wrap is reserved for that child process.",
  );
  process.exit(2);
}

const shellQuote = value =>
  /^[A-Za-z0-9_./:=@-]+$/.test(value) ? value : `'${value.replaceAll("'", "'\\''")}'`;
const evidenceCommand = [
  "dbus-run-session",
  "--",
  "node",
  relative(repoRoot, selfPath),
  ...process.argv.slice(2).filter(arg => arg !== "--no-wrap"),
].map(shellQuote).join(" ");

const ensureDir = path => mkdirSync(dirname(path), { recursive: true });
const write = (path, content) => {
  ensureDir(path);
  writeFileSync(path, content);
};
const readJson = path => {
  try {
    return JSON.parse(readFileSync(path, "utf8"));
  } catch {
    return null;
  }
};
const sha256 = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const artifactEntry = path => ({
  path: relative(repoRoot, path),
  sha256: sha256(path),
  bytes: statSync(path).size,
});
const shellText = (command, args, env = process.env) => {
  const result = spawnSync(command, args, { cwd: repoRoot, env, encoding: "utf8" });
  return (result.stdout ?? "").trim();
};
const osPrettyName = () => {
  const content = readFileSync("/etc/os-release", "utf8");
  return content.split(/\r?\n/).find(line => line.startsWith("PRETTY_NAME="))
    ?.replace(/^PRETTY_NAME=/, "").replace(/^"|"$/g, "") ?? "Linux";
};
const findRenderNode = () => {
  const dri = "/dev/dri";
  if (!existsSync(dri)) return "";
  try {
    return readdirSync(dri).find(name => name.startsWith("renderD")) ?? "";
  } catch {
    return "";
  }
};
const isObject = value =>
  typeof value === "object" && value !== null && !Array.isArray(value);

const common = {
  level: "L2",
  commit: shellText("git", ["rev-parse", "HEAD"]),
  host: shellText("uname", ["-n"]),
  os: osPrettyName(),
  architecture: shellText("uname", ["-m"]),
  window: "showcase/accessibility-probe",
  backend: "linux",
  generations: [],
  semanticsCommits: [],
  nativeTree: {
    source: "at-spi-client",
    requiredIdentifiers: [...LINUX_CANONICAL_IDS],
    observedIdentifiers: [],
    missingIdentifiers: [...LINUX_CANONICAL_IDS],
    nodeCount: 0,
  },
  actions: [],
  keyboardFocus: [],
  accessibilityFocus: [],
  announcements: [],
  environment: {},
  result: "failed",
  failures: [],
  unverifiedCapabilities: [...LINUX_UNVERIFIED_BOUNDARIES],
  provenance: {},
};

const buildEnvironment = () => {
  const env = { ...process.env };
  const shimDir = mkdtempSync(join(tmpdir(), "moui-linux-a11y-link-"));
  const vulkan = "/usr/lib/x86_64-linux-gnu/libvulkan.so.1";
  if (existsSync(vulkan)) {
    try {
      symlinkSync(vulkan, join(shimDir, "libvulkan.so"));
      env.LIBRARY_PATH = `${shimDir}${env.LIBRARY_PATH ? `:${env.LIBRARY_PATH}` : ""}`;
    } catch {
      // The build still reports the link failure below if this is required.
    }
  }
  const cflags = spawnSync("pkg-config", ["--cflags", "gio-2.0"], { encoding: "utf8" });
  const libs = spawnSync("pkg-config", ["--libs", "gio-2.0"], { encoding: "utf8" });
  if (cflags.status === 0 && cflags.stdout.trim()) {
    env.MOUI_LINUX_GLIB_STUB_CC_FLAGS = cflags.stdout.trim();
  }
  if (libs.status === 0 && libs.stdout.trim()) {
    env.MOUI_LINUX_GLIB_CC_LINK_FLAGS = libs.stdout.trim();
  }
  return env;
};

const stopChild = child => {
  if (!child || child.exitCode !== null || child.signalCode !== null) return;
  child.kill("SIGTERM");
  setTimeout(() => {
    if (child.exitCode === null && child.signalCode === null) child.kill("SIGKILL");
  }, 2000).unref();
};

const runProbe = (args, env, timeoutMs) => new Promise(resolvePromise => {
  const child = spawn("python3", args, {
    cwd: repoRoot,
    env,
    stdio: ["ignore", "pipe", "pipe"],
  });
  let stdout = "";
  let stderr = "";
  child.stdout?.on("data", chunk => {
    stdout += chunk.toString();
  });
  child.stderr?.on("data", chunk => {
    stderr += chunk.toString();
  });
  let timedOut = false;
  const timer = setTimeout(() => {
    timedOut = true;
    stopChild(child);
  }, timeoutMs + 15000);
  child.on("error", error => {
    clearTimeout(timer);
    resolvePromise({ status: -1, stdout, stderr: `${stderr}${error.message}\n`, timedOut });
  });
  child.on("close", (status, signal) => {
    clearTimeout(timer);
    resolvePromise({
      status: status ?? (signal ? 1 : -1),
      stdout,
      stderr,
      timedOut,
      signal,
    });
  });
});

const main = async () => {
  const buildEnv = buildEnvironment();
  if (!options.skipBuild) {
    const build = spawnSync(
      "moon",
      ["build", "examples/showcase/linux_skia", "--target", "native"],
      { cwd: repoRoot, env: buildEnv, encoding: "utf8", timeout: 300000 },
    );
    write(options.buildLog, `${build.stdout ?? ""}${build.stderr ?? ""}`);
    if (build.error || build.status !== 0) {
      common.failures.push(`Showcase Linux build failed: ${build.error?.message ?? `exit ${build.status}`}`);
    }
  } else {
    write(options.buildLog, "skipped\n");
  }

  const runtimeDir = mkdtempSync(join(tmpdir(), "moui-linux-a11y-runtime-"));
  chmodSync(runtimeDir, 0o700);
  const waylandDisplay = "wayland-moui-a11y";
  const westonLog = resolve(artifactRoot, "weston.log");
  const weston = spawn(
    "weston",
    ["--backend=headless-backend.so", `--socket=${waylandDisplay}`, "--idle-time=0",
      `--log=${westonLog}`],
    {
      cwd: repoRoot,
      env: {
        ...buildEnv,
        XDG_RUNTIME_DIR: runtimeDir,
        WAYLAND_DISPLAY: waylandDisplay,
      },
      stdio: ["ignore", "pipe", "pipe"],
    },
  );
  const westonOutput = [];
  weston.stdout?.on("data", chunk => westonOutput.push(chunk.toString()));
  weston.stderr?.on("data", chunk => westonOutput.push(chunk.toString()));
  await new Promise(resolvePromise => {
    const deadline = Date.now() + 5000;
    const poll = () => {
      if (existsSync(join(runtimeDir, waylandDisplay))) resolvePromise();
      else if (Date.now() >= deadline) resolvePromise();
      else setTimeout(poll, 100);
    };
    poll();
  });
  if (weston.exitCode !== null) {
    common.failures.push(`Weston headless failed to start (exit ${weston.exitCode})`);
  }

  const appLogChunks = [];
  const binary = resolve(
    repoRoot,
    "_build/native/debug/build/examples/showcase/linux_skia/linux_skia.exe",
  );
  let app = null;
  let appExitCode = null;
  if (common.failures.length === 0) {
    app = spawn(binary, [], {
      cwd: repoRoot,
      env: {
        ...buildEnv,
        XDG_RUNTIME_DIR: runtimeDir,
        WAYLAND_DISPLAY: waylandDisplay,
        MOUI_ACCESSIBILITY_PROBE: "1",
        MOUI_ACCESSIBILITY_EVIDENCE: "1",
        MOUI_ACCESSIBILITY_PROBE_EXIT_MS: String(options.probeExitMs),
      },
      stdio: ["ignore", "pipe", "pipe"],
    });
    app.stdout?.on("data", chunk => appLogChunks.push(chunk.toString()));
    app.stderr?.on("data", chunk => appLogChunks.push(chunk.toString()));
    app.on("error", error => {
      appExitCode = -1;
      appLogChunks.push(`app spawn error: ${error.message}\n`);
    });
    await new Promise(resolvePromise => setTimeout(resolvePromise, 1500));
  }

  let probeStatus = -1;
  let cleanupStatus = -1;
  if (app && app.exitCode === null) {
    const probeRun = await runProbe(
      [
        resolve(repoRoot, "scripts/linux-accessibility-probe.py"),
        "--mode", "probe",
        "--output", options.probeJson,
        "--timeout-ms", String(options.timeoutMs),
      ],
      buildEnv,
      options.timeoutMs,
    );
    probeStatus = probeRun.status ?? 1;
    write(
      options.probeRunLog,
      `status=${probeStatus}\n--- stdout ---\n${probeRun.stdout ?? ""}` +
      `--- stderr ---\n${probeRun.stderr ?? ""}`,
    );
    if (probeRun.timedOut) common.failures.push("AT-SPI probe exceeded its wall-clock timeout");
    if (probeStatus !== 0) common.failures.push(`AT-SPI probe exited ${probeStatus}`);
    await new Promise(resolvePromise => {
      if (!app || app.exitCode !== null) return resolvePromise();
      const timer = setTimeout(() => {
        stopChild(app);
        resolvePromise();
      }, options.probeExitMs + 15000);
      app.once("close", () => {
        clearTimeout(timer);
        resolvePromise();
      });
    });
  }
  write(options.appLog, appLogChunks.join(""));

  const cleanupRun = spawnSync(
    "python3",
    [
      resolve(repoRoot, "scripts/linux-accessibility-probe.py"),
      "--mode", "cleanup",
      "--output", options.cleanupJson,
    ],
    { cwd: repoRoot, env: buildEnv, encoding: "utf8", timeout: 30000 },
  );
  cleanupStatus = cleanupRun.status ?? 1;
  if (cleanupRun.error) {
    common.failures.push(`AT-SPI cleanup probe launch failed: ${cleanupRun.error.message}`);
  }
  if (cleanupStatus !== 0) common.failures.push(`AT-SPI cleanup probe exited ${cleanupStatus}`);
  if (!app) {
    write(options.probeJson, `${JSON.stringify({
      schemaVersion: 1,
      result: "failed",
      failures: ["Showcase did not launch"],
    }, null, 2)}\n`);
    write(options.cleanupJson, `${JSON.stringify({
      result: "failed",
      appPresent: false,
      failures: ["Showcase did not launch"],
    }, null, 2)}\n`);
  }
  if (app) appExitCode = app.exitCode;
  stopChild(weston);
  rmSync(runtimeDir, { recursive: true, force: true });

  const probeDocument = readJson(options.probeJson) ?? {
    result: "failed",
    failures: ["AT-SPI probe document is missing or invalid"],
  };
  const cleanupDocument = readJson(options.cleanupJson) ?? {
    result: "failed",
    appPresent: false,
    failures: ["AT-SPI cleanup document is missing or invalid"],
  };
  const appLogText = readFileSync(options.appLog, "utf8");
  const parsed = parseAppEvidenceLog(appLogText);
  const probeCatalog = readJson(resolve(repoRoot, "checks/accessibility-probe.json")) ?? { controls: [] };

  common.generations = parsed.generations;
  common.semanticsCommits = parsed.semanticsCommits;
  common.actions = (probeDocument.actions ?? []).map(action => ({
    ...action,
    source: "at-spi-client",
  }));
  common.accessibilityFocus = [
    ...parsed.focus.map(item => ({ source: "runtime", ...item })),
    ...(probeDocument.signalSummary?.focus > 0 ? [{
      source: "at-spi-signal",
      kind: "Focus",
      count: probeDocument.signalSummary.focus,
    }] : []),
  ];
  common.keyboardFocus = [];
  common.announcements = parsed.announcements;
  const controls = probeDocument.controls ?? {};
  const observedIdentifiers = LINUX_CANONICAL_IDS.filter(id =>
    isObject(controls[id]) && (id !== "a11y.dialog" ||
      (controls[id].observed === true && controls[id].dismissed === true)),
  );
  common.nativeTree = {
    source: "at-spi-client",
    clientProtocol: probeDocument.environment?.clientProtocol ?? "",
    appBusName: probeDocument.app?.busName ?? "",
    requiredIdentifiers: [...LINUX_CANONICAL_IDS],
    observedIdentifiers,
    missingIdentifiers: LINUX_CANONICAL_IDS.filter(id => !observedIdentifiers.includes(id)),
    nodeCount: probeDocument.snapshots?.final?.nodeCount ?? 0,
    initialNodeCount: probeDocument.snapshots?.initial?.nodeCount ?? 0,
    finalNodeCount: probeDocument.snapshots?.final?.nodeCount ?? 0,
    dialog: probeDocument.dialog ?? {},
    controlSnapshots: controls,
    runtimeActionRequests: parsed.requests,
    runtimeReceipts: parsed.receipts,
    signalSummary: probeDocument.signalSummary ?? {},
  };
  common.environment = {
    sessionBus: "isolated dbus-run-session",
    sessionBusAddress: process.env.DBUS_SESSION_BUS_ADDRESS ?? "",
    accessibilityBus: "org.a11y.Bus",
    accessibilityBusAddress: probeDocument.environment?.accessibilityBusAddress ?? "",
    clientProtocol: probeDocument.environment?.clientProtocol ?? "",
    displayServer: "weston",
    displayMode: "weston-headless",
    physicalDisplay: false,
    hostname: shellText("uname", ["-n"]),
    os: osPrettyName(),
    kernel: shellText("uname", ["-r"]),
    architecture: shellText("uname", ["-m"]),
    compositor: shellText("weston", ["--version"]).split(/\r?\n/)[0] ?? "",
    libatspiVersion: shellText("pkg-config", ["--modversion", "atspi-2"]),
    atspiRegistry: true,
    gpuRenderNode: findRenderNode(),
  };

  const failures = [...common.failures];
  if (appExitCode !== 0) failures.push(`Showcase exited ${appExitCode ?? "unknown"} instead of clean lifecycle shutdown`);
  if (probeDocument.result !== "passed") {
    failures.push(...(probeDocument.failures ?? ["AT-SPI probe did not pass"]));
  }
  if (cleanupDocument.result !== "passed") {
    failures.push(...(cleanupDocument.failures ?? ["AT-SPI cleanup did not pass"]));
  }
  common.failures = [...new Set(failures)];
  common.result = common.failures.length === 0 ? "passed" : "failed";

  const artifacts = [];
  for (const path of [
    options.probeJson,
    options.cleanupJson,
    options.appLog,
    options.buildLog,
    options.probeRunLog,
    westonLog,
  ]) {
    if (existsSync(path) && statSync(path).size > 0) artifacts.push(artifactEntry(path));
  }
  common.provenance = {
    kind: "matching-host",
    command: evidenceCommand,
    recordedAt: new Date().toISOString(),
    commit: common.commit,
    host: common.host,
    os: common.os,
    architecture: common.architecture,
    appExitCode,
    probeExitCode: probeStatus,
    cleanupExitCode: cleanupStatus,
    artifacts,
  };

  if (common.result === "passed") {
    const artifactContents = {};
    for (const artifact of artifacts) {
      artifactContents[artifact.path] = readFileSync(resolve(repoRoot, artifact.path));
    }
    const validation = validateLinuxAccessibilityEvidence(common, {
      probeDocument,
      cleanupDocument,
      appLogText,
      probeCatalog,
      expectedCommit: common.commit,
      expectedHost: common.host,
      expectedOs: common.os,
      expectedArchitecture: common.architecture,
      artifactContents,
    });
    if (validation.length > 0) {
      common.result = "failed";
      common.failures.push(...validation);
    }
  }
  write(options.manifest, `${JSON.stringify(common, null, 2)}\n`);
  console.log(`wrote ${options.manifest}`);
  if (common.result !== "passed") {
    for (const failure of common.failures) console.error(`- ${failure}`);
  }
  if (options.requirePassed && common.result !== "passed") process.exit(1);
};

await main();
