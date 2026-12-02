#!/usr/bin/env node
// Release gate: `moui new` and `moui agent init` must pin the same release
// line that the published modules carry. A stale constant here silently gives
// every generated project an old framework and renderer, so this check is
// intentionally source-level and cheap enough for the PR static profile.

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = path.dirname(path.dirname(fileURLToPath(import.meta.url)));

function fail(message) {
  process.stderr.write(`scaffold version pins: ${message}\n`);
  process.exit(1);
}

function read(relativePath) {
  const fullPath = path.join(repoRoot, relativePath);
  try {
    return fs.readFileSync(fullPath, "utf8");
  } catch (error) {
    fail(`cannot read ${relativePath}: ${error.message}`);
  }
}

function lineNumber(source, index) {
  return source.slice(0, index).split("\n").length;
}

function readConstant(source, name) {
  const pattern = new RegExp(
    `^.*let\\s+${name}\\s*:\\s*String\\s*=\\s*"([^"]+)"`,
    "m",
  );
  const match = source.match(pattern);
  if (!match) fail(`missing ${name} in moui_cli/scaffold_plan/model.mbt`);
  return {
    value: match[1],
    line: lineNumber(source, match.index),
  };
}

function readModuleVersion(relativePath) {
  const source = read(relativePath);
  const match = source.match(/^\s*version\s*=\s*"([^"]+)"/m);
  if (!match) fail(`missing version in ${relativePath}`);
  return {
    value: match[1],
    line: lineNumber(source, match.index),
  };
}

function majorMinor(version) {
  const match = version.match(/^(\d+)\.(\d+)\./);
  if (!match) fail(`unsupported version: ${version}`);
  return `${match[1]}.${match[2]}.x`;
}

const scaffoldPath = "moui_cli/scaffold_plan/model.mbt";
const scaffold = read(scaffoldPath);
const pins = {
  moui: readConstant(scaffold, "default_moui_dependency_version"),
  webRenderer: readConstant(
    scaffold,
    "default_web_renderer_dependency_version",
  ),
  skiaRenderer: readConstant(
    scaffold,
    "default_moui_skia_renderer_dependency_version",
  ),
};

const modules = {
  moui: readModuleVersion("moui/moon.mod"),
  webRenderer: readModuleVersion("moui_web_renderer/moon.mod"),
  skiaRenderer: readModuleVersion("moui_skia_renderer/moon.mod"),
};

const errors = [];
for (const key of Object.keys(pins)) {
  if (pins[key].value !== modules[key].value) {
    errors.push(
      `${scaffoldPath}:${pins[key].line} pins ${pins[key].value}, ` +
        `but its module manifest carries ${modules[key].value}`,
    );
  }
}

const policy = JSON.parse(read("checks/compatibility-policy.json"));
const expectedLine = majorMinor(modules.moui.value);
if (policy.currentReleaseLine !== expectedLine) {
  errors.push(
    `checks/compatibility-policy.json currentReleaseLine is ` +
      `${policy.currentReleaseLine}, but moui/moon.mod is ${modules.moui.value} ` +
      `(${expectedLine})`,
  );
}

if (errors.length > 0) {
  for (const error of errors) process.stderr.write(`scaffold version pins: ${error}\n`);
  process.exit(1);
}

process.stdout.write(
  `scaffold version pins: ok (${pins.moui.value} for moui, ` +
    `${pins.webRenderer.value} for moui_web_renderer, ` +
    `${pins.skiaRenderer.value} for moui_skia_renderer; ` +
    `policy ${policy.currentReleaseLine})\n`,
);
