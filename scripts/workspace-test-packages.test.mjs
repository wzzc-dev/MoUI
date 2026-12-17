#!/usr/bin/env node

import assert from "node:assert/strict";
import test from "node:test";
import {
  hostPlatformTag,
  packagePlatformTags,
  selectHostPackages,
} from "./lib/workspace-test-packages.mjs";

const packages = [
  "moui/core",
  "moui/backend/linux",
  "moui/backend/macos",
  "moui/backend/ios",
  "moui/backend/windows",
  "moui/backend/android",
  "moui/backend/harmonyos",
  "moui/backend/wechat",
  "moui_text_providers/fontconfig",
  "moui_text_providers/coretext",
  "moui_text_providers/directwrite",
  "examples/showcase/linux_skia",
  "examples/showcase/macos_skia",
  "examples/showcase/windows_skia",
  "moui_tests/tester/linux_p5_l3",
  "moui_tests/tester/macos_p5_l3",
  "moui_tests/tester/windows_p5_l3",
  "moui_skia/examples/triangle_window_macos",
  "moui_skia/examples/triangle_window",
  "moui_skia/examples/text_window",
  "moui_skia",
  "tools/moui/claim_macos_gpu_promotion",
];

const manifests = new Map([
  [
    "moui_skia/examples/triangle_window",
    'import { "wzzc-dev/window/windows" }\noptions("native-stub": ["win32_gdi_stub.c"])',
  ],
  [
    "moui_skia/examples/text_window",
    'options("native-stub": ["win32_gdi_stub.c"])',
  ],
]);

test("Node and explicit host names map to package platform tags", () => {
  assert.equal(hostPlatformTag("darwin"), "macos");
  assert.equal(hostPlatformTag("linux"), "linux");
  assert.equal(hostPlatformTag("win32"), "windows");
  assert.equal(hostPlatformTag("android"), "android");
  assert.equal(hostPlatformTag("freebsd"), null);
});

test("platform tags cover path segments, package name affixes, and provider aliases", () => {
  assert.deepEqual(packagePlatformTags("moui/backend/macos"), ["macos"]);
  assert.deepEqual(packagePlatformTags("./moui\\backend\\windows/"), ["windows"]);
  assert.deepEqual(packagePlatformTags("examples/showcase/linux_skia"), ["linux"]);
  assert.deepEqual(packagePlatformTags("moui_skia/examples/triangle_window_macos"), ["macos"]);
  assert.deepEqual(packagePlatformTags("moui_tests/tester/windows_p4b_l3"), ["windows"]);
  assert.deepEqual(packagePlatformTags("moui_text_providers/coretext"), ["macos"]);
  assert.deepEqual(packagePlatformTags("moui_text_providers/coretext/subpackage"), ["macos"]);
  assert.deepEqual(packagePlatformTags("moui_text_providers/directwrite"), ["windows"]);
  assert.deepEqual(packagePlatformTags("moui_text_providers/fontconfig"), ["linux"]);
  assert.deepEqual(
    packagePlatformTags("moui_skia/examples/triangle_window", 'import { "wzzc-dev/window/windows" }'),
    ["windows"],
  );
  assert.deepEqual(
    packagePlatformTags("moui_skia/examples/text_window", 'options("native-stub": ["win32_gdi_stub.c"])'),
    ["windows"],
  );
  assert.deepEqual(packagePlatformTags("moui_skia"), []);
  assert.deepEqual(packagePlatformTags("tools/moui/claim_macos_gpu_promotion"), []);
  assert.deepEqual(
    packagePlatformTags("moui/core", 'options("native-stub": ["native_clock.c"])'),
    [],
  );
});

test("Linux selection keeps generic and Linux packages and skips every other host", () => {
  const { hostTag, selected, skipped } = selectHostPackages(packages, "linux", manifests);
  assert.equal(hostTag, "linux");
  assert.deepEqual(selected, [
    "moui/core",
    "moui/backend/linux",
    "moui_text_providers/fontconfig",
    "examples/showcase/linux_skia",
    "moui_tests/tester/linux_p5_l3",
    "moui_skia",
    "tools/moui/claim_macos_gpu_promotion",
  ]);
  assert.deepEqual(
    skipped.map(({ packagePath }) => packagePath),
    [
      "moui/backend/macos",
      "moui/backend/ios",
      "moui/backend/windows",
      "moui/backend/android",
      "moui/backend/harmonyos",
      "moui/backend/wechat",
      "moui_text_providers/coretext",
      "moui_text_providers/directwrite",
      "examples/showcase/macos_skia",
      "examples/showcase/windows_skia",
      "moui_tests/tester/macos_p5_l3",
      "moui_tests/tester/windows_p5_l3",
      "moui_skia/examples/triangle_window_macos",
      "moui_skia/examples/triangle_window",
      "moui_skia/examples/text_window",
    ],
  );
});

test("macOS selection keeps Darwin packages but still drops mobile-only packages", () => {
  const { hostTag, selected, skipped } = selectHostPackages(packages, "darwin", manifests);
  assert.equal(hostTag, "macos");
  assert.deepEqual(selected, [
    "moui/core",
    "moui/backend/macos",
    "moui_text_providers/coretext",
    "examples/showcase/macos_skia",
    "moui_tests/tester/macos_p5_l3",
    "moui_skia/examples/triangle_window_macos",
    "moui_skia",
    "tools/moui/claim_macos_gpu_promotion",
  ]);
  assert(skipped.some(({ packagePath }) => packagePath === "moui/backend/ios"));
  assert(skipped.some(({ packagePath }) => packagePath === "moui/backend/android"));
  assert(skipped.some(({ packagePath }) => packagePath === "moui/backend/harmonyos"));
  assert(skipped.some(({ packagePath }) => packagePath === "moui/backend/wechat"));
});

test("Windows selection keeps Windows packages and skips Linux and Darwin", () => {
  const { hostTag, selected } = selectHostPackages(packages, "win32", manifests);
  assert.equal(hostTag, "windows");
  assert.deepEqual(selected, [
    "moui/core",
    "moui/backend/windows",
    "moui_text_providers/directwrite",
    "examples/showcase/windows_skia",
    "moui_tests/tester/windows_p5_l3",
    "moui_skia/examples/triangle_window",
    "moui_skia/examples/text_window",
    "moui_skia",
    "tools/moui/claim_macos_gpu_promotion",
  ]);
});

test("a mobile host keeps only packages for that mobile target plus generic packages", () => {
  const { selected } = selectHostPackages(packages, "android", manifests);
  assert.deepEqual(selected, [
    "moui/core",
    "moui/backend/android",
    "moui_skia",
    "tools/moui/claim_macos_gpu_promotion",
  ]);
});
