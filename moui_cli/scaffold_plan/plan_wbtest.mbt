///|
fn test_project_options(
  platforms : Array[String],
  bundle_id~ : String? = None,
  template~ : String = "counter",
  renderer~ : String = "skia",
) -> ProjectOptions {
  {
    target: "unused",
    id: "sample_app",
    module_name: "example/sample_app",
    title: "Sample App",
    moui_version: default_moui_dependency_version,
    moui_skia_renderer_version: default_moui_skia_renderer_dependency_version,
    renderer,
    template,
    platforms,
    bundle_id,
  }
}

///|
fn test_planned_text(files : Array[PlannedFile], path : String) -> String raise {
  for file in files {
    if file.path == path {
      return @utf8.decode(file.bytes) catch {
        _ => fail("planned file is not valid UTF-8: " + path)
      }
    }
  }
  fail("planned file not found: " + path)
}

///|
test "default platforms include Web and the current desktop host" {
  inspect(default_platforms(Macos).join(","), content="web,macos")
  inspect(default_platforms(Windows).join(","), content="web,windows")
  inspect(default_platforms(Linux).join(","), content="web,linux")
  inspect(default_platforms(Unknown).join(","), content="web")
}

///|
test "explicit platforms are additive and normalized in canonical order" {
  match normalize_platforms(Macos, ["windows", "ANDROID", "web"]) {
    Ok(platforms) =>
      inspect(platforms.join(","), content="web,macos,windows,android")
    Err(message) => fail(message)
  }
  match normalize_platforms(Unknown, ["all"]) {
    Ok(platforms) =>
      inspect(
        platforms.join(","),
        content="web,macos,windows,linux,android,ios,harmonyos",
      )
    Err(message) => fail(message)
  }
  inspect(normalize_platforms(Linux, ["plan9"]) is Err(_), content="true")
}

///|
test "hello template emits greet app instead of counter" {
  match
    build_project_file_plan(
      test_project_options(["web"], template="hello"),
      "0.0.0-test",
    ) {
    Ok(files) => {
      let app = test_planned_text(files, "app/app.mbt")
      assert_true(app.contains("Say hello"))
      assert_true(app.contains("Greet"))
      assert_true(!app.contains("Increment"))
      assert_true(app.contains("program_with_environment"))
      assert_true(app.contains("@services.AppEnvironment"))
      let test_src = test_planned_text(files, "app/app_test.mbt")
      assert_true(test_src.contains("hello greet flips greeted"))
      let root_mod = test_planned_text(files, "moon.mod")
      assert_true(
        root_mod.contains(
          "wzzc-dev/moui_web_renderer@" +
          default_web_renderer_dependency_version,
        ),
      )
      assert_false(root_mod.contains("wzzc-dev/moui_skia_renderer"))
    }
    Err(message) => fail(message)
  }
}

///|
test "generated project includes a local dev entrypoint" {
  let files = match
    build_project_file_plan(test_project_options(["web"]), "0.0.0-test") {
    Ok(files) => files
    Err(message) => fail(message)
  }
  let dev = test_planned_text(files, ".moui/dev.mjs")
  assert_true(dev.contains("MOUI_DEV_STATE_FILE"))
  assert_true(dev.contains("__moui/status"))
}

