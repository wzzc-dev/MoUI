///|
fn MacosNativeHostBackend::dispatch_window_event(
  self : MacosNativeHostBackend,
  window_id : @host.WindowId,
  event : @window_core.WindowEvent,
) -> Unit {
  match event {
    ModifiersChanged(modifiers) =>
      self.core.modifiers = @window_input.modifiers_to_core(modifiers)
    _ => ()
  }
  match
    @window_input.window_event_to_host_with_modifiers(
      event,
      self.core.last_pointer,
      self.core.modifiers,
      scale_factor=self.current_scale_factor(window_id),
    ) {
    Some(host_event) => self.dispatch_host_event(window_id, host_event)
    None => ()
  }
}

///|
/// Dispatch a platform-neutral event that has already crossed the Platform
/// Bridge. Native keyboard decoding still enters through `dispatch_window_event`.
fn MacosNativeHostBackend::dispatch_host_event(
  self : MacosNativeHostBackend,
  window_id : @host.WindowId,
  host_event : @host.Event,
) -> Unit {
  @window_host.dispatch_host_event(
    self.core.lifecycle,
    self.core.input,
    self.core.services,
    window_id,
    host_event,
    adjust=event => Some(event),
  )
}

///|
/// Push an app-declared drag band to one surface, skipping unchanged work.
///
/// Extracted from `MacosNativeHostBackend::sync_window_drag_region` so the
/// target-selection and revision-gating rules are testable without a live
/// AppKit window: `set_region` stands in for the native call.
///
/// `applied`/`applied_window` describe what the previous push covered. A
/// different target surface always re-pushes, because the band is per-surface
/// state. `available` reports whether the surface can accept a band yet; when
/// it cannot, the previous `applied` is returned unchanged so the pending
/// declaration is retried on a later tick instead of being recorded as done.
fn push_window_drag_region_to_surface(
  source : @services.WindowDragRegionSource,
  window_id : @host.WindowId,
  applied : Int32?,
  applied_window : @host.WindowId?,
  available : Bool,
  set_region : (@core.Rect?) -> Unit,
) -> (Int32?, @host.WindowId?) {
  if !available {
    return (applied, applied_window)
  }
  let effective = match applied_window {
    Some(previous) => if previous == window_id { applied } else { None }
    None => None
  }
  let next = @services.apply_window_drag_region(source, effective, region => {
    set_region(region)
    true
  })
  (next, Some(window_id))
}

///|
/// Push the app-declared drag band to AppKit when, and only when, the declared
/// geometry changed since the last successful push.
///
/// This runs on the host loop tick rather than at declaration time because the
/// app may declare its band before any window exists.
fn MacosNativeHostBackend::sync_window_drag_region(
  self : MacosNativeHostBackend,
) -> Unit {
  let source = match self.window_drag {
    Some(source) => source
    None => return ()
  }
  let window_id = match self.core.lifecycle.active_runtime_slot() {
    Some(slot) => slot.id
    None => return ()
  }
  let actions = match self.core.lifecycle.surface_actions(window_id) {
    Some(actions) => actions
    None => return ()
  }
  // The presenter only accepts a band once it has a native view.
  let available = (actions.native_view_handle)() is Some(_)
  let (applied, applied_window) = push_window_drag_region_to_surface(
    source,
    window_id,
    self.window_drag_applied,
    self.window_drag_window,
    available,
    region => (actions.set_drag_region)(region),
  )
  self.window_drag_applied = applied
  self.window_drag_window = applied_window
}

///|
fn MacosNativeHostBackend::drain_window_requests(
  self : MacosNativeHostBackend,
  event_loop : @window_macos.ActiveEventLoop,
) -> Unit {
  match self.quit_intent {
    Some(source) => if source.drain() { return }
    None => ()
  }
  self.sync_observed_window_control_state()
  // App-declared window-control intents become logical requests before the
  // queue is drained, so one tick both enqueues and applies them.
  @window_host.sync_window_controls(
    self.window_controls,
    self.core.lifecycle,
    macos_window_control_capabilities(),
  )
  self.core.lifecycle.drain_window_requests(request => {
    self.apply_window_request(event_loop, request)
  })
}

