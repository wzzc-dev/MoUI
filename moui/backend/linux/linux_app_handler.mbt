///|
pub impl @window_linux.ApplicationHandler for LinuxNativeHostBackend with fn can_create_surfaces(
  self,
  event_loop,
) {
  let base_attributes = @window_core.WindowAttributes::default()
    .with_title(self.core.title)
    .with_surface_size(
      @window_input.core_size_to_window_surface_size(self.core.runtime.size()),
    )
  let attributes = if self.transparent_titlebar {
    base_attributes.with_platform_attributes(
      self.platform_attributes.with_titlebar_transparent(true),
      // Note: Linux/Wayland titlebar transparency depends on the compositor and
      // client-side decoration support. The window package handles the mapping.
    )
  } else {
    base_attributes
  }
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
      event_loop.exit()
      None
    }
  }
  match window {
    Some(window) => {
      let initial_surface_metrics = linux_window_surface_metrics(window)
      let decorations = linux_client_decoration_state(window)
      let initial_metrics = linux_content_metrics_for_surface(
        initial_surface_metrics, decorations,
      )
      if decorations.active {
        linux_request_surface_for_content(window, initial_metrics, decorations)
      }
      let surface_metrics = linux_window_surface_metrics(window)
      let metrics = linux_content_metrics_for_surface(
        surface_metrics, decorations,
      )
      let window_id = self.core.lifecycle
        .window_registry()
        .open(title=self.core.title, metrics~, primary=true)
      ignore(
        self.core.lifecycle.bind_platform_window(
          platform_id=window.id(),
          window_id~,
        ),
      )
      self.register_primary_runtime_slot(window_id)
      self.core.driver.set_redraw_scheduler(() => {
        self.request_redraw_window_if_needed(window_id)
      })
      match
        (self.core.surface_binding.create_renderer)(window, surface_metrics) {
        Some(resolution) => {
          let renderer = resolution
          ignore(
            @window_host.attach_window_surface(
              self.core.lifecycle,
              self.core.frames,
              self.core.images,
              window_id,
              renderer,
              self.linux_surface_actions(window, renderer),
            ),
          )
          self.core.driver.set_text_system(renderer.text_system())
          ignore(self.core.driver.dispatch(Resized(metrics)))
          ignore(
            self.core.platform_slots.insert(
              @window_lifecycle.WindowSlot::new(
                host_id=window_id,
                window~,
                extra=decorations,
              ),
            ),
          )
          self.sync_atspi_window(window_id)
          window.request_redraw()
          self.drain_window_requests(event_loop)
          match self.route_intake {
            Some(intake) => ignore(intake.mark_ready())
            None => ()
          }
        }
        None => {
          self.rollback_window_record(window_id)
          window.drop()
          event_loop.exit()
        }
      }
    }
    None => ()
  }
}

///|
pub impl @window_linux.ApplicationHandler for LinuxNativeHostBackend with fn about_to_wait(
  self,
  event_loop,
) {
  // Accessibility evidence probes drive the tree from another process. Once
  // the deadline passes, dispose the windows first so the AT-SPI lifecycle
  // receipts are emitted, then leave the host loop through the normal path.
  match self.accessibility_probe_exit_at_ms {
    Some(deadline) if linux_monotonic_now_ms() >= deadline => {
      self.accessibility_probe_exit_at_ms = None
      let window_ids : Array[@host.WindowId] = []
      for slot in self.core.lifecycle.runtime_slots().open_slots() {
        window_ids.push(slot.id)
      }
      for window_id in window_ids {
        self.dispose_window(window_id)
      }
      event_loop.exit()
      return
    }
    _ => ()
  }
  // Drain pending platform-view commands through any installed plugins.
  for slot in self.core.platform_slots.slots {
    let handle = slot.window.wl_surface()
    for plugin in self.core.platform_view_plugins {
      (plugin.drain_commands)(handle)
    }
  }
  // A plugin with a nested native event loop (e.g. WebKitGTK) may still have
  // outstanding work; keep the host spinning until the earliest reported
  // deadline instead of stalling on `Wait`.
  let plugin_deadline = @window_host.platform_view_plugins_next_deadline(
    self.core.platform_view_plugins,
  )
  // The window loop polls X11/Wayland directly, so GLib timeout sources used
  // by `@services.TimerSource` only run when the backend pumps the default
  // context. Dispatch due timers here and sleep until the next GLib deadline.
  let timer_timeout_ms = linux_timer_pump()
  let timer_deadline = if timer_timeout_ms >= 0 {
    Some(linux_monotonic_now_ms().to_int64() + timer_timeout_ms.to_int64())
  } else {
    None
  }
  let deadline = match (plugin_deadline, timer_deadline) {
    (Some(plugin), Some(timer)) =>
      Some(if plugin < timer { plugin } else { timer })
    (Some(plugin), None) => Some(plugin)
    (None, Some(timer)) => Some(timer)
    (None, None) => None
  }
  let deadline = match (deadline, self.accessibility_probe_exit_at_ms) {
    (Some(current), Some(exit_at)) =>
      Some(
        if current < exit_at.to_int64() {
          current
        } else {
          exit_at.to_int64()
        },
      )
    (None, Some(exit_at)) => Some(exit_at.to_int64())
    (current, None) => current
  }
  let deadline = match (deadline, self.route_intake) {
    (Some(current), Some(_)) => {
      let route_deadline = linux_monotonic_now_ms().to_int64() + 50
      Some(if current < route_deadline { current } else { route_deadline })
    }
    (None, Some(_)) => Some(linux_monotonic_now_ms().to_int64() + 50)
    (current, None) => current
  }
  match deadline {
    Some(deadline) =>
      event_loop.set_control_flow(
        @window_core.ControlFlow::wait_until(deadline),
      )
    None => event_loop.set_control_flow(Wait)
  }
  self.drain_window_requests(event_loop)
  match self.route_intake {
    Some(intake) => ignore(intake.drain())
    None => ()
  }
  for slot in self.core.lifecycle.runtime_slots().open_slots() {
    let current = slot.driver.environment()
    let next = linux_environment_with_accessibility_settings(current)
    if next != current {
      slot.driver.set_environment(next)
    }
  }
  for slot in self.core.lifecycle.runtime_slots().open_slots() {
    self.sync_atspi_window(slot.id)
  }
}

