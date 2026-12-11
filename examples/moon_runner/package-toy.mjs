#!/usr/bin/env node

import { createHash } from "node:crypto";
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { dirname, extname, join, relative, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const moduleDir = join(repoRoot, "examples/moon_runner");
const sourceDir = join(moduleDir, "toy_source");
const artifactDir = join(repoRoot, "artifacts");
const packageDir = join(artifactDir, "moon-runner-toy");
const packageZip = join(artifactDir, "moon-runner-toy.zip");
const packageReport = join(artifactDir, "moon-runner-toy-package.json");
const builtWasm = join(
  repoRoot,
  "_build/wasm-gc/release/build/examples/moon_runner/toy_wasm/toy_wasm.wasm",
);

const files = [
  ["index.html", join(sourceDir, "index.html")],
  ["style.css", join(sourceDir, "style.css")],
  ["toy.js", join(sourceDir, "toy.js")],
  ["favicon.svg", join(sourceDir, "favicon.svg")],
  ["app.wasm", builtWasm],
];
const names = files.map(([name]) => name);
const allowedExtensions = new Set([
  ".html",
  ".css",
  ".js",
  ".wasm",
  ".png",
  ".jpg",
  ".jpeg",
  ".gif",
  ".webp",
  ".svg",
  ".ico",
  ".woff",
  ".woff2",
  ".ttf",
  ".otf",
  ".mp3",
  ".ogg",
  ".wav",
  ".m4a",
  ".aac",
]);
const forbiddenSegments = new Set([
  ".git",
  "node_modules",
  "source-map",
  ".map",
]);
const megaByte = 1024 * 1024;

function fail(message) {
  throw new Error(message);
}

function run(command, args, options = {}) {
  const result = spawnSync(command, args, {
    cwd: options.cwd ?? repoRoot,
    encoding: "utf8",
    stdio: options.capture ? "pipe" : "inherit",
  });
  if (result.error) {
    fail(`${command} failed to start: ${result.error.message}`);
  }
  if (result.status !== 0) {
    const detail = result.stderr?.trim() || result.stdout?.trim() || "no output";
    fail(`${command} ${args.join(" ")} failed: ${detail}`);
  }
  return result.stdout ?? "";
}

function sha256(path) {
  return createHash("sha256").update(readFileSync(path)).digest("hex");
}

function validateHtml(fileName, text) {
  if (/<iframe\b/i.test(text)) {
    fail(`${fileName}: iframe embedding is not allowed`);
  }
  for (const match of text.matchAll(/(?:src|href)\s*=\s*"([^"]+)"/gi)) {
    const target = match[1];
    if (
      target.startsWith("#") ||
      target.startsWith("data:") ||
      target.startsWith("mailto:") ||
      target.startsWith("tel:")
    ) {
      continue;
    }
    if (/^(?:https?:)?\/\//i.test(target)) {
      fail(`${fileName}: external URL is not allowed: ${target}`);
    }
    if (target.startsWith("/")) {
      fail(`${fileName}: absolute asset path is not allowed: ${target}`);
    }
    const local = target.replace(/^\.\//, "");
    if (!existsSync(join(packageDir, local))) {
      fail(`${fileName}: referenced asset is missing: ${target}`);
    }
  }
}

function validateTextAssets() {
  for (const name of names) {
    if (!/\.(?:html|css|js)$/i.test(name)) {
      continue;
    }
    const text = readFileSync(join(packageDir, name), "utf8");
    if (name.endsWith(".html")) {
      validateHtml(name, text);
    }
    if (/(?:src|href)\s*=\s*["']\//i.test(text) || /url\(\s*["']?\//i.test(text)) {
      fail(`${name}: absolute asset path is not allowed`);
    }
    if (/\bfetch\(\s*["']\//.test(text)) {
      fail(`${name}: absolute fetch path is not allowed`);
    }
    if (/https?:\/\//i.test(text)) {
      fail(`${name}: external runtime dependency is not allowed`);
    }
  }
}

function validateZip(entries) {
  const expected = [...names].sort();
  const actual = [...entries].sort();
  if (JSON.stringify(expected) !== JSON.stringify(actual)) {
    fail(
      `zip entries do not match the staged files: expected ${expected.join(", ")}, got ${actual.join(", ")}`,
    );
  }
  if (entries.some(name => name.includes("/") || name.includes("\\"))) {
    fail("index.html must be at the zip root; nested top-level paths are not allowed");
  }
  for (const name of entries) {
    const segments = name.split(/[\\/]/);
    if (segments.some(segment => forbiddenSegments.has(segment))) {
      fail(`forbidden file in package: ${name}`);
    }
    const extension = extname(name).toLowerCase();
    if (!allowedExtensions.has(extension) || extension === ".map") {
      fail(`extension is not whitelisted: ${name}`);
    }
  }
  const indexPath = join(packageDir, "index.html");
  const indexSize = statSync(indexPath).size;
  if (indexSize > megaByte) {
    fail(`index.html is ${indexSize} bytes; the limit is ${megaByte}`);
  }
  const unpackedBytes = names.reduce(
    (total, name) => total + statSync(join(packageDir, name)).size,
    0,
  );
  if (unpackedBytes > 50 * megaByte) {
    fail(`package contents are ${unpackedBytes} bytes; the limit is 50 MiB`);
  }
  const zipBytes = statSync(packageZip).size;
  if (zipBytes > 50 * megaByte) {
    fail(`zip is ${zipBytes} bytes; the limit is 50 MiB`);
  }
  return { indexSize, unpackedBytes, zipBytes };
}

run("moon", [
  "build",
  "examples/moon_runner/toy_wasm",
  "--target",
  "wasm-gc",
  "--release",
]);

if (!existsSync(builtWasm)) {
  fail(`wasm build did not produce ${builtWasm}`);
}

rmSync(packageDir, { recursive: true, force: true });
rmSync(packageZip, { force: true });
mkdirSync(packageDir, { recursive: true });
for (const [name, source] of files) {
  if (!existsSync(source)) {
    fail(`missing package input: ${source}`);
  }
  copyFileSync(source, join(packageDir, name));
}

validateTextAssets();
run("zip", ["-q", "-r", packageZip, ...names], { cwd: packageDir });

const listing = run("unzip", ["-Z1", packageZip], { capture: true })
  .split(/\r?\n/)
  .map(line => line.trim())
  .filter(Boolean);
const sizes = validateZip(listing);
const report = {
  package: relative(repoRoot, packageZip),
  entries: names,
  indexBytes: sizes.indexSize,
  unpackedBytes: sizes.unpackedBytes,
  zipBytes: sizes.zipBytes,
  sha256: sha256(packageZip),
  limits: {
    indexBytes: megaByte,
    packageBytes: 50 * megaByte,
  },
  verified: {
    indexAtZipRoot: true,
    relativeAssetPaths: true,
    externalRuntimeDependencies: false,
    iframeEmbedding: false,
    whitelistedExtensions: true,
    sourceMaps: false,
    byteLimits: true,
  },
};
writeFileSync(packageReport, `${JSON.stringify(report, null, 2)}\n`);

console.log(`Toy package: ${packageZip}`);
console.log(`Entries: ${names.join(", ")}`);
console.log(
  `Sizes: index ${sizes.indexSize} B, unpacked ${sizes.unpackedBytes} B, zip ${sizes.zipBytes} B`,
);
console.log(`Report: ${packageReport}`);
console.log(`SHA-256: ${report.sha256}`);
