#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { hostname } from "node:os";
import { dirname, isAbsolute, join, resolve } from "node:path";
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

const usage = () => {
  console.error(
    "Usage: node scripts/record-mobile-screen-reader-evidence.mjs " +
    "--descriptor PATH [--catalog PATH] [--artifact PATH] " +
    "[--observed-at UTC] [--require-passed] [--skip-artifact]",
  );
};

const resolvePath = value =>
  isAbsolute(value) ? value : resolve(repoRoot, value);

const parseArgs = args => {
  const options = {
    descriptor: null,
    catalog: DEFAULT_CATALOG,
    artifact: null,
    observedAt: null,
    requirePassed: false,
    skipArtifact: false,
  };
  for (let index = 0; index < args.length; index += 1) {
    const arg = args[index];
    if (["--descriptor", "--catalog", "--artifact", "--observed-at"].includes(arg)) {
      const value = args[index + 1];
      if (!value) throw new Error(`${arg} requires a value`);
      if (arg === "--descriptor") options.descriptor = resolvePath(value);
      if (arg === "--catalog") options.catalog = resolvePath(value);
      if (arg === "--artifact") options.artifact = resolvePath(value);
      if (arg === "--observed-at") options.observedAt = value;
      index += 1;
    } else if (arg === "--require-passed") {
      options.requirePassed = true;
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
  const artifact = options.artifact ??
    descriptorProvenance.artifact ??
    placeholderArtifact;
  const record = {
    ...descriptor,
    provenance: {
      ...descriptorProvenance,
      producer: "scripts/record-mobile-screen-reader-evidence.mjs",
      command: descriptorProvenance.command ??
        `node scripts/record-mobile-screen-reader-evidence.mjs --descriptor ${options.descriptor}`,
      artifact,
      observedAt,
      commit,
      host: descriptorProvenance.host ?? hostname(),
    },
  };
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
      ? artifact
      : join(artifact, "screen-reader-record.json");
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
