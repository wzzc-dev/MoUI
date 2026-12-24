///|
/// Renderer-neutral Linux composition entry. Concrete renderer factories are
/// supplied by the application and are resolved only after a native window
/// exists and can provide its host surface kit.
pub fn entry(
  options~ : LinuxHostAppOptions = LinuxHostAppOptions::new(),
  smoke_options~ : LinuxHostSmokeOptions = LinuxHostSmokeOptions::new(),
) -> @apphost.PlatformEntry {
  @apphost.PlatformEntry::new(
    id="linux",
    launch=request => {
      let binding = linux_surface_binding(request.renderer_providers())
      launch_linux_app(
        request.title(),
        request.runtime(),
        binding~,
        options~,
        smoke_options~,
        window_requests=request.window_requests(),
      )
    },
    launch_async=Some(async fn(request, frame_interval_ms) {
      let binding = linux_surface_binding(request.renderer_providers())
      launch_linux_app_async_pump(
        request.title(),
        request.runtime(),
        binding~,
        options~,
        window_requests=request.window_requests(),
        frame_interval_ms~,
      )
    }),
  )
}

///|
fn linux_surface_binding(
  providers : Array[@render.RendererProvider],
) -> LinuxSurfaceBinding {
  let image_source = @host_image_native.filesystem_image_source()
  LinuxSurfaceBinding::new(create_renderer=(window, metrics) => {
    let renderer_metrics = metrics
    let host_present = @render.PresentTarget::new(
      description="Linux host CPU presenter",
      present=frame => {
        window.present_rgba_pixels(
          frame.width(),
          frame.height(),
          frame.row_bytes(),
          frame.pixels(),
        ) ==
        0
      },
    )
    // X11 windows omit the display handle on purpose: the GPU provider
    // rejects Linux surfaces without one (`skia_native_surface_error`), which
    // steers hybrid resolution to the CPU raster route. The GPU route is
    // Vulkan-Wayland only; forwarding an Xlib `Display*` there would be
    // misinterpreted as a `wl_display`.
    let display_handle = match window.windowing_backend() {
      X11 => None
      Wayland => Some(window.wl_display())
    }
    let native_surface = @render.NativeSurface::new(
      surface_handle=window.wl_surface(),
      display_handle~,
      present=_ => true,
    )
    let surface = @render.HostSurface::new(
      metrics=renderer_metrics,
      cpu_present=Some(host_present),
      native_surface~,
      image_source=Some(image_source),
    )
    @apphost.resolve_renderer_session(providers, surface)
  })
}

///|
fn launch_linux_app(
  title : String,
  runtime : @apphost.AppRuntime,
  binding~ : LinuxSurfaceBinding,
  options~ : LinuxHostAppOptions,
  smoke_options~ : LinuxHostSmokeOptions,
  window_requests~ : @host.WindowRequests,
) -> Unit {
  let launch = linux_prepare_route_launch(options)
  match launch.role {
    Secondary => linux_finish_route_launch(launch)
    Disabled | Primary | Unavailable => {
      let (event_loop, app) = create_linux_app(
        title,
        runtime,
        binding~,
        options~,
        smoke_options~,
        window_requests~,
        route_intake=launch.intake,
      )
      event_loop.run_app(app)
      linux_finish_route_launch(launch)
    }
  }
}

///|
async fn launch_linux_app_async_pump(
  title : String,
  runtime : @apphost.AppRuntime,
  binding~ : LinuxSurfaceBinding,
  options~ : LinuxHostAppOptions,
  window_requests~ : @host.WindowRequests,
  frame_interval_ms~ : Int32,
) -> Unit {
  let launch = linux_prepare_route_launch(options)
  if launch.role is Secondary {
    linux_finish_route_launch(launch)
    return ()
  }
  let (event_loop, app) = create_linux_app(
    title,
    runtime,
    binding~,
    options~,
    smoke_options=LinuxHostSmokeOptions::new(),
    window_requests~,
    route_intake=launch.intake,
  )
  defer linux_finish_route_launch(launch)
  while !event_loop.exiting() {
    // `None` runs one non-blocking message-loop turn, including AboutToWait.
    // Some(0) skips AboutToWait, which starves GLib timers and AT-SPI D-Bus
    // servicing while the host loop is otherwise idle.
    match event_loop.pump_app_events(None, app) {
      Exit(_) => return ()
      Continue => ()
    }
    @async.sleep(frame_interval_ms)
  }
}

