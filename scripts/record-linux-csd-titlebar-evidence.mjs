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

const repoRoot = resolve(new URL("..", import.meta.url).pathname);
const selfPath = fileURLToPath(import.meta.url);
const artifactRoot = resolve(repoRoot, "artifacts/accessibility/linux-csd-titlebar");
const childMarker = "MOUI_LINUX_CSD_TITLEBAR_RECORDER_CHILD";

const usage = () => {
  console.error(
    "Usage: node scripts/record-linux-csd-titlebar-evidence.mjs " +
    "[--manifest PATH] [--probe-json PATH] [--cleanup-json PATH] " +
    "[--app-log PATH] [--build-log PATH] [--weston-log PATH] " +
    "[--probe-run-log PATH] [--timeout-ms N] [--probe-exit-ms N] " +
    "[--skip-build] [--require-passed] [--no-wrap]",
  );
};

const parseArgs = args => {
  const options = {
    manifest: resolve(artifactRoot, "manifest.json"),
    probeJson: resolve(artifactRoot, "probe.json"),
    cleanupJson: resolve(artifactRoot, "cleanup.json"),
    appLog: resolve(artifactRoot, "app.log"),
    buildLog: resolve(artifactRoot, "build.log"),
    westonLog: resolve(artifactRoot, "weston.log"),
    probeRunLog: resolve(artifactRoot, "probe-run.log"),
    timeoutMs: 45000,
    probeExitMs: 60000,
    skipBuild: false,
    requirePassed: false,
    noWrap: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if ([
      "--manifest", "--probe-json", "--cleanup-json", "--app-log",
      "--build-log", "--weston-log", "--probe-run-log",
      "--timeout-ms", "--probe-exit-ms",
    ].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--manifest") options.manifest = resolve(repoRoot, value);
      if (arg === "--probe-json") options.probeJson = resolve(repoRoot, value);
      if (arg === "--cleanup-json") options.cleanupJson = resolve(repoRoot, value);
      if (arg === "--app-log") options.appLog = resolve(repoRoot, value);
      if (arg === "--build-log") options.buildLog = resolve(repoRoot, value);
      if (arg === "--weston-log") options.westonLog = resolve(repoRoot, value);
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
      throw new Error(
        `--${field.replace(/[A-Z]/g, value => `-${value.toLowerCase()}`)} must be positive`,
      );
    }
  }
  if (options.probeExitMs < 30000) {
    throw new Error("--probe-exit-ms must leave enough time for every titlebar action");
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
  const wrapped = spawnSync(
    "dbus-run-session",
    ["--", process.execPath, selfPath, ...process.argv.slice(2), "--no-wrap"],
    {
      cwd: repoRoot,
      env: { ...process.env, [childMarker]: "1" },
      stdio: "inherit",
    },
  );
  if (wrapped.error) {
    console.error(`dbus-run-session failed: ${wrapped.error.message}`);
    process.exit(1);
  }
  process.exit(wrapped.status ?? 1);
}
if (process.env[childMarker] !== "1" || !process.env.DBUS_SESSION_BUS_ADDRESS) {
  console.error(
    "The Linux CSD titlebar recorder must run through its isolated " +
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

const common = {
  level: "L2",
  scope: "linux-csd-titlebar-atspi",
  commit: shellText("git", ["rev-parse", "HEAD"]),
  host: shellText("uname", ["-n"]),
  os: osPrettyName(),
  kernel: shellText("uname", ["-r"]),
  architecture: shellText("uname", ["-m"]),
  window: "showcase/linux_skia",
  backend: "linux",
  titlebarTree: {},
  actions: [],
  environment: {},
  unverifiedCapabilities: [
    "screen-reader L3 navigation and spoken output",
    "physical desktop session",
    "keyboard-only titlebar traversal",
    "libatspi action cache",
    "macOS and Windows behavior",
    "any native_accessibility_bridge_available or L3 promotion",
  ],
  result: "failed",
  failures: [],
  provenance: {},
};

const buildEnvironment = () => {
  const env = { ...process.env };
  const shimDir = mkdtempSync(join(tmpdir(), "moui-linux-csd-link-"));
  const vulkan = "/usr/lib/x86_64-linux-gnu/libvulkan.so.1";
  if (existsSync(vulkan)) {
    try {
      symlinkSync(vulkan, join(shimDir, "libvulkan.so"));
      env.LIBRARY_PATH = `${shimDir}${env.LIBRARY_PATH ? `:${env.LIBRARY_PATH}` : ""}`;
    } catch {
      // The build log reports the link failure if this shim is mandatory.
    }
  }
  const cflags = spawnSync(
    "pkg-config",
    ["--cflags", "gio-unix-2.0", "gio-2.0"],
    { encoding: "utf8" },
  );
  const libs = spawnSync(
    "pkg-config",
    ["--libs", "gio-unix-2.0", "gio-2.0"],
    { encoding: "utf8" },
  );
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

const parseTitlebarActions = text => {
  const actions = [];
  for (const line of text.split(/\r?\n/)) {
    const match = line.match(
      /moui-a11y titlebar-action node=(\d+) button=([A-Za-z]+)/,
    );
    if (match) actions.push({ nodeId: match[1], button: match[2] });
  }
  return actions;
};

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
      common.failures.push(
        `Showcase Linux build failed: ${build.error?.message ?? `exit ${build.status}`}`,
      );
    }
  } else {
    write(options.buildLog, "skipped\n");
  }

  const runtimeDir = mkdtempSync(join(tmpdir(), "moui-linux-csd-runtime-"));
  chmodSync(runtimeDir, 0o700);
  const waylandDisplay = "wayland-moui-csd-a11y";
  ensureDir(options.westonLog);
  write(options.westonLog, "");
  const weston = spawn(
    "weston",
    [
      "--backend=headless-backend.so",
      `--socket=${waylandDisplay}`,
      "--idle-time=0",
      `--log=${options.westonLog}`,
    ],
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
  if (!existsSync(join(runtimeDir, waylandDisplay))) {
    common.failures.push("Weston headless did not create its Wayland socket");
  }

  const appLogChunks = [];
  const binary = resolve(
    repoRoot,
    "_build/native/debug/build/examples/showcase/linux_skia/linux_skia.exe",
  );
  if (!existsSync(binary)) {
    common.failures.push(`Showcase binary is missing: ${relative(repoRoot, binary)}`);
  }
  let app = null;
  let appExitCode = null;
  let appTerminatedAfterClose = false;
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
  if (app && app.exitCode === null) {
    const probeRun = await runProbe(
      [
        resolve(repoRoot, "scripts/linux-csd-titlebar-probe.py"),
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
    if (probeRun.timedOut) {
      common.failures.push("AT-SPI titlebar probe exceeded its wall-clock timeout");
    }
    if (probeStatus !== 0) {
      common.failures.push(`AT-SPI titlebar probe exited ${probeStatus}`);
    }
    await new Promise(resolvePromise => {
      if (!app || app.exitCode !== null) return resolvePromise();
      const timer = setTimeout(() => {
        appTerminatedAfterClose = true;
        stopChild(app);
        resolvePromise();
      }, 5000);
      app.once("close", () => {
        clearTimeout(timer);
        resolvePromise();
      });
    });
  } else {
    write(
      options.probeRunLog,
      `status=${probeStatus}\n--- stdout ---\n--- stderr ---\nShowcase did not launch\n`,
    );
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
  const cleanupStatus = cleanupRun.status ?? 1;
  if (cleanupRun.error) {
    common.failures.push(`AT-SPI cleanup probe launch failed: ${cleanupRun.error.message}`);
  }
  if (cleanupStatus !== 0) {
    common.failures.push(`AT-SPI cleanup probe exited ${cleanupStatus}`);
  }
  if (app) appExitCode = app.exitCode;
  stopChild(weston);
  rmSync(runtimeDir, { recursive: true, force: true });

  const probeDocument = readJson(options.probeJson) ?? {
    result: "failed",
    failures: ["AT-SPI titlebar probe document is missing or invalid"],
  };
  const cleanupDocument = readJson(options.cleanupJson) ?? {
    result: "failed",
    appPresent: false,
    failures: ["AT-SPI cleanup document is missing or invalid"],
  };
  const appLogText = readFileSync(options.appLog, "utf8");
  const titlebarActions = parseTitlebarActions(appLogText);
  const lifecycleDisposed = /moui-a11y lifecycle .* status=disposed/.test(appLogText);

  common.titlebarTree = {
    initial: probeDocument.snapshots?.initial ?? {},
    maximized: probeDocument.snapshots?.maximized ?? {},
    containerSemanticId: "moui.linux.titlebar.controls",
    buttonSemanticIds: [
      "moui.linux.titlebar.close",
      "moui.linux.titlebar.maximize",
      "moui.linux.titlebar.minimize",
    ],
    stableNodeIds: {
      container: "18446744073709551360",
      close: "18446744073709551361",
      minimize: "18446744073709551362",
      maximize: "18446744073709551363",
    },
    policy: {
      slotSize: 28,
      gap: 8,
      edgeMargin: 8,
      titlebarHeight: 32,
    },
  };
  common.actions = probeDocument.actions ?? [];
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
    appEvidenceTitlebarActions: titlebarActions,
    lifecycleDisposed,
  };

  const failures = [...common.failures];
  if (!appTerminatedAfterClose && appExitCode !== 0) {
    failures.push(`Showcase exited ${appExitCode ?? "unknown"} instead of clean close`);
  }
  if (!lifecycleDisposed) {
    failures.push("app evidence log is missing a disposed AT-SPI lifecycle");
  }
  if (probeDocument.result !== "passed") {
    failures.push(...(probeDocument.failures ?? ["AT-SPI titlebar probe did not pass"]));
  }
  if (cleanupDocument.result !== "passed") {
    failures.push(...(cleanupDocument.failures ?? ["AT-SPI cleanup did not pass"]));
  }
  const expectedButtons = ["maximize", "restore", "minimize", "close"];
  for (const button of expectedButtons) {
    const action = common.actions.find(item => item.button === button);
    if (!action || action.passed !== true || action.accepted !== true) {
      failures.push(`AT-SPI ${button} action was not observed as passed`);
    }
  }
  if (!common.titlebarTree.initial?.container) {
    failures.push("initial synthetic titlebar snapshot is missing");
  }
  if (!common.titlebarTree.maximized?.container) {
    failures.push("maximized synthetic titlebar snapshot is missing");
  }
  for (const button of ["Close", "Maximize", "Minimize"]) {
    if (!titlebarActions.some(action => action.button === button)) {
      failures.push(`app evidence log is missing a titlebar action for ${button}`);
    }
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
    options.westonLog,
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
    appTerminatedAfterClose,
    probeExitCode: probeStatus,
    cleanupExitCode: cleanupStatus,
    artifacts,
  };

  write(options.manifest, `${JSON.stringify(common, null, 2)}\n`);
  console.log(`wrote ${options.manifest}`);
  if (common.result !== "passed") {
    for (const failure of common.failures) console.error(`- ${failure}`);
  }
  if (options.requirePassed && common.result !== "passed") process.exit(1);
};

await main();
