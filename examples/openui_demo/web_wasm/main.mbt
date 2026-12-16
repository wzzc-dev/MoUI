///|
#export_name("_start")
pub fn start() -> Unit {
  stream_publish_source(stream_to_extern(@openui_demo_app.demo_source()))
  stream_publish_source_chunks(
    stream_to_extern(@openui_demo_app.demo_source_chunks_json()),
  )
  let environment = @services.AppEnvironment::new(
    timer=Some(@web.web_timer_source()),
  )
  @apphost.run_app(
    "MoUI OpenUI Demo",
    @runtime.new_program_with_dimensions(
      program=@openui_demo_app.program_for_query(environment, web_query(), config => {
        web_transport(config)
      }),
      width=1040.0,
      height=820.0,
    ),
  )
  .render_all(@webgpu_adapter.from_env())
  .backend(@web.entry())
  .run()
}
