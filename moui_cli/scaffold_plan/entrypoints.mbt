///|
pub fn mobile_entrypoint_pkg_text(
  module_name : String,
  platform : String,
  renderer~ : String = "skia",
) -> String {
  let renderer_import = if renderer == "sun" {
    "  \"wzzc-dev/moui_sun_renderer\" @render_sun,"
  } else {
    "  \"wzzc-dev/moui_skia_renderer\" @render_skia,"
  }
  let template =
    #|import {
    #|  "wzzc-dev/moui/runtime",
    #|  "wzzc-dev/moui/apphost",
    #|  "wzzc-dev/moui/backend/__PLATFORM__" @platform_host,
    #|__RENDERER_IMPORT__
    #|  "__MODULE__/app" @app,
    #|}
    #|
    #|supported_targets = "native"
    #|
    #|pkgtype(kind: "executable")
    #|
    #|options(
    #|  targets: { "main.mbt": [ "native" ] },
    #|)
  template
  .replace_all(old="__MODULE__", new=module_name)
  .replace_all(old="__PLATFORM__", new=platform)
  .replace_all(old="__RENDERER_IMPORT__", new=renderer_import)
}

///|
pub fn mobile_entrypoint_main_text(
  platform : String,
  renderer~ : String = "skia",
) -> String {
  let skia_platform = match platform {
    "android" => "Android"
    "ios" => "IOS"
    "harmonyos" => "HarmonyOS"
    _ => abort("unsupported embedded-runtime platform: " + platform)
  }
  let renderer_line = if renderer == "sun" {
    ".render(@render_sun.raster())"
  } else {
    ".render_all(@render_skia.from_env(platform=@render_skia.NativeGpuPlatform::__SKIA_PLATFORM__))".replace_all(
      old="__SKIA_PLATFORM__",
      new=skia_platform,
    )
  }
  let template =
    #|///|
    #|/// Embedded runtime composition root.
    #|fn main {
    #|  let environment = @platform_host.app_environment()
    #|  let runtime = @runtime.new_program_with_dimensions(
    #|    program=@app.program_with_environment(environment),
    #|    width=320.0,
    #|    height=640.0,
    #|  )
    #|  @apphost.run_app("MoUI app (window-hosted)", runtime)
    #|    __RENDERER_LINE__
    #|    .backend(@platform_host.entry())
    #|    .run()
    #|}
  template.replace_all(old="__RENDERER_LINE__", new=renderer_line)
}
