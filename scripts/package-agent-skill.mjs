#!/usr/bin/env node
// Build or verify the moui-dev skill pack. Integrity is a per-file SHA256SUMS
// list plus a provenance record; there is no signing key in V1. Generated
// artifacts stay under artifacts/ and are never committed.

import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const sourceDir = path.join(repoRoot, "skills", "moui-dev");
const sourceFiles = ["SKILL.md", "README.md", "skill.json", path.join("agents", "openai.yaml")];

function fail(message) {
  process.stderr.write(`moui-dev skill pack: ${message}\n`);
  process.exit(1);
}

function parseArgs(argv) {
  let version = "";
  let out = "";
  let check = false;
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--check") {
      check = true;
    } else if (arg === "--version" || arg === "--out") {
      const value = argv[i + 1];
      if (!value) fail(`${arg} requires a value`);
      if (arg === "--version") version = value;
      else out = value;
      i += 1;
    } else if (arg === "-h" || arg === "--help") {
      process.stdout.write(
        "Usage: node scripts/package-agent-skill.mjs [--version VERSION] [--out DIR] [--check]\n",
      );
      process.exit(0);
    } else {
      fail(`unknown argument: ${arg}`);
    }
  }
  return { version, out, check };
}

function readCliVersion() {
  const manifest = fs.readFileSync(path.join(repoRoot, "moui_cli", "moon.mod"), "utf8");
  const match = manifest.match(/^\s*version\s*=\s*"([^"]+)"/m);
  if (!match) fail("could not read moui_cli version from moon.mod");
  return match[1];
}

function nextMinor(version) {
  const match = version.match(/^(\d+)\.(\d+)\.\d+(?:[-+].*)?$/);
  if (!match) fail(`unsupported version: ${version}`);
  return `${match[1]}.${Number(match[2]) + 1}.0`;
}

function sha256(bytes) {
  return createHash("sha256").update(bytes).digest("hex");
}

function stampedManifest(manifest, version) {
  return {
    ...manifest,
    version,
    requires: {
      ...(manifest.requires ?? {}),
      binary: "moui",
      versionRange: `>=${version} <${nextMinor(version)}`,
    },
  };
}

function catalogMarkdown(manifest) {
  const lines = [
    "# moui-dev Command Catalog",
    "",
    "Generated from `skill.json` by `scripts/package-agent-skill.mjs`; do not edit by hand.",
    "",
    `- Version: \`${manifest.version}\``,
    `- Binary: \`${manifest.requires.binary}\` (${manifest.requires.versionRange})`,
    "",
    "## Read-only commands",
    "",
  ];
  for (const entry of manifest.commands) {
    lines.push(`- \`${entry.name}\` (${entry.mode})`);
    lines.push(`  - argv: \`${entry.argv.join(" ")}\``);
    if (entry.description) lines.push(`  - ${entry.description}`);
  }
  lines.push("", "## Write operations", "");
  for (const entry of manifest.writes) {
    lines.push(`- \`${entry.name}\` (${entry.mode})`);
    lines.push(`  - argv: \`${entry.argv.join(" ")}\``);
    if (entry.description) lines.push(`  - ${entry.description}`);
  }
  return `${lines.join("\n")}\n`;
}

function catalogJson(manifest) {
  return `${JSON.stringify(
    {
      schemaVersion: 1,
      name: manifest.name,
      version: manifest.version,
      binary: manifest.requires.binary,
      versionRange: manifest.requires.versionRange,
      commands: manifest.commands,
      writes: manifest.writes,
    },
    null,
    2,
  )}\n`;
}

function generatedCatalog(manifest) {
  return {
    [path.join("reference", "catalog.md")]: catalogMarkdown(manifest),
    [path.join("reference", "catalog.json")]: catalogJson(manifest),
  };
}

function gitValue(args) {
  try {
    return execFileSync("git", args, { cwd: repoRoot, encoding: "utf8" }).trim();
  } catch {
    return null;
  }
}

function ensureSource() {
  for (const file of sourceFiles) {
    const full = path.join(sourceDir, file);
    if (!fs.existsSync(full) || !fs.statSync(full).isFile()) {
      fail(`missing skill source: ${path.relative(repoRoot, full)}`);
    }
  }
  const manifestPath = path.join(sourceDir, "skill.json");
  let manifest;
  try {
    manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
  } catch (error) {
    fail(`invalid skill.json: ${error.message}`);
  }
  if (manifest.name !== "moui-dev") fail("skill.json name must be moui-dev");
  if (!Array.isArray(manifest.commands) || !Array.isArray(manifest.writes)) {
    fail("skill.json must declare commands and writes arrays");
  }
  for (const entry of [...manifest.commands, ...manifest.writes]) {
    if (!entry.name || !Array.isArray(entry.argv) || entry.argv.length === 0) {
      fail("every skill entry needs a name and a non-empty argv");
    }
    if (entry.argv[0] !== "moui") fail(`skill entry ${entry.name} must start with moui`);
  }
  return manifest;
}

