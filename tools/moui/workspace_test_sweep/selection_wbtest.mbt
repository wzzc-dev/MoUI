// White-box tests for the pure workspace host-selection contract. These port
// the six Node tests from PR #159 and pin the path, manifest, and stub edges
// the runner relies on.

///|
fn workspace_package(path : String) -> WorkspacePackage {
  { path, manifest: "", }
}

///|
fn package_with_manifest(path : String, manifest : String) -> WorkspacePackage {
  { path, manifest, }
}

///|
test "Node and explicit host names map to package platform tags" {
  assert_eq(host_platform_tag("darwin"), Some("macos"))
  assert_eq(host_platform_tag("linux"), Some("linux"))
  assert_eq(host_platform_tag("win32"), Some("windows"))
  assert_eq(host_platform_tag("android"), Some("android"))
  assert_eq(host_platform_tag("freebsd"), None)
  assert_eq(host_platform_tag("unknown"), None)
}

///|
test "platform tags cover path segments, package name affixes, and provider aliases" {
  assert_eq(package_platform_tags("moui/backend/macos"), ["macos"])
  assert_eq(package_platform_tags("./moui\\backend\\windows/"), ["windows"])
  assert_eq(package_platform_tags("examples/showcase/linux_skia"), ["linux"])
  assert_eq(package_platform_tags("moui_skia/examples/triangle_window_macos"), [
    "macos",
  ])
  assert_eq(package_platform_tags("moui_tests/tester/windows_p4b_l3"), [
    "windows",
  ])
  assert_eq(package_platform_tags("moui_text_providers/coretext"), ["macos"])
  assert_eq(package_platform_tags("moui_text_providers/coretext/subpackage"), [
    "macos",
  ])
  assert_eq(package_platform_tags("moui_text_providers/directwrite"), [
    "windows",
  ])
  assert_eq(package_platform_tags("moui_text_providers/fontconfig"), ["linux"])
  assert_eq(
    package_platform_tags(
      "moui_skia/examples/triangle_window",
      manifest_text="import { \"wzzc-dev/window/windows\" }",
    ),
    ["windows"],
  )
  assert_eq(
    package_platform_tags(
      "moui_skia/examples/text_window",
      manifest_text="options(\"native-stub\": [\"win32_gdi_stub.c\"])",
    ),
    ["windows"],
  )
  assert_eq(package_platform_tags("moui_skia"), [])
  assert_eq(package_platform_tags("tools/moui/claim_macos_gpu_promotion"), [])
  assert_eq(
    package_platform_tags(
      "moui/core",
      manifest_text="options(\"native-stub\": [\"native_clock.c\"])",
    ),
    [],
  )
}

///|
test "manifest platform imports and native stubs respect token boundaries" {
  assert_eq(
    package_platform_tags(
      "pkg",
      manifest_text="import { \"xmoui/backend/linux\" }",
    ),
    [],
  )
  assert_eq(
    package_platform_tags(
      "pkg",
      manifest_text="import { \"moui/backend/linux2\" }",
    ),
    [],
  )
  assert_eq(
    package_platform_tags(
      "pkg",
      manifest_text="import { \"moui/backend/linux-native\" }",
    ),
    ["linux"],
  )
  assert_eq(
    package_platform_tags(
      "pkg",
      manifest_text="import { \"wzzc-dev/window/win32\" }",
    ),
    [],
  )
  assert_eq(
    package_platform_tags(
      "pkg",
      manifest_text="import { \"wzzc-dev/moui_3d/backend/macos\" }",
    ),
    ["macos"],
  )
  assert_eq(
    package_platform_tags(
      "pkg",
      manifest_text="options(\"native-stub\": [\"windows_gdi_stub.c\", \"win32_other.mm\", \"notwindows_stub.c\", \"windows_stub.txt\"])",
    ),
    ["windows"],
  )
  assert_eq(
    package_platform_tags(
      "pkg",
      manifest_text="note = \"nested 'macos_foo.c' value\"",
    ),
    ["macos"],
  )
  assert_eq(
    package_platform_tags(
      "pkg",
      manifest_text="import { \"wzzc-dev/window/linux\" } options(\"native-stub\": [\"macos_foo.mbt\"])",
    ),
    ["linux", "macos"],
  )
}

