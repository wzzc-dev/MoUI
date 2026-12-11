#!/usr/bin/env node

// Runs the main golden suite against the real Skia raster provider.
//
// The generic check runner forces the Skia stub on by default. Golden pixels
// need the real locked provider, so this wrapper removes that override and
// pins the host key used by the checked-in baselines.

import { spawnSync } from "node:child_process";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const hostKey = process.platform === "darwin"
  ? "macos"
  : process.platform === "linux"
  ? "linux"
  : null;

if (!hostKey) {
  console.error(
    `golden Skia run does not support this host (${process.platform}); expected macOS or Linux`,
  );
  process.exit(2);
}

const env = { ...process.env, MOUI_GOLDEN_HOST: hostKey };
delete env.MOUI_SKIA_DISABLE_PREBUILD_SKIA;
delete env.MOUI_SKIA_STUB_LIB;
delete env.MOUI_SKIA_STUB_MODE;

const result = spawnSync(
  "moon",
  ["test", "moui_tests/golden", "--target", "native"],
  { cwd: repoRoot, env, stdio: "inherit", shell: false },
);
if (result.error) {
  console.error(result.error.message);
  process.exit(1);
}
process.exit(result.status ?? 1);
