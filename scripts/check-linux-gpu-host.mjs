#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import {
  mkdirSync,
  readdirSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, resolve } from "node:path";

import {
  evaluateLinuxGpuHost,
  hostCheckReport,
  parseVulkanDeviceTypes,
} from "./lib/linux-host-prerequisites.mjs";

const usage = () => {
  console.error(
    "Usage: node scripts/check-linux-gpu-host.mjs --log PATH",
  );
};

let logPath = "";
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  if (args[index] === "--log") {
    logPath = args[index + 1] ?? "";
    index += 1;
  } else if (args[index] === "--help" || args[index] === "-h") {
    usage();
    process.exit(0);
  } else {
    console.error(`unknown argument: ${args[index]}`);
    usage();
    process.exit(2);
  }
}
if (!logPath) {
  usage();
  process.exit(2);
}

const driEntries = (() => {
  try {
    return readdirSync("/dev/dri").sort();
  } catch {
    return [];
  }
})();
const renderNodes = driEntries
  .filter(entry => entry.startsWith("renderD"))
  .map(entry => join("/dev/dri", entry));

const xdgRuntimeDir = `${process.env.XDG_RUNTIME_DIR ?? ""}`.trim();
const waylandDisplay = `${process.env.WAYLAND_DISPLAY ?? ""}`.trim();
const waylandSocketPath = !waylandDisplay
  ? ""
  : waylandDisplay.startsWith("/")
    ? waylandDisplay
    : xdgRuntimeDir
      ? join(xdgRuntimeDir, waylandDisplay)
      : "";
let waylandSocketExists = false;
if (waylandSocketPath) {
  try {
    waylandSocketExists = statSync(waylandSocketPath).isSocket();
  } catch {
    waylandSocketExists = false;
  }
}

const vulkan = spawnSync("vulkaninfo", ["--summary"], {
  encoding: "utf8",
  timeout: 30_000,
});
const vulkanInfoAvailable = !vulkan.error;
const vulkanInfoStatus =
  typeof vulkan.status === "number" ? vulkan.status : vulkan.error ? 1 : 1;
const vulkanDeviceTypes = parseVulkanDeviceTypes(
  `${vulkan.stdout ?? ""}\n${vulkan.stderr ?? ""}`,
);

const result = evaluateLinuxGpuHost({
  renderNodes,
  driEntries,
  waylandDisplay,
  waylandSocketPath,
  waylandSocketExists,
  vulkanInfoAvailable,
  vulkanInfoStatus,
  vulkanDeviceTypes,
});
const lines = hostCheckReport(result);
const absoluteLogPath = resolve(logPath);
mkdirSync(dirname(absoluteLogPath), { recursive: true });
writeFileSync(absoluteLogPath, `${lines.join("\n")}\n`);
for (const line of lines) {
  console.log(line);
}
if (!result.ok) {
  process.exit(1);
}