///|
test "generated dev runner sends Content-Type for static assets" {
  let files = match
    build_project_file_plan(test_project_options(["web"]), "0.0.0-test") {
    Ok(files) => files
    Err(message) => fail(message)
  }
  let dev = test_planned_text(files, ".moui/dev.mjs")
  // The static-file branch must send a JavaScript MIME type for .js/.mjs
  // (browsers refuse to execute ES modules without one), application/wasm
  // for .wasm, and text/css / application/json for the other asset types,
  // falling back to application/octet-stream for unknown extensions.
  assert_true(dev.contains("const types = { \".wasm\": \"application/wasm\""))
  assert_true(
    dev.contains("types[path.extname(file)] || \"application/octet-stream\""),
  )
  assert_true(dev.contains("\".wasm\": \"application/wasm\""))
  assert_true(dev.contains("\".js\": \"text/javascript\""))
  assert_true(dev.contains("\".mjs\": \"text/javascript\""))
  assert_true(dev.contains("\".css\": \"text/css\""))
  assert_true(dev.contains("\".json\": \"application/json\""))
  assert_true(dev.contains("\"application/octet-stream\""))
  assert_true(dev.contains("\"cache-control\", \"no-store\""))
  // HTML behavior is unchanged: client.js injection and the HTML MIME type.
  assert_true(dev.contains("<head><script src=\"/__moui/client.js\"></script>"))
  assert_true(dev.contains("\"text/html; charset=utf-8\""))
  // Special routes keep their own headers.
  assert_true(dev.contains("\"/__moui/client.js\""))
  assert_true(dev.contains("\"/__moui/status\""))
  assert_true(dev.contains("\"/__moui/devtools.json\""))
}

///|
test "project names and validation reject unsafe identifiers" {
  inspect(
    project_id_from_path("/tmp/123 Hello-app"),
    content="app_123_hello_app",
  )
  inspect(product_name("sample_app"), content="SampleApp")
  inspect(
    validate_project_options(test_project_options(["web"])) is Ok(_),
    content="true",
  )
  let mobile_without_bundle = test_project_options(["web", "android"])
  inspect(
    validate_project_options(mobile_without_bundle) is Err(_),
    content="true",
  )
  let bad_module = {
    ..test_project_options(["web"]),
    module_name: "missing-owner",
  }
  inspect(validate_project_options(bad_module) is Err(_), content="true")
  let bad_renderer = { ..test_project_options(["web"]), renderer: "metal", }
  match validate_project_options(bad_renderer) {
    Err(message) =>
      assert_true(message.contains("renderer must be skia or sun"))
    Ok(_) => fail("expected an unknown renderer to be rejected")
  }
}

