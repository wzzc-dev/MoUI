#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { hostname } from "node:os";
import {
  basename,
  dirname,
  isAbsolute,
  join,
  relative,
  resolve,
} from "node:path";
import { fileURLToPath } from "node:url";
import {
  validateCatalog,
  validateScreenReaderRecord,
} from "./validate-mobile-screen-reader-evidence.mjs";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const DEFAULT_CATALOG = resolve(
  repoRoot,
  "checks/accessibility-mobile-screen-reader.json",
);
const ISO_TIMESTAMP = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/;
const isNonEmptyString = value =>
  typeof value === "string" && value.trim().length > 0;
const isObject = value =>
  typeof value === "object" && value !== null && !Array.isArray(value);

const usage = () => {
  console.error(
    "Usage: node scripts/record-mobile-screen-reader-evidence.mjs " +
    "--descriptor PATH [--catalog PATH] [--artifact PATH] " +
    "[--session-artifact PATH] [--inventory-artifact PATH] " +
    "[--observed-at UTC] [--require-passed] [--verify-artifacts] " +
    "[--skip-artifact]",
  );
};

const resolvePath = value =>
  isAbsolute(value) ? value : resolve(repoRoot, value);

const parseArgs = args => {
  const options = {
    descriptor: null,
    catalog: DEFAULT_CATALOG,
    artifact: null,
    sessionArtifact: null,
    inventoryArtifact: null,
    observedAt: null,
    requirePassed: false,
    verifyArtifacts: false,
    skipArtifact: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if ([
      "--descriptor",
      "--catalog",
      "--artifact",
      "--session-artifact",
      "--inventory-artifact",
      "--observed-at",
    ].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--descriptor") options.descriptor = resolvePath(value);
      if (arg === "--catalog") options.catalog = resolvePath(value);
      if (arg === "--artifact") options.artifact = resolvePath(value);
      if (arg === "--session-artifact") options.sessionArtifact = resolvePath(value);
      if (arg === "--inventory-artifact") options.inventoryArtifact = resolvePath(value);
      if (arg === "--observed-at") options.observedAt = value;
      index += 1;
    } else if (arg === "--require-passed") {
      options.requirePassed = true;
    } else if (arg === "--verify-artifacts") {
      options.verifyArtifacts = true;
    } else if (arg === "--skip-artifact") {
      options.skipArtifact = true;
    } else if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  if (!options.descriptor) throw new Error("--descriptor is required");
  return options;
};

const gitCommit = () => {
  const result = spawnSync("git", ["rev-parse", "HEAD"], {
    cwd: repoRoot,
    encoding: "utf8",
  });
  if (result.status !== 0) {
    throw new Error(
      `git rev-parse HEAD failed: ${(result.stderr ?? "").trim()}`,
    );
  }
  return result.stdout.trim();
};

const writeJson = (path, value) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
};

const sha256File = path =>
  createHash("sha256").update(readFileSync(path)).digest("hex");

const repoRelative = path => {
  const absolute = resolve(path);
  const display = relative(repoRoot, absolute);
  return display.startsWith("..") ? absolute : display;
};

const computeArtifactHash = (
  value,
  label,
  { required = false, verify = false } = {},
) => {
  const artifact = value?.artifact;
  if (!isNonEmptyString(artifact)) {
    if (required) throw new Error(`${label}.artifact is required`);
    return;
  }
  const absolute = isAbsolute(artifact) ? artifact : resolve(repoRoot, artifact);
  if (!existsSync(absolute)) {
    if (required || verify) {
      throw new Error(`${label}.artifact does not exist: ${artifact}`);
    }
    return;
  }
  const actual = sha256File(absolute);
  if (value.artifactSha256 !== undefined && value.artifactSha256 !== actual) {
    throw new Error(
      `${label}.artifactSha256 does not match ${artifact}`,
    );
  }
  value.artifact = repoRelative(absolute);
  value.artifactSha256 = actual;
};