///|
/// macOS exposes native zoom and fullscreen queries, so AppKit-driven changes
/// (green-button zoom, fullscreen titlebar control, system transitions) enter
/// the lifecycle record and reach app chrome through the normal mirror.
fn MacosNativeHostBackend::sync_observed_window_control_state(
  self : MacosNativeHostBackend,
) -> Unit {
  let id = match self.core.lifecycle.active_runtime_slot() {
    Some(slot) => slot.id
    None => return
  }
  let platform_slot = match self.core.platform_slots.lookup_host(id) {
    Some(slot) => slot
    None => return
  }
  self.core.lifecycle.record_observed_window_state(
    id,
    maximized=platform_slot.window.is_maximized(),
    fullscreen=platform_slot.window.is_fullscreen(),
  )
}

///|
fn macos_window_control_capabilities() -> @services.WindowControlCapabilities {
  // AppKit can change the style mask, but matching-host L3 observed the
  // titlebar and traffic lights remain visible after `set_decorations(false)`.
  // Do not claim a visual guarantee the native surface does not provide.
  {
    minimize: true,
    maximize: true,
    show: true,
    fullscreen: true,
    decorations: false,
  }
}

///|
fn MacosNativeHostBackend::apply_window_request(
  self : MacosNativeHostBackend,
  event_loop : @window_macos.ActiveEventLoop,
  request : @host.WindowRequest,
) -> @host.WindowRequestResult {
  @window_host.apply_window_request(
    self.core.lifecycle,
    self.core.input,
    self.core.services,
    request,
    open_window=open_request => self.open_window(event_loop, open_request),
    dispose_window=id => self.dispose_window(id),
    exit=() => event_loop.exit(),
  )
}

///|
fn MacosNativeHostBackend::open_window(
  self : MacosNativeHostBackend,
  event_loop : @window_macos.ActiveEventLoop,
  request : @host.WindowOpenRequest,
) -> @host.WindowRequestResult {
  match self.core.lifecycle.open_resolution(request) {
    OpenRejected(message) => WindowRejected(message)
    OpenResolved(resolved) => self.create_resolved_window(event_loop, resolved)
  }
}

///|
fn MacosNativeHostBackend::create_resolved_window(
  self : MacosNativeHostBackend,
  event_loop : @window_macos.ActiveEventLoop,
  resolved : @window_lifecycle.WindowResolvedOpen,
) -> @host.WindowRequestResult {
  let platform = @window_core.PlatformWindowAttributes::default()
    .with_fullsize_content_view(true)
    .with_titlebar_transparent(true)
    .with_movable_by_window_background(true)
  let attributes = @window_core.WindowAttributes::default()
    .with_title(resolved.record.title)
    .with_surface_size(
      @window_input.core_size_to_window_surface_size(
        resolved.record.metrics.logical_size,
      ),
    )
    .with_platform_attributes(platform)
  let window : @window_macos.Window? = Some(
    event_loop.try_create_window(attributes),
  ) catch {
    err => {
      println("error creating macOS window: \{err}")
      None
    }
  }
  match window {
    Some(window) => self.attach_resolved_window(window, resolved)
    None => {
      self.core.lifecycle.rollback_window_record(resolved.id)
      WindowRejected("failed to create macOS window")
    }
  }
}

