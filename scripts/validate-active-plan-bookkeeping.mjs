#!/usr/bin/env node

import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const DEFAULT_REPO_ROOT = resolve(fileURLToPath(new URL("..", import.meta.url)));
const HEADING = /^##\s+(.+?)\s*$/;
const CHECKBOX = /^\s*- \[( |x|X)\] /;

// `docs/plans/active/` is in-flight working memory, not a backlog: the cap is
// the count the last release-window review left it with, and it only moves
// down (see docs/plans/README.md § Active-plan WIP cap). At the cap, adding a
// plan means retiring one in the same change.
const ACTIVE_PLAN_CAP = 46;

export const validateRepository = repoRoot => {
  const root = resolve(repoRoot);
  const plansDir = join(root, "docs/plans/active");
  if (!existsSync(plansDir)) {
    throw new Error("missing required directory: docs/plans/active");
  }
  const files = readdirSync(plansDir)
    .filter(entry => entry.endsWith(".md"))
    .sort();
  const warnings = [];
  const errors = [];
  for (const file of files) {
    const relativePath = `docs/plans/active/${file}`;
    const lines = readFileSync(join(plansDir, file), "utf8").split("\n");
    const acceptance = [];
    const releaseChecklist = [];
    let section = null;
    for (const line of lines) {
      const heading = HEADING.exec(line);
      if (heading) {
        const name = heading[1].trim().toLowerCase();
        if (name === "acceptance") {
          section = acceptance;
        } else if (name === "release checklist") {
          section = releaseChecklist;
        } else {
          section = null;
        }
        continue;
      }
      if (section) {
        const checkbox = CHECKBOX.exec(line);
        if (checkbox) section.push(checkbox[1].toLowerCase() === "x");
      }
    }
    if (
      releaseChecklist.length > 0 &&
      releaseChecklist.some(checked => !checked)
    ) {
      errors.push(
        `${relativePath}: Release Checklist has unchecked items; a release checklist requires zero`,
      );
    }
    if (
      acceptance.length > 0 &&
      acceptance.every(checked => !checked)
    ) {
      warnings.push(relativePath);
    }
  }
  if (files.length > ACTIVE_PLAN_CAP) {
    errors.push(
      `docs/plans/active: ${files.length} active plans exceed the WIP cap of ${ACTIVE_PLAN_CAP}; retire a plan into done/INDEX.md or debt/ in the same change (docs/plans/README.md § Active-plan WIP cap)`,
    );
  }
  if (errors.length > 0) {
    throw new Error(errors.join("\n"));
  }
  return { planCount: files.length, cap: ACTIVE_PLAN_CAP, warnings };
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-active-plan-bookkeeping.mjs [--repo-root PATH]",
  );
};

const main = () => {
  let repoRoot = DEFAULT_REPO_ROOT;
  const args = process.argv.slice(2);
  for (let index = 0; index < args.length; index += 1) {
    if (args[index] === "--repo-root") {
      const value = args[index + 1];
      if (!value) {
        usage();
        process.exit(2);
      }
      repoRoot = resolve(value);
      index += 1;
    } else if (args[index] === "--help" || args[index] === "-h") {
      usage();
      process.exit(0);
    } else {
      console.error(`unknown argument: ${args[index]}`);
      usage();
      process.exit(2);
    }
  }
  try {
    const result = validateRepository(repoRoot);
    if (result.warnings.length > 0) {
      console.log(
        `active plan bookkeeping: ok (${result.planCount}/${ACTIVE_PLAN_CAP} active plans); warning: ${result.warnings.length} plan(s) have an all-unchecked Acceptance section: ${result.warnings.join(", ")}`,
      );
    } else {
      console.log(
        `active plan bookkeeping: ok (${result.planCount}/${ACTIVE_PLAN_CAP} active plans)`,
      );
    }
  } catch (error) {
    console.error(error.message);
    process.exit(1);
  }
};

if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  main();
}
