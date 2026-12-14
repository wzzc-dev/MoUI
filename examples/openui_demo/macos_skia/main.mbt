///|
fn main {
  match @transport_native.native_transport_from_env() {
    Some(owner) => @async.run_async_main(() => run_live(owner))
    None => run_canned()
  }
}

///|
fn install_devtools(runtime : @runtime.AppRuntime) -> Unit {
  match @devtools_socket.devtools_port_file_path() {
    Some(port_file) =>
      @devtools_socket.install_devtools_socket(
        runtime,
        port_file~,
        file_path=@devtools_publish.devtools_file_path(),
      )
    None =>
      match @devtools_publish.devtools_file_path() {
        Some(path) =>
          @devtools_publish.install_devtools_publisher(runtime, path~)
        None => ()
      }
  }
}

///|
fn run_canned() -> Unit {
  let environment = @macos_backend.app_environment()
  let runtime = @runtime.new_program_with_dimensions(
    program=@openui_demo_app.program_with_environment(environment),
    width=1040.0,
    height=820.0,
    state_transport=match @native_services.dev_state_transport_path() {
      Some(path) => Some(@native_services.dev_state_transport(path))
      None => None
    },
    transient_transport=match @native_services.dev_transient_transport_path() {
      Some(path) => Some(@native_services.dev_transient_transport(path))
      None => None
    },
  )
  install_devtools(runtime)
  @apphost.run_app("MoUI OpenUI Demo", runtime)
  .render_all(@render_skia.from_env(platform=MacOS))
  .backend(@macos_backend.entry())
  .run()
}

///|
async fn run_live(owner : @transport_native.NativeSseTransport) -> Unit {
  let transport = match @transport_native.live_env_url() {
    Some(url) =>
      owner.live_transport(
        url~,
        headers=@transport_native.live_env_headers(),
        model=@transport_native.live_env_model(),
      )
    None => abort("live transport requires OPENUI_DEMO_STREAM_URL")
  }
  let environment = @macos_backend.app_environment()
  let runtime = @runtime.new_program_with_dimensions(
    program=@openui_demo_app.program_with_environment(
      environment,
      transport=Some(transport),
    ),
    width=1040.0,
    height=820.0,
    state_transport=match @native_services.dev_state_transport_path() {
      Some(path) => Some(@native_services.dev_state_transport(path))
      None => None
    },
    transient_transport=match @native_services.dev_transient_transport_path() {
      Some(path) => Some(@native_services.dev_transient_transport(path))
      None => None
    },
  )
  install_devtools(runtime)
  let window_task : async () -> Unit = async fn() {
    @apphost.run_app("MoUI OpenUI Demo (live)", runtime)
    .render_all(@render_skia.from_env(platform=MacOS))
    .backend(@macos_backend.entry())
    .run_async_pump()
  }
  let worker_task : async () -> Unit = async fn() {
    @transport_native.worker_loop(owner)
  }
  @macos_backend.run_window_with_workers(window=window_task, workers=[
    worker_task,
  ])
}
