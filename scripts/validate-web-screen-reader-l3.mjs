#!/usr/bin/env node

import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  loadWebScreenReaderProbe,
  validateWebScreenReaderL3Section,
} from "./lib/web-screen-reader-l3.mjs";

const DEFAULT_REPO_ROOT = resolve(fileURLToPath(new URL("..", import.meta.url)));

const usage = () => {
  console.error(
    "Usage: node scripts/validate-web-screen-reader-l3.mjs " +
    "[--repo-root PATH] [--require-passed] [--require-artifacts] " +
    "[--verify-captions] [--family chrome|safari|edge|firefox]",
  );
};

let repoRoot = DEFAULT_REPO_ROOT;
let requirePassed = false;
let requireArtifacts = false;
let verifyCaptions = false;
let requireFamily = "";
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (arg === "--repo-root" || arg === "--family") {
    const value = args[index + 1];
    if (!value) {
      usage();
      process.exit(2);
    }
    if (arg === "--repo-root") repoRoot = resolve(value);
    if (arg === "--family") requireFamily = value;
    index += 1;
  } else if (arg === "--require-passed") {
    requirePassed = true;
  } else if (arg === "--require-artifacts") {
    requireArtifacts = true;
  } else if (arg === "--verify-captions") {
    verifyCaptions = true;
  } else if (arg === "--help" || arg === "-h") {
    usage();
    process.exit(0);
  } else {
    console.error(`unknown argument: ${arg}`);
    usage();
    process.exit(2);
  }
}

try {
  const matrix = JSON.parse(
    readFileSync(resolve(repoRoot, "checks/web-browser-support.json"), "utf8"),
  );
  const probe = loadWebScreenReaderProbe(repoRoot);
  const errors = validateWebScreenReaderL3Section(
    repoRoot,
    matrix.screenReaderL3,
    probe,
    { requirePassed, requireArtifacts, verifyCaptions, requireFamily },
  );
  if (errors.length > 0) throw new Error(errors.join("\n"));
  console.log(
    `web screen reader L3: ok (${matrix.screenReaderL3.families.length} families; ` +
    `passed=${matrix.screenReaderL3.families
      .filter(entry => entry.status === "passed")
      .map(entry => entry.family)
      .join(",") || "none"}; artifacts=${requireArtifacts ? "verified" : "structural"})`,
  );
} catch (error) {
  console.error(error.message);
  process.exit(1);
}
