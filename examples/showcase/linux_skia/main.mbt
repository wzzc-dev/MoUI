///|
fn main {
  let runtime = @showcase.runtime(
    host_summary=@linux_backend.linux_capability_summary(),
    environment=@linux_backend.app_environment(),
    initial_section_code=if @showcase.env_flag("MOUI_ACCESSIBILITY_PROBE") {
      2
    } else {
      0
    },
  )
  @apphost.run_app("MoUI Showcase", runtime)
  .render_all(@render_skia.from_env(platform=Linux))
  .backend(
    @linux_backend.entry(
      smoke_options=@linux_backend.LinuxHostSmokeOptions::new(
        first_frame_smoke_auto_exit=@showcase.env_flag("MOUI_FIRST_FRAME_EXIT"),
        accessibility_probe_exit_ms=@showcase.env_int(
          "MOUI_ACCESSIBILITY_PROBE_EXIT_MS",
        ).unwrap_or(0),
      ),
    ),
  )
  .run()
}
