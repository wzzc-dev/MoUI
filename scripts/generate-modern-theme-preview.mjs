#!/usr/bin/env node

// Generate the opt-in Modern theme A/B preview.
//
// Runs the native offscreen gallery tool with `--preview` (Skia raster, 2x
// scale), then encodes the raw RGBA frames as PNG under
// `artifacts/modern-theme-preview/`. Evidence stays out of git.
//
// Usage:
//   node scripts/generate-modern-theme-preview.mjs
//   node scripts/generate-modern-theme-preview.mjs --out DIR
import { spawnSync } from "node:child_process";
import {
  mkdtempSync,
  mkdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { encodePng8 } from "./lib/png-rgba.mjs";
import { repoRoot } from "./lib/window-dependency.mjs";

const usage = () => {
  console.error(
    "Usage: node scripts/generate-modern-theme-preview.mjs [--out DIR]",
  );
};

let outDir = resolve(repoRoot, "artifacts/modern-theme-preview");
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  if (args[index] === "--out") {
    if (index + 1 >= args.length) {
      usage();
      process.exit(2);
    }
    outDir = resolve(repoRoot, args[index + 1]);
    index += 1;
  } else if (args[index] === "--help" || args[index] === "-h") {
    usage();
    process.exit(0);
  } else {
    console.error(`Unknown argument: ${args[index]}`);
    usage();
    process.exit(2);
  }
}

const scratch = mkdtempSync(join(tmpdir(), "moui-modern-preview-"));
process.on("exit", () => rmSync(scratch, { recursive: true, force: true }));

const run = spawnSync(
  "moon",
  [
    "-C",
    "moui_tests",
    "run",
    "gallery_screenshots",
    "--target",
    "native",
    "--",
    "--preview",
    "--out",
    scratch,
  ],
  { cwd: repoRoot, encoding: "utf8", shell: false },
);
const output = `${run.stdout ?? ""}\n${run.stderr ?? ""}`;
if (run.status !== 0) {
  if (run.stdout) process.stdout.write(run.stdout);
  if (run.stderr) process.stderr.write(run.stderr);
  if (output.includes("skia renderer unavailable")) {
    console.error(
      "generate-modern-theme-preview: skipped because Skia is unavailable on this host",
    );
  } else {
    console.error(
      "generate-modern-theme-preview: the offscreen preview render failed",
    );
  }
  process.exit(run.status ?? 1);
}

const manifest = JSON.parse(
  readFileSync(join(scratch, "manifest.json"), "utf8"),
);
mkdirSync(outDir, { recursive: true });

for (const frame of manifest.frames) {
  const pixels = readFileSync(join(scratch, frame.file));
  const expectedBytes = frame.width * frame.height * 4;
  if (pixels.length !== expectedBytes) {
    console.error(
      `${frame.name}: ${pixels.length} bytes, expected ${expectedBytes}`,
    );
    process.exit(1);
  }
  const png = encodePng8({
    width: frame.width,
    height: frame.height,
    rowBytes: frame.rowBytes,
    pixels,
  });
  const path = join(outDir, `${frame.name}.png`);
  writeFileSync(path, png);
  console.log(`${frame.name}: wrote ${path}`);
}

console.log(`Modern theme preview artifacts: ${outDir}`);
