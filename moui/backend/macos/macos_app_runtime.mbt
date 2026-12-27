///|
let macos_first_present_pump_limit = 16

///|
let macos_native_ime_smoke_timeout_ms = 30_000

///|
/// Renderer-neutral macOS composition entry. Renderer factories are resolved
/// after AppKit has created a window and supplied its content-view handle.
pub fn entry(
  options~ : MacosHostAppOptions = MacosHostAppOptions::new(),
  smoke_options~ : MacosHostSmokeOptions = MacosHostSmokeOptions::new(),
) -> @apphost.PlatformEntry {
  @apphost.PlatformEntry::new(
    id="macos",
    launch=request => {
      let binding = macos_surface_binding(request.renderer_providers())
      launch_macos_app(
        request.title(),
        request.runtime(),
        binding~,
        options~,
        smoke_options~,
        window_requests=request.window_requests(),
      )
    },
    launch_async=Some(async fn(request, frame_interval_ms) {
      let binding = macos_surface_binding(request.renderer_providers())
      launch_macos_app_async_pump(
        request.title(),
        request.runtime(),
        binding~,
        options~,
        smoke_options~,
        window_requests=request.window_requests(),
        frame_interval_ms~,
      )
    }),
    install_external_event_loop=Some(macos_install_external_event_loop),
  )
}

///|
fn macos_surface_binding(
  providers : Array[@render.RendererProvider],
) -> MacosSurfaceBinding {
  let image_source = @host_image_native.filesystem_image_source()
  MacosSurfaceBinding::new(
    create_renderer=(window, metrics) => {
      match macos_native_view_handle(window) {
        Some(raw_view) => {
          let renderer_metrics = metrics
          let host_present = @render.PresentTarget::with_partial_present(
            description="macOS host CPU presenter",
            present=frame => {
              macos_present_pixels_to_view(
                raw_view,
                frame.width(),
                frame.height(),
                frame.row_bytes(),
                frame.pixels(),
                frame.pixels().length(),
              ) ==
              0
            },
            present_partial=(frame, rects) => {
              let rect_meta = macos_partial_rect_meta(rects)
              macos_present_partial_pixels_to_view(
                raw_view,
                frame.width(),
                frame.height(),
                frame.pixels(),
                frame.pixels().length(),
                rect_meta,
                rect_meta.length(),
                rects.length(),
              ) ==
              0
            },
          )
          let layer = macos_surface_layer_from_view(
            raw_view,
            renderer_metrics.physical_size.width.ceil().to_int(),
            renderer_metrics.physical_size.height.ceil().to_int(),
            renderer_metrics.scale_factor,
          )
          let native_surface = @render.NativeSurface::new(
            surface_handle=layer,
            present=_ => true,
            resize=next_metrics => {
              ignore(
                macos_surface_layer_from_view(
                  raw_view,
                  next_metrics.physical_size.width.ceil().to_int(),
                  next_metrics.physical_size.height.ceil().to_int(),
                  next_metrics.scale_factor,
                ),
              )
            },
          )
          let surface = @render.HostSurface::new(
            metrics=renderer_metrics,
            cpu_present=Some(host_present),
            native_surface~,
            image_source=Some(image_source),
          )
          @apphost.resolve_renderer_session(providers, surface)
        }
        None => None
      }
    },
    sync_surface=(window, metrics) => {
      match macos_native_view_handle(window) {
        Some(raw_view) =>
          ignore(
            macos_surface_layer_from_view(
              raw_view,
              metrics.physical_size.width.ceil().to_int(),
              metrics.physical_size.height.ceil().to_int(),
              metrics.scale_factor,
            ),
          )
        None => ()
      }
    },
  )
}

///|
fn launch_macos_app(
  title : String,
  runtime : @apphost.AppRuntime,
  binding~ : MacosSurfaceBinding,
  options~ : MacosHostAppOptions = MacosHostAppOptions::new(),
  smoke_options~ : MacosHostSmokeOptions = MacosHostSmokeOptions::new(),
  window_requests~ : @host.WindowRequests = @window_lifecycle.WindowRequestQueue::new().requests(),
) -> Unit {
  let launch = macos_prepare_route_launch(options)
  match launch.role {
    Secondary => macos_finish_route_launch(launch)
    Disabled | Primary | Unavailable => {
      let (event_loop, app) = create_macos_app(
        title,
        runtime,
        binding~,
        options~,
        smoke_options~,
        window_requests~,
        route_intake=launch.intake,
      )
      if smoke_options.native_ime_runtime_smoke {
        run_native_ime_smoke_loop(event_loop, app)
      } else if smoke_options.first_frame_smoke_auto_exit {
        run_app_until_first_present(event_loop, app)
      } else {
        // Performance smoke uses the normal event loop so platform VSync / redraw
        // pacing can produce a continuous present stream. Completion still exits
        // from finish_presented_window once duration + samples are met.
        event_loop.run_app(app)
      }
      macos_finish_route_launch(launch)
    }
  }
}

