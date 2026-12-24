// `moui package <platform> <app>` — produce distributable artifacts:
// Windows portable folders with `run.cmd`, macOS `.app` bundles, and web
// bundles. Linux can emit a portable native bundle or an installable
// Debian archive. Ports the shell helpers (`package_windows_app_msvc.ps1`,
// `package-macos-app.sh`, `package-web-app.mjs`) into the CLI. Invoked
// without positional arguments, `moui package` keeps the legacy release
// planner behavior (`package_report.mbt`).

///|
pub fn copy_file(source : String, destination : String) -> Result[Unit, String] {
  let bytes = @fs.read_file_to_bytes(source) catch {
    _ => return Err("could not read file for packaging: " + source)
  }
  @fs.write_bytes_to_file(destination, bytes) catch {
    _ => return Err("could not write packaged file: " + destination)
  }
  Ok(())
}

///|
pub fn find_existing_file(candidates : Array[String]) -> String? {
  for candidate in candidates {
    if candidate != "" && path_is_file(candidate) {
      return Some(candidate)
    }
  }
  None
}

///|
pub fn validate_package_manifest(
  manifest_path : String,
  platform : String,
  build_base : String,
) -> String {
  ignore(build_base)
  let text = @fs.read_file_to_string(manifest_path) catch {
    _ => return "manifest validation failed: could not read " + manifest_path
  }
  match validate_package_manifest_text(text, platform) {
    Ok(_) => "manifest validated"
    Err(message) => "manifest validation failed: " + message
  }
}

///|
fn manifest_validation_failed(note : String) -> Bool {
  note.has_prefix("manifest validation failed")
}

///|
fn package_bundle_name(platform : String, app : String) -> String {
  if platform == "macos" {
    app + ".app"
  } else {
    app
  }
}

///|
fn package_dry_run_outcome(
  platform : String,
  app : String,
  output_path : String,
  files : Array[String],
  json : Bool,
  signing~ : String = "",
  notarization~ : String = "",
) -> CliOutcome {
  if json {
    let fields : Map[String, Json] = Map([])
    fields["schemaVersion"] = Json::number(1.0)
    fields["ok"] = Json::boolean(true)
    fields["command"] = Json::string("package")
    fields["platform"] = Json::string(platform)
    fields["app"] = Json::string(app)
    fields["bundleName"] = Json::string(package_bundle_name(platform, app))
    fields["output"] = Json::string(output_path)
    fields["dryRun"] = Json::boolean(true)
    fields["files"] = Json(files)
    fields["validation"] = Json::string(
      "not-run (dry-run; manifest not written)",
    )
    if signing != "" {
      fields["signing"] = Json::string(signing)
    }
    if notarization != "" {
      fields["notarization"] = Json::string(notarization)
    }
    stdout_outcome(Json::object(fields).stringify(indent=2) + "\n")
  } else {
    let mut text = "[package] " + platform + " app=" + app + " (dry-run)\n"
    text += "  output: " + output_path + "\n"
    text += "  files: " + files.join(", ") + "\n"
    if signing != "" {
      text += "  signing: " + signing + "\n"
    }
    if notarization != "" {
      text += "  notarization: " + notarization + "\n"
    }
    stdout_outcome(text)
  }
}

///|
/// Resolve the package identity consistently for every desktop and web
/// packager: explicit --name, then manifest title, then manifest id, then a
/// product-cased directory fallback.
fn project_manifest_identity(app_root : String) -> (String, String) {
  let text = match
    read_file_string_optional(join_path(app_root, "moui.project.json")) {
    Some(value) => value
    None => return ("", "")
  }
  let parsed = @json.parse(text) catch { _ => return ("", "") }
  let fields = match parsed {
    Json::Object(fields) => fields
    _ => return ("", "")
  }
  let title = match fields.get("title") {
    Some(Json::String(value)) => value.trim().to_owned()
    _ => ""
  }
  let id = match fields.get("id") {
    Some(Json::String(value)) => value.trim().to_owned()
    _ => ""
  }
  (title, id)
}

///|
pub fn resolve_package_name(
  options : PackageBuildOptions,
  app_root : String,
) -> String {
  match options.name {
    Some(value) if value.trim().to_owned() != "" =>
      return value.trim().to_owned()
    _ => ()
  }
  let (title, id) = project_manifest_identity(app_root)
  if title != "" {
    return title
  }
  if id != "" {
    return id
  }
  @plan.product_name(base_name(app_root))
}

