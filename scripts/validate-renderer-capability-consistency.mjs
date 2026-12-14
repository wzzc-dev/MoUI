#!/usr/bin/env node

// The tool imports the native Skia renderer, so it builds on macOS only.
// Hooks outside macOS print a skip line.
import { runMoonbitTool } from "./lib/moonbit-tool-runner.mjs";

runMoonbitTool("tools_product/moui/validate_renderer_capability_consistency", [
  "--repo-root",
  process.cwd(),
  ...process.argv.slice(2),
], { host: "darwin" });