///|
test "default macOS project file plan is exact" {
  let files = match
    build_project_file_plan(
      test_project_options(["web", "macos"]),
      "0.0.0-test",
    ) {
    Ok(files) => files
    Err(message) => fail(message)
  }
  inspect(
    files.map(file => file.path).join("\n"),
    content=(
      #|.gitignore
      #|.moui/dev.mjs
      #|README.md
      #|app/app.mbt
      #|app/app_test.mbt
      #|app/moon.pkg
      #|macos_skia/main.mbt
      #|macos_skia/moon.pkg
      #|moon.mod
      #|moon.work
      #|moui.project.json
      #|web_wasm/index.html
      #|web_wasm/main.mbt
      #|web_wasm/moon.pkg
    ),
  )
  inspect(
    test_planned_text(files, "moon.work"),
    content=(
      #|members = [
      #|  ".",
      #|]
      #|
    ),
  )
  let expected_manifest = [
    "{",
    "  \"schemaVersion\": 1,",
    "  \"id\": \"sample_app\",",
    "  \"title\": \"Sample App\",",
    "  \"module\": \"example/sample_app\",",
    "  \"mouiVersion\": \"" + default_moui_dependency_version + "\",",
    "  \"renderer\": \"skia\",",
    "  \"platforms\": [",
    "    \"web\",",
    "    \"macos\"",
    "  ],",
    "  \"fileAssociations\": [],",
    "  \"urlSchemes\": []",
    "}",
    "",
  ].join("\n")
  inspect(
    test_planned_text(files, "moui.project.json"),
    content=expected_manifest,
  )
  let root_mod = test_planned_text(files, "moon.mod")
  assert_true(
    root_mod.contains("wzzc-dev/moui@" + default_moui_dependency_version),
  )
  assert_true(
    root_mod.contains(
      "wzzc-dev/moui_web_renderer@" + default_web_renderer_dependency_version,
    ),
  )
  assert_true(
    root_mod.contains(
      "wzzc-dev/moui_skia_renderer@" +
      default_moui_skia_renderer_dependency_version,
    ),
  )
  assert_false(root_mod.contains("wzzc-dev/moui_sun_renderer"))
  assert_true(root_mod.contains("preferred_target = \"native\""))
  let web_pkg = test_planned_text(files, "web_wasm/moon.pkg")
  assert_true(web_pkg.contains("wzzc-dev/moui_web_renderer"))
  assert_true(web_pkg.contains("@webgpu_adapter"))
  assert_true(web_pkg.contains("wzzc-dev/moui/services"))
  assert_true(web_pkg.contains("pkgtype(kind: \"foreign_library\")"))
  let web_main = test_planned_text(files, "web_wasm/main.mbt")
  assert_true(web_main.contains("@apphost.run_app"))
  assert_true(web_main.contains(".render_all(@webgpu_adapter.from_env())"))
  assert_true(web_main.contains("@services.RouteSource::new()"))
  assert_true(web_main.contains("@app.program_with_environment("))
  assert_true(web_main.contains("@web.app_environment(routes~)"))
  assert_true(
    web_main.contains("@web.WebAppOptions::new(route_source=Some(routes))"),
  )
  assert_true(
    web_main.contains("#export_name(\"web_complete_async_file_open_text\")"),
  )
  assert_true(
    web_main.contains("#export_name(\"web_complete_async_text_file_read\")"),
  )
  assert_true(
    web_main.contains("#export_name(\"web_complete_async_text_file_write\")"),
  )
  assert_true(web_main.contains("#export_name(\"web_dispatch_pointer_input\")"))
  assert_true(web_main.contains("pub fn web_dispatch_pointer_input"))
  // The generated project's moon.mod pins default_moui_dependency_version and
  // its browser_runtime.js comes from that same registry package. The 0.3
  // Web pointer ABI carries pointer_id + pressure (10 args); a generated shim
  // that still forwards only 8 fails `moon build --target wasm-gc` with
  // "requires 10 arguments, but is given 8". Keep the shim, the default pin,
  // and this assertion on the same release line.
  assert_true(web_main.contains("pointer_id : Int"))
  assert_true(web_main.contains("pressure : Double"))
  assert_true(
    web_main.contains("button,\n    modifiers,\n    pointer_id,\n    pressure,"),
  )
  assert_false(web_main.contains("@web.run_app"))
  let html = test_planned_text(files, "web_wasm/index.html")
  inspect(
    html.contains("../_build/wasm-gc/debug/build/web_wasm/web_wasm.wasm"),
    content="true",
  )
  inspect(html.contains("build/example/sample_app/web_wasm"), content="false")
  let desktop_pkg = test_planned_text(files, "macos_skia/moon.pkg")
  let desktop_main = test_planned_text(files, "macos_skia/main.mbt")
  assert_true(desktop_pkg.contains("wzzc-dev/moui/backend/macos"))
  assert_true(
    desktop_pkg.contains("  \"wzzc-dev/moui_skia_renderer\" @render_skia,"),
  )
  assert_true(desktop_pkg.contains("wzzc-dev/moui/runtime"))
  assert_true(desktop_pkg.contains("wzzc-dev/moui/apphost"))
  assert_false(desktop_pkg.contains("wzzc-dev/moui/backend/macos/"))
  assert_true(desktop_main.contains("fn main {"))
  assert_true(desktop_main.contains("@platform_host.app_environment()"))
  assert_true(
    desktop_main.contains("@app.program_with_environment(environment)"),
  )
  assert_true(desktop_main.contains("@apphost.run_app"))
  assert_true(
    desktop_main.contains(
      ".render_all(@render_skia.from_env(platform=@render_skia.NativeGpuPlatform::MacOS))",
    ),
  )
  assert_true(desktop_main.contains(".backend(@platform_host.entry())"))
  let app_pkg = test_planned_text(files, "app/moon.pkg")
  assert_true(app_pkg.contains("wzzc-dev/moui/services"))
  let app = test_planned_text(files, "app/app.mbt")
  assert_true(app.contains("program_with_environment"))
  assert_true(app.contains("@moui.Program::new_with_environment"))
  assert_true(app.contains("_environment : @services.AppEnvironment"))
  let app_test = test_planned_text(files, "app/app_test.mbt")
  assert_true(app_test.contains("@services.AppEnvironment::new()"))
  let readme = test_planned_text(files, "README.md")
  assert_true(readme.contains("Milky2018/xml@0.6.0"))
  assert_true(readme.contains("moonbitlang/core/json"))
  assert_true(readme.contains("wzzc-dev/moui_richtext@"))
  assert_true(readme.contains("wzzc-dev/moui_i18n@"))
  assert_true(readme.contains("wzzc-dev/moui/services"))
  assert_true(readme.contains("program_with_environment"))
  assert_true(readme.contains("Embedded mobile entrypoints"))
  assert_true(readme.contains("@services.RouteSource::new()"))
  assert_true(readme.contains("web_complete_async_file_open_text"))
  assert_true(readme.contains("frame(..., height=viewport_height)"))
  assert_true(readme.contains("virtual_list"))
  assert_true(readme.contains("searchbar"))
  assert_true(readme.contains("moui dev --once --json"))
  assert_true(readme.contains("moui verify"))
}

