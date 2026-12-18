///|
using @build {type DesktopTarget}

///|
test "macos dev bundle components replace non-identifier characters" {
  inspect(macos_dev_bundle_component("Showcase 2"), content="Showcase-2")
  inspect(macos_dev_bundle_component("moon/UI"), content="moon-UI")
  inspect(macos_dev_bundle_component(""), content="app")
}

///|
test "macos dev bundle path stays under the build base" {
  let target : DesktopTarget = {
    platform: "macos",
    package_path: "macos_skia",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: "/tmp/demo-app",
    build_base: "/tmp/demo-workspace",
    package_path: "macos_skia",
    target,
  }
  inspect(
    macos_dev_bundle_dir(flow, "Demo"),
    content="/tmp/demo-workspace/_build/moui-run/Demo.app",
  )
}

///|
test "macos dev bundle id falls back to the product name" {
  let target : DesktopTarget = {
    platform: "macos",
    package_path: "macos_skia",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: "/tmp/moui-dev-bundle-id-test",
    build_base: "/tmp",
    package_path: "macos_skia",
    target,
  }
  inspect(
    macos_dev_bundle_id(flow, "Demo App"),
    content="dev.wzzc.moui.dev.demo-app.macos-skia",
  )
}

///|
test "macOS dev bundle plist carries manifest associations and escapes XML" {
  let manifest : @plan.ProjectManifest = {
    schema_version: 1,
    id: "demo",
    title: "Demo & <Docs>",
    module_name: "example/demo",
    moui_version: "0.10.7",
    renderer: "skia",
    platforms: ["macos"],
    bundle_id: Some("dev.example.demo"),
    file_associations: [
      {
        extension: "md",
        mime_type: "text/markdown",
        handler: "dev.example.demo",
      },
    ],
    url_schemes: [{ scheme: "moui-p2a", handler: "dev.example.demo", }],
  }
  let plist = macos_dev_bundle_info_plist(
    "Demo & <Dev>",
    "dev.example.demo.dev",
    "demo",
    Some(manifest),
  )
  assert_true(plist.contains("<key>CFBundleDocumentTypes</key>"))
  assert_true(plist.contains("<string>md</string>"))
  assert_true(plist.contains("<string>text/markdown</string>"))
  assert_true(plist.contains("Demo &amp; &lt;Docs&gt; md document"))
  assert_true(plist.contains("<key>CFBundleURLTypes</key>"))
  assert_true(plist.contains("<string>moui-p2a</string>"))
  assert_true(plist.contains("Demo &amp; &lt;Dev&gt;"))
  let empty = macos_dev_bundle_info_plist(
    "Demo",
    "dev.example.demo.dev",
    "demo",
    None,
  )
  assert_false(empty.contains("CFBundleDocumentTypes"))
  assert_false(empty.contains("CFBundleURLTypes"))
}