///|
test "Linux selection keeps generic and Linux packages and skips every other host" {
  let packages = [
    workspace_package("moui/core"),
    workspace_package("moui/backend/linux"),
    workspace_package("moui/backend/macos"),
    workspace_package("moui/backend/ios"),
    workspace_package("moui/backend/windows"),
    workspace_package("moui/backend/android"),
    workspace_package("moui/backend/harmonyos"),
    workspace_package("moui/backend/wechat"),
    workspace_package("moui_text_providers/fontconfig"),
    workspace_package("moui_text_providers/coretext"),
    workspace_package("moui_text_providers/directwrite"),
    workspace_package("examples/showcase/linux_skia"),
    workspace_package("examples/showcase/macos_skia"),
    workspace_package("examples/showcase/windows_skia"),
    workspace_package("moui_tests/tester/linux_p5_l3"),
    workspace_package("moui_tests/tester/macos_p5_l3"),
    workspace_package("moui_tests/tester/windows_p5_l3"),
    workspace_package("moui_skia/examples/triangle_window_macos"),
    package_with_manifest(
      "moui_skia/examples/triangle_window", "import { \"wzzc-dev/window/windows\" }\noptions(\"native-stub\": [\"win32_gdi_stub.c\"])",
    ),
    package_with_manifest(
      "moui_skia/examples/text_window", "options(\"native-stub\": [\"win32_gdi_stub.c\"])",
    ),
    workspace_package("moui_skia"),
    workspace_package("tools/moui/claim_macos_gpu_promotion"),
  ]
  let selection = select_host_packages(packages, "linux")
  assert_eq(selection.host_tag, Some("linux"))
  assert_eq(selection.selected, [
    "moui/core", "moui/backend/linux", "moui_text_providers/fontconfig", "examples/showcase/linux_skia",
    "moui_tests/tester/linux_p5_l3", "moui_skia", "tools/moui/claim_macos_gpu_promotion",
  ])
  assert_eq(selection.skipped.map(entry => entry.package_path), [
    "moui/backend/macos", "moui/backend/ios", "moui/backend/windows", "moui/backend/android",
    "moui/backend/harmonyos", "moui/backend/wechat", "moui_text_providers/coretext",
    "moui_text_providers/directwrite", "examples/showcase/macos_skia", "examples/showcase/windows_skia",
    "moui_tests/tester/macos_p5_l3", "moui_tests/tester/windows_p5_l3", "moui_skia/examples/triangle_window_macos",
    "moui_skia/examples/triangle_window", "moui_skia/examples/text_window",
  ])
}

///|
test "macOS selection keeps Darwin packages but still drops mobile-only packages" {
  let packages = [
    workspace_package("moui/core"),
    workspace_package("moui/backend/macos"),
    workspace_package("moui/backend/ios"),
    workspace_package("moui/backend/android"),
    workspace_package("moui/backend/harmonyos"),
    workspace_package("moui/backend/wechat"),
    workspace_package("moui_text_providers/coretext"),
    workspace_package("examples/showcase/macos_skia"),
    workspace_package("moui_tests/tester/macos_p5_l3"),
    workspace_package("moui_skia/examples/triangle_window_macos"),
    package_with_manifest(
      "moui_skia/examples/triangle_window", "import { \"wzzc-dev/window/windows\" }",
    ),
    workspace_package("moui_skia"),
    workspace_package("tools/moui/claim_macos_gpu_promotion"),
  ]
  let selection = select_host_packages(packages, "darwin")
  assert_eq(selection.host_tag, Some("macos"))
  assert_eq(selection.selected, [
    "moui/core", "moui/backend/macos", "moui_text_providers/coretext", "examples/showcase/macos_skia",
    "moui_tests/tester/macos_p5_l3", "moui_skia/examples/triangle_window_macos",
    "moui_skia", "tools/moui/claim_macos_gpu_promotion",
  ])
  assert_true(
    selection.skipped.any(entry => entry.package_path == "moui/backend/ios"),
  )
  assert_true(
    selection.skipped.any(entry => entry.package_path == "moui/backend/android"),
  )
  assert_true(
    selection.skipped.any(entry => {
      entry.package_path == "moui/backend/harmonyos"
    }),
  )
  assert_true(
    selection.skipped.any(entry => entry.package_path == "moui/backend/wechat"),
  )
}

///|
test "Windows selection keeps Windows packages and skips Linux and Darwin" {
  let packages = [
    workspace_package("moui/core"),
    workspace_package("moui/backend/linux"),
    workspace_package("moui/backend/macos"),
    workspace_package("moui/backend/windows"),
    workspace_package("moui_text_providers/fontconfig"),
    workspace_package("moui_text_providers/coretext"),
    workspace_package("moui_text_providers/directwrite"),
    workspace_package("examples/showcase/linux_skia"),
    workspace_package("examples/showcase/windows_skia"),
    workspace_package("moui_tests/tester/windows_p5_l3"),
    workspace_package("moui_skia/examples/triangle_window_macos"),
    package_with_manifest(
      "moui_skia/examples/triangle_window", "import { \"wzzc-dev/window/windows\" }",
    ),
    package_with_manifest(
      "moui_skia/examples/text_window", "options(\"native-stub\": [\"win32_gdi_stub.c\"])",
    ),
    workspace_package("moui_skia"),
    workspace_package("tools/moui/claim_macos_gpu_promotion"),
  ]
  let selection = select_host_packages(packages, "win32")
  assert_eq(selection.host_tag, Some("windows"))
  assert_eq(selection.selected, [
    "moui/core", "moui/backend/windows", "moui_text_providers/directwrite", "examples/showcase/windows_skia",
    "moui_tests/tester/windows_p5_l3", "moui_skia/examples/triangle_window", "moui_skia/examples/text_window",
    "moui_skia", "tools/moui/claim_macos_gpu_promotion",
  ])
}

///|
test "a mobile host keeps only packages for that mobile target plus generic packages" {
  let packages = [
    workspace_package("moui/core"),
    workspace_package("moui/backend/linux"),
    workspace_package("moui/backend/macos"),
    workspace_package("moui/backend/android"),
    workspace_package("moui/backend/ios"),
    workspace_package("moui/backend/harmonyos"),
    workspace_package("moui/backend/wechat"),
    workspace_package("moui_skia"),
  ]
  let selection = select_host_packages(packages, "android")
  assert_eq(selection.selected, [
    "moui/core", "moui/backend/android", "moui_skia",
  ])
  assert_eq(selection.skipped.length(), 5)
  assert_true(
    selection.skipped.any(entry => entry.package_path == "moui/backend/ios"),
  )
}