///|
pub fn package_build_outcome(
  platform : String,
  app : String,
  output_path : String,
  validator_note : String,
  json : Bool,
  signing~ : String = "",
  notarization~ : String = "",
  notarization_submission_id~ : String? = None,
) -> CliOutcome {
  if json {
    let fields : Map[String, Json] = Map([])
    fields["schemaVersion"] = Json::number(1.0)
    fields["ok"] = Json::boolean(true)
    fields["command"] = Json::string("package")
    fields["platform"] = Json::string(platform)
    fields["app"] = Json::string(app)
    fields["bundleName"] = Json::string(package_bundle_name(platform, app))
    fields["output"] = Json::string(output_path)
    fields["validation"] = Json::string(validator_note)
    if signing != "" {
      fields["signing"] = Json::string(signing)
    }
    if notarization != "" {
      fields["notarization"] = Json::string(notarization)
    }
    match notarization_submission_id {
      Some(value) => fields["notarizationSubmissionId"] = Json::string(value)
      None => ()
    }
    stdout_outcome(Json::object(fields).stringify(indent=2) + "\n")
  } else {
    let mut text = "[package] " + platform + " app=" + app + "\n"
    text += "  output: " + output_path + "\n"
    text += "  " + validator_note + "\n"
    if signing != "" {
      text += "  signing: " + signing + "\n"
    }
    if notarization != "" {
      text += "  notarization: " + notarization + "\n"
    }
    match notarization_submission_id {
      Some(value) => text += "  notarization submission: " + value + "\n"
      None => ()
    }
    stdout_outcome(text)
  }
}

