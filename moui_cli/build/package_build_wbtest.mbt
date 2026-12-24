///|
test "package parser defaults to release and accepts linux" {
  let parsed = match parse_package_build_args(["linux", "app"], ".") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(parsed.platform, content="linux")
  inspect(parsed.options.release, content="true")
  inspect(parsed.options.allow_cross, content="false")
  inspect(parsed.options.no_build, content="false")
  inspect(parsed.options.linux_format, content="bundle")
}

///|
fn package_linux_format_error(args : Array[String]) -> String {
  match parse_package_build_args(args, ".") {
    Err(message) => message
    Ok(_) => "<ok>"
  }
}

///|
test "package parser accepts the deb linux format" {
  let inline = match
    parse_package_build_args(["linux", "app", "--linux-format=deb"], ".") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(inline.options.linux_format, content="deb")
  let separate = match
    parse_package_build_args(["linux", "app", "--linux-format", "deb"], ".") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(separate.options.linux_format, content="deb")
  let bundle = match
    parse_package_build_args(["linux", "app", "--linux-format=bundle"], ".") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(bundle.options.linux_format, content="bundle")
}

///|
test "package parser rejects invalid, duplicate, and non-linux formats" {
  assert_eq(
    package_linux_format_error(["linux", "app", "--linux-format=rpm"]),
    "unsupported --linux-format: rpm (expected bundle or deb)",
  )
  assert_eq(
    package_linux_format_error([
      "linux", "app", "--linux-format=deb", "--linux-format=bundle",
    ]),
    "duplicate option for moui package: --linux-format",
  )
  assert_eq(
    package_linux_format_error(["macos", "app", "--linux-format=deb"]),
    "--linux-format is supported only by moui package linux",
  )
  assert_eq(
    package_linux_format_error(["linux", "app", "--linux-format"]),
    "missing value for --linux-format",
  )
}

///|
test "package parser honors debug, release, and allow-cross flags" {
  let debug = match parse_package_build_args(["macos", "app", "--debug"], ".") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(debug.options.release, content="false")
  let release = match
    parse_package_build_args(["macos", "app", "--debug", "--release"], ".") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(release.options.release, content="true")
  let cross = match
    parse_package_build_args(["linux", "app", "--allow-cross"], ".") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(cross.options.allow_cross, content="true")
}

///|
test "package parser still rejects mobile targets" {
  let result = parse_package_build_args(["android", "app"], ".")
  match result {
    Ok(_) => fail("mobile targets must be rejected by moui package")
    Err(message) =>
      assert_true(
        message.contains("mobile artifacts are produced by `moui build"),
      )
  }
}

///|
test "package help routes to the positional packager" {
  assert_true(package_build_requested(["--help"]))
  assert_true(package_build_requested(["--json", "-h"]))
  assert_true(package_build_requested(["linux", "."]))
}

///|
test "package parser records the macOS icon path" {
  let parsed = match
    parse_package_build_args(["macos", "app", "--icon", "icon.icns"], "/tmp") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(parsed.options.icon.unwrap(), content="/tmp/icon.icns")
}

