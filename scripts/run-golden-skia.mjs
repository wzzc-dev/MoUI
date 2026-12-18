#!/usr/bin/env node

// Runs the main golden suite against the real Skia raster provider.
//
// The MoonBit tool pins MOUI_GOLDEN_HOST to the checked-in baseline key and
// removes the generic check-runner stub overrides before spawning `moon test`
// with inherited stdio.

import { repoRoot, runMoonbitTool } from "./lib/moonbit-tool-runner.mjs";

runMoonbitTool("tools/moui/run_golden_skia", ["--repo-root", repoRoot]);