///|
pub fn run_package_build(args : Array[String], cwd : String) -> CliOutcome {
  let json = json_requested(args)
  let parsed = match parse_package_build_args(args, cwd) {
    Ok(value) => value
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  if parsed.help {
    return stdout_outcome(package_build_usage())
  }
  let json = parsed.json
  let options = parsed.options
  let host = detect_host_platform()
  if !options.allow_cross &&
    parsed.platform != "web" &&
    parsed.platform != host.name() {
    return failed_outcome(
      "cannot package " +
      parsed.platform +
      " on a " +
      host.name() +
      " host; run on a matching host or pass --allow-cross",
      json,
      package_build_usage(),
    )
  }
  let renderer = match
    @rt.resolve_desktop_command_renderer(
      resolve_path(cwd, parsed.app),
      Some(options.renderer),
    ) {
    Ok(value) => value
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let flow = match
    resolve_desktop_flow(cwd, parsed.app, parsed.platform, renderer~) {
    Ok(value) => value
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let name = resolve_package_name(options, flow.app_root)
  let dist_root = resolve_path(
    cwd,
    options.output_dir.unwrap_or("dist/" + parsed.platform),
  )
  let artifact = if parsed.platform == "web" ||
    options.no_build ||
    options.dry_run {
    desktop_artifact_path(
      flow.build_base,
      flow.package_path,
      flow.target.target,
      release=options.release,
    )
  } else {
    match desktop_build_once(flow, host, release=options.release, quiet=json) {
      Ok(value) => value
      Err(message) =>
        return failed_outcome(message, json, package_build_usage())
    }
  }
  match parsed.platform {
    "windows" =>
      package_windows_portable(flow, options, name, dist_root, artifact, json)
    "macos" =>
      package_macos_bundle(flow, options, name, dist_root, artifact, json)
    "linux" =>
      if options.linux_format == "deb" {
        package_linux_deb(flow, options, name, dist_root, artifact, json)
      } else {
        package_linux_bundle(flow, options, name, dist_root, artifact, json)
      }
    "web" => package_web_bundle(flow, options, name, dist_root, json, cwd)
    _ =>
      failed_outcome(
        "packaging for " + parsed.platform + " is not implemented",
        json,
        package_build_usage(),
      )
  }
}

///|
/// Depth-limited file search used to find the Skia ICU data table in the
/// release cache without re-implementing the provider lock resolver.
pub fn find_file_under(root : String, name : String, depth : Int32) -> String? {
  if depth < 0 || !path_is_dir(root) {
    return None
  }
  let entries = @fs.read_dir(root).to_owned() catch { _ => return None }
  for entry in entries {
    let child = join_path(root, entry)
    if path_is_file(child) && base_name(child) == name {
      return Some(child)
    }
    if path_is_dir(child) {
      match find_file_under(child, name, depth - 1) {
        Some(found) => return Some(found)
        None => ()
      }
    }
  }
  None
}

///|
/// Find `icudtl.dat` under the release Skia caches used by the repo and
/// generated projects. Missing data is a warning-level packaging gap, so the
/// caller keeps the rest of the bundle.
pub fn find_icudtl_data(flow : DesktopFlow) -> String? {
  let workspace = moon_workspace_root(flow.build_base).unwrap_or("")
  let roots = [
    join_path(flow.build_base, "moui_skia/.skia-cache/release"),
    join_path(flow.app_root, "moui_skia/.skia-cache/release"),
    if workspace == "" {
      ""
    } else {
      join_path(workspace, "moui_skia/.skia-cache/release")
    },
    ".skia-cache/release",
    "moui_skia/.skia-cache/release",
  ]
  for root in roots {
    if root != "" {
      match find_file_under(root, "icudtl.dat", 8) {
        Some(path) => return Some(path)
        None => ()
      }
    }
  }
  None
}

///|
pub fn package_windows_portable(
  flow : DesktopFlow,
  options : PackageBuildOptions,
  name : String,
  dist_root : String,
  artifact : String,
  json : Bool,
) -> CliOutcome {
  let app_dir = join_path(dist_root, name)
  let executable = name + ".exe"
  let manifest_path = join_path(app_dir, "moui-package.json")
  if options.dry_run {
    return package_dry_run_outcome(
      "windows",
      name,
      app_dir,
      [
        executable, "run.cmd", "moui-package.json", "zlib DLL (if configured)", "icudtl.dat (if available)",
      ],
      json,
    )
  }
  if !path_is_file(artifact) {
    return failed_outcome(
      "build artifact not found: " + artifact,
      json,
      package_build_usage(),
    )
  }
  remove_tree(app_dir)
  match mkdir_p(app_dir) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  match copy_file(artifact, join_path(app_dir, executable)) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let runtime_files = ["run.cmd"]
  match msvc_zlib_root(flow.app_root) {
    Some(triplet) =>
      match msvc_zlib_runtime_dll(triplet) {
        Some(dll) => {
          let dll_name = base_name(dll)
          match copy_file(dll, join_path(app_dir, dll_name)) {
            Ok(_) => runtime_files.push(dll_name)
            Err(message) =>
              return failed_outcome(message, json, package_build_usage())
          }
        }
        None => ()
      }
    None => ()
  }
  match find_icudtl_data(flow) {
    Some(path) =>
      match copy_file(path, join_path(app_dir, "icudtl.dat")) {
        Ok(_) => runtime_files.push("icudtl.dat")
        Err(message) =>
          return failed_outcome(message, json, package_build_usage())
      }
    None => ()
  }
  let run_cmd = [
      "@echo off",
      "setlocal",
      "set \"PATH=%~dp0;%PATH%\"",
      "\"%~dp0" + executable + "\" %*",
      "exit /b %ERRORLEVEL%",
    ].join("\r\n") +
    "\r\n"
  @fs.write_bytes_to_file(
    join_path(app_dir, "run.cmd"),
    @utf8.encode(run_cmd[:], bom=false),
  ) catch {
    _ =>
      return failed_outcome(
        "could not write run.cmd",
        json,
        package_build_usage(),
      )
  }
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["platform"] = Json::string("windows")
  fields["outputKind"] = Json::string("portable-folder")
  fields["appName"] = Json::string(name)
  fields["moonPackage"] = Json::string(flow.package_path)
  fields["version"] = Json::string(options.version)
  fields["buildNumber"] = Json::string(options.build_number)
  fields["executable"] = Json::string(executable)
  fields["bundleName"] = Json::string(name)
  fields["runtimeFiles"] = Json(runtime_files)
  let manifest = Json::object(fields).stringify(indent=2) + "\n"
  @fs.write_bytes_to_file(manifest_path, @utf8.encode(manifest[:], bom=false)) catch {
    _ =>
      return failed_outcome(
        "could not write moui-package.json",
        json,
        package_build_usage(),
      )
  }
  let note = validate_package_manifest(
    manifest_path,
    "windows",
    flow.build_base,
  )
  if manifest_validation_failed(note) {
    remove_tree(app_dir)
    return failed_outcome(note, json, package_build_usage())
  }
  package_build_outcome("windows", name, app_dir, note, json)
}

///|
/// Linux native bundle: the executable plus a launcher, a desktop entry, and
/// the schema-1 package manifest. `--linux-format=deb` selects the opt-in
/// Debian archive path instead; AppImage remains open.
pub fn package_linux_bundle(
  flow : DesktopFlow,
  options : PackageBuildOptions,
  name : String,
  dist_root : String,
  artifact : String,
  json : Bool,
) -> CliOutcome {
  let app_dir = join_path(dist_root, name)
  // The launcher, the desktop entry, and the executable all use the app name:
  // `Exec=<moon package leaf>` produced a relative, uninstallable entry.
  let executable = name
  let manifest_path = join_path(app_dir, "moui-package.json")
  if options.dry_run {
    return package_dry_run_outcome(
      "linux",
      name,
      app_dir,
      [executable, "run.sh", name + ".desktop", "moui-package.json"],
      json,
    )
  }
  if !path_is_file(artifact) {
    return failed_outcome(
      "build artifact not found: " + artifact,
      json,
      package_build_usage(),
    )
  }
  remove_tree(app_dir)
  match mkdir_p(app_dir) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let binary_path = join_path(app_dir, executable)
  match copy_file(artifact, binary_path) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  match make_executable(binary_path) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let run_sh = "#!/bin/sh\n" +
    "DIR=$(CDPATH= cd -- \"$(dirname -- \"$0\")\" && pwd)\n" +
    "exec \"$DIR/" +
    executable +
    "\" \"$@\"\n"
  let run_sh_path = join_path(app_dir, "run.sh")
  @fs.write_bytes_to_file(run_sh_path, @utf8.encode(run_sh[:], bom=false)) catch {
    _ =>
      return failed_outcome(
        "could not write run.sh",
        json,
        package_build_usage(),
      )
  }
  match make_executable(run_sh_path) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let desktop_name = name + ".desktop"
  let desktop_entry = "[Desktop Entry]\n" +
    "Type=Application\n" +
    "Name=" +
    name +
    "\n" +
    "Exec=" +
    executable +
    "\n" +
    "TryExec=" +
    executable +
    "\n" +
    "Terminal=false\n" +
    "Categories=Utility;\n"
  @fs.write_bytes_to_file(
    join_path(app_dir, desktop_name),
    @utf8.encode(desktop_entry[:], bom=false),
  ) catch {
    _ =>
      return failed_outcome(
        "could not write " + desktop_name,
        json,
        package_build_usage(),
      )
  }
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["platform"] = Json::string("linux")
  fields["outputKind"] = Json::string("native-bundle")
  fields["appName"] = Json::string(name)
  fields["moonPackage"] = Json::string(flow.package_path)
  fields["version"] = Json::string(options.version)
  fields["buildNumber"] = Json::string(options.build_number)
  fields["executable"] = Json::string(executable)
  fields["bundleName"] = Json::string(name)
  fields["runtimeFiles"] = Json((["run.sh", desktop_name] : Array[String]))
  let manifest = Json::object(fields).stringify(indent=2) + "\n"
  @fs.write_bytes_to_file(manifest_path, @utf8.encode(manifest[:], bom=false)) catch {
    _ =>
      return failed_outcome(
        "could not write moui-package.json",
        json,
        package_build_usage(),
      )
  }
  let note = validate_package_manifest(manifest_path, "linux", flow.build_base)
  if manifest_validation_failed(note) {
    remove_tree(app_dir)
    return failed_outcome(note, json, package_build_usage())
  }
  package_build_outcome("linux", name, app_dir, note, json)
}

///|
/// Standalone web packager used when the repo-local `package-web-app.mjs` is
/// not present (generated projects). It builds a release wasm artifact and
/// copies the index/runtime assets with their module paths rewritten for a
/// flat static bundle. Compression siblings are the repo packager's job.
pub fn package_web_bundle_fallback(
  flow : DesktopFlow,
  options : PackageBuildOptions,
  name : String,
  dist_root : String,
  json : Bool,
) -> CliOutcome {
  let source_root = join_path(flow.build_base, flow.package_path)
  let index_path = join_path(source_root, "index.html")
  if !path_is_file(index_path) {
    return failed_outcome(
      "web index.html not found: " + index_path,
      json,
      package_build_usage(),
    )
  }
  let artifact = if options.no_build {
    desktop_artifact_path(
      flow.build_base,
      flow.package_path,
      flow.target.target,
      release=true,
    )
  } else {
    match
      desktop_build_once(flow, detect_host_platform(), release=true, quiet=json) {
      Ok(value) => value
      Err(message) =>
        return failed_outcome(message, json, package_build_usage())
    }
  }
  if !path_is_file(artifact) {
    return failed_outcome(
      "web build artifact not found: " + artifact,
      json,
      package_build_usage(),
    )
  }
  let out_dir = join_path(dist_root, name)
  let wasm_name = base_name(artifact)
  remove_tree(out_dir)
  match mkdir_p(out_dir) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  match copy_file(artifact, join_path(out_dir, wasm_name)) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let index_source = @fs.read_file_to_string(index_path) catch {
    _ =>
      return failed_outcome(
        "could not read web index.html",
        json,
        package_build_usage(),
      )
  }
  let wasm_url = "./" + wasm_name
  let index_text = index_source
    .replace_all(
      old="../.mooncakes/wzzc-dev/moui_web_renderer/runtime.js",
      new="./runtime.js",
    )
    .replace_all(old="../moui_web_renderer/runtime.js", new="./runtime.js")
    .replace_all(
      old="../_build/wasm-gc/debug/build/" + flow.package_path + "/" + wasm_name,
      new=wasm_url,
    )
    .replace_all(
      old="../_build/wasm-gc/release/build/" +
        flow.package_path +
        "/" +
        wasm_name,
      new=wasm_url,
    )
    .replace_all(
      old="./_build/wasm-gc/debug/build/" + flow.package_path + "/" + wasm_name,
      new=wasm_url,
    )
  @fs.write_bytes_to_file(
    join_path(out_dir, "index.html"),
    @utf8.encode(index_text[:], bom=false),
  ) catch {
    _ =>
      return failed_outcome(
        "could not write packaged index.html",
        json,
        package_build_usage(),
      )
  }
  let runtime_source = match
    find_existing_file([
      join_path(flow.build_base, "moui_web_renderer/runtime.js"),
      join_path(
        flow.build_base,
        ".mooncakes/wzzc-dev/moui_web_renderer/runtime.js",
      ),
    ]) {
    Some(path) => path
    None =>
      return failed_outcome(
        "web runtime.js was not found under the workspace",
        json,
        package_build_usage(),
      )
  }
  let runtime_text = @fs.read_file_to_string(runtime_source) catch {
    _ =>
      return failed_outcome(
        "could not read web runtime.js",
        json,
        package_build_usage(),
      )
  }
  let runtime_text = runtime_text.replace_all(
    old="../moui/backend/web/browser_runtime.js",
    new="./browser_runtime.js",
  )
  @fs.write_bytes_to_file(
    join_path(out_dir, "runtime.js"),
    @utf8.encode(runtime_text[:], bom=false),
  ) catch {
    _ =>
      return failed_outcome(
        "could not write packaged runtime.js",
        json,
        package_build_usage(),
      )
  }
  let browser_source = match
    find_existing_file([
      join_path(flow.build_base, "moui/backend/web/browser_runtime.js"),
      join_path(
        flow.build_base,
        ".mooncakes/wzzc-dev/moui/backend/web/browser_runtime.js",
      ),
    ]) {
    Some(path) => path
    None =>
      return failed_outcome(
        "web browser_runtime.js was not found under the workspace",
        json,
        package_build_usage(),
      )
  }
  match copy_file(browser_source, join_path(out_dir, "browser_runtime.js")) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let runtime_files = [
    "index.html", wasm_name, "runtime.js", "browser_runtime.js",
  ]
  match
    find_existing_file([
      join_path(flow.build_base, "moui_web_renderer/canvas2d_runtime.js"),
      join_path(
        flow.build_base,
        ".mooncakes/wzzc-dev/moui_web_renderer/canvas2d_runtime.js",
      ),
    ]) {
    Some(path) =>
      match copy_file(path, join_path(out_dir, "canvas2d_runtime.js")) {
        Ok(_) => runtime_files.push("canvas2d_runtime.js")
        Err(message) =>
          return failed_outcome(message, json, package_build_usage())
      }
    None => ()
  }
  for directory in ["assets", "docs"] {
    let source = join_path(source_root, directory)
    if path_is_dir(source) {
      let target = join_path(out_dir, directory)
      match mkdir_p(target) {
        Ok(_) => ()
        Err(message) =>
          return failed_outcome(message, json, package_build_usage())
      }
      match copy_tree(source, target) {
        Ok(_) => ()
        Err(message) =>
          return failed_outcome(message, json, package_build_usage())
      }
    }
  }
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["platform"] = Json::string("web")
  fields["outputKind"] = Json::string("static-bundle")
  fields["appName"] = Json::string(name)
  fields["moonPackage"] = Json::string(flow.package_path)
  fields["version"] = Json::string(options.version)
  fields["buildNumber"] = Json::string(options.build_number)
  fields["executable"] = Json::string(wasm_name)
  fields["bundleName"] = Json::string(name)
  fields["runtimeFiles"] = Json(runtime_files)
  let manifest = Json::object(fields).stringify(indent=2) + "\n"
  @fs.write_bytes_to_file(
    join_path(out_dir, "moui-package.json"),
    @utf8.encode(manifest[:], bom=false),
  ) catch {
    _ =>
      return failed_outcome(
        "could not write moui-package.json",
        json,
        package_build_usage(),
      )
  }
  let note = validate_package_manifest(
    join_path(out_dir, "moui-package.json"),
    "web",
    flow.build_base,
  )
  if manifest_validation_failed(note) {
    remove_tree(out_dir)
    return failed_outcome(note, json, package_build_usage())
  }
  package_build_outcome("web", name, out_dir, note, json)
}

///|
/// The web bundle is produced by the shared Node packager; the CLI locates
/// it in the workspace (or the installed MoUI package) and streams its
/// output. The script performs its own release+strip build.
pub fn package_web_bundle(
  flow : DesktopFlow,
  options : PackageBuildOptions,
  name : String,
  dist_root : String,
  json : Bool,
  cwd : String,
) -> CliOutcome {
  if options.dry_run {
    let out_dir = join_path(dist_root, name)
    return package_dry_run_outcome(
      "web",
      name,
      out_dir,
      [
        "index.html", "*.wasm", "runtime.js", ".gz/.br siblings", "bundle-size.json",
        "moui-package.json",
      ],
      json,
    )
  }
  let script = match
    find_existing_file([
      join_path(flow.build_base, "scripts/package-web-app.mjs"),
      "scripts/package-web-app.mjs",
      join_path(cwd, "scripts/package-web-app.mjs"),
      join_path(
        moon_workspace_root(cwd).unwrap_or(""),
        ".mooncakes/wzzc-dev/moui/scripts/package-web-app.mjs",
      ),
    ]) {
    Some(path) => path
    None =>
      return package_web_bundle_fallback(flow, options, name, dist_root, json)
  }
  let out_dir = join_path(dist_root, name)
  let argv = ["node", script, flow.package_path, "--out", out_dir]
  if json {
    argv.push("--json")
  }
  if options.no_build {
    argv.push("--no-build")
  }
  let result = match
    process_exec_argv(argv, cwd=flow.build_base, capture=true) {
    Ok(value) => value
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  if result.exit_code != 0 {
    return failed_outcome(
      "web packaging failed with exit code " +
      result.exit_code.to_string() +
      (if result.stderr != "" { ": " + result.stderr } else { "" }),
      json,
      package_build_usage(),
    )
  }
  let child_stdout = if !json && result.stdout != "" {
    result.stdout.trim().to_owned() + "\n"
  } else {
    ""
  }
  let diagnostics = if result.stderr != "" {
    result.stderr.trim().to_owned() + "\n"
  } else {
    ""
  }
  let wasm_name = base_name(flow.package_path) + ".wasm"
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["platform"] = Json::string("web")
  fields["outputKind"] = Json::string("static-bundle")
  fields["appName"] = Json::string(name)
  fields["moonPackage"] = Json::string(flow.package_path)
  fields["version"] = Json::string(options.version)
  fields["buildNumber"] = Json::string(options.build_number)
  fields["executable"] = Json::string(wasm_name)
  fields["bundleName"] = Json::string(name)
  fields["runtimeFiles"] = Json(
    (["index.html", wasm_name, "runtime.js"] : Array[String]),
  )
  let manifest = Json::object(fields).stringify(indent=2) + "\n"
  @fs.write_bytes_to_file(
    join_path(out_dir, "moui-package.json"),
    @utf8.encode(manifest[:], bom=false),
  ) catch {
    _ =>
      return failed_outcome(
        "could not write moui-package.json",
        json,
        package_build_usage(),
      )
  }
  let note = validate_package_manifest(
    join_path(out_dir, "moui-package.json"),
    "web",
    flow.build_base,
  )
  if manifest_validation_failed(note) {
    remove_tree(out_dir)
    return failed_outcome(note, json, package_build_usage())
  }
  let outcome = package_build_outcome("web", name, out_dir, note, json)
  {
    exit_code: outcome.exit_code,
    stdout: child_stdout + outcome.stdout,
    stderr: diagnostics,
  }
}