///|
fn MacosNativeHostBackend::attach_resolved_window(
  self : MacosNativeHostBackend,
  window : @window_macos.Window,
  resolved : @window_lifecycle.WindowResolvedOpen,
) -> @host.WindowRequestResult {
  let metrics = @window_input.surface_metrics_from_physical(
    window.surface_size(),
    scale_factor=window.scale_factor(),
  )
  match (self.core.surface_binding.create_renderer)(window, metrics) {
    Some(resolution) => {
      let renderer = resolution
      ignore(self.core.lifecycle.window_registry().resize(resolved.id, metrics))
      ignore(
        self.core.lifecycle
        .runtime_slots()
        .sync_open_from_registry(self.core.lifecycle.window_registry()),
      )
      let record = match
        self.core.lifecycle.window_registry().lookup(resolved.id) {
        Some(record) => record
        None => resolved.record
      }
      let driver = @apphost.HostRuntimeDriver::new(
        runtime=resolved.instance.runtime,
        schedule_redraw=() => (),
      )
      driver.set_redraw_scheduler(() => {
        self.request_redraw_window_if_needed(resolved.id)
      })
      driver.set_environment(
        macos_environment_with_accessibility_settings(
          self.core.services
          .bridge()
          .environment_with_system_theme(driver.environment()),
        ),
      )
      driver.set_text_system(renderer.text_system())
      ignore(driver.dispatch(Resized(metrics)))
      ignore(
        self.core.lifecycle.register_runtime_slot(
          @window_lifecycle.WindowRuntimeSlot::from_driver(record~, driver~),
        ),
      )
      ignore(
        self.core.lifecycle.bind_platform_window(
          platform_id=window.id(),
          window_id=resolved.id,
        ),
      )
      ignore(
        self.core.platform_slots.insert(
          @window_lifecycle.WindowSlot::new(
            host_id=resolved.id,
            window~,
            extra=(),
          ),
        ),
      )
      ignore(
        @window_host.attach_window_surface(
          self.core.lifecycle,
          self.core.frames,
          self.core.images,
          resolved.id,
          renderer,
          self.macos_surface_actions(window, renderer),
        ),
      )
      self.sync_accessibility_window(resolved.id)
      self.request_platform_redraw(resolved.id)
      WindowOpened(resolved.id)
    }
    None => {
      window.drop()
      self.core.lifecycle.rollback_window_record(resolved.id)
      WindowRejected("failed to create macOS renderer")
    }
  }
}

///|
fn MacosNativeHostBackend::register_primary_runtime_slot(
  self : MacosNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  self.core.lifecycle.register_primary_runtime_slot(window_id, self.core.driver)
}

///|
fn MacosNativeHostBackend::current_scale_factor(
  self : MacosNativeHostBackend,
  window_id : @host.WindowId,
) -> Double {
  match self.core.platform_slots.lookup_host(window_id) {
    Some(slot) => slot.window.scale_factor()
    None => 1.0
  }
}

///|
fn MacosNativeHostBackend::request_redraw(
  self : MacosNativeHostBackend,
) -> Unit {
  if self.frame_tick_pacing {
    if macos_any_runtime_slot_needs_redraw(self.core.lifecycle) {
      macos_async_frame_owed_mark()
    }
    return
  }
  @window_host.request_redraw(self.core.lifecycle, self.core.images)
}

///|
/// The runtime's redraw scheduler. Under tick pacing a frame is only marked
/// owed: the display link wakes the loop at the next refresh and
/// `redraw_frame_tick_windows` turns that tick into AppKit redraw requests.
/// Without the deferral a frame that still needs a follow-up would redraw as
/// fast as it renders.
fn MacosNativeHostBackend::request_redraw_window_if_needed(
  self : MacosNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  if self.frame_tick_pacing {
    let owed = match self.core.lifecycle.runtime_slot_lookup(window_id) {
      Some(slot) => @window_host.runtime_slot_needs_redraw(slot)
      None => false
    }
    if owed {
      macos_async_frame_owed_mark()
    }
    return
  }
  @window_host.request_redraw_window_if_needed(
    self.core.lifecycle,
    self.core.images,
    window_id,
  )
}

