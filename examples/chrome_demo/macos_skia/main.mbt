///|
fn main {
  let controls = @services.WindowControlSource::new()
  let runtime = @runtime.new_program_with_dimensions(
    program=@demo.program(controls),
    width=960.0,
    height=620.0,
  )
  @apphost.run_app("MoUI Chrome Demo", runtime)
  .render_all(@render_skia.from_env(platform=MacOS))
  .backend(
    @macos_backend.entry(
      options=@macos_backend.MacosHostAppOptions::new(
        window_controls=Some(controls),
      ),
    ),
  )
  .run()
}
