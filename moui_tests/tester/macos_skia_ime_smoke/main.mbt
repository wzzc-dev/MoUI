///|
fn main {
  @apphost.run_app("MoUI Text Input Smoke", @fixture.runtime())
  .render(@render_skia.raster(font_resolution=EmptyTypeface))
  .backend(
    @macos.entry(
      smoke_options=@macos.MacosHostSmokeOptions::new(
        native_ime_runtime_smoke=true,
      ),
    ),
  )
  .run()
}