///|
pub impl @window_linux.ApplicationHandler for LinuxNativeHostBackend with fn window_event(
  self,
  event_loop,
  platform_window_id,
  event,
) {
  self.drain_window_requests(event_loop)
  if event_loop.exiting() {
    return ()
  }
  let window_id = match self.core.lifecycle.lookup_window(platform_window_id) {
    Some(window_id) => window_id
    None => return ()
  }
  let surface_size = match self.core.platform_slots.lookup_host(window_id) {
    Some(slot) => Some(slot.window.surface_size())
    None => None
  }
  match
    @window_input.transform_cross_platform_event(
      event,
      scale_factor=self.current_scale_factor(window_id),
      surface_size~,
    ) {
    CloseRequested => {
      self.dispatch_host_event(window_id, CloseRequested)
      self.dispose_window(window_id)
      if self.core.lifecycle.runtime_slots_empty() {
        event_loop.exit()
      }
      return ()
    }
    DispatchHostEvent(host_event) => {
      match host_event {
        Resized(surface_metrics) => {
          match self.core.platform_slots.lookup_host(window_id) {
            Some(slot) =>
              slot.set_extra(extra=linux_client_decoration_state(slot.window))
            None => ()
          }
          ignore(
            @window_host.sync_observed_resize(
              self.core.lifecycle,
              self.core.input,
              self.core.services,
              window_id,
              surface_metrics,
            ),
          )
        }
        _ => self.dispatch_host_event(window_id, host_event)
      }
      return ()
    }
    WindowRedrawRequired => {
      if self.redraw_window(window_id) {
        event_loop.exit()
      }
      return ()
    }
    PlatformSpecific => ()
  }
  match event {
    PointerMoved(_, position, _, _) => {
      self.core.last_pointer = @window_input.normalize_pointer_position(
        position,
        scale_factor=self.current_scale_factor(window_id),
      )
      self.dispatch_window_event(window_id, event)
    }
    PointerButton(_, _, position, _, _) => {
      self.core.last_pointer = @window_input.normalize_pointer_position(
        position,
        scale_factor=self.current_scale_factor(window_id),
      )
      self.dispatch_pointer_or_context_menu(window_id, event)
    }
    DragEntered(_, position) | DragMoved(position) | DragDropped(_, position) => {
      self.core.last_pointer = @window_input.normalize_pointer_position(
        position,
        scale_factor=self.current_scale_factor(window_id),
      )
      self.dispatch_window_event(window_id, event)
    }
    DragLeft(Some(position)) => {
      self.core.last_pointer = @window_input.normalize_pointer_position(
        position,
        scale_factor=self.current_scale_factor(window_id),
      )
      self.dispatch_window_event(window_id, event)
    }
    KeyboardInput(_, _, _) => self.dispatch_window_event(window_id, event)
    Ime(_) => self.dispatch_window_event(window_id, event)
    ModifiersChanged(_) => self.dispatch_window_event(window_id, event)
    _ => self.dispatch_window_event(window_id, event)
  }
}