///|
fn create_linux_app(
  title : String,
  runtime : @apphost.AppRuntime,
  binding~ : LinuxSurfaceBinding,
  options~ : LinuxHostAppOptions,
  smoke_options~ : LinuxHostSmokeOptions,
  window_requests~ : @host.WindowRequests,
  route_intake~ : @window_services.DesktopRouteIntake?,
) -> (@window_linux.EventLoop, LinuxNativeHostBackend) {
  // A composition root that did not wire `AppBuilder::window_requests` hands
  // us the unavailable port, whose pushes vanish. Install a backend-owned
  // queue so window-control intents and CSD button requests still flow.
  let fallback_requests = @window_lifecycle.WindowRequestQueue::new()
  let window_requests = @window_lifecycle.effective_window_requests(
    window_requests,
    fallback_requests.requests(),
  )
  let event_loop = @window_linux.EventLoop::new()
  let services = linux_service_bridge(
    system_theme=linux_color_scheme_from_theme(event_loop.system_theme()),
  )
  runtime.set_environment(
    linux_environment_with_accessibility_settings(
      services.environment_with_system_theme(runtime.environment()),
    ),
  )
  let app = LinuxNativeHostBackend::{
    core: @window_host.DesktopNativeHostBackendCore::new(
      title~,
      runtime~,
      window_requests~,
      surface_binding=binding,
      services=@window_services.WindowServiceState::new(bridge=services),
      scene_resolver=options.scene_resolver,
      event_sources=options.event_sources,
      frame_clock=options.frame_clock,
      driver_hooks=options.driver_hooks,
      platform_view_plugins=options.platform_view_plugins,
      first_frame_smoke_auto_exit=smoke_options.first_frame_smoke_auto_exit,
    ),
    atspi_state: LinuxAtspiHostState::new(),
    accessibility_probe_exit_at_ms: if smoke_options.accessibility_probe_exit_ms >
      0 {
      Some(
        linux_monotonic_now_ms() +
        smoke_options.accessibility_probe_exit_ms.to_double(),
      )
    } else {
      None
    },
    transparent_titlebar: options.transparent_titlebar,
    platform_attributes: options.platform_attributes,
    window_controls: options.window_controls,
    quit_intent: options.quit_intent,
    titlebar_press: None,
    titlebar_hover: None,
    route_intake,
  }
  app.core.driver.set_redraw_scheduler(() => app.request_redraw())
  ignore(
    @window_host.install_quit_intent_handler(
      options.quit_intent,
      app.core.lifecycle,
      exit=() => event_loop.exit(),
    ),
  )
  @apphost.install_platform_view_plugins(options.platform_view_plugins, (
    window_ptr,
    id,
    event,
  ) => app.dispatch_platform_view_event_from_plugin(window_ptr, id, event))
  (event_loop, app)
}

///|
fn linux_color_scheme_from_theme(
  theme : @window_core.Theme?,
) -> @core.ColorScheme {
  match theme {
    Some(Dark) => Dark
    _ => Light
  }
}

///|
pub fn linux_adjust_host_event_for_client_decorations(
  event : @host.Event,
  decorations : LinuxClientDecorationState,
) -> @host.Event? {
  if !decorations.active {
    Some(event)
  } else {
    match event {
      Pointer(pointer) => {
        let y = pointer.position.y - decorations.titlebar_height
        if y < 0.0 {
          None
        } else {
          Some(
            Pointer(
              @core.PointerEvent::new(
                position=@core.Point::new(x=pointer.position.x, y~),
                phase=pointer.phase,
                button=pointer.button,
                wheel_delta=pointer.wheel_delta,
                modifiers=pointer.modifiers,
                id=pointer.id,
                pressure=pointer.pressure,
              ),
            ),
          )
        }
      }
      Scroll(scroll) => {
        let y = scroll.position.y - decorations.titlebar_height
        if y < 0.0 {
          None
        } else {
          Some(
            Scroll(
              @host.HostScrollEvent::new(
                position=@core.Point::new(x=scroll.position.x, y~),
                delta=scroll.delta,
                phase=scroll.phase,
              ),
            ),
          )
        }
      }
      DragDrop(drop) =>
        match drop.position {
          Some(position) => {
            let y = position.y - decorations.titlebar_height
            let paths = drop.paths.copy()
            if y < 0.0 {
              None
            } else {
              Some(
                DragDrop(
                  @core.DragDropEvent::new(
                    phase=drop.phase,
                    paths~,
                    position=Some(@core.Point::new(x=position.x, y~)),
                  ),
                ),
              )
            }
          }
          None => Some(event)
        }
      Resized(metrics) => Some(Resized(metrics))
      _ => Some(event)
    }
  }
}

///|
