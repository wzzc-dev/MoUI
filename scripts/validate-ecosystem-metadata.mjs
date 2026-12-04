#!/usr/bin/env node

import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const readJson = relativePath => {
  const path = join(repoRoot, relativePath);
  if (!existsSync(path)) throw new Error(`missing metadata file: ${relativePath}`);
  try {
    return JSON.parse(readFileSync(path, "utf8"));
  } catch (error) {
    throw new Error(`invalid JSON in ${relativePath}: ${error.message}`);
  }
};

const policy = readJson("checks/compatibility-policy.json");
const quality = readJson("checks/component-quality.json");
const governance = readJson("checks/portfolio-governance.json");
if (
  policy.schemaVersion !== 1 ||
  quality.schemaVersion !== 1 ||
  governance.schemaVersion !== 1
) {
  throw new Error("ecosystem metadata must use schemaVersion 1");
}
const modulePath = join(repoRoot, "moui/moon.mod");
if (!existsSync(modulePath)) {
  throw new Error("missing module manifest: moui/moon.mod");
}
const versionMatch = /(?:^|\n)version\s*=\s*"([^"]+)"/.exec(
  readFileSync(modulePath, "utf8"),
);
if (!versionMatch || !/^\d+\.\d+\.\d+$/.test(versionMatch[1])) {
  throw new Error("moui/moon.mod must declare a numeric semantic version");
}
const [major, minor] = versionMatch[1].split(".");
const releaseLine = `${major}.${minor}.x`;
if (policy.currentReleaseLine !== releaseLine) {
  throw new Error(
    `compatibility policy currentReleaseLine ${policy.currentReleaseLine} must equal module manifest line ${releaseLine}`,
  );
}
if (governance.releaseCoupling?.line !== releaseLine) {
  throw new Error(
    `portfolio governance releaseCoupling.line ${governance.releaseCoupling?.line} must equal module manifest line ${releaseLine}`,
  );
}
if (policy.versioning?.scheme !== "semver") {
  throw new Error("compatibility policy must declare semver versioning");
}
if (!Number.isInteger(policy.deprecation?.minimumNoticeReleases) || policy.deprecation.minimumNoticeReleases < 2) {
  throw new Error("deprecation policy must retain at least two release notices");
}
const allowedLevels = new Set(["stable", "preview", "experimental"]);
const allowedStatuses = new Set(["ready", "partial", "contract-only"]);
const ids = new Set();
for (const component of quality.components ?? []) {
  for (const field of ["id", "package", "level", "status", "evidence"]) {
    if (!(field in component)) throw new Error(`component ${component.id ?? "<unknown>"} is missing ${field}`);
  }
  if (ids.has(component.id)) throw new Error(`duplicate component id: ${component.id}`);
  ids.add(component.id);
  if (!allowedLevels.has(component.level) || !allowedStatuses.has(component.status)) {
    throw new Error(`invalid quality classification for ${component.id}`);
  }
  if (!Array.isArray(component.evidence) || component.evidence.length === 0) {
    throw new Error(`component ${component.id} needs evidence paths`);
  }
  for (const evidence of component.evidence) {
    if (!existsSync(join(repoRoot, evidence))) throw new Error(`missing evidence for ${component.id}: ${evidence}`);
  }
}
if (!policy.consumerGate?.command.includes("external-consumer-ci.mjs")) {
  throw new Error("compatibility policy must point at the external consumer gate");
}
console.log(
  `ecosystem metadata: ok (${quality.components.length} quality records; release line ${releaseLine})`,
);
