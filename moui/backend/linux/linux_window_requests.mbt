///|
fn LinuxNativeHostBackend::dispatch_window_event(
  self : LinuxNativeHostBackend,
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
fn LinuxNativeHostBackend::dispatch_host_event(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
  host_event : @host.Event,
) -> Unit {
  let slot = self.core.platform_slots.lookup_host(window_id)
  let decorations = match slot {
    Some(slot) => slot.extra
    None => LinuxClientDecorationState::new(active=false)
  }
  // Client-side decorations own the titlebar band: buttons issue window
  // requests, the body starts a native window move, and scroll over the band is
  // swallowed instead of scrolling content that is not under the pointer.
  // Before this, every event in the band was dropped while the painted buttons
  // stayed visible (issue #24).
  match (slot, host_event) {
    (Some(slot), Pointer(pointer)) =>
      if decorations.active && pointer.position.y < decorations.titlebar_height {
        let content_width = linux_window_surface_metrics(slot.window).logical_size.width
        // Track hover for the button feedback; a change repaints the band.
        let hovered = match pointer.phase {
          Exit => None
          _ =>
            linux_titlebar_button_at(
              content_width,
              decorations.titlebar_height,
              pointer.position,
            )
        }
        if hovered != self.titlebar_hover {
          self.titlebar_hover = hovered
          slot.window.request_redraw()
        }
        match
          linux_titlebar_pointer_action(
            decorations,
            content_width,
            pointer.position,
            pointer.phase,
            pointer.button,
            self.titlebar_press,
          ) {
          Pass => ()
          Consume => return
          Drag => {
            self.titlebar_press = None
            slot.window.drag_window() catch {
              _ => ()
            }
            return
          }
          Press(button) => {
            self.titlebar_press = Some(button)
            // Repaint now: the pressed dot shrinks, and without an explicit
            // request nothing else damages the band until the release.
            slot.window.request_redraw()
            return
          }
          Activate(button) => {
            self.titlebar_press = None
            self.activate_titlebar_button(window_id, button)
            // Restore the idle dot immediately; the window request that
            // follows usually repaints anyway, but a rejected or no-op
            // request (e.g. already in the target state) must not leave a
            // stale pressed dot on screen.
            slot.window.request_redraw()
            return
          }
        }
      }
    (Some(_), Scroll(scroll)) =>
      if decorations.active && scroll.position.y < decorations.titlebar_height {
        return
      }
    _ => ()
  }
  @window_host.dispatch_host_event(
    self.core.lifecycle,
    self.core.input,
    self.core.services,
    window_id,
    host_event,
    adjust=event => {
      linux_adjust_host_event_for_client_decorations(event, decorations)
    },
  )
}

///|
/// Map one CSD titlebar button to the same `WindowRequest` whether it came
/// from a pointer release or an AT-SPI `click`/`press` action.
fn linux_titlebar_button_window_request(
  window_id : @host.WindowId,
  button : LinuxTitlebarButton,
  maximized : Bool,
) -> @host.WindowRequest? {
  match button {
    Close => Some(CloseWindow(window_id))
    Minimize => Some(MinimizeWindow(window_id))
    Maximize =>
      if maximized {
        Some(RestoreWindow(window_id))
      } else {
        Some(MaximizeWindow(window_id))
      }
  }
}

///|
/// Turn a completed client-side-decoration button press into a window request.
fn LinuxNativeHostBackend::activate_titlebar_button(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
  button : LinuxTitlebarButton,
) -> Unit {
  let queue = self.core.lifecycle.requests()
  let maximized = match button {
    Maximize =>
      match self.core.lifecycle.window_registry().lookup(window_id) {
        Some(record) => record.maximized
        None => return
      }
    _ => false
  }
  match linux_titlebar_button_window_request(window_id, button, maximized) {
    Some(request) => queue.push(request)
    None => ()
  }
}

///|
fn LinuxNativeHostBackend::drain_window_requests(
  self : LinuxNativeHostBackend,
  event_loop : @window_linux.ActiveEventLoop,
) -> Unit {
  match self.quit_intent {
    Some(source) => if source.drain() { return }
    None => ()
  }
  self.sync_observed_window_control_state()
  @window_host.sync_window_controls(
    self.window_controls,
    self.core.lifecycle,
    linux_window_control_capabilities(event_loop.windowing_backend()),
  )
  self.sync_window_titlebar_insets()
  self.core.lifecycle.drain_window_requests(request => {
    self.apply_window_request(event_loop, request)
  })
}

///|
/// Wayland reports maximize changes through `MaximizedChanged`; the pinned
/// wrapper projects that into `is_maximized`. X11 has no matching event, and
/// neither Linux backend exposes a native fullscreen transition event, so
/// those values are bounded to app/request state. The mirror therefore cannot
/// claim a perfect native-state view on Linux.
fn LinuxNativeHostBackend::sync_observed_window_control_state(
  self : LinuxNativeHostBackend,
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
fn linux_window_control_capabilities(
  backend : @window_linux.WindowingBackend,
) -> @services.WindowControlCapabilities {
  match backend {
    @window_linux.WindowingBackend::X11 =>
      linux_window_control_capabilities_for_x11(true)
    @window_linux.WindowingBackend::Wayland =>
      linux_window_control_capabilities_for_x11(false)
  }
}

///|
/// Minimize is one-way through native set_minimized(true). The pinned window
/// crate's set_minimized(false) is a no-op, but ShowWindow also calls
/// set_visible(true): on X11 that maps the window and clears iconic state,
/// while Wayland only attaches a placeholder buffer and cannot unminimize.
/// Decorations are also not guaranteed: Wayland silently no-ops without
/// xdg-decoration, and X11 Motif hints can be ignored by the window manager.
fn linux_window_control_capabilities_for_x11(
  x11 : Bool,
) -> @services.WindowControlCapabilities {
  {
    minimize: true,
    maximize: true,
    show: x11,
    fullscreen: true,
    decorations: false,
  }
}

///|
/// Mirror the CSD titlebar occupancy to the app-facing control source, so
/// chrome can lay out against the band (mygo-style titlebar insets). Windows
/// with server-side decorations report no client insets.
fn LinuxNativeHostBackend::sync_window_titlebar_insets(
  self : LinuxNativeHostBackend,
) -> Unit {
  match self.window_controls {
    Some(controls) => {
      let insets = match self.core.lifecycle.active_runtime_slot() {
        Some(active) =>
          match self.core.platform_slots.lookup_host(active.id) {
            Some(platform_slot) =>
              if platform_slot.extra.active {
                Some(@core.Insets::{
                  top: platform_slot.extra.titlebar_height,
                  right: 0.0,
                  bottom: 0.0,
                  left: 0.0,
                })
              } else {
                None
              }
            None => None
          }
        None => None
      }
      controls.set_titlebar_insets(insets~)
    }
    None => ()
  }
}

///|
fn LinuxNativeHostBackend::apply_window_request(
  self : LinuxNativeHostBackend,
  event_loop : @window_linux.ActiveEventLoop,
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
fn LinuxNativeHostBackend::open_window(
  self : LinuxNativeHostBackend,
  event_loop : @window_linux.ActiveEventLoop,
  request : @host.WindowOpenRequest,
) -> @host.WindowRequestResult {
  match self.core.lifecycle.open_resolution(request) {
    OpenRejected(message) => WindowRejected(message)
    OpenResolved(resolved) => self.create_resolved_window(event_loop, resolved)
  }
}

///|
fn LinuxNativeHostBackend::create_resolved_window(
  self : LinuxNativeHostBackend,
  event_loop : @window_linux.ActiveEventLoop,
  resolved : @window_lifecycle.WindowResolvedOpen,
) -> @host.WindowRequestResult {
  let requested_surface_metrics = linux_surface_metrics_for_content(
    resolved.record.metrics,
    LinuxClientDecorationState::new(active=true),
  )
  let attributes = @window_core.WindowAttributes::default()
    .with_title(resolved.record.title)
    .with_surface_size(
      @window_input.host_metrics_to_dpi_size(requested_surface_metrics),
    )
  let linux_attributes = @window_linux.WindowAttributesLinux::default().with_app_id(
    "dev.wzzc.moui.showcase",
  )
  let window : @window_linux.Window? = Some(
    event_loop.try_create_window_with_linux_attributes(
      attributes, linux_attributes,
    ),
  ) catch {
    err => {
      println("error creating Linux window: \{err}")
      None
    }
  }
  match window {
    Some(window) => self.attach_resolved_window(window, resolved)
    None => {
      self.rollback_window_record(resolved.id)
      WindowRejected("failed to create Linux window")
    }
  }
}

///|
fn LinuxNativeHostBackend::attach_resolved_window(
  self : LinuxNativeHostBackend,
  window : @window_linux.Window,
  resolved : @window_lifecycle.WindowResolvedOpen,
) -> @host.WindowRequestResult {
  let initial_surface_metrics = linux_window_surface_metrics(window)
  let decorations = linux_client_decoration_state(window)
  let initial_metrics = linux_content_metrics_for_surface(
    initial_surface_metrics, decorations,
  )
  if decorations.active {
    linux_request_surface_for_content(window, initial_metrics, decorations)
  }
  let surface_metrics = linux_window_surface_metrics(window)
  let metrics = linux_content_metrics_for_surface(surface_metrics, decorations)
  match (self.core.surface_binding.create_renderer)(window, surface_metrics) {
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
        self.core.services
        .bridge()
        .environment_with_system_theme(driver.environment()),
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
            extra=decorations,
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
          self.linux_surface_actions(window, renderer),
        ),
      )
      self.request_platform_redraw(resolved.id)
      WindowOpened(resolved.id)
    }
    None => {
      window.drop()
      self.rollback_window_record(resolved.id)
      WindowRejected("failed to create Linux renderer")
    }
  }
}

