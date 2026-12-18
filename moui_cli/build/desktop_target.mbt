// Desktop and web target resolution shared by `moui build`, `moui run`,
// and `moui package`. Entrypoint naming follows the repository convention:
// `<platform>_skia`, `<platform>_wgpu`, `<platform>_sun`, `web_wasm`.
// The positional `<app>` argument is the project directory that holds the
// entrypoint packages (or the entrypoint package directory itself).

///|
pub(all) struct DesktopTarget {
  platform : String
  package_path : String
  target : String
}

///|
pub fn desktop_platform_supported(platform : String) -> Bool {
  platform == "macos" ||
  platform == "windows" ||
  platform == "linux" ||
  platform == "web"
}

///|
/// Entrypoint package candidates for a desktop/web platform, ordered by
/// preference. `renderer` selects a specific backend ("skia" / "wgpu" /
/// "sun"); "auto" selects only the Skia mainline or the bare platform
/// package. WGPU and Sun require an explicit renderer override.
pub fn desktop_entrypoint_candidates(
  platform : String,
  renderer~ : String = "auto",
) -> Result[Array[String], String] {
  if platform == "web" {
    return Ok(["web_wasm"])
  }
  let suffix : String = match renderer {
    "skia" | "auto" => "_skia"
    "wgpu" => "_wgpu"
    "sun" => "_sun"
    other =>
      return Err(
        "unknown renderer for desktop targets: " +
        other +
        " (expected auto / skia / wgpu / sun external/lab)",
      )
  }
  let primary = platform + suffix
  let names = [primary]
  if renderer == "auto" {
    for fallback in [""] {
      let name = platform + fallback
      if name != primary {
        names.push(name)
      }
    }
  }
  let candidates : Array[String] = []
  // `cmd/<platform>` is the conventional MoonBit command-package layout. It
  // comes after the root-level names so existing projects keep their order.
  for prefix in ["", "cmd/"] {
    for name in names {
      candidates.push(prefix + name)
    }
  }
  Ok(candidates)
}

///|
pub fn desktop_entrypoint_exists(root : String, candidate : String) -> Bool {
  let path = join_path(root, candidate)
  @fs.is_dir(path) catch {
    _ => false
  }
}

///|
/// Resolve the entrypoint package for a desktop/web target under the
/// project root that holds the entrypoint packages.
pub fn resolve_desktop_target(
  app_root : String,
  platform : String,
  renderer~ : String = "auto",
) -> Result[DesktopTarget, String] {
  let candidates = match desktop_entrypoint_candidates(platform, renderer~) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  for candidate in candidates {
    if desktop_entrypoint_exists(app_root, candidate) {
      let target = if platform == "web" { "wasm-gc" } else { "native" }
      return Ok({ platform, package_path: candidate, target, })
    }
  }
  let expected = candidates.join(", ")
  Err(
    "no " +
    platform +
    " entrypoint package found under " +
    app_root +
    " (expected one of: " +
    expected +
    ")",
  )
}

///|
/// Resolve the project root that holds the entrypoint packages. Accepts
/// either the project directory or an entrypoint package directory such as
/// `windows_skia` / `web_wasm`.
pub fn resolve_desktop_root(
  base : String,
  app : String,
  platform : String,
  renderer~ : String = "auto",
) -> Result[String, String] {
  let root = resolve_path(base, app)
  let candidates = match desktop_entrypoint_candidates(platform, renderer~) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  for candidate in candidates {
    if desktop_entrypoint_exists(root, candidate) {
      return Ok(root)
    }
  }
  // The argument may point at the entrypoint package itself, either named
  // `<platform>_skia` / `<platform>_wgpu` / `<platform>_sun` / `web_wasm`
  // or the bare platform name (`cmd/linux`).
  let leaf = base_name(root)
  let is_entrypoint_package = leaf == "web_wasm" ||
    leaf == platform ||
    leaf.has_suffix("_skia") ||
    leaf.has_suffix("_wgpu") ||
    leaf.has_suffix("_sun")
  if is_entrypoint_package {
    let has_manifest = @fs.is_file(join_path(root, "moon.pkg")) catch {
      _ => false
    }
    if has_manifest {
      return Ok(parent_dir(root))
    }
  }
  Ok(root)
}

