#!/usr/bin/env node

import { runMoonbitTool } from "./lib/moonbit-tool-runner.mjs";

runMoonbitTool("tools/moui/validate_api_freeze", [
  "--repo-root",
  process.cwd(),
  ...process.argv.slice(2),
]);
