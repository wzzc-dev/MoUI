///|
fn has_flag(args : Array[String], flag : String) -> Bool {
  let mut index = 0
  while index < args.length() {
    if args[index] == flag {
      return true
    }
    index = index + 1
  }
  false
}

///|
fn preview_density(args : Array[String]) -> @gallery_app.PreviewDensity {
  if has_flag(args, "--compact") {
    @gallery_app.PreviewDensity::Compact
  } else if has_flag(args, "--comfortable") {
    @gallery_app.PreviewDensity::Comfortable
  } else {
    @gallery_app.PreviewDensity::Standard
  }
}

///|
fn main {
  let args = @env.args()
  // Resolve through a Desktop `ThemeSpec` (not just a resolved theme) so a
  // host `ThemeChanged(Dark)` rebuild keeps the preset and its metrics.
  let environment = @moui.Environment::neutral().with_theme_spec(
    @views.desktop_theme_spec(),
  )
  if has_flag(args, "--modern") || has_flag(args, "--preview") {
    let model = @gallery_app.preview_model(
      @gallery_app.PreviewPreset::Modern,
      has_flag(args, "--dark"),
      preview_density(args),
    )
    let runtime = @runtime.new_program_with_dimensions(
      program=@gallery_app.preview_program_with_model(model),
      width=1080.0,
      height=820.0,
      environment~,
    )
    @apphost.run_app("MoUI Gallery · Modern preview", runtime)
    .render_all(@render_skia.from_env(platform=MacOS))
    .backend(@macos.entry())
    .run()
  } else {
    let runtime = @runtime.new_program_with_dimensions(
      program=@gallery_app.program(),
      width=1080.0,
      height=820.0,
      environment~,
    )
    @apphost.run_app("MoUI Gallery", runtime)
    .render_all(@render_skia.from_env(platform=MacOS))
    .backend(@macos.entry())
    .run()
  }
}