const computeCommandHashes = (inventory, verify) => {
  for (const [index, command] of (inventory?.commands ?? []).entries()) {
    if (
      typeof command !== "object" ||
      command === null ||
      typeof command.artifact !== "string"
    ) {
      continue;
    }
    const absolute = isAbsolute(command.artifact)
      ? command.artifact
      : resolve(repoRoot, command.artifact);
    if (!existsSync(absolute)) {
      if (verify) {
        throw new Error(`inventory.commands[${index}].artifact does not exist: ${command.artifact}`);
      }
      continue;
    }
    const actual = sha256File(absolute);
    if (command.outputSha256 !== undefined && command.outputSha256 !== actual) {
      throw new Error(
        `inventory.commands[${index}].outputSha256 does not match ${command.artifact}`,
      );
    }
    command.artifact = repoRelative(absolute);
    command.outputSha256 = actual;
  }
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
  let descriptor;
  let catalog;
  try {
    descriptor = JSON.parse(readFileSync(options.descriptor, "utf8"));
    catalog = JSON.parse(readFileSync(options.catalog, "utf8"));
  } catch (error) {
    console.error(`failed to read descriptor or catalog: ${error.message}`);
    process.exit(2);
  }
  if (
    typeof descriptor !== "object" ||
    descriptor === null ||
    Array.isArray(descriptor)
  ) {
    console.error("descriptor must be a JSON object");
    process.exit(2);
  }
  let observedAt = options.observedAt;
  if (!observedAt) {
    observedAt = new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
  }
  if (!ISO_TIMESTAMP.test(observedAt) || Number.isNaN(Date.parse(observedAt))) {
    console.error("--observed-at must be a real UTC ISO timestamp");
    process.exit(2);
  }
  let commit;
  try {
    commit = gitCommit();
  } catch (error) {
    console.error(error.message);
    process.exit(2);
  }
  const descriptorProvenance = descriptor.provenance ?? {};
  const platform = descriptor.platform ?? "unknown";
  const placeholderArtifact = `artifacts/accessibility/mobile/${platform}/`;
  const session = descriptor.session == null
    ? null
    : {
        ...descriptor.session,
        ...(options.sessionArtifact
          ? {
              capture: {
                ...(descriptor.session.capture ?? {}),
                method:
                  descriptor.session.capture?.method ??
                  "screen-reader-session-capture",
                command:
                  descriptor.session.capture?.command ??
                  `node scripts/record-mobile-screen-reader-evidence.mjs --descriptor ${options.descriptor}`,
                artifact: repoRelative(options.sessionArtifact),
                capturedAt:
                  descriptor.session.capture?.capturedAt ??
                  observedAt,
              },
            }
          : {}),
      };
  const inventory = descriptor.inventory == null
    ? null
    : {
        ...descriptor.inventory,
        ...(options.inventoryArtifact
          ? { artifact: repoRelative(options.inventoryArtifact) }
          : {}),
        commands: Array.isArray(descriptor.inventory.commands)
          ? descriptor.inventory.commands.map(command => ({ ...command }))
          : descriptor.inventory.commands,
      };
  if (options.sessionArtifact && !session) {
    console.error("--session-artifact requires a descriptor session object");
    process.exit(2);
  }
  if (options.inventoryArtifact && !inventory) {
    console.error("--inventory-artifact requires a descriptor inventory object");
    process.exit(2);
  }
  try {
    if (inventory) {
      computeArtifactHash(inventory, "inventory", {
        verify: options.verifyArtifacts,
      });
      computeCommandHashes(inventory, options.verifyArtifacts);
    }
    if (session?.capture) {
      computeArtifactHash(session.capture, "session.capture", {
        required: descriptor.status === "passed",
        verify: options.verifyArtifacts,
      });
    }
  } catch (error) {
    console.error(error.message);
    process.exit(2);
  }
  const inventoryCommands = Array.isArray(inventory?.commands)
    ? inventory.commands
        .map(command => command?.command)
        .filter(isNonEmptyString)
    : [];
  const commands = descriptorProvenance.commands ??
    (descriptorProvenance.command
      ? [descriptorProvenance.command]
      : [
          ...inventoryCommands,
          ...(isNonEmptyString(session?.capture?.command)
            ? [session.capture.command]
            : []),
        ].filter((command, index, all) => all.indexOf(command) === index));
  const provenanceArtifact =
    options.artifact ??
    descriptorProvenance.artifact ??
    session?.capture?.artifact ??
    inventory?.artifact ??
    placeholderArtifact;
  const record = {
    ...descriptor,
    session,
    inventory,
    provenance: {
      ...descriptorProvenance,
      producer: "scripts/record-mobile-screen-reader-evidence.mjs",
      commands,
      artifact: provenanceArtifact,
      observedAt,
      commit,
      host: descriptorProvenance.host ?? hostname(),
    },
  };
  if (record.status === "passed" && isObject(record.session?.capture)) {
    record.provenance.artifact = record.session.capture.artifact;
    record.provenance.artifactSha256 = record.session.capture.artifactSha256;
    record.provenance.observedAt =
      record.session.capture.capturedAt ?? record.provenance.observedAt;
  }
  if (record.status === "blocked" && isObject(record.inventory)) {
    record.provenance.artifact = record.inventory.artifact;
    record.provenance.artifactSha256 = record.inventory.artifactSha256;
    record.provenance.observedAt =
      record.inventory.observedAt ?? record.provenance.observedAt;
  }
  try {
    computeArtifactHash(record.provenance, "provenance", {
      required: record.status === "passed",
      verify: options.verifyArtifacts,
    });
  } catch (error) {
    console.error(error.message);
    process.exit(2);
  }
  observedAt = record.provenance.observedAt;
  const artifact = record.provenance.artifact;
  const recordFailures = validateScreenReaderRecord(record, "descriptor");
  if (recordFailures.length > 0) {
    console.error(recordFailures.join("\n"));
    process.exit(1);
  }
  if (options.requirePassed && record.status !== "passed") {
    console.error(
      `--require-passed: descriptor status is ${record.status}; ` +
      "a passed record requires actual screen-reader navigation and spoken output",
    );
    process.exit(1);
  }
  if (!Array.isArray(catalog.records)) {
    console.error("catalog.records must be an array");
    process.exit(1);
  }
  const existingIndex = catalog.records.findIndex(
    candidate => candidate?.id === record.id,
  );
  const updatedCatalog = {
    ...catalog,
    records: [...catalog.records],
  };
  if (existingIndex >= 0) {
    updatedCatalog.records[existingIndex] = record;
  } else {
    updatedCatalog.records.push(record);
  }
  const catalogFailures = validateCatalog(updatedCatalog);
  if (catalogFailures.length > 0) {
    console.error(catalogFailures.join("\n"));
    process.exit(1);
  }
  writeJson(options.catalog, updatedCatalog);
  let artifactPath = null;
  if (!options.skipArtifact) {
    artifactPath = artifact.endsWith(".json")
      ? join(
          dirname(artifact),
          `${basename(artifact, ".json")}-screen-reader-record.json`,
        )
      : join(artifact, "screen-reader-record.json");
    if (resolve(artifactPath) === resolve(artifact)) {
      throw new Error("snapshot artifact path must not overwrite cited evidence");
    }
    writeJson(artifactPath, { recordedAt: observedAt, record });
  }
  console.log(
    `recorded ${record.id}: status=${record.status} ` +
    `deviceKind=${record.deviceKind} ` +
    `physicalDeviceClaim=${record.physicalDeviceClaim}`,
  );
  console.log(`catalog: ${options.catalog}`);
  if (artifactPath) console.log(`artifact: ${artifactPath}`);
  if (record.status === "passed" && !record.physicalDeviceClaim) {
    console.log(
      "note: emulator/simulator pass recorded separately; it does not satisfy the physical screen-reader gate",
    );
  }
};

main();
