#!/usr/bin/env node

import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import {
  findDefaultRootFailures,
  findRendererHorizontalFailures,
  findRendererIsolationFailures,
  findRootClosureFailures,
  importedModuleNames,
  moduleNameForSpec,
  parseWorkspaceMembers,
} from "./validate-renderer-isolation.mjs";

const withTempRoot = fn => {
  const root = mkdtempSync(join(tmpdir(), "moui-renderer-isolation-"));
  try {
    return fn(root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
};

const writeFile = (root, rel, text = "") => {
  mkdirSync(join(root, rel, ".."), { recursive: true });
  writeFileSync(join(root, rel), text);
};

const writeModule = (root, directory, name, imports = []) => {
  const lines = [`name = "${name}"`, "", "version = \"0.11.0\"", "", "import {"];
  for (const dependency of imports) lines.push(`  "${dependency}@0.11.0",`);
  lines.push("}", "");
  writeFile(root, `${directory}/moon.mod`, `${lines.join("\n")}\n`);
};

const writePackage = (root, directory, imports = []) => {
  const lines = ["import {"];
  for (const dependency of imports) lines.push(`  "${dependency}",`);
  lines.push("}", "");
  writeFile(root, `${directory}/moon.pkg`, `${lines.join("\n")}\n`);
};

const buildFixture = ({
  root,
  modules,
  routes = [],
  packageImports = {},
}) => {
  writeFile(
    root,
    "moon.work",
    `members = [\n${modules.map(module => `  "./${module.directory}",`).join("\n")}\n]\n`,
  );
  for (const module of modules) {
    writeModule(root, module.directory, module.name, module.imports ?? []);
    writePackage(root, module.directory, packageImports[module.directory] ?? []);
  }
  const releaseModules = modules.map(module => ({
    name: module.name,
    directory: module.directory,
    publication: module.name === "wzzc-dev/moui_tests" ? "internal" : "public",
    role: module.role ?? "base",
    releaseStage: "base-bindings",
  }));
  writeFile(
    root,
    "checks/release-modules.json",
    `${JSON.stringify({ schemaVersion: 1, modules: releaseModules }, null, 2)}\n`,
  );
  writeFile(
    root,
    "checks/platform-matrix.json",
    `${JSON.stringify({ schemaVersion: 1, routes }, null, 2)}\n`,
  );
};

const baseModules = () => [
  { directory: "moui", name: "wzzc-dev/moui" },
  { directory: "moui_skia_renderer", name: "wzzc-dev/moui_skia_renderer", role: "renderer" },
  { directory: "moui_wgpu_renderer", name: "wzzc-dev/moui_wgpu_renderer", role: "renderer" },
];

test("workspace and package import parsing reads module identities", () => {
  assert.deepEqual(
    parseWorkspaceMembers('members = [\n  "./moui",\n  "./moui_tests",\n]\n'),
    ["./moui", "./moui_tests"],
  );
  assert.equal(moduleNameForSpec("wzzc-dev/moui/core@0.11.0"), "wzzc-dev/moui");
  assert.deepEqual(
    importedModuleNames(
      'import {\n  "wzzc-dev/moui/core",\n  "wzzc-dev/moui_wgpu_renderer",\n}\nfor "test"',
      ["wzzc-dev/moui", "wzzc-dev/moui_wgpu_renderer"],
    ),
    [],
  );
  assert.deepEqual(
    importedModuleNames(
      'import {\n  "wzzc-dev/moui/core",\n  "wzzc-dev/moui_wgpu_renderer",\n}\n',
      ["wzzc-dev/moui", "wzzc-dev/moui_wgpu_renderer"],
    ),
    ["wzzc-dev/moui", "wzzc-dev/moui_wgpu_renderer"],
  );
});

test("root module closure rejects a transitive renderer dependency", () => {
  withTempRoot(root => {
    const modules = baseModules();
    modules.push({
      directory: "helper",
      name: "wzzc-dev/helper",
      imports: ["wzzc-dev/moui_wgpu_renderer"],
    });
    modules[0].imports = ["wzzc-dev/helper"];
    buildFixture({ root, modules });
    const failures = findRendererIsolationFailures(root);
    assert.ok(
      failures.some(
        failure =>
          failure.includes("root wzzc-dev/moui dependency closure") &&
          failure.includes("wzzc-dev/moui_wgpu_renderer") &&
          failure.includes("wzzc-dev/moui -> wzzc-dev/helper -> wzzc-dev/moui_wgpu_renderer"),
      ),
      failures.join("\n"),
    );
  });
});

test("renderer modules reject horizontal renderer dependencies", () => {
  withTempRoot(root => {
    const modules = baseModules();
    modules[1].imports = ["wzzc-dev/moui_wgpu_renderer"];
    buildFixture({ root, modules });
    const failures = findRendererIsolationFailures(root);
    assert.ok(
      failures.some(
        failure =>
          failure.includes("renderer wzzc-dev/moui_skia_renderer") &&
          failure.includes("wzzc-dev/moui_wgpu_renderer"),
      ),
      failures.join("\n"),
    );
  });
});

test("default composition roots reject WGPU and Sun package imports", () => {
  withTempRoot(root => {
    const modules = baseModules();
    modules.push(
      { directory: "examples/showcase", name: "examples/showcase" },
      {
        directory: "examples/showcase/linux_skia",
        name: "examples/showcase/linux_skia",
        role: "entrypoint",
      },
    );
    buildFixture({
      root,
      modules,
      routes: [
        {
          id: "linux-skia",
          renderer: "skia",
          showcasePackage: "examples/showcase/linux_skia",
          releaseBlocking: true,
        },
      ],
      packageImports: {
        "examples/showcase/linux_skia": [
          "wzzc-dev/moui_wgpu_renderer",
          "wzzc-dev/moui_sun_renderer",
        ],
      },
    });
    const failures = findRendererIsolationFailures(root);
    assert.ok(failures.some(failure => failure.includes("wzzc-dev/moui_wgpu_renderer")));
    assert.ok(failures.some(failure => failure.includes("wzzc-dev/moui_sun_renderer")));
    assert.ok(failures.some(failure => failure.includes("linux-skia")));
  });
});

test("test-scoped renderer imports do not fail a default root", () => {
  withTempRoot(root => {
    const modules = baseModules();
    modules.push(
      { directory: "examples/showcase", name: "examples/showcase" },
      {
        directory: "examples/showcase/linux_skia",
        name: "examples/showcase/linux_skia",
        role: "entrypoint",
      },
    );
    buildFixture({
      root,
      modules,
      routes: [
        {
          id: "linux-skia",
          renderer: "skia",
          showcasePackage: "examples/showcase/linux_skia",
          releaseBlocking: true,
        },
      ],
    });
    writeFile(
      root,
      "examples/showcase/linux_skia/moon.pkg",
      'import {\n  "wzzc-dev/moui_wgpu_renderer",\n} for "test"\n',
    );
    assert.deepEqual(findRendererIsolationFailures(root), []);
  });
});

test("focused checks report each failure independently", () => {
  withTempRoot(root => {
    const modules = baseModules();
    modules.push({ directory: "helper", name: "wzzc-dev/helper" });
    modules[0].imports = ["wzzc-dev/moui_wgpu_renderer"];
    modules[1].imports = ["wzzc-dev/moui_wgpu_renderer"];
    buildFixture({
      root,
      modules,
      routes: [
        {
          id: "linux-skia",
          renderer: "skia",
          showcasePackage: "helper",
          releaseBlocking: true,
        },
      ],
      packageImports: { helper: ["wzzc-dev/moui_wgpu_renderer"] },
    });
    const index = new Map(
      modules.map(module => [
        module.name,
        { directory: module.directory, releaseRole: module.role },
      ]),
    );
    assert.ok(findRootClosureFailures(root, index).length > 0);
    assert.ok(
      findRendererHorizontalFailures(root, index, [
        "wzzc-dev/moui_skia_renderer",
        "wzzc-dev/moui_wgpu_renderer",
      ]).length > 0,
    );
    assert.ok(
      findDefaultRootFailures(
        root,
        {
          routes: [
            {
              id: "linux-skia",
              renderer: "skia",
              showcasePackage: "helper",
              releaseBlocking: true,
            },
          ],
        },
        index,
      ).length > 0,
    );
  });
});

test("the checked-in repository passes the renderer isolation guard", () => {
  assert.deepEqual(findRendererIsolationFailures(), []);
});