///|
test "sun scaffold emits only the sun provider and renderer startup" {
  let files = match
    build_project_file_plan(
      test_project_options(["web", "linux"], renderer="sun"),
      "0.0.0-test",
    ) {
    Ok(files) => files
    Err(message) => fail(message)
  }
  let paths : Array[String] = []
  for file in files {
    paths.push(file.path)
  }
  assert_true(paths.contains("linux_sun/main.mbt"))
  assert_true(paths.contains("linux_sun/moon.pkg"))
  assert_false(paths.contains("linux_skia/main.mbt"))
  let root_mod = test_planned_text(files, "moon.mod")
  assert_true(
    root_mod.contains(
      "wzzc-dev/moui_sun_renderer@" +
      default_moui_sun_renderer_dependency_version,
    ),
  )
  assert_true(
    root_mod.contains(
      "wzzc-dev/moui_web_renderer@" + default_web_renderer_dependency_version,
    ),
  )
  assert_false(root_mod.contains("wzzc-dev/moui_skia_renderer"))
  let desktop_pkg = test_planned_text(files, "linux_sun/moon.pkg")
  assert_true(
    desktop_pkg.contains("  \"wzzc-dev/moui_sun_renderer\" @render_sun,"),
  )
  assert_true(desktop_pkg.contains("@render_sun"))
  assert_false(desktop_pkg.contains("@render_skia"))
  let desktop_main = test_planned_text(files, "linux_sun/main.mbt")
  assert_true(desktop_main.contains(".render(@render_sun.raster())"))
  assert_false(desktop_main.contains("@render_skia"))
  assert_false(desktop_main.contains(".render_all("))
  let manifest = test_planned_text(files, "moui.project.json")
  assert_true(manifest.contains("\"renderer\": \"sun\""))
  let readme = test_planned_text(files, "README.md")
  assert_true(readme.contains("Selected renderer: `sun`"))
  assert_true(readme.contains("moon run linux_sun --target native"))
}

///|
test "sun scaffold rejects mobile platforms without skia fallback" {
  match
    build_project_file_plan(
      test_project_options(
        ["web", "android"],
        bundle_id=Some("dev.example.sample"),
        renderer="sun",
      ),
      "0.0.0-test",
    ) {
    Err(message) => {
      assert_true(message.contains("renderer sun"))
      assert_true(message.contains("no fallback to skia"))
    }
    Ok(_) => fail("expected sun + mobile to fail closed")
  }
}

