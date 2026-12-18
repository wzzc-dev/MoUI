#!/usr/bin/env node

import { runMoonbitTool } from "./lib/moonbit-tool-runner.mjs";

runMoonbitTool("tools/moui/bump_release_line", [
  ...process.argv.slice(2),
  "--repo-root",
  process.cwd(),
]);