///|
/// Drive the native IME smoke from outside `finish_presented_window`.
///
/// The first present happens while the primary window is still being shown, so
/// the smoke cannot start until the window becomes key. Once the lifecycle
/// reports `WindowFocused`, this bounded pump starts phase 0 directly: a plain
/// platform redraw only reaches `redraw_window`, while the runtime submits no
/// new frame until the IME phase marks the surface dirty. Later phases still
/// wait for their own presented frame, and the whole run is bounded so a
/// headless or unfocused host fails instead of hanging.
fn run_native_ime_smoke_loop(
  event_loop : @window_macos.EventLoop,
  app : MacosNativeHostBackend,
) -> Unit {
  let started_ms = macos_perf_now_ms()
  while !app.native_ime_runtime_smoke_done && !event_loop.exiting() {
    match event_loop.pump_app_events(Some(1), app) {
      Exit(_) => return ()
      Continue => ()
    }
    match app.core.lifecycle.active_runtime_slot() {
      Some(slot) => {
        if app.native_ime_runtime_smoke_phase == 0 &&
          !app.native_ime_runtime_smoke_done &&
          slot.record.phase == WindowFocused {
          ignore(app.record_native_ime_runtime_smoke(slot.id))
        }
        app.request_platform_redraw(slot.id)
        if slot.record.phase != WindowFocused {
          match app.core.platform_slots.lookup_host(slot.id) {
            Some(platform_slot) => platform_slot.window.focus_window()
            None => ()
          }
        }
      }
      None => ()
    }
    if macos_perf_now_ms() - started_ms >
      macos_native_ime_smoke_timeout_ms.to_double() {
      println(
        "MoUI native IME runtime failed timeout_ms=\{macos_native_ime_smoke_timeout_ms} app=native-ime-smoke",
      )
      app.native_ime_runtime_smoke_done = true
      event_loop.exit()
    }
  }
  event_loop.exit()
}

///|
/// Run a window loop alongside background workers; when the window exits,
/// cancel the workers and return.
///
/// **为什么需要这个函数（而不是让各入口自己写 `@async.all`）**：
/// `@async.all([...])` 要等**每一个**兄弟任务结束才返回。而 GUI 应用的
/// worker 几乎都是 `while true { queue.get() }` 的常驻循环——窗口关掉后
/// window_task 返回，其它 worker 永远不返回，于是 `all` 永不返回、进程
/// 永不退出。用户看到的现象是「点系统信号灯关不掉窗口 / 卡住」：窗口没了、
/// Dock 图标还在、进程只能强杀。
///
/// 这个陷阱在本仓至少复现过 4 次（studio / agent_counter / terminal /
/// mo_workbench 的入口都是同一个写法），所以正确的组合方式必须由**框架**
/// 提供，而不是指望每个入口作者都记得。
///
/// 语义：
/// - `window` 是**主任务**：它返回即代表应用该退出了；
/// - `workers` 是随从：主任务一返回就被取消（`return_immediately`），
///   不阻塞进程退出；
/// - 主任务抛错也照样收敛（错误打印后取消 worker），避免「报错反而卡死」。
///
/// 典型用法（`main` 里）：
/// ```mbt nocheck
/// @macos.run_window_with_workers(
///   window=fn() { ...run_async_pump() },
///   workers=[provider_loop, compile_loop],
/// )
/// ```
pub async fn run_window_with_workers(
  window~ : async () -> Unit,
  workers~ : Array[async () -> Unit],
) -> Unit {
  @async.with_task_group(group => {
    for worker in workers {
      group.spawn_bg(worker)
    }
    window() catch {
      err => println("window loop exited with error: \{err}")
    }
    // 主任务结束 = 应用退出：取消所有常驻 worker，进程随即收敛。
    group.return_immediately(())
  })
}

