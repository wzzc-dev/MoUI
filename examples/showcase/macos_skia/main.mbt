///|
fn main {
  // P2b matching-host probe. Default showcase behavior is unchanged unless the
  // probe env flag is set; the route log is the L3 observation surface.
  let single_instance_probe = @showcase.env_flag("MOUI_SINGLE_INSTANCE_PROBE")
  let share_probe = @showcase.env_flag("MOUI_SHARE_PROBE")
  let print_probe = @showcase.env_flag("MOUI_PRINT_PROBE")
  let routes = @services.RouteSource::new()
  if single_instance_probe {
    let subscription = routes.subscription(
      key="p2b-route-probe",
      label="P2b route probe",
      map=event => {
        println("P2B-ROUTE source=" + event.source + " target=" + event.route())
        Some(event)
      },
    )
    ignore(subscription.runtime_sources()[0].start(_ => ()))
  }
  let environment = @macos_backend.app_environment(
    routes=if single_instance_probe { Some(routes) } else { None },
  )
  let runtime = @showcase.runtime(
    host_summary=@macos_backend.macos_capability_summary(),
    environment~,
    initial_section_code=if @showcase.env_flag("MOUI_ACCESSIBILITY_PROBE") {
      2
    } else {
      0
    },
    transient_transport=match @native_services.dev_transient_transport_path() {
      Some(path) => Some(@native_services.dev_transient_transport(path))
      None => None
    },
    route_host=if single_instance_probe {
      Some(
        @showcase.route_host(
          source=routes,
          push=_ => (),
          replace=_ => (),
          back=() => (),
          forward=() => (),
        ),
      )
    } else {
      None
    },
  )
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
  @apphost.run_app("MoUI Showcase", runtime)
  // .render(@render_skia.raster())
  .render(@render_skia.gpu(platform=MacOS))
  .backend(
    @macos_backend.entry(
      smoke_options=@macos_backend.MacosHostSmokeOptions::new(
        first_frame_smoke_auto_exit=@showcase.env_flag("MOUI_FIRST_FRAME_EXIT"),
      ),
      options=@macos_backend.MacosHostAppOptions::new(
        routes=if single_instance_probe { Some(routes) } else { None },
        single_instance=if single_instance_probe {
          @services.SingleInstanceOptions::enabled(
            key="dev.wzzc.moui.showcase.p2b",
          )
        } else {
          @services.SingleInstanceOptions::disabled()
        },
        on_ready=Some(() => {
          if share_probe {
            // `on_ready` runs before AppKit orders the first window front and
            // makes it key. Wait for the first delayed timer tick so the share
            // probe observes a visible main window instead of racing startup.
            let timer = @macos_backend.macos_timer_source()
            let subscription = timer.subscription(
              interval_ms=400.0,
              key="p2c-share-probe",
              label="P2c share probe",
              map=_ => (),
            )
            let ticks = Ref(0)
            let cancel : Ref[(() -> Unit)?] = Ref(None)
            let request_share = () => {
              println("MOUI_P2C_SHARE_REQUEST")
              let task = environment
                .services()
                .platform()
                .sharing()
                .share(
                  @services.ShareRequest::new(
                    title="MoUI P2c Share Probe",
                    text="Native macOS share picker L3",
                    url=Some("https://example.test/moui-p2c"),
                  ),
                )
              ignore(
                task.start(result => {
                  match result {
                    Success(_) => println("MOUI_P2C_SHARE_OK")
                    Failure(error) =>
                      println(
                        "MOUI_P2C_SHARE_FAILURE " +
                        error.code +
                        ": " +
                        error.message,
                      )
                    Cancelled => println("MOUI_P2C_SHARE_CANCELLED")
                  }
                }),
              )
            }
            let handle = subscription.runtime_sources()[0].start(_ => {
              ticks.val = ticks.val + 1
              // The timer source fires once immediately; the second tick is
              // the delayed observation point after window presentation.
              if ticks.val == 2 {
                match cancel.val {
                  Some(stop) => stop()
                  None => ()
                }
                request_share()
              }
            })
            cancel.val = handle
          }
          if print_probe {
            // Match the share probe's delayed observation point so the sheet
            // is requested only after AppKit makes the first window key.
            let timer = @macos_backend.macos_timer_source()
            let subscription = timer.subscription(
              interval_ms=400.0,
              key="p2d-print-probe",
              label="P2d print probe",
              map=_ => (),
            )
            let ticks = Ref(0)
            let cancel : Ref[(() -> Unit)?] = Ref(None)
            let request_print = () => {
              println("MOUI_P2D_PRINT_REQUEST")
              let task = environment
                .services()
                .platform()
                .printing()
                .print(
                  @services.PrintRequest::new(
                    title="MoUI P2d Print Probe",
                    text="MoUI P2d native print probe\nLine 2: The print panel should be visible.\nLine 3: Escape cancels without terminating the app.",
                  ),
                )
              ignore(
                task.start(result => {
                  match result {
                    Success(_) => println("MOUI_P2D_PRINT_OK")
                    Failure(error) =>
                      println(
                        "MOUI_P2D_PRINT_FAILURE " +
                        error.code +
                        ": " +
                        error.message,
                      )
                    Cancelled => println("MOUI_P2D_PRINT_CANCELLED")
                  }
                }),
              )
            }
            let handle = subscription.runtime_sources()[0].start(_ => {
              ticks.val = ticks.val + 1
              if ticks.val == 2 {
                match cancel.val {
                  Some(stop) => stop()
                  None => ()
                }
                request_print()
              }
            })
            cancel.val = handle
          }
          if @showcase.env_flag("MOUI_ACCESSIBILITY_PROBE") {
            @macos_backend.application_menu_on_ready(
              @showcase.accessibility_probe_menus(),
              runtime,
            )()
          }
        }),
      ),
    ),
  )
  .run()
}