///|
fn LinuxNativeHostBackend::dispatch_pointer_or_context_menu(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
  event : @window_core.WindowEvent,
) -> Unit {
  if @window_input.window_event_is_context_menu_button(event) {
    if self.pointer_is_in_client_titlebar(window_id) {
      return ()
    }
    // The press/release reaches the view tree first so per-target
    // `on_secondary_tap` handlers can record what was clicked; the menu is
    // built afterwards from that state. Without a handler on the hit view
    // the driver falls back to the program's global context-menu commands.
    self.dispatch_window_event(window_id, event)
    if @window_input.window_event_is_context_menu_trigger(event) {
      match self.core.lifecycle.runtime_slots().lookup(window_id) {
        Some(slot) =>
          ignore(slot.driver.show_context_menu(self.core.services.bridge()))
        None => ()
      }
      self.sync_text_input_session()
    }
  } else {
    self.dispatch_window_event(window_id, event)
  }
}

///|
fn LinuxNativeHostBackend::pointer_is_in_client_titlebar(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Bool {
  match self.core.platform_slots.lookup_host(window_id) {
    Some(slot) =>
      slot.extra.active && self.core.last_pointer.y < slot.extra.titlebar_height
    None => false
  }
}

///|
fn LinuxNativeHostBackend::redraw_window(
  self : LinuxNativeHostBackend,
  window_id : @host.WindowId,
) -> Bool {
  match self.core.platform_slots.lookup_host(window_id) {
    Some(platform_slot) =>
      @window_host.run_window_redraw(
        self.core.lifecycle,
        self.core.frames,
        self.core.images,
        self.core.input,
        window_id,
        render=(renderer, runtime_slot, submission) => {
          let frame = submission.frame()
          platform_slot.window.pre_present_notify()
          let surface_metrics = linux_window_surface_metrics(
            platform_slot.window,
          )
          let commands = linux_client_decorated_commands_with_clear_color(
            frame.commands,
            title=runtime_slot.record.title,
            metrics=surface_metrics,
            decorations=platform_slot.extra,
            clear_color=frame.clear_color,
            hover=self.titlebar_hover,
            pressed=self.titlebar_press,
            maximized=runtime_slot.record.maximized,
          )
          let has_platform_views = frame.platform_views.length() > 0
          if has_platform_views {
            let offset_y = platform_slot.extra.titlebar_height
            let handle = platform_slot.window.wl_surface()
            for plugin in self.core.platform_view_plugins {
              match plugin.setup_platform_view_draw {
                Some(setup_fn) =>
                  setup_fn(handle, frame, offset_y, draw => {
                    let sink = @core.PlatformViewPixelSink::new(draw=fn(
                      pixels,
                      width,
                      height,
                      stride,
                      x,
                      y,
                      draw_width,
                      draw_height,
                    ) {
                      renderer.draw_platform_view_pixels(
                        pixels, width, height, stride, x, y, draw_width, draw_height,
                      )
                    })
                    renderer.set_platform_view_draw_fn(
                      Some(fn() { draw(sink) }),
                    )
                  })
                None => ()
              }
            }
          }
          let result = renderer.render_frame(
            @render.RenderFrameSubmission::new(token=submission.token(), frame={
              ..frame,
              commands,
              damage: if platform_slot.extra.active {
                @core.DamageRegion::full("linux client decorations")
              } else {
                frame.damage
              },
            }),
          )
          if has_platform_views {
            renderer.set_platform_view_draw_fn(None)
          }
          @apphost.sync_platform_view_plugins(
            self.core.platform_view_plugins,
            platform_slot.window.wl_surface(),
            frame,
            content_offset=platform_slot.extra.titlebar_height,
          )
          result
        },
        finish_presented=runtime_slot => {
          @apphost.finish_first_frame_smoke_auto_exit(
            platform_name="Linux",
            title=runtime_slot.record.title,
            flag=self.core.first_frame_smoke_auto_exit,
            finish=fn() {
              self.core.first_frame_smoke_auto_exit = false
              self.dispose_window(window_id)
            },
          )
        },
      )
    None => false
  }
}

///|
/// Handle a decoded platform-view event received from a plugin's native event
/// dispatcher. Routes it into the runtime tree via
/// `HostRuntimeDriver::dispatch_platform_view`, bypassing `Event` entirely.
fn LinuxNativeHostBackend::dispatch_platform_view_event_from_plugin(
  self : LinuxNativeHostBackend,
  window_ptr : UInt64,
  id : String,
  event : @core.PlatformViewEvent,
) -> Unit {
  match self.platform_view_host_id(window_ptr) {
    Some(window_id) => {
      match self.core.lifecycle.runtime_slots().lookup(window_id) {
        Some(slot) => slot.driver.dispatch_platform_view(id, event)
        None => ()
      }
      self.sync_text_input_session()
      self.request_redraw_window_if_needed(window_id)
    }
    None => ()
  }
}

///|
/// Resolve a native `wl_surface` handle back to its `WindowId` by scanning
/// the live platform slots. Used to route native platform-view events.
fn LinuxNativeHostBackend::platform_view_host_id(
  self : LinuxNativeHostBackend,
  native_surface : UInt64,
) -> @host.WindowId? {
  for slot in self.core.platform_slots.slots {
    if slot.window.wl_surface() == native_surface {
      return Some(slot.host_id)
    }
  }
  None
}
