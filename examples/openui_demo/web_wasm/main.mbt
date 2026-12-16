///|
#export_name("_start")
pub fn start() -> Unit {
  let environment = @services.AppEnvironment::new(
    timer=Some(@web.web_timer_source()),
  )
  let query = web_query()
  let width = @openui_demo_app.query_int(query, "width", 1040).to_double()
  let height = @openui_demo_app.query_int(query, "height", 820).to_double()
  @apphost.run_app(
    "MoUI OpenUI Demo",
    @runtime.new_program_with_dimensions(
      program=@openui_demo_app.program_for_query(environment, query, config => {
        web_transport(config)
      }),
      width~,
      height~,
    ),
  )
  .render_all(@webgpu_adapter.from_env())
  .backend(@web.entry())
  .run()
}
