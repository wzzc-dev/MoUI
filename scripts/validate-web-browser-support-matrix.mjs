#!/usr/bin/env node

import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { validateWebBrowserSupportMatrix } from "./lib/web-browser-support-matrix.mjs";

const DEFAULT_REPO_ROOT = resolve(fileURLToPath(new URL("..", import.meta.url)));

const usage = () => {
  console.error(
    "Usage: node scripts/validate-web-browser-support-matrix.mjs [--repo-root PATH]",
  );
};

let repoRoot = DEFAULT_REPO_ROOT;
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  if (args[index] === "--repo-root") {
    const value = args[index + 1];
    if (!value) {
      usage();
      process.exit(2);
    }
    repoRoot = resolve(value);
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

try {
  const result = validateWebBrowserSupportMatrix(repoRoot);
  console.log(
    `web browser support matrix: ok (${result.familyCount} browser families; CI observes chrome only)`,
  );
} catch (error) {
  console.error(error.message);
  process.exit(1);
}