function bundleDir(version, out) {
  if (out) return path.resolve(repoRoot, out);
  return path.resolve(repoRoot, `artifacts/agent-skill/moui-dev-${version}`);
}

function writeBundle(version, out) {
  const manifest = ensureSource();
  const outputDir = bundleDir(version, out);
  fs.rmSync(outputDir, { recursive: true, force: true });
  fs.mkdirSync(path.join(outputDir, "agents"), { recursive: true });

  for (const file of sourceFiles) {
    const target = path.join(outputDir, file);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.copyFileSync(path.join(sourceDir, file), target);
  }

  const manifestOut = stampedManifest(manifest, version);
  fs.writeFileSync(
    path.join(outputDir, "skill.json"),
    `${JSON.stringify(manifestOut, null, 2)}\n`,
  );

  const generated = generatedCatalog(manifestOut);
  for (const [file, contents] of Object.entries(generated)) {
    const target = path.join(outputDir, file);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, contents);
  }

  const bundleFiles = [...sourceFiles, ...Object.keys(generated)];
  const entries = bundleFiles
    .map((file) => {
      const bytes = fs.readFileSync(path.join(outputDir, file));
      return { path: file.split(path.sep).join("/"), sha256: sha256(bytes), size: bytes.length };
    })
    .sort((a, b) => a.path.localeCompare(b.path));

  fs.writeFileSync(
    path.join(outputDir, "SHA256SUMS"),
    `${entries.map((entry) => `${entry.sha256}  ${entry.path}`).join("\n")}\n`,
  );
  fs.writeFileSync(
    path.join(outputDir, "provenance.json"),
    `${JSON.stringify(
      {
        schemaVersion: 1,
        name: "moui-dev",
        version,
        sourceCommit: gitValue(["rev-parse", "HEAD"]),
        releaseTag: gitValue(["describe", "--tags", "--always"]),
        files: entries,
        signature: null,
      },
      null,
      2,
    )}\n`,
  );

  process.stdout.write(
    `moui-dev ${version}: ${entries.length} files -> ${path.relative(repoRoot, outputDir)}\n`,
  );
}

function checkBundle(version, out) {
  const sourceManifest = ensureSource();
  const outputDir = bundleDir(version, out);
  if (!fs.existsSync(outputDir)) {
    fail(`pack not found at ${path.relative(repoRoot, outputDir)}; build it first`);
  }
  const provenancePath = path.join(outputDir, "provenance.json");
  const provenance = JSON.parse(fs.readFileSync(provenancePath, "utf8"));
  if (provenance.version !== version) {
    fail(`provenance version ${provenance.version} does not match ${version}`);
  }
  const sums = fs
    .readFileSync(path.join(outputDir, "SHA256SUMS"), "utf8")
    .trim()
    .split("\n")
    .filter(Boolean)
    .map((line) => {
      const [hash, file] = line.split(/\s+/, 2);
      return { hash, file };
    });
  for (const entry of provenance.files) {
    const full = path.join(outputDir, entry.path);
    if (!fs.existsSync(full)) fail(`bundle is missing ${entry.path}`);
    const bytes = fs.readFileSync(full);
    if (sha256(bytes) !== entry.sha256 || bytes.length !== entry.size) {
      fail(`hash mismatch for ${entry.path}`);
    }
    const sum = sums.find((item) => item.file === entry.path);
    if (!sum || sum.hash !== entry.sha256) {
      fail(`SHA256SUMS does not match provenance for ${entry.path}`);
    }
  }
  const manifest = JSON.parse(fs.readFileSync(path.join(outputDir, "skill.json"), "utf8"));
  if (manifest.version !== version) {
    fail(`skill.json version ${manifest.version} does not match ${version}`);
  }
  const expectedManifest = stampedManifest(sourceManifest, version);
  const generated = generatedCatalog(expectedManifest);
  for (const [file, contents] of Object.entries(generated)) {
    const full = path.join(outputDir, file);
    if (!fs.existsSync(full)) fail(`bundle is missing generated ${file}`);
    if (fs.readFileSync(full, "utf8") !== contents) {
      fail(`generated ${file} is stale; rebuild the pack`);
    }
    if (!provenance.files.some((entry) => entry.path === file.split(path.sep).join("/"))) {
      fail(`provenance is missing generated ${file}`);
    }
  }
  process.stdout.write(`moui-dev ${version}: integrity OK\n`);
}

const args = parseArgs(process.argv.slice(2));
const version = args.version || readCliVersion();
if (!version) fail("could not determine version");
if (args.check) checkBundle(version, args.out);
else writeBundle(version, args.out);