///|
/// Predicted `moon build` output path for a desktop/web target. `moon` names
/// executables `<package-leaf>.exe` on every host platform.
///
/// `package_path` is relative to `build_base` (the workspace root, or the
/// module root for a standalone project). The artifact itself follows the
/// module layout: `_build/<target>/<stage>/build/` + the package path
/// relative to its nearest `moon.mod` module root, prefixed with the module
/// name only when the workspace lists more than one module (that is when
/// `moon` needs module names to keep `_build` paths unique).
pub fn desktop_artifact_path(
  build_base : String,
  package_path : String,
  target : String,
  release~ : Bool = false,
) -> String {
  let package_dir = join_path(build_base, normalized_path(package_path))
  let module_root = moon_module_root(package_dir)
  let module_name = match module_root {
    Some(root) =>
      match read_file_string_optional(join_path(root, "moon.mod")) {
        Some(text) => moon_mod_name(text).unwrap_or("")
        None => ""
      }
    None => ""
  }
  let module_name = if module_name != "" &&
    moon_workspace_namespaces_modules(package_dir) {
    module_name
  } else {
    ""
  }
  let module_package_path = match module_root {
    Some(root) => relative_path_under(root, package_dir)
    None => normalized_path(package_path)
  }
  join_path(
    build_base,
    desktop_artifact_relative_path(
      module_name,
      module_package_path,
      base_name(package_path),
      target,
      release~,
    ),
  )
}

///|
/// Relative artifact path beneath `_build` for a package at
/// `module_package_path` inside `module_name`. An empty `module_name` selects
/// the standalone / single-module workspace layout, which omits the module
/// prefix; an empty or `.` package path is the module root package itself.
pub fn desktop_artifact_relative_path(
  module_name : String,
  module_package_path : String,
  package_leaf : String,
  target : String,
  release~ : Bool = false,
) -> String {
  let stage = if release { "release" } else { "debug" }
  let extension = if target == "wasm-gc" { ".wasm" } else { ".exe" }
  let mut path = "_build/" + target + "/" + stage + "/build/"
  if module_name != "" {
    path += normalized_path(module_name) + "/"
  }
  let module_package_path = normalized_path(module_package_path)
  if module_package_path != "" && module_package_path != "." {
    path += module_package_path + "/"
  }
  path + package_leaf + extension
}

///|
/// The directory `moon build` writes `_build` under: the enclosing workspace
/// root when one exists, otherwise the module root of a standalone project
/// (nearest `moon.mod`), and only then the app root itself.
pub fn desktop_build_base(app_root : String) -> String {
  match moon_workspace_root(app_root) {
    Some(root) => root
    None =>
      match moon_module_root(app_root) {
        Some(root) => root
        None => app_root
      }
  }
}

///|
/// Spawn-cwd and package-path pair for `moon build`: moon is invoked from
/// the build base (workspace root) with the package path relative to it.
pub fn desktop_moon_invocation_for_root(
  app_root : String,
  target : DesktopTarget,
) -> (String, String) {
  let build_base = desktop_build_base(app_root)
  let package_path = relative_path_under(
    build_base,
    join_path(app_root, target.package_path),
  )
  (build_base, package_path)
}

///|
pub(all) struct DesktopFlow {
  app_root : String
  build_base : String
  package_path : String
  target : DesktopTarget
}

///|
/// One-shot resolution for command flows that start from a base directory
/// and a positional `<app>` argument.
pub fn resolve_desktop_flow(
  base : String,
  app : String,
  platform : String,
  renderer~ : String = "auto",
) -> Result[DesktopFlow, String] {
  let app_root = match resolve_desktop_root(base, app, platform, renderer~) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let target = match resolve_desktop_target(app_root, platform, renderer~) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let (build_base, package_path) = desktop_moon_invocation_for_root(
    app_root, target,
  )
  Ok({ app_root, build_base, package_path, target, })
}
