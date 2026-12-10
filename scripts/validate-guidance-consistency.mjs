#!/usr/bin/env node

import { runMoonbitTool } from "./lib/moonbit-tool-runner.mjs";

// Node supplies only the reference date; the 90-day plan rule lives in MoonBit.
const today = new Date().toISOString().slice(0, 10);

runMoonbitTool("tools/moui/validate_guidance_consistency", [
  "--repo-root", process.cwd(), "--today", today,
]);