///|
async fn launch_macos_app_async_pump(
  title : String,
  runtime : @apphost.AppRuntime,
  binding~ : MacosSurfaceBinding,
  options~ : MacosHostAppOptions = MacosHostAppOptions::new(),
  smoke_options~ : MacosHostSmokeOptions = MacosHostSmokeOptions::new(),
  window_requests~ : @host.WindowRequests = @window_lifecycle.WindowRequestQueue::new().requests(),
  frame_interval_ms~ : Int32 = 8,
) -> Unit {
  macos_request_frame_clock()
  let launch = macos_prepare_route_launch(options)
  match launch.role {
    Secondary => macos_finish_route_launch(launch)
    Disabled | Primary | Unavailable => {
      let (event_loop, app) = create_macos_app(
        title,
        runtime,
        binding~,
        options~,
        smoke_options~,
        window_requests~,
        route_intake=launch.intake,
      )
      defer macos_finish_route_launch(launch)
      if smoke_options.first_frame_smoke_auto_exit {
        run_async_pump_until_first_present(event_loop, app, frame_interval_ms)
        macos_stop_frame_clock()
        return ()
      }
      if macos_external_event_loop_installed() {
        // The async runtime pumps AppKit through `MacosAsyncLoop::poll`, so
        // this task only owns the app's lifetime: it returns when the loop
        // exits (or the task is cancelled), which is the app's exit signal.
        app.frame_tick_pacing = macos_frame_pacing_enabled()
        macos_frame_clock_tick_wake.val = true
        macos_async_loop_attach(event_loop, app)
        defer macos_async_loop_release(event_loop)
        macos_async_loop_wait_for_exit()
        return ()
      }
      // A bounded wait on the display clock. The wait normally ends on the next
      // refresh (8.3 ms at 120 Hz, 16.7 ms at 60 Hz); the timeout only keeps a
      // stopped or occluded display from stalling the host.
      let active_wait_ms = 20
      while !event_loop.exiting() {
        // Process input and due events before waiting, so pointer/keyboard latency
        // does not include the refresh wait. The redraw pass then starts on the
        // refresh boundary instead of an arbitrary timer phase.
        match event_loop.pump_app_events(Some(0), app) {
          Exit(_) => {
            macos_stop_frame_clock()
            return ()
          }
          Continue => ()
        }
        let frame_owed = app.core.driver.runtime.needs_redraw() ||
          macos_timer_sub_frame_active() ||
          macos_any_runtime_slot_needs_redraw(app.core.lifecycle)
        let action = macos_frame_wait_action(
          frame_owed~,
          vsync_available=macos_frame_clock_is_running(),
          pacing_enabled=macos_frame_pacing_enabled(),
        )
        match action {
          WaitForVsync => {
            ignore(@window_macos.host_wait_for_vsync(active_wait_ms))
            match event_loop.pump_app_events(Some(0), app) {
              Exit(_) => {
                macos_stop_frame_clock()
                return ()
              }
              Continue => ()
            }
          }
          SleepActive =>
            // No display clock (headless, or the escape hatch is off): keep the
            // previous tight poll so animations still advance.
            @async.sleep(1)
          SleepIdle =>
            // Wait inside AppKit instead of sleeping outside it: a pointer or
            // keyboard event wakes this immediately, so input latency is not
            // bounded by the idle interval. The timeout only returns control
            // so background async workers and timers keep making progress.
            match event_loop.pump_app_events(Some(frame_interval_ms), app) {
              Exit(_) => {
                macos_stop_frame_clock()
                return ()
              }
              Continue => ()
            }
        }
      }
      macos_stop_frame_clock()
    }
  }
}

