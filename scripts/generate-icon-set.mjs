#!/usr/bin/env node

import { repoRoot, runMoonbitTool } from "./lib/moonbit-tool-runner.mjs";

runMoonbitTool("tools/moui/generate_icon_set", [
  "--repo-root",
  repoRoot,
  ...process.argv.slice(2),
]);