///|
test "mobile config contains window-hosted platform defaults" {
  let options = test_project_options(
    ["web", "android", "ios", "harmonyos"],
    bundle_id=Some("dev.example.sample"),
  )
  let files = match build_project_file_plan(options, "0.0.0-test") {
    Ok(files) => files
    Err(message) => fail(message)
  }
  let mobile = test_planned_text(files, "moui.mobile.json")
  let root_mod = test_planned_text(files, "moon.mod")
  inspect(
    root_mod.contains(
      "wzzc-dev/moui_skia_renderer@" +
      default_moui_skia_renderer_dependency_version,
    ),
    content="true",
  )
  inspect(
    root_mod.contains(
      "wzzc-dev/moui_web_renderer@" + default_web_renderer_dependency_version,
    ),
    content="true",
  )
  for platform in ["android", "ios", "harmonyos"] {
    let package_text = test_planned_text(
      files,
      platform + "_window_hosted/moon.pkg",
    )
    let main_text = test_planned_text(
      files,
      platform + "_window_hosted/main.mbt",
    )
    inspect(package_text.contains("wzzc-dev/moui/runtime"), content="true")
    inspect(package_text.contains("wzzc-dev/moui/apphost"), content="true")
    inspect(
      package_text.contains("wzzc-dev/moui/backend/" + platform),
      content="true",
    )
    inspect(
      package_text.contains("wzzc-dev/moui_skia_renderer"),
      content="true",
    )
    inspect(
      package_text.contains("wzzc-dev/moui/backend/" + platform + "/"),
      content="false",
    )
    inspect(main_text.contains("@apphost.run_app"), content="true")
    inspect(
      main_text.contains("@platform_host.app_environment()"),
      content="true",
    )
    inspect(
      main_text.contains("@app.program_with_environment(environment)"),
      content="true",
    )
    inspect(
      main_text.contains(".render_all(@render_skia.from_env(platform="),
      content="true",
    )
    inspect(
      main_text.contains(".backend(@platform_host.entry())"),
      content="true",
    )
  }
  let parsed = @json.parse(mobile) catch {
    _ => fail("generated moui.mobile.json must parse")
  }
  guard parsed is Object(root) else {
    fail("generated moui.mobile.json must be an object")
  }
  inspect(
    root.get("schemaVersion") is Some(Number(1.0, repr=_)),
    content="true",
  )
  inspect(root.get("appPackage") is Some(String("app")), content="true")
  guard root.get("android") is Some(Object(android)) else {
    fail("missing Android defaults")
  }
  inspect(android.get("minSdk") is Some(Number(23.0, repr=_)), content="true")
  guard root.get("ios") is Some(Object(ios)) else {
    fail("missing iOS defaults")
  }
  inspect(ios.get("deploymentTarget") is Some(String("15.0")), content="true")
  guard root.get("harmonyos") is Some(Object(harmonyos)) else {
    fail("missing HarmonyOS defaults")
  }
  inspect(
    harmonyos.get("compatibleSdkVersion") is Some(Number(20.0, repr=_)),
    content="true",
  )
}

///|
test "project manifest parser rejects unsupported and duplicate platforms" {
  let unsupported = test_project_options(["web"])
  let unsupported_manifest : ProjectManifest = {
    schema_version: 1,
    id: unsupported.id,
    title: unsupported.title,
    module_name: unsupported.module_name,
    moui_version: unsupported.moui_version,
    renderer: "skia",
    platforms: ["web", "plan9"],
    bundle_id: None,
    file_associations: [],
    url_schemes: [],
  }
  inspect(
    parse_project_manifest(unsupported_manifest.to_json_text()) is Err(_),
    content="true",
  )
  let duplicate_manifest = {
    ..unsupported_manifest,
    platforms: ["web", "web"],
  }
  inspect(
    parse_project_manifest(duplicate_manifest.to_json_text()) is Err(_),
    content="true",
  )
}