///|
fn create_macos_app(
  title : String,
  runtime : @apphost.AppRuntime,
  binding~ : MacosSurfaceBinding,
  options~ : MacosHostAppOptions,
  smoke_options~ : MacosHostSmokeOptions,
  window_requests~ : @host.WindowRequests,
  route_intake~ : @window_services.DesktopRouteIntake?,
) -> (@window_macos.EventLoop, MacosNativeHostBackend) {
  // A composition root that did not wire `AppBuilder::window_requests` hands
  // us the unavailable port, whose pushes vanish. Install a backend-owned
  // queue so app-declared window-control intents still reach AppKit.
  let fallback_requests = @window_lifecycle.WindowRequestQueue::new()
  let window_requests = @window_lifecycle.effective_window_requests(
    window_requests,
    fallback_requests.requests(),
  )
  let event_loop = @window_macos.EventLoop::EventLoop()
  let services = macos_service_bridge()
  let mut environment = services.environment_with_system_theme(
    runtime.environment(),
  )
  // Seed the Desktop preset's accent from the host before the first frame;
  // later accent changes arrive as `AccentColorChanged` window events.
  match event_loop.system_accent_color() {
    Some(argb) =>
      environment = environment.with_system_accent(
        Some(@core.Color::from_argb(argb)),
      )
    None => ()
  }
  runtime.set_environment(
    macos_environment_with_accessibility_settings(environment),
  )
  let app = MacosNativeHostBackend::{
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
    accessibility_state: MacosAccessibilityState::new(),
    transparent_titlebar: options.transparent_titlebar,
    show_after_first_present: options.show_after_first_present,
    platform_attributes: options.platform_attributes,
    // The Dock icon must be applied after `did_finish_launching`: the launch
    // policy switch re-registers the app with the Dock, which resets any icon
    // set earlier back to the generic system icon. `on_ready` runs after the
    // primary window is ready and the default menu is installed, so the icon
    // sticks; applying it before the app's own on_ready callback keeps an
    // explicit user override (e.g. `set_application_icon_path`) winning.
    on_ready: Some(() => {
      macos_apply_dock_icon(options.dock_icon_path)
      match options.on_ready {
        Some(callback) => callback()
        None => ()
      }
    }),
    min_window_size: options.min_window_size,
    window_drag: options.window_drag,
    window_controls: options.window_controls,
    quit_intent: options.quit_intent,
    window_background: options.window_background,
    window_drag_applied: None,
    window_drag_window: None,
    frame_tick_pacing: false,
    native_ime_runtime_smoke: smoke_options.native_ime_runtime_smoke,
    native_ime_runtime_smoke_in_present: false,
    native_ime_runtime_smoke_done: false,
    slider_drag_smoke: smoke_options.slider_drag_smoke,
    slider_drag_smoke_done: false,
    slider_drag_smoke_down_dispatched: false,
    slider_drag_smoke_x: 0.0,
    slider_drag_smoke_last_present_ms: 0.0,
    slider_drag_smoke_intervals_ms: [],
    native_ime_runtime_smoke_phase: 0,
    native_ime_runtime_smoke_wait_redraws: 0,
    native_ime_runtime_smoke_before_commit_text: "",
    performance_smoke_duration_ms: smoke_options.performance_smoke_duration_ms,
    performance_smoke_warm_up_presents: smoke_options.performance_smoke_warm_up_presents,
    performance_smoke_refresh_hz: smoke_options.performance_smoke_refresh_hz,
    performance_smoke_active: smoke_options.performance_enabled() &&
    !smoke_options.first_frame_smoke_auto_exit,
    performance_smoke_presented: 0,
    performance_smoke_started_ms: 0.0,
    performance_smoke_measure_started_ms: 0.0,
    performance_smoke_last_present_ms: 0.0,
    performance_smoke_last_checkpoint_ms: 0.0,
    performance_smoke_intervals_ms: [],
    promotion_lifecycle_enabled: smoke_options.promotion_lifecycle_enabled &&
    smoke_options.performance_enabled() &&
    !smoke_options.first_frame_smoke_auto_exit,
    promotion_surface_cycles_target: smoke_options.promotion_surface_cycles,
    promotion_fg_bg_cycles_target: smoke_options.promotion_fg_bg_cycles,
    promotion_context_loss_target: smoke_options.promotion_context_loss_count,
    promotion_phase: 0,
    promotion_surface_cycles_done: 0,
    promotion_fg_bg_cycles_done: 0,
    promotion_context_loss_done: 0,
    promotion_context_loss_injected: 0,
    promotion_wait_presents: 0,
    promotion_mailbox_ok: false,
    promotion_readback_eliminated: false,
    promotion_runtime_preserved: true,
    promotion_automatic_fallback: false,
    promotion_recovered_within_vsyncs: 0,
    promotion_recovery_count_before: 0,
    promotion_recovery_count_after: 0,
    promotion_fallback_count: 0,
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
fn run_app_until_first_present(
  event_loop : @window_macos.EventLoop,
  app : MacosNativeHostBackend,
) -> Unit {
  let mut remaining = macos_first_present_pump_limit
  while remaining > 0 && !event_loop.exiting() {
    match event_loop.pump_app_events(Some(1), app) {
      Exit(_) => return ()
      Continue => ()
    }
    remaining = remaining - 1
  }
  if app.core.first_frame_smoke_auto_exit {
    println(
      "macOS renderer first-frame smoke did not present before pump limit",
    )
    event_loop.exit()
  }
}

///|
/// Cooperative counterpart to `run_app_until_first_present`.
///
/// The async pump owns the frame loop, so the synchronous bounded pump cannot
/// be reused verbatim: this one yields to the runtime between attempts, which
/// keeps sibling background tasks making progress while the window settles.
/// The bound matters — without it a first frame that never presents would spin
/// forever and stall CI instead of failing it.
async fn run_async_pump_until_first_present(
  event_loop : @window_macos.EventLoop,
  app : MacosNativeHostBackend,
  frame_interval_ms : Int32,
) -> Unit {
  let mut remaining = macos_first_present_pump_limit
  while remaining > 0 && !event_loop.exiting() {
    match event_loop.pump_app_events(Some(1), app) {
      Exit(_) => {
        macos_stop_frame_clock()
        return ()
      }
      Continue => ()
    }
    remaining = remaining - 1
    @async.sleep(frame_interval_ms)
  }
  macos_stop_frame_clock()
  if app.core.first_frame_smoke_auto_exit {
    println(
      "macOS renderer first-frame smoke did not present before pump limit",
    )
    event_loop.exit()
  }
}
