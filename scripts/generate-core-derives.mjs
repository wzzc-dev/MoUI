#!/usr/bin/env node

import { repoRoot, runMoonbitTool } from "./lib/moonbit-tool-runner.mjs";

runMoonbitTool("tools/moui/generate_core_derives", [
  "--repo-root",
  repoRoot,
  ...process.argv.slice(2),
]);
