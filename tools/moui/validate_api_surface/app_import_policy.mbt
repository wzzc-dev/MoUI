///|
fn runtime_consumer_roots() -> Array[String] {
  [
    "benchmarks", "examples", "moui/backend", "moui_tests", "moui/views", "moui_devtools",
    "website",
  ]
}

///|
fn backend_runtime_interface_paths() -> Array[String] {
  [
    "moui/backend/pkg.generated.mbti", "moui/backend/web/pkg.generated.mbti", "moui/backend/macos/pkg.generated.mbti",
    "moui/backend/windows/pkg.generated.mbti", "moui/backend/linux/pkg.generated.mbti",
    "moui/backend/android/pkg.generated.mbti", "moui/backend/ios/pkg.generated.mbti",
    "moui/backend/harmonyos/pkg.generated.mbti",
  ]
}

///|
fn max_shared_app_runtime_imports() -> Int32 {
  0
}

///|
fn max_shared_app_core_imports() -> Int32 {
  20
}

///|
/// Post-domain-sugar refactor, `@core` is a first-class shared-app dependency;
/// this list is retained only for tests that assert the guard still tracks paths.
/// MoMark (the `examples/momark` submodule) is the reference rich text editing
/// kernel consumer: its editor reads `@core` text editing primitives and the
/// paragraph layout contract directly, matching the framework pieces listed in
/// docs/markdown-editor.md.
fn allowed_shared_app_core_imports() -> Array[String] {
  [
    "examples/browser/app/moon.pkg", "examples/mo_workbench/app/moon.pkg", "examples/pdf_workbench/app/moon.pkg",
    "examples/showcase/app/moon.pkg", "website/app/moon.pkg",
    // Chrome demo (issue #25/#24 runtime evidence): the app exists to declare
    // `CursorStyle`/`CursorIcon` — core cursor vocabulary — and to read
    // `WindowControlSource` observed state, so it consumes `wzzc-dev/moui/core`
    // directly by design, like the rich-text kernel consumers above.
     "examples/chrome_demo/app/moon.pkg",
    // Terminal example: the cell grid must equal the renderer's measured
    // monospace advance, so the app consumes `@core.TextSystem` /
    // `TextLayoutInput` (the text-measurement kernel) directly; a 0.6em
    // estimate drifts one cell by column 29 and misplaces the thin cursor.
     "examples/terminal/app/moon.pkg",
  ]
}

///|
/// Shared apps are pure TEA packages. Runtime, host wire protocol, renderer,
/// and concrete backend imports belong in composition or integration packages.
fn allowed_shared_app_runtime_imports() -> Array[String] {
  []
}
