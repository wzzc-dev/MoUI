#!/usr/bin/env node

import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";
import { validateWindowsUiaEvidence } from "./validate-windows-uia-accessibility-evidence.mjs";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const toPosix = path => path.replace(/\\/g, "/");
const displayPath = path => toPosix(relative(repoRoot, resolve(path)));
const defaultProbe = resolve(repoRoot, "artifacts/accessibility/windows/uia-probe.json");
const defaultAppLog = resolve(repoRoot, "artifacts/accessibility/windows/showcase.stderr.log");
const defaultManifest = resolve(repoRoot, "artifacts/accessibility/windows/manifest.json");

const usage = () => {
  console.error(
    "Usage: node scripts/record-windows-accessibility-evidence.mjs " +
    "[--probe-json PATH] [--app-log PATH] [--manifest PATH] [--command TEXT] " +
    "[--allow-dirty] [--require-passed]",
  );
};

const options = {
  probeJson: defaultProbe,
  appLog: defaultAppLog,
  manifest: defaultManifest,
  command: "scripts/windows-accessibility-evidence.ps1",
  requireClean: true,
  requirePassed: false,
};
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (["--probe-json", "--app-log", "--manifest", "--command"].includes(arg)) {
    const value = args[index + 1];
    if (!value) throw new Error(`${arg} requires a value`);
    if (arg === "--probe-json") options.probeJson = resolve(repoRoot, value);
    if (arg === "--app-log") options.appLog = resolve(repoRoot, value);
    if (arg === "--manifest") options.manifest = resolve(repoRoot, value);
    if (arg === "--command") options.command = value;
    index += 1;
  } else if (arg === "--allow-dirty") {
    options.requireClean = false;
  } else if (arg === "--require-passed") {
    options.requirePassed = true;
  } else if (arg === "--help" || arg === "-h") {
    usage();
    process.exit(0);
  } else {
    throw new Error(`unknown argument: ${arg}`);
  }
}

const readArtifact = path => {
  if (!existsSync(path)) return "";
  return readFileSync(path, "utf8");
};
const sha256 = path => {
  if (!existsSync(path)) return "";
  return createHash("sha256").update(readFileSync(path)).digest("hex");
};
const runGit = commandArgs => {
  const result = spawnSync("git", commandArgs, {
    cwd: repoRoot,
    encoding: "utf8",
  });
  return {
    ok: result.status === 0,
    stdout: (result.stdout ?? "").trim(),
    stderr: (result.stderr ?? "").trim(),
  };
};
const asNumber = value => {
  if (!/^\d+$/.test(String(value ?? ""))) return null;
  return BigInt(value);
};
const sortGenerations = values =>
  [...new Set(values)]
    .filter(value => /^\d+$/.test(String(value)))
    .sort((left, right) => asNumber(left) < asNumber(right) ? -1 : 1);

const parseEvidenceLines = lines => {
  const generations = [];
  const semanticsCommits = [];
  const requests = [];
  const receipts = [];
  const announcements = [];
  for (const line of lines) {
    const text = line.replace(/^.*moui-a11y\s+/, "");
    const commit = text.match(
      /^commit kind=(\w+) generation=(\d+) root=(\d+) nodes=(\d+) removed=(\d+) announcements=(\d+)$/,
    );
    if (commit) {
      generations.push(commit[2]);
      semanticsCommits.push({
        kind: commit[1],
        generation: commit[2],
        root: commit[3],
        nodeCount: Number(commit[4]),
        removedCount: Number(commit[5]),
        announcementCount: Number(commit[6]),
      });
    }
    const request = text.match(
      /^action-request id=([^ ]+) node=(\d+) generation=(\d+) kind=([^ ]+) value=(.*)$/,
    );
    if (request) {
      requests.push({
        id: request[1],
        nodeId: request[2],
        generation: request[3],
        kind: request[4],
        value: request[5],
      });
    }
    const receipt = text.match(
      /^action-receipt node=(\d+) kind=([^ ]+) before=(\d+) after=(\d+) pending=(true|false)$/,
    );
    if (receipt) {
      generations.push(receipt[3], receipt[4]);
      receipts.push({
        nodeId: receipt[1],
        kind: receipt[2],
        before: receipt[3],
        after: receipt[4],
        pending: receipt[5] === "true",
        result: "passed",
    });
    }
    const announcement = text.match(
      /^announcement node=(\d+) generation=(\d+) live=([^ ]+) atomic=(true|false) text=(.*)$/,
    );
    if (announcement) {
      announcements.push({
        source: "runtime-evidence",
        nodeId: announcement[1],
        generation: announcement[2],
        live: announcement[3],
        atomic: announcement[4] === "true",
        text: announcement[5],
        result: "passed",
      });
    }
  }
  return { generations, semanticsCommits, requests, receipts, announcements };
};

const normalizeRequestKind = kind =>
  typeof kind === "string" && kind.startsWith("scroll_") ? "scroll" : kind;

const matchActionTrace = (nativeActions, requests, receipts) => {
  const matched = [];
  const failures = [];
  for (const action of nativeActions) {
    const request = requests.find(candidate =>
      candidate.id === action.id &&
      normalizeRequestKind(candidate.kind) === action.action &&
      !matched.some(item => item.request === candidate),
    );
    const receipt = request && receipts.find(candidate =>
      candidate.nodeId === request.nodeId &&
      candidate.kind === normalizeRequestKind(request.kind) &&
      asNumber(candidate.before) !== null &&
      asNumber(request.generation) !== null &&
      asNumber(candidate.before) >= asNumber(request.generation) &&
      !matched.some(item => item.receipt === candidate),
    );
    if (!request || !receipt) {
      failures.push(
        `native action lacks matching request/receipt: ${action.id} ${action.action}`,
      );
    } else {
      matched.push({ native: action, request, receipt });
    }
  }
  return { matched, failures };
};

