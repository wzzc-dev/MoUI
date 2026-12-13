///|
#export_name("_start")
pub fn start() -> Unit {
  let environment = @services.AppEnvironment::new(
    timer=Some(@web.web_timer_source()),
  )
  @apphost.run_app(
    "MoUI OpenUI Demo",
    @runtime.new_program_with_dimensions(
      program=@openui_demo_app.program_with_environment(environment),
      width=1040.0,
      height=820.0,
    ),
  )
  .render_all(@webgpu_adapter.from_env())
  .backend(@web.entry())
  .run()
}