///|
test "project manifest parses optional file associations and URL schemes" {
  let text =
    #|{
    #|  "schemaVersion": 1,
    #|  "id": "demo",
    #|  "title": "Demo",
    #|  "module": "example/demo",
    #|  "mouiVersion": "0.10.7",
    #|  "platforms": ["macos", "windows", "linux"],
    #|  "bundleId": "dev.example.demo",
    #|  "fileAssociations": [
    #|    {
    #|      "extension": "md",
    #|      "mimeType": "text/markdown"
    #|    }
    #|  ],
    #|  "urlSchemes": [
    #|    {
    #|      "scheme": "demo"
    #|    }
    #|  ]
    #|}
  let manifest = match parse_project_manifest(text) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(manifest.file_associations.length(), 1)
  assert_eq(manifest.file_associations[0].extension, "md")
  assert_eq(manifest.file_associations[0].mime_type, "text/markdown")
  assert_eq(manifest.file_associations[0].handler, "dev.example.demo")
  assert_eq(manifest.url_schemes.length(), 1)
  assert_eq(manifest.url_schemes[0].scheme, "demo")
  assert_eq(manifest.url_schemes[0].handler, "dev.example.demo")
  assert_eq(manifest.renderer, "skia")
  let rendered = manifest.to_json_text()
  assert_true(rendered.contains("\"renderer\": \"skia\""))
  assert_true(rendered.contains("\"fileAssociations\""))
  assert_true(rendered.contains("\"urlSchemes\""))
  assert_true(rendered.contains("\"mimeType\": \"text/markdown\""))
}

///|
test "project manifest defaults association handlers to id without bundleId" {
  let text =
    #|{
    #|  "schemaVersion": 1,
    #|  "id": "demo",
    #|  "title": "Demo",
    #|  "module": "example/demo",
    #|  "mouiVersion": "0.10.7",
    #|  "platforms": ["macos"],
    #|  "fileAssociations": [
    #|    {
    #|      "extension": "txt",
    #|      "mimeType": "text/plain"
    #|    }
    #|  ],
    #|  "urlSchemes": [
    #|    {
    #|      "scheme": "demo"
    #|    }
    #|  ]
    #|}
  let manifest = match parse_project_manifest(text) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(manifest.file_associations[0].handler, "demo")
  assert_eq(manifest.url_schemes[0].handler, "demo")
}

///|
test "project manifest rejects invalid association declarations" {
  let base =
    #|{
    #|  "schemaVersion": 1,
    #|  "id": "demo",
    #|  "title": "Demo",
    #|  "module": "example/demo",
    #|  "mouiVersion": "0.10.7",
    #|  "platforms": ["macos"],
    #|  "fileAssociations": [
    #|    {
    #|      "extension": ".md",
    #|      "mimeType": "text/markdown"
    #|    }
    #|  ]
    #|}
  inspect(parse_project_manifest(base) is Err(_), content="true")
  let bad_mime = base
    .replace(old=".md", new="md")
    .replace(old="text/markdown", new="text")
  inspect(parse_project_manifest(bad_mime) is Err(_), content="true")
  let bad_scheme = base.replace(
    old="  \"fileAssociations\": [\n    {\n      \"extension\": \".md\",\n      \"mimeType\": \"text/markdown\"\n    }\n  ]",
    new="  \"urlSchemes\": [\n    {\n      \"scheme\": \"Demo\"\n    }\n  ]",
  )
  inspect(parse_project_manifest(bad_scheme) is Err(_), content="true")
}

