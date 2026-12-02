#!/usr/bin/env node
// Release smoke for the generated-project onboarding path:
//   moui new -> moon check -> moui agent inspect -> moui agent validate
// It also checks `moui agent init --here`, which shares the same scaffold plan.
// Run from the repository root after installing the CLI (`moon install`);
// `moui` must be on PATH or passed with `--moui`.

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

const usage = () => {
  console.error(
    "Usage: node scripts/scaffold-smoke.mjs [--moui PATH] [--keep] [--full-validate]",
  );
};

let mouiBinary = process.env.MOUI_BIN || "moui";
let keep = false;
let fullValidate = false;
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (arg === "--moui") {
    mouiBinary = args[index + 1] ?? "";
    if (mouiBinary === "") {
      usage();
      process.exit(2);
    }
    index += 1;
  } else if (arg === "--keep") {
    keep = true;
  } else if (arg === "--full-validate") {
    fullValidate = true;
  } else if (arg === "-h" || arg === "--help") {
    usage();
    process.exit(0);
  } else {
    console.error(`Unknown argument: ${arg}`);
    usage();
    process.exit(2);
  }
}

function fail(message) {
  process.stderr.write(`scaffold smoke: ${message}\n`);
  process.exit(1);
}

function run(argv, cwd, timeoutMs = 15 * 60 * 1000) {
  const result = spawnSync(argv[0], argv.slice(1), {
    cwd,
    encoding: "utf8",
    env: process.env,
    stdio: ["ignore", "pipe", "pipe"],
    timeout: timeoutMs,
    maxBuffer: 64 * 1024 * 1024,
  });
  if (result.error) fail(`${argv.join(" ")}: ${result.error.message}`);
  if (result.status !== 0) {
    const detail = (result.stderr || result.stdout || "").trim();
    fail(`${argv.join(" ")} exited ${result.status}${detail ? `:\n${detail}` : ""}`);
  }
  return result.stdout;
}

function parseJsonOutput(label, output) {
  const trimmed = output.trim();
  if (trimmed.startsWith("{")) {
    try {
      return JSON.parse(trimmed);
    } catch {
      // Fall through to the line scan: the CLI may have printed a warning first.
    }
  }
  const lines = trimmed.split("\n").reverse();
  for (const line of lines) {
    if (!line.trim().startsWith("{")) continue;
    try {
      return JSON.parse(line);
    } catch {
      // Keep scanning.
    }
  }
  fail(`${label}: output is not a JSON object:\n${trimmed.slice(0, 2000)}`);
}

function readPins(projectDir) {
  const manifestPath = path.join(projectDir, "moon.mod");
  if (!fs.existsSync(manifestPath)) {
    fail(`generated project has no moon.mod: ${manifestPath}`);
  }
  const source = fs.readFileSync(manifestPath, "utf8");
  const pins = {};
  const pattern = /["']wzzc-dev\/(moui|moui_web_renderer|moui_skia_renderer)@([^"']+)["']/g;
  for (const match of source.matchAll(pattern)) {
    pins[match[1]] = match[2];
  }
  return pins;
}

function assertPins(label, projectDir, expectedVersion) {
  const pins = readPins(projectDir);
  const expected = {
    moui: expectedVersion,
    moui_web_renderer: expectedVersion,
    moui_skia_renderer: expectedVersion,
  };
  for (const [name, version] of Object.entries(expected)) {
    if (pins[name] !== version) {
      fail(
        `${label}: moon.mod pins ${name}@${pins[name] ?? "<missing>"}, ` +
          `expected ${name}@${version}`,
      );
    }
  }
  return pins;
}

const version = parseJsonOutput(
  "moui --version --json",
  run([mouiBinary, "--version", "--json"], process.cwd(), 60 * 1000),
);
if (version.ok !== true || !version.defaultMouiDependencyVersion) {
  fail(`moui --version --json did not report a default dependency: ${JSON.stringify(version)}`);
}
const releaseLine = version.defaultMouiDependencyVersion;
if (releaseLine === "0.4.0") {
  fail("moui --version still reports the stale 0.4.0 default");
}

const root = fs.mkdtempSync(path.join(os.tmpdir(), "moui-scaffold-smoke-"));
const appDir = path.join(root, "app");
const agentDir = path.join(root, "agent-app");
let succeeded = false;
try {
  const newOutput = run([mouiBinary, "new", "app", "--json"], root);
  const created = parseJsonOutput("moui new", newOutput);
  if (created.ok !== true) {
    fail(`moui new did not create a project: ${JSON.stringify(created)}`);
  }
  const appPins = assertPins("moui new", appDir, releaseLine);

  run(["moon", "check", "--target", "native"], appDir);

  const inspect = parseJsonOutput(
    "moui agent inspect",
    run(
      [mouiBinary, "agent", "inspect", "--project", ".", "--compact", "--json"],
      appDir,
    ),
  );
  if (inspect.ok !== true || !inspect.report) {
    fail(`moui agent inspect failed: ${JSON.stringify(inspect)}`);
  }

  const validateArgs = [
    mouiBinary,
    "agent",
    "validate",
    "--project",
    ".",
    "--json",
  ];
  if (!fullValidate) validateArgs.push("--checks", "build,test");
  const validate = parseJsonOutput(
    "moui agent validate",
    run(validateArgs, appDir),
  );
  if (validate.ok !== true) {
    fail(`moui agent validate failed: ${JSON.stringify(validate)}`);
  }

  fs.mkdirSync(agentDir, { recursive: true });
  const init = parseJsonOutput(
    "moui agent init",
    run([mouiBinary, "agent", "init", "--here", "--json"], agentDir),
  );
  if (init.ok !== true) {
    fail(`moui agent init failed: ${JSON.stringify(init)}`);
  }
  const agentPins = assertPins("moui agent init", agentDir, releaseLine);

  process.stdout.write(
    `scaffold smoke: ok (${process.platform}, release ${releaseLine})\n` +
      `  moui new pins: ${JSON.stringify(appPins)}\n` +
      `  moui agent init pins: ${JSON.stringify(agentPins)}\n` +
      `  inspect: ${inspect.report.view_tree?.node_count ?? "ok"}; ` +
      `validate: ${validate.checks?.length ?? 0} checks\n`,
  );
  succeeded = true;
} finally {
  if (keep || !succeeded) {
    process.stderr.write(`scaffold smoke: kept project at ${root}\n`);
  } else {
    fs.rmSync(root, {
      recursive: true,
      force: true,
      maxRetries: 5,
      retryDelay: 200,
    });
  }
}