///|
test "package macOS writes PkgInfo and copies the icon" {
  let root = "/tmp/moui-package-macos-test"
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let artifact = join_path(root, "demo.exe")
  let icon = join_path(root, "AppIcon.icns")
  @fs.write_bytes_to_file(artifact, @utf8.encode("binary", bom=false)) catch {
    _ => fail("could not write the fake artifact")
  }
  @fs.write_bytes_to_file(icon, @utf8.encode("icon", bom=false)) catch {
    _ => fail("could not write the fake icon")
  }
  let target : DesktopTarget = {
    platform: "macos",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options : PackageBuildOptions = {
    output_dir: None,
    name: None,
    version: "1.0.0",
    build_number: "7",
    bundle_id: Some("dev.example.demo"),
    icon: Some(icon),
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: false,
    linux_format: "bundle",
  }
  let outcome = package_macos_bundle(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    artifact,
    false,
  )
  inspect(outcome.exit_code, content="0")
  let bundle = join_path(root, "dist/Demo.app")
  assert_true(path_is_file(join_path(bundle, "Contents/PkgInfo")))
  assert_true(
    path_is_file(join_path(bundle, "Contents/Resources/AppIcon.icns")),
  )
  let plist = @fs.read_file_to_string(join_path(bundle, "Contents/Info.plist")) catch {
    _ => ""
  }
  assert_true(plist.contains("dev.example.demo"))
  assert_true(plist.contains("AppIcon.icns"))
}

///|
test "package macOS writes manifest document and URL declarations" {
  let root = "/tmp/moui-package-macos-association-test"
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let manifest = "{\n" +
    "  \"schemaVersion\": 1,\n" +
    "  \"id\": \"demo\",\n" +
    "  \"title\": \"Demo & <Docs>\",\n" +
    "  \"module\": \"example/demo\",\n" +
    "  \"mouiVersion\": \"0.10.7\",\n" +
    "  \"platforms\": [\"macos\"],\n" +
    "  \"bundleId\": \"dev.example.demo\",\n" +
    "  \"fileAssociations\": [\n" +
    "    {\"extension\": \"md\", \"mimeType\": \"text/markdown\"}\n" +
    "  ],\n" +
    "  \"urlSchemes\": [\n" +
    "    {\"scheme\": \"moui-p2a\"}\n" +
    "  ]\n" +
    "}\n"
  @fs.write_bytes_to_file(
    join_path(root, "moui.project.json"),
    @utf8.encode(manifest[:], bom=false),
  ) catch {
    _ => fail("could not write the project manifest")
  }
  let artifact = join_path(root, "demo.exe")
  @fs.write_bytes_to_file(artifact, @utf8.encode("binary", bom=false)) catch {
    _ => fail("could not write the fake artifact")
  }
  let target : DesktopTarget = {
    platform: "macos",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options : PackageBuildOptions = {
    output_dir: None,
    name: None,
    version: "1.0.0",
    build_number: "7",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: false,
    linux_format: "bundle",
  }
  let outcome = package_macos_bundle(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    artifact,
    false,
  )
  inspect(outcome.exit_code, content="0")
  let plist = @fs.read_file_to_string(
    join_path(root, "dist/Demo.app/Contents/Info.plist"),
  ) catch {
    _ => fail("could not read the generated Info.plist")
  }
  assert_true(plist.contains("dev.example.demo"))
  assert_true(plist.contains("<key>CFBundleDocumentTypes</key>"))
  assert_true(plist.contains("<string>md</string>"))
  assert_true(plist.contains("<string>text/markdown</string>"))
  assert_true(plist.contains("Demo &amp; &lt;Docs&gt; md document"))
  assert_true(plist.contains("<key>CFBundleURLTypes</key>"))
  assert_true(plist.contains("<string>moui-p2a</string>"))
}

///|
test "package Linux writes the launcher and desktop entry" {
  let root = "/tmp/moui-package-linux-test"
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let artifact = join_path(root, "demo")
  @fs.write_bytes_to_file(artifact, @utf8.encode("binary", bom=false)) catch {
    _ => fail("could not write the fake artifact")
  }
  let target : DesktopTarget = {
    platform: "linux",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options : PackageBuildOptions = {
    output_dir: None,
    name: None,
    version: "1.0.0",
    build_number: "7",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: false,
    linux_format: "bundle",
  }
  let outcome = package_linux_bundle(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    artifact,
    false,
  )
  inspect(outcome.exit_code, content="0")
  let bundle = join_path(root, "dist/Demo")
  assert_true(path_is_file(join_path(bundle, "run.sh")))
  assert_true(path_is_file(join_path(bundle, "Demo.desktop")))
  // The executable is named after the app, and the desktop entry launches and
  // probes that name (not the moon package leaf, which was `demo`).
  assert_true(path_is_file(join_path(bundle, "Demo")))
  let desktop = @fs.read_file_to_string(join_path(bundle, "Demo.desktop")) catch {
    _ => ""
  }
  assert_true(desktop.contains("Exec=Demo\n"))
  assert_true(desktop.contains("TryExec=Demo\n"))
  let manifest = @fs.read_file_to_string(join_path(bundle, "moui-package.json")) catch {
    _ => ""
  }
  assert_true(manifest.contains("\"executable\": \"Demo\""))
  assert_true(manifest.contains("\"appName\": \"Demo\""))
  assert_true(manifest.contains("\"bundleName\": \"Demo\""))
  assert_true(outcome.stdout.contains("manifest validated"))
}

///|
test "package identity prefers explicit name, then title, then id" {
  let root = "/tmp/moui-package-identity-test"
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let manifest = "{\n" +
    "  \"schemaVersion\": 1,\n" +
    "  \"id\": \"moreader\",\n" +
    "  \"title\": \"MoReader\",\n" +
    "  \"module\": \"example/moreader\",\n" +
    "  \"mouiVersion\": \"0.11.3\",\n" +
    "  \"platforms\": [\"linux\", \"web\"]\n" +
    "}\n"
  @fs.write_bytes_to_file(
    join_path(root, "moui.project.json"),
    @utf8.encode(manifest[:], bom=false),
  ) catch {
    _ => fail("could not write the project manifest")
  }
  let default_options : PackageBuildOptions = {
    output_dir: None,
    name: None,
    version: "0.1.0",
    build_number: "1",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: false,
    linux_format: "bundle",
  }
  assert_eq(resolve_package_name(default_options, root), "MoReader")
  let renamed : PackageBuildOptions = {
    output_dir: None,
    name: Some("Reader"),
    version: "0.1.0",
    build_number: "1",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: false,
    linux_format: "bundle",
  }
  assert_eq(resolve_package_name(renamed, root), "Reader")
  let whitespace_title = manifest.replace(
    old="\"title\": \"MoReader\"",
    new="\"title\": \"   \"",
  )
  @fs.write_bytes_to_file(
    join_path(root, "moui.project.json"),
    @utf8.encode(whitespace_title[:], bom=false),
  ) catch {
    _ => fail("could not write the project manifest")
  }
  assert_eq(resolve_package_name(default_options, root), "moreader")
  remove_tree(root)
}

///|
test "linux and web dry-run JSON share identity and emit schema 1" {
  let root = "/tmp/moui-package-dry-run-json-test"
  remove_tree(root)
  let target : DesktopTarget = {
    platform: "linux",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options : PackageBuildOptions = {
    output_dir: None,
    name: Some("MoReader"),
    version: "0.1.0",
    build_number: "1",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: true,
    linux_format: "bundle",
  }
  let linux = package_linux_bundle(
    flow,
    options,
    "MoReader",
    join_path(root, "dist/linux"),
    "",
    true,
  )
  inspect(linux.exit_code, content="0")
  let linux_json = @json.parse(linux.stdout)
  guard linux_json is Object(linux_fields) else {
    fail("expected Linux dry-run JSON")
  }
  assert_true(linux_fields.get("schemaVersion") == Some(Json::number(1.0)))
  assert_true(linux_fields.get("dryRun") == Some(Json::boolean(true)))
  assert_true(linux_fields.get("app") == Some(Json::string("MoReader")))
  assert_true(
    linux_fields.get("output") ==
    Some(Json::string(join_path(root, "dist/linux/MoReader"))),
  )
  let web_target : DesktopTarget = {
    platform: "web",
    package_path: "web_wasm",
    target: "wasm-gc",
  }
  let web_flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "web_wasm",
    target: web_target,
  }
  let web = package_web_bundle(
    web_flow,
    options,
    "MoReader",
    join_path(root, "dist/web"),
    true,
    root,
  )
  inspect(web.exit_code, content="0")
  let web_json = @json.parse(web.stdout)
  guard web_json is Object(web_fields) else {
    fail("expected web dry-run JSON")
  }
  assert_true(web_fields.get("schemaVersion") == Some(Json::number(1.0)))
  assert_true(web_fields.get("dryRun") == Some(Json::boolean(true)))
  assert_true(web_fields.get("app") == Some(Json::string("MoReader")))
  assert_true(
    web_fields.get("output") ==
    Some(Json::string(join_path(root, "dist/web/MoReader"))),
  )
}

///|
test "web fallback packager rewrites module paths into a flat bundle" {
  let root = "/tmp/moui-web-package-test"
  remove_tree(root)
  let web_dir = join_path(root, "web_wasm")
  let build_dir = join_path(root, "_build/wasm-gc/release/build/web_wasm")
  let runtime_dir = join_path(root, ".mooncakes/wzzc-dev/moui_web_renderer")
  let browser_dir = join_path(root, ".mooncakes/wzzc-dev/moui/backend/web")
  for directory in [web_dir, build_dir, runtime_dir, browser_dir] {
    match mkdir_p(directory) {
      Ok(_) => ()
      Err(message) => fail(message)
    }
  }
  let index =
    #|<!doctype html><script type="module">
    #|import { bootMouiWasmGcApp } from "../.mooncakes/wzzc-dev/moui_web_renderer/runtime.js";
    #|bootMouiWasmGcApp({ wasmUrl: new URL("../_build/wasm-gc/debug/build/web_wasm/web_wasm.wasm", import.meta.url) });
    #|</script>
  @fs.write_bytes_to_file(
    join_path(web_dir, "index.html"),
    @utf8.encode(index[:], bom=false),
  ) catch {
    _ => fail("could not write the fake index")
  }
  @fs.write_bytes_to_file(
    join_path(build_dir, "web_wasm.wasm"),
    @utf8.encode("wasm", bom=false),
  ) catch {
    _ => fail("could not write the fake wasm")
  }
  @fs.write_bytes_to_file(
    join_path(runtime_dir, "runtime.js"),
    @utf8.encode(
      "import { connectWindowWeb } from \"../moui/backend/web/browser_runtime.js\";\n",
      bom=false,
    ),
  ) catch {
    _ => fail("could not write the fake runtime")
  }
  @fs.write_bytes_to_file(
    join_path(browser_dir, "browser_runtime.js"),
    @utf8.encode("export const WEB_INPUT_FLAGS = {};\n", bom=false),
  ) catch {
    _ => fail("could not write the fake browser runtime")
  }
  @fs.write_bytes_to_file(
    join_path(runtime_dir, "canvas2d_runtime.js"),
    @utf8.encode(
      "export const createCanvas2dImports = () => ({});\n",
      bom=false,
    ),
  ) catch {
    _ => fail("could not write the fake canvas runtime")
  }
  let target : DesktopTarget = {
    platform: "web",
    package_path: "web_wasm",
    target: "wasm-gc",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "web_wasm",
    target,
  }
  let options : PackageBuildOptions = {
    output_dir: None,
    name: None,
    version: "1.0.0",
    build_number: "7",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: false,
    linux_format: "bundle",
  }
  let outcome = package_web_bundle_fallback(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    false,
  )
  inspect(outcome.exit_code, content="0")
  let bundle = join_path(root, "dist/Demo")
  let bundled_index = @fs.read_file_to_string(join_path(bundle, "index.html")) catch {
    _ => ""
  }
  assert_true(bundled_index.contains("./runtime.js"))
  assert_true(bundled_index.contains("./web_wasm.wasm"))
  let bundled_runtime = @fs.read_file_to_string(join_path(bundle, "runtime.js")) catch {
    _ => ""
  }
  assert_true(bundled_runtime.contains("./browser_runtime.js"))
  assert_true(path_is_file(join_path(bundle, "web_wasm.wasm")))
  assert_true(path_is_file(join_path(bundle, "browser_runtime.js")))
  assert_true(path_is_file(join_path(bundle, "canvas2d_runtime.js")))
  let manifest = @fs.read_file_to_string(join_path(bundle, "moui-package.json")) catch {
    _ => ""
  }
  assert_true(manifest.contains("\"appName\": \"Demo\""))
  assert_true(manifest.contains("\"bundleName\": \"Demo\""))
  assert_true(outcome.stdout.contains("manifest validated"))
}

///|
test "web JSON packaging suppresses the child packager envelope on stderr" {
  let root = "/tmp/moui-web-script-envelope-test"
  remove_tree(root)
  let script_dir = join_path(root, "scripts")
  match mkdir_p(script_dir) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let script =
    #|import { mkdirSync, writeFileSync } from "node:fs";
    #|const out = process.argv[process.argv.indexOf("--out") + 1];
    #|mkdirSync(out, { recursive: true });
    #|writeFileSync(`${out}/index.html`, "<!doctype html>");
    #|process.stderr.write("packager diagnostic\n");
    #|console.log(JSON.stringify({
    #|  schemaVersion: 1,
    #|  ok: true,
    #|  command: "package",
    #|  platform: "web",
    #|  app: "MoReader",
    #|  bundleName: "MoReader",
    #|  output: out,
    #|}));
  @fs.write_bytes_to_file(
    join_path(script_dir, "package-web-app.mjs"),
    @utf8.encode(script[:], bom=false),
  ) catch {
    _ => fail("could not write the fake web packager")
  }
  let target : DesktopTarget = {
    platform: "web",
    package_path: "web_wasm",
    target: "wasm-gc",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "web_wasm",
    target,
  }
  let options : PackageBuildOptions = {
    output_dir: None,
    name: Some("MoReader"),
    version: "1.0.0",
    build_number: "7",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: false,
    linux_format: "bundle",
  }
  let outcome = package_web_bundle(
    flow,
    options,
    "MoReader",
    join_path(root, "dist"),
    true,
    root,
  )
  remove_tree(root)
  inspect(outcome.exit_code, content="0")
  inspect(outcome.stderr.contains("packager diagnostic"), content="true")
  inspect(outcome.stderr.contains("\"bundleName\""), content="false")
  let envelope = @json.parse(outcome.stdout) catch {
    _ => fail("web package stdout must be the CLI envelope")
  }
  guard envelope is Object(fields) else {
    fail("web package stdout must be an object")
  }
  inspect(fields.get("app") == Some(Json::string("MoReader")), content="true")
  inspect(
    fields.get("validation") == Some(Json::string("manifest validated")),
    content="true",
  )
}

///|
test "package Windows copies icudtl.dat from the Skia release cache" {
  let root = "/tmp/moui-package-windows-test"
  remove_tree(root)
  let icu_dir = join_path(root, "moui_skia/.skia-cache/release/lib")
  match mkdir_p(icu_dir) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let artifact = join_path(root, "demo.exe")
  @fs.write_bytes_to_file(artifact, @utf8.encode("binary", bom=false)) catch {
    _ => fail("could not write the fake artifact")
  }
  @fs.write_bytes_to_file(
    join_path(icu_dir, "icudtl.dat"),
    @utf8.encode("icu", bom=false),
  ) catch {
    _ => fail("could not write the fake ICU data")
  }
  let target : DesktopTarget = {
    platform: "windows",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options : PackageBuildOptions = {
    output_dir: None,
    name: None,
    version: "1.0.0",
    build_number: "7",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run: false,
    linux_format: "bundle",
  }
  let outcome = package_windows_portable(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    artifact,
    false,
  )
  inspect(outcome.exit_code, content="0")
  assert_true(path_is_file(join_path(root, "dist/Demo/icudtl.dat")))
}