///|
fn LinuxNativeHostBackend::register_primary_runtime_slot(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  self.core.lifecycle.register_primary_runtime_slot(window_id, self.core.driver)
}

///|
fn LinuxNativeHostBackend::current_scale_factor(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Double {
  match self.core.platform_slots.lookup_host(window_id) {
    Some(slot) => slot.window.scale_factor()
    None => 1.0
  }
}

///|
fn LinuxNativeHostBackend::request_redraw(
  self : LinuxNativeHostBackend,
) -> Unit {
  @window_host.request_redraw(self.core.lifecycle, self.core.images)
}

///|
fn LinuxNativeHostBackend::request_redraw_window_if_needed(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  @window_host.request_redraw_window_if_needed(
    self.core.lifecycle,
    self.core.images,
    window_id,
  )
}

///|
fn LinuxNativeHostBackend::request_platform_redraw(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  match self.core.platform_slots.lookup_host(window_id) {
    Some(slot) => slot.window.request_redraw()
    None => ()
  }
}

///|
fn LinuxNativeHostBackend::dispose_window(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  self.dispose_atspi_window(window_id)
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
fn LinuxNativeHostBackend::rollback_window_record(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Unit {
  self.core.lifecycle.rollback_window_record(window_id)
}

///|
fn LinuxNativeHostBackend::sync_text_input_session(
  self : LinuxNativeHostBackend,
) -> Unit {
  @window_host.sync_text_input_session(self.core.lifecycle, self.core.input)
}

///|
fn LinuxNativeHostBackend::linux_surface_actions(
  self : LinuxNativeHostBackend,
  window : @window_linux.Window,
  renderer : @render.RendererSession,
) -> @window_lifecycle.WindowSurfaceActions {
  @window_lifecycle.WindowSurfaceActions::new(
    focus=fn() { window.focus_window() },
    request_resize=fn(metrics) {
      let decorations = linux_client_decoration_state(window)
      linux_request_surface_for_content(window, metrics, decorations)
      let surface_metrics = linux_window_surface_metrics(window)
      (self.core.surface_binding.sync_surface)(window, surface_metrics)
      renderer.resize(@window_host.to_render_metrics(surface_metrics))
      linux_content_metrics_for_surface(surface_metrics, decorations)
    },
    sync_observed_resize=fn(surface_metrics) {
      let decorations = linux_client_decoration_state(window)
      (self.core.surface_binding.sync_surface)(window, surface_metrics)
      renderer.resize(@window_host.to_render_metrics(surface_metrics))
      linux_content_metrics_for_surface(surface_metrics, decorations)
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
    drop=fn() { window.drop() },
    native_view_handle=fn() { Some(window.wl_surface()) },
    dispose_platform_views=fn() {
      let handle = window.wl_surface()
      for plugin in self.core.platform_view_plugins {
        (plugin.dispose_platform_views)(handle)
      }
    },
  )
}
