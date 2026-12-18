///|
/// Renderer selection at the filesystem/environment boundary. The pure
/// precedence lives in `scaffold_plan/renderer.mbt`; this layer reads
/// `MOUI_RENDERER` and the nearest `moui.project.json`.

///|
pub fn project_manifest_root(start : String) -> String? {
  ancestor_holding_file(start, "moui.project.json")
}

///|
/// Read the nearest project manifest renderer. `None` means no manifest was
/// found (legacy projects default to Skia). Invalid manifests fail closed.
pub fn project_renderer_at(start : String) -> Result[String?, String] {
  let root = match project_manifest_root(start) {
    Some(value) => value
    None => return Ok(None)
  }
  let path = join_path(root, "moui.project.json")
  let text = match read_file_string_optional(path) {
    Some(value) => value
    None => return Err("could not read project manifest: " + path)
  }
  let manifest = match @plan.parse_project_manifest(text) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  Ok(Some(manifest.renderer))
}

///|
/// Resolve a renderer for an existing project:
/// CLI override > `MOUI_RENDERER` > `moui.project.json.renderer` > `skia`.
///
/// A valid CLI or environment selection short-circuits manifest parsing so an
/// unrelated manifest error cannot override an explicit renderer choice.
pub fn resolve_project_renderer(
  start : String,
  cli_override : String?,
) -> Result[String, String] {
  let environment = @env.get_env_var(@plan.moui_renderer_env_var)
  if cli_override is Some(_) || environment is Some(_) {
    return @plan.resolve_renderer(cli_override, environment, None)
  }
  let manifest_renderer = match project_renderer_at(start) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  Ok(manifest_renderer.unwrap_or(@plan.default_renderer))
}

///|
fn is_desktop_renderer(value : String) -> Bool {
  value == "auto" || value == "skia" || value == "wgpu" || value == "sun"
}

///|
fn normalize_desktop_renderer(value : String) -> String? {
  let normalized = value.to_lower()
  if is_desktop_renderer(normalized) {
    Some(normalized)
  } else {
    None
  }
}

///|
/// Resolve the desktop/web renderer:
/// CLI override > `MOUI_RENDERER` > manifest renderer > `auto`.
///
/// `auto` is retained only for manifests that predate the renderer axis or
/// monorepo-style entrypoints without a `moui.project.json`; generated
/// projects carry `renderer: "skia"`. Explicit `sun` never falls back.
pub fn resolve_desktop_renderer(
  start : String,
  cli_override : String?,
) -> Result[String, String] {
  match cli_override {
    Some(value) =>
      match normalize_desktop_renderer(value) {
        Some(renderer) => return Ok(renderer)
        None =>
          return Err(
            "--renderer must be auto, skia, wgpu, or sun, got: " +
            value +
            " (refusing to fall back to skia)",
          )
      }
    None => ()
  }
  match @env.get_env_var(@plan.moui_renderer_env_var) {
    Some(value) =>
      match normalize_desktop_renderer(value) {
        Some(renderer) => return Ok(renderer)
        None =>
          return Err(
            "MOUI_RENDERER must be auto, skia, wgpu, or sun, got: " +
            value +
            " (refusing to fall back to skia)",
          )
      }
    None => ()
  }
  let manifest_renderer = match project_renderer_at(start) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  Ok(manifest_renderer.unwrap_or("auto"))
}

///|
/// Resolve a command-line renderer for `run`, `build`, and `package`.
/// `auto` is a compatibility sentinel for "no renderer-axis override", so it
/// still consults `MOUI_RENDERER` and the project manifest.
pub fn resolve_desktop_command_renderer(
  start : String,
  cli_override : String?,
) -> Result[String, String] {
  let explicit = match cli_override {
    Some(value) if value.to_lower() != "auto" => Some(value)
    _ => None
  }
  resolve_desktop_renderer(start, explicit)
}

///|
/// Resolve a renderer for a brand-new scaffold. There is no manifest yet:
/// CLI override > `MOUI_RENDERER` > `skia`.
pub fn resolve_new_renderer(cli_override : String?) -> Result[String, String] {
  @plan.resolve_renderer(
    cli_override,
    @env.get_env_var(@plan.moui_renderer_env_var),
    None,
  )
}

///|
/// Whether a project module already pins the selected native renderer.
pub fn project_module_has_renderer(
  moon_mod_text : String,
  renderer : String,
) -> Bool {
  moon_mod_text.contains("\"" + @plan.renderer_module(renderer))
}

///|
pub fn project_missing_renderer_message(
  module_name : String,
  renderer : String,
) -> String {
  let renderer_module = @plan.renderer_module(renderer)
  let base = "project module " +
    module_name +
    " does not depend on " +
    renderer_module +
    "; add it to moon.mod (generated " +
    renderer +
    " projects include it)."
  if renderer == "sun" {
    base + " Refusing to fall back to skia."
  } else {
    base
  }
}
