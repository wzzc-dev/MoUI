#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  writeFileSync,
} from "node:fs";
import { hostname, platform as hostPlatform, release } from "node:os";
import { dirname, isAbsolute, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const DEFAULT_OUTPUT = "artifacts/accessibility/mobile/inventory";
const COMMAND_TIMEOUT_MS = 60_000;
const MAX_BUFFER = 32 * 1024 * 1024;

const usage = () => {
  console.error(
    "Usage: node scripts/capture-mobile-screen-reader-inventory.mjs " +
    "[--output PATH] [--run-id UTC_ID] [--adb PATH] [--hdc PATH]",
  );
};

const parseArgs = args => {
  const options = {
    output: DEFAULT_OUTPUT,
    runId: null,
    adb: process.env.ADB ?? "adb",
    hdc: process.env.HDC ?? "hdc",
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (["--output", "--run-id", "--adb", "--hdc"].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--output") options.output = value;
      if (arg === "--run-id") options.runId = value;
      if (arg === "--adb") options.adb = value;
      if (arg === "--hdc") options.hdc = value;
      index += 1;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  return options;
};

const utcNow = () =>
  new Date().toISOString().replace(/\.\d{3}Z$/, "Z");

const sha256 = value =>
  createHash("sha256").update(value).digest("hex");

const sha256File = path =>
  sha256(readFileSync(path));

const repoRelative = path => {
  const absolute = resolve(path);
  const display = relative(repoRoot, absolute);
  return display.startsWith("..") ? absolute : display;
};

const ensureDir = path => mkdirSync(path, { recursive: true });

const writeText = (path, text) => {
  ensureDir(dirname(path));
  writeFileSync(path, text);
};

const runCommand = (id, command, args, outputDir, displayCommand = null) => {
  const startedAt = utcNow();
  const result = spawnSync(command, args, {
    cwd: repoRoot,
    encoding: "utf8",
    timeout: COMMAND_TIMEOUT_MS,
    maxBuffer: MAX_BUFFER,
  });
  const endedAt = utcNow();
  const exitCode = result.error
    ? 127
    : (result.status ?? 1);
  const output = `${result.stdout ?? ""}${result.stderr ?? ""}`;
  const artifact = join(outputDir, `${id}.txt`);
  writeText(artifact, output);
  return {
    id,
    command: displayCommand ?? [command, ...args].join(" "),
    startedAt,
    endedAt,
    exitCode,
    output,
    outputSha256: sha256(output),
    artifact: repoRelative(artifact),
  };
};

const firstNonEmptyLine = value => {
  const line = `${value ?? ""}`
    .split(/\r?\n/)
    .map(item => item.trim())
    .find(item => item.length > 0);
  return line ?? "";
};

const parseAdb = output => {
  const devices = [];
  for (const line of output.split(/\r?\n/)) {
    if (!line || /^List of devices attached/.test(line)) continue;
    const match = line.match(/^(\S+)\s+(\S+)(?:\s+.*)?$/);
    if (!match) continue;
    const [, serial, state] = match;
    const model = line.match(/\bmodel:(\S+)/)?.[1] ?? "";
    const product = line.match(/\bproduct:(\S+)/)?.[1] ?? "";
    const device = line.match(/\bdevice:(\S+)/)?.[1] ?? "";
    const transport = serial.startsWith("emulator-") ? "emulator" : "usb";
    devices.push({
      serial,
      state,
      model,
      product,
      device,
      transport,
      kind: transport === "emulator" ? "emulator" : "physical",
      online: state === "device",
    });
  }
  return devices;
};

const parseDevicectl = outputDir => {
  const path = join(outputDir, "devicectl-devices.json");
  if (!existsSync(path)) return { devices: [], artifact: null };
  const parsed = JSON.parse(readFileSync(path, "utf8"));
  const devices = (parsed.result?.devices ?? []).map(device => {
    const connection = device.connectionProperties ?? {};
    const properties = device.deviceProperties ?? {};
    const hardware = device.hardwareProperties ?? {};
    const tunnelState = connection.tunnelState ?? "unknown";
    const ddiServicesAvailable = properties.ddiServicesAvailable === true;
    const state = tunnelState === "unavailable"
      ? "unavailable"
      : ddiServicesAvailable
        ? "available"
        : tunnelState;
    return {
      id: hardware.udid ?? device.identifier ?? "",
      name: properties.name ?? hardware.marketingName ?? "",
      model: hardware.productType ?? "",
      serial: hardware.serialNumber ?? "",
      state,
      tunnelState,
      ddiServicesAvailable,
      developerModeStatus: properties.developerModeStatus ?? "",
      osVersion: properties.osVersionNumber ?? "",
      osBuild: properties.osBuildUpdate ?? "",
      coreDeviceId: device.identifier ?? "",
      transport: "coredevice",
      online: ["available", "connected", "online"].includes(state),
    };
  });
  return { devices, artifact: repoRelative(path), artifactSha256: sha256File(path) };
};

const parseXcdevice = output => {
  let entries = [];
  try {
    entries = JSON.parse(output);
  } catch {
    return { devices: [], physical: [], simulators: [] };
  }
  const devices = entries.map(entry => ({
    id: entry.identifier ?? "",
    name: entry.name ?? "",
    model: entry.modelName ?? entry.modelCode ?? "",
    state: entry.available === true ? "available" : "unavailable",
    platform: entry.platform ?? "",
    simulator: entry.simulator === true,
    osVersion: entry.operatingSystemVersion ?? "",
    transport: entry.interface ?? "",
    online: entry.available === true,
  }));
  return {
    devices,
    physical: devices.filter(device =>
      device.simulator === false &&
      device.platform === "com.apple.platform.iphoneos"),
    simulators: devices.filter(device => device.simulator === true),
  };
};

const parseSimctl = output => {
  const booted = [];
  const all = [];
  for (const line of output.split(/\r?\n/)) {
    const match = line.match(/^\s*(.+?)\s+\(([0-9A-F-]{36})\)\s+\((.+)\)\s*$/);
    if (!match) continue;
    const [, name, id, state] = match;
    const simulator = {
      name,
      id,
      state,
      online: state === "Booted",
      kind: "simulator",
    };
    all.push(simulator);
    if (state === "Booted") booted.push(simulator);
  }
  return { all, booted };
};

const parseHdc = output => {
  const targets = output
    .split(/\r?\n/)
    .map(item => item.trim())
    .filter(item =>
      item.length > 0 &&
      item !== "[Empty]" &&
      !/^\[Empty\]/.test(item));
  return targets.map(target => ({
    id: target,
    state: "available",
    online: true,
    kind: "physical",
  }));
};

const countCodesigningIdentities = output => {
  const match = output.match(/(\d+)\s+valid identities? found/i);
  return match ? Number(match[1]) : 0;
};

const provisioningProfiles = () => {
  const directory = join(
    process.env.HOME ?? "",
    "Library/MobileDevice/Provisioning Profiles",
  );
  if (!existsSync(directory)) {
    return { directory, exists: false, count: 0, files: [] };
  }
  const files = readdirSync(directory)
    .filter(name => name !== ".DS_Store")
    .sort();
  return { directory, exists: true, count: files.length, files };
};

const main = () => {
  let options;
  try {
    options = parseArgs(process.argv.slice(2));
  } catch (error) {
    console.error(error.message);
    usage();
    process.exit(2);
  }
  const runId = options.runId ?? utcNow().replace(/[:.-]/g, "");
  const outputDir = isAbsolute(options.output)
    ? join(options.output, runId)
    : join(repoRoot, options.output, runId);
  ensureDir(outputDir);

  const startedAt = utcNow();
  const adb = runCommand("adb-devices", options.adb, ["devices", "-l"], outputDir);
  const devicectlJson = runCommand(
    "devicectl-list",
    "xcrun",
    ["devicectl", "list", "devices", "--json-output", join(outputDir, "devicectl-devices.json")],
    outputDir,
  );
  const xcdevice = runCommand("xcdevice-list", "xcrun", ["xcdevice", "list"], outputDir);
  const simctl = runCommand(
    "simctl-devices-available",
    "xcrun",
    ["simctl", "list", "devices", "available"],
    outputDir,
  );
  const hdc = runCommand("hdc-list-targets", options.hdc, ["list", "targets"], outputDir);
  const identities = runCommand(
    "security-find-identity",
    "security",
    ["find-identity", "-v", "-p", "codesigning"],
    outputDir,
  );
  const profileListing = runCommand(
    "provisioning-profiles",
    "sh",
    [
      "-c",
      'ls -la "$HOME/Library/MobileDevice/Provisioning Profiles"',
    ],
    outputDir,
    'sh -c \'ls -la "$HOME/Library/MobileDevice/Provisioning Profiles"\'',
  );
  const profiles = provisioningProfiles();
  const endedAt = utcNow();

  const adbDevices = parseAdb(adb.output);
  const devicectl = parseDevicectl(outputDir);
  const xcdeviceInfo = parseXcdevice(xcdevice.output);
  const simctlInfo = parseSimctl(simctl.output);
  const harmonyTargets = parseHdc(hdc.output);
  const codesigningIdentities = countCodesigningIdentities(identities.output);

  const summary = {
    schemaVersion: 1,
    kind: "mobile-screen-reader-live-inventory",
    runId,
    startedAt,
    observedAt: endedAt,
    host: {
      hostname: hostname(),
      platform: hostPlatform(),
      release: release(),
      arch: process.arch,
    },
    commands: [
      adb,
      devicectlJson,
      xcdevice,
      simctl,
      hdc,
      identities,
      profileListing,
    ],
    analysis: {
      android: {
        devices: adbDevices,
        onlinePhysicalDevices: adbDevices.filter(device =>
          device.kind === "physical" && device.online),
      },
      ios: {
        devicectl: devicectl.devices,
        devicectlArtifact: devicectl.artifact,
        devicectlArtifactSha256: devicectl.artifactSha256,
        xcdevice: xcdeviceInfo.devices,
        xcdevicePhysical: xcdeviceInfo.physical,
        xcdeviceSimulators: xcdeviceInfo.simulators,
        simulators: simctlInfo.all,
        bootedSimulators: simctlInfo.booted,
        codesigningIdentities,
        provisioningProfiles: {
          directory: profiles.directory,
          exists: profiles.exists,
          count: profiles.count,
          files: profiles.files,
        },
      },
      harmonyos: {
        targets: harmonyTargets,
      },
    },
    summary: {
      androidOnlinePhysicalDevices: adbDevices.filter(device =>
        device.kind === "physical" && device.online).length,
      androidOnlineEmulators: adbDevices.filter(device =>
        device.kind === "emulator" && device.online).length,
      iosOnlinePhysicalDevices: devicectl.devices.filter(device =>
        device.online).length,
      iosBootedSimulators: simctlInfo.booted.length,
      harmonyosOnlineTargets: harmonyTargets.length,
      codesigningIdentities,
      provisioningProfiles: profiles.count,
    },
  };
  const summaryPath = join(outputDir, "inventory-summary.json");
  const summaryText = `${JSON.stringify(summary, null, 2)}\n`;
  writeText(summaryPath, summaryText);
  const summarySha = sha256(summaryText);
  writeText(join(outputDir, "inventory-summary.sha256"), `${summarySha}  inventory-summary.json\n`);
  console.log(`inventory: ${repoRelative(summaryPath)}`);
  console.log(`sha256: ${summarySha}`);
  console.log(
    `android online physical: ${summary.summary.androidOnlinePhysicalDevices}; ` +
    `ios online physical: ${summary.summary.iosOnlinePhysicalDevices}; ` +
    `harmonyos targets: ${summary.summary.harmonyosOnlineTargets}`,
  );
};

main();