///|
test "project manifest renderer accepts sun and rejects unknown values" {
  let base =
    #|{
    #|  "schemaVersion": 1,
    #|  "id": "demo",
    #|  "title": "Demo",
    #|  "module": "example/demo",
    #|  "mouiVersion": "0.10.7",
    #|  "renderer": "__RENDERER__",
    #|  "platforms": ["linux"]
    #|}
  let sun = base.replace(old="__RENDERER__", new="sun")
  match parse_project_manifest(sun) {
    Ok(manifest) => {
      assert_eq(manifest.renderer, "sun")
      assert_true(manifest.to_json_text().contains("\"renderer\": \"sun\""))
    }
    Err(message) => fail(message)
  }
  let invalid = base.replace(old="__RENDERER__", new="metal")
  match parse_project_manifest(invalid) {
    Err(message) =>
      assert_true(
        message.contains(
          "moui.project.json renderer must be skia or sun, got: metal",
        ),
      )
    Ok(_) => fail("expected an unknown manifest renderer to fail closed")
  }
  let not_string = base.replace(old="\"__RENDERER__\"", new="1")
  inspect(parse_project_manifest(not_string) is Err(_), content="true")
}

///|
test "macOS plist declarations include document and URL types with escaping" {
  let manifest : ProjectManifest = {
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
    url_schemes: [{ scheme: "demo", handler: "dev.example.demo", }],
  }
  let documents = macos_plist_document_types(manifest)
  assert_true(documents.contains("<key>CFBundleDocumentTypes</key>"))
  assert_true(documents.contains("<string>md</string>"))
  assert_true(documents.contains("<string>text/markdown</string>"))
  assert_true(documents.contains("Demo &amp; &lt;Docs&gt; md document"))
  assert_true(documents.contains("<string>Editor</string>"))
  assert_true(documents.contains("<string>Default</string>"))
  let urls = macos_plist_url_types(manifest)
  assert_true(urls.contains("<key>CFBundleURLTypes</key>"))
  assert_true(urls.contains("dev.example.demo.demo"))
  assert_true(urls.contains("<string>demo</string>"))
  let empty : ProjectManifest = {
    ..manifest,
    file_associations: [],
    url_schemes: [],
  }
  assert_eq(macos_plist_document_types(empty), "")
  assert_eq(macos_plist_url_types(empty), "")
}

///|
test "addon template emits a library module without platform entrypoints" {
  match
    build_project_file_plan(
      test_project_options([], template="addon"),
      "0.0.0-test",
    ) {
    Ok(files) => {
      let paths : Array[String] = []
      for file in files {
        paths.push(file.path)
      }
      assert_true(paths.contains("sample_app/moon.pkg"))
      assert_true(paths.contains("sample_app/sample_app_control.mbt"))
      assert_true(paths.contains("sample_app/sample_app_control_test.mbt"))
      assert_false(paths.contains("app/app.mbt"))
      assert_false(paths.contains(".moui/dev.mjs"))
      assert_false(paths.any(path => path.contains("_skia")))
      let control = test_planned_text(
        files, "sample_app/sample_app_control.mbt",
      )
      assert_true(control.contains("impl @core.ViewNode for SampleApp"))
      assert_true(control.contains("pub fn[Msg] sample_app_badge("))
      assert_true(control.contains("@core.View::from_node("))
      let test_src = test_planned_text(
        files, "sample_app/sample_app_control_test.mbt",
      )
      assert_true(
        test_src.contains("sample_app_badge(label=\"Addon\", count=3)"),
      )
      assert_true(test_src.contains("draw_commands"))
      let pkg = test_planned_text(files, "sample_app/moon.pkg")
      assert_true(pkg.contains("for \"test\""))
      assert_true(pkg.contains("wzzc-dev/moui/runtime"))
      assert_false(pkg.contains("test_support"))
      let root_mod = test_planned_text(files, "moon.mod")
      assert_true(root_mod.contains("wzzc-dev/moui@"))
      assert_false(root_mod.contains("moui_web_renderer"))
      assert_false(root_mod.contains("moui_skia_renderer"))
      let readme = test_planned_text(files, "README.md")
      assert_true(readme.contains("MoUI addon"))
    }
    Err(message) => fail(message)
  }
}
