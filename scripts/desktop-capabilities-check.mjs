#!/usr/bin/env node

import { repoRoot, runMoonbitTool } from "./lib/moonbit-tool-runner.mjs";

runMoonbitTool("tools/moui/validate_desktop_capabilities", [
  "--repo-root",
  repoRoot,
]);