const probePath = options.probeJson;
const appLogPath = options.appLog;
if (!existsSync(probePath)) {
  throw new Error(`missing UIA probe artifact: ${displayPath(probePath)}`);
}

const rawProbe = JSON.parse(readFileSync(probePath, "utf8"));
const probe = JSON.parse(
  readFileSync(resolve(repoRoot, "checks/accessibility-probe.json"), "utf8"),
);
const appOutput = readArtifact(appLogPath);
const parsed = parseEvidenceLines(appOutput.split(/\r?\n/));
const nativeActions = Array.isArray(rawProbe.actions)
  ? rawProbe.actions.filter(action => action && action.source === "uia-client")
  : [];
const trace = matchActionTrace(nativeActions, parsed.requests, parsed.receipts);

const commitResult = runGit(["rev-parse", "HEAD"]);
const statusResult = runGit(["status", "--porcelain", "--untracked-files=no"]);
const commit = commitResult.ok ? commitResult.stdout : "";
const worktreeClean = statusResult.ok && statusResult.stdout.length === 0;
const windowsBuild = String(rawProbe.environment?.windowsBuild ?? "");
const host = String(rawProbe.host ?? "");
const os = windowsBuild ? `Windows ${windowsBuild}` : "";
const architecture =
  process.arch === "x64" ? "x86_64" :
  process.arch === "ia32" ? "x86" :
  process.arch;

const initialFailures = [];
if (!commitResult.ok) {
  initialFailures.push(`git rev-parse HEAD failed: ${commitResult.stderr}`);
}
if (!worktreeClean) {
  initialFailures.push("tracked worktree is dirty; commit the exact evidence source first");
}
if (rawProbe.source !== "uia-client") {
  initialFailures.push("UIA probe source is not uia-client");
}
if (rawProbe.result !== "passed") {
  initialFailures.push("UIA probe result is not passed");
  initialFailures.push(...(Array.isArray(rawProbe.failures) ? rawProbe.failures : []));
}
if (!Array.isArray(rawProbe.nativeTree?.missingIdentifiers) ||
    rawProbe.nativeTree.missingIdentifiers.length > 0) {
  initialFailures.push("UIA native tree is missing canonical identifiers");
}
if (rawProbe.nativeTree?.dialog?.dismissed !== true) {
  initialFailures.push("UIA dialog was not dismissed through the native action");
}
if (!Array.isArray(rawProbe.uiaEvents) ||
    !rawProbe.uiaEvents.some(event =>
      event && event.automationId === "a11y.status" &&
      /Notification|LiveRegionChanged/i.test(event.event ?? ""))) {
  initialFailures.push("UIA client did not observe the live status announcement");
}
if (parsed.announcements.length === 0) {
  initialFailures.push("runtime evidence contains no announcements");
}
initialFailures.push(...trace.failures);

const manifest = {
  level: "L2",
  commit,
  host,
  os,
  architecture,
  window: probe.route,
  backend: "windows",
  generations: sortGenerations(parsed.generations),
  semanticsCommits: parsed.semanticsCommits,
  nativeTree: {
    ...(rawProbe.nativeTree ?? {}),
    source: "uia-client",
    probeSource: rawProbe.source,
    probeResult: rawProbe.result,
    clientSession: rawProbe.session,
    runtimeActionRequests: parsed.requests,
    runtimeReceipts: parsed.receipts,
    matchedActionTrace: trace.matched,
  },
  actions: [
    ...nativeActions,
    ...parsed.receipts.map(receipt => ({ ...receipt, source: "runtime-receipt" })),
  ],
  keyboardFocus: Array.isArray(rawProbe.keyboardFocus) ? rawProbe.keyboardFocus : [],
  accessibilityFocus: Array.isArray(rawProbe.accessibilityFocus)
    ? rawProbe.accessibilityFocus
    : [],
  announcements: parsed.announcements,
  uiaEvents: Array.isArray(rawProbe.uiaEvents) ? rawProbe.uiaEvents : [],
  environment: {
    ...(rawProbe.environment ?? {}),
    session: rawProbe.session,
    interactive: rawProbe.interactive,
    user: rawProbe.user,
  },
  result: "passed",
  failures: [],
  unverifiedCapabilities: Array.isArray(rawProbe.unverifiedCapabilities)
    ? rawProbe.unverifiedCapabilities
    : [],
  provenance: {
    kind: "matching-host-artifact",
    host,
    os,
    architecture,
    commit,
    worktreeClean,
    observedAt: rawProbe.completedAt ?? new Date().toISOString(),
    command: options.command,
    probe: displayPath(probePath),
    appLog: displayPath(appLogPath),
    probeSha256: sha256(probePath),
    appLogSha256: sha256(appLogPath),
  },
  artifacts: [
    { kind: "uia-client-probe", path: displayPath(probePath), sha256: sha256(probePath) },
    { kind: "showcase-app-log", path: displayPath(appLogPath), sha256: sha256(appLogPath) },
  ],
};

const validationFailures = validateWindowsUiaEvidence(manifest, probe);
const failures = [...initialFailures, ...validationFailures];
manifest.failures = failures;
if (failures.length > 0) manifest.result = "failed";

mkdirSync(dirname(options.manifest), { recursive: true });
writeFileSync(options.manifest, `${JSON.stringify(manifest, null, 2)}\n`);
console.log(`wrote ${displayPath(options.manifest)}`);
if (failures.length > 0) {
  for (const failure of failures) console.error(`- ${failure}`);
  if (options.requirePassed) process.exit(1);
}
