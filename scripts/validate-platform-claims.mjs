#!/usr/bin/env node

import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const DEFAULT_REPO_ROOT = resolve(fileURLToPath(new URL("..", import.meta.url)));

const HISTORICAL_PREFIXES = [
  "docs/plans/",
  "docs/decisions/",
  "docs/releases/",
  "docs/release-notes/",
  "docs/ai-sessions/",
  "docs/rfcs/",
];

const FORBIDDEN_ROUTE_LABELS = new Map([
  [
    "metal-direct",
    "experimental moui_metal_renderer provider; the macOS product route is skia-hybrid on metal-gpu",
  ],
  [
    "vulkan-wayland-direct",
    "not a product route label; the Linux product route is skia-hybrid on vulkan-gpu",
  ],
  [
    "d3d12-direct",
    "not a product route label; the Windows product route is skia-hybrid on direct3d-gpu",
  ],
]);

const ALLOWED_CONTEXT =
  /(experimental|not claimed|no product commitment|separate (?:renderer|item|route)|seven-gate|moui_metal_renderer|direct host-GPU|parked|does not|is not|not the product|retired|historical|non-product)/i;

const isHistorical = path =>
  HISTORICAL_PREFIXES.some(prefix => path.startsWith(prefix));

const walkMarkdown = (root, directory) => {
  const files = [];
  for (const entry of readdirSync(directory, { withFileTypes: true })) {
    const path = join(directory, entry.name);
    if (entry.isDirectory()) {
      files.push(...walkMarkdown(root, path));
    } else if (entry.isFile() && entry.name.endsWith(".md")) {
      files.push(relative(root, path).split("\\").join("/"));
    }
  }
  return files;
};

export const validateRepository = repoRoot => {
  const root = resolve(repoRoot);
  const docsRoot = join(root, "docs");
  if (!existsSync(docsRoot)) {
    throw new Error("missing required directory: docs");
  }
  const files = walkMarkdown(root, docsRoot)
    .filter(path => !isHistorical(path))
    .sort();
  const errors = [];
  for (const relativePath of files) {
    const lines = readFileSync(join(root, relativePath), "utf8").split("\n");
    for (let index = 0; index < lines.length; index += 1) {
      const line = lines[index];
      for (const [label, explanation] of FORBIDDEN_ROUTE_LABELS) {
        if (!line.includes(label)) continue;
        if (ALLOWED_CONTEXT.test(line)) continue;
        errors.push(
          `${relativePath}:${index + 1}: "${label}" is presented as a product/actual route without negation or experimental context (${explanation})`,
        );
      }
    }
  }
  if (errors.length > 0) {
    throw new Error(errors.join("\n"));
  }
  return { documentCount: files.length };
};

const usage = () => {
  console.error(
    "Usage: node scripts/validate-platform-claims.mjs [--repo-root PATH]",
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
    console.log(
      `platform claims: ok (${result.documentCount} live docs scanned)`,
    );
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