///|
/// Turn a display tick into AppKit redraw requests for every runtime slot that
/// still owes a frame. A slot whose need retired in between requests nothing.
fn MacosNativeHostBackend::redraw_frame_tick_windows(
  self : MacosNativeHostBackend,
) -> Unit {
  for slot in self.core.lifecycle.runtime_slots().open_slots() {
    if @window_host.runtime_slot_needs_redraw(slot) {
      self.request_platform_redraw(slot.id)
    }
  }
}

///|
fn MacosNativeHostBackend::request_platform_redraw(
  self : MacosNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  @window_host.request_platform_redraw(self.core.lifecycle, window_id)
}

///|
fn MacosNativeHostBackend::dispose_window(
  self : MacosNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  self.dispose_accessibility_window(window_id)
  @window_host.dispose_window(
    self.core.lifecycle,
    self.core.frames,
    self.core.images,
    self.core.services,
    window_id,
    input=self.core.input,
  )
  ignore(self.core.platform_slots.remove_host(window_id))
}

///|
fn MacosNativeHostBackend::rollback_window_record(
  self : MacosNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  self.core.lifecycle.rollback_window_record(window_id)
}

///|
fn MacosNativeHostBackend::sync_text_input_session(
  self : MacosNativeHostBackend,
) -> Unit {
  @window_host.sync_text_input_session(self.core.lifecycle, self.core.input)
}

///|
fn MacosNativeHostBackend::macos_surface_actions(
  self : MacosNativeHostBackend,
  window : @window_macos.Window,
  renderer : @render.RendererSession,
) -> @window_lifecycle.WindowSurfaceActions {
  @window_lifecycle.WindowSurfaceActions::new(
    focus=fn() { window.focus_window() },
    request_resize=fn(metrics) {
      ignore(
        window.request_surface_size(
          @window_input.core_size_to_window_surface_size(metrics.logical_size),
        ),
      )
      (self.core.surface_binding.sync_surface)(window, metrics)
      renderer.resize(@window_host.to_render_metrics(metrics))
      metrics
    },
    sync_observed_resize=fn(metrics) {
      (self.core.surface_binding.sync_surface)(window, metrics)
      renderer.resize(@window_host.to_render_metrics(metrics))
      metrics
    },
    set_minimized=fn(minimized) { window.set_minimized(minimized) },
    set_visible=fn(visible) { window.set_visible(visible) },
    set_maximized=fn(maximized) { window.set_maximized(maximized) },
    set_fullscreen=fn(fullscreen) {
      window.set_fullscreen(
        if fullscreen {
          Some(Borderless(None))
        } else {
          None
        },
      )
    },
    set_decorations=fn(decorated) { window.set_decorations(decorated) },
    set_cursor=fn(icon) {
      window.set_cursor_icon(@window_host.cursor_icon_to_window(icon))
    },
    request_redraw=fn() { window.request_redraw() },
    request_ime_update=fn(action) {
      match action {
        EnableIme(request) | UpdateIme(request) | DisableIme(request) =>
          window.request_ime_update(request) catch {
            _ => ()
          }
        NoImeChange => ()
      }
    },
    set_drag_region=fn(region) {
      match macos_native_view_handle(window) {
        Some(handle) =>
          match region {
            Some(rect) =>
              // MoUI logical (top-left) rect; the AppKit side performs the
              // conversion into its own coordinate space.
              macos_set_drag_region(
                handle,
                rect.origin.x,
                rect.origin.y,
                rect.size.width,
                rect.size.height,
              )
            None => macos_clear_drag_region(handle)
          }
        None => ()
      }
    },
    drop=fn() { window.drop() },
    native_view_handle=fn() { macos_native_view_handle(window) },
    dispose_platform_views=fn() {
      match macos_native_view_handle(window) {
        Some(handle) =>
          for plugin in self.core.platform_view_plugins {
            (plugin.dispose_platform_views)(handle)
          }
        None => ()
      }
    },
  )
}
