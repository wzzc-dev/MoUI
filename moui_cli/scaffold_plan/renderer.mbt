///|
/// Renderer selection axis for standalone MoUI projects.
///
/// `skia` is the mainline default. `sun` is an opt-in external provider from
/// the MoUI-Sun lab; it must never be selected as an implicit fallback.

///|
/// The published Sun renderer package version pinned by generated projects.
/// Sun releases independently from the framework and CLI.
pub let default_moui_sun_renderer_dependency_version : String = "0.11.0"

///|
pub let default_renderer : String = "skia"

///|
pub let moui_renderer_env_var : String = "MOUI_RENDERER"

///|
pub fn is_renderer(value : String) -> Bool {
  value == "skia" || value == "sun"
}

///|
pub fn normalize_renderer(value : String) -> String? {
  let normalized = value.to_lower()
  if is_renderer(normalized) {
    Some(normalized)
  } else {
    None
  }
}

///|
pub fn renderer_module(renderer : String) -> String {
  if renderer == "sun" {
    "wzzc-dev/moui_sun_renderer"
  } else {
    "wzzc-dev/moui_skia_renderer"
  }
}

///|
/// Resolve the renderer with the shared precedence:
/// CLI flag > `MOUI_RENDERER` > project manifest > default (`skia`).
///
/// Invalid values fail closed at the layer that supplied them; this function
/// never falls back to Skia after an explicit value was rejected.
pub fn resolve_renderer(
  cli : String?,
  environment : String?,
  manifest : String?,
) -> Result[String, String] {
  match cli {
    Some(value) =>
      match normalize_renderer(value) {
        Some(renderer) => return Ok(renderer)
        None =>
          return Err(
            "--renderer must be skia or sun, got: " +
            value +
            " (refusing to fall back to skia)",
          )
      }
    None => ()
  }
  match environment {
    Some(value) =>
      match normalize_renderer(value) {
        Some(renderer) => return Ok(renderer)
        None =>
          return Err(
            "MOUI_RENDERER must be skia or sun, got: " +
            value +
            " (refusing to fall back to skia)",
          )
      }
    None => ()
  }
  match manifest {
    Some(value) =>
      match normalize_renderer(value) {
        Some(renderer) => Ok(renderer)
        None =>
          Err(
            "moui.project.json renderer must be skia or sun, got: " +
            value +
            " (refusing to fall back to skia)",
          )
      }
    None => Ok(default_renderer)
  }
}
