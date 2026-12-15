///|
test "macos startup surface size preserves runtime logical dimensions" {
  let size = @window_input.core_size_to_window_surface_size(
    @core.Size::new(width=800.0, height=600.0),
  )
  assert_eq(size.to_logical(2.0), LogicalSize(800.0, 600.0))
  assert_eq(size.to_physical(2.0), PhysicalSize(1600, 1200))
}

///|
test "macos menu command payload records utf8 byte lengths" {
  let encoded = @utf8.decode_lossy(
    @host_services_desktop.encode_menu_commands([
      @core.ActionCommand::new(intent=Copy, label="Copy"),
      @core.ActionCommand::new(intent=Paste, label="粘贴", enabled=false),
    ])[:],
    ignore_bom=false,
  )
  inspect(encoded, content="1:4:Copy\n0:6:粘贴")
}

///|
test "macos host options carry optional scene resolver and smoke options stay separate" {
  assert_true(MacosHostAppOptions::new().show_after_first_present)
  let request = @host.WindowOpenRequest::new(
    title="Inspector",
    scene=@host.WindowScene::new(scene_id="inspector"),
    metrics=@core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=320.0, height=240.0),
    ),
  )
  match MacosHostAppOptions::new().scene_resolver.resolve(request) {
    SceneRejected(message) =>
      inspect(message, content="window scene resolver is unavailable")
    _ => fail("expected default macOS scene resolver rejection")
  }
  let resolver = @window_lifecycle.WindowSceneResolver::new(resolve=request => {
    SceneResolved(
      @window_lifecycle.WindowSceneInstance::new(
        request~,
        runtime=@apphost.AppRuntime::new_view(
          root=(@views.empty() : @core.View[Unit]),
          size=request.metrics.logical_size,
        ),
      ),
    )
  })
  let options = MacosHostAppOptions::new(
    scene_resolver=resolver,
    event_sources=Some(@apphost.HostPlatformEventSources::new()),
    show_after_first_present=false,
  )
  let smoke_options = MacosHostSmokeOptions::new(
    first_frame_smoke_auto_exit=true,
    native_ime_runtime_smoke=true,
  )
  assert_true(smoke_options.first_frame_smoke_auto_exit)
  assert_true(smoke_options.native_ime_runtime_smoke)
  assert_false(options.show_after_first_present)
  match options.event_sources {
    Some(sources) => {
      inspect(sources.host_events().active_handler_count(), content="0")
      inspect(sources.window_events().active_handler_count(), content="0")
    }
    None => fail("expected configured macOS platform event sources")
  }
  match options.scene_resolver.resolve(request) {
    SceneResolved({ runtime, .. }) =>
      assert_true(runtime.size() == @core.Size::new(width=320.0, height=240.0))
    _ => fail("expected configured macOS scene resolver")
  }
}

///|
extern "C" fn macos_gpu_surface_presenter_test() -> Int32 = "moui_macos_gpu_surface_presenter_test"

///|
extern "C" fn macos_gpu_surface_partial_overlay_hit_test() -> Int32 = "moui_macos_gpu_surface_partial_overlay_hit_test"

///|
/// Exercises the presenter drag-region associated object, the `hitTest:` gate
/// that lets `mouseDown:` run, and the set/clear FFI entry points.
extern "C" fn macos_drag_region_test() -> Int32 = "moui_macos_drag_region_test"

///|
/// The CPU presenter must keep a stable layer-backed view and swap its image
/// contents directly; replacing an NSImageView image causes AppKit flash-white
/// frames while a neighboring scroll view is invalidating the host window.
extern "C" fn macos_cpu_presenter_stable_layer_test() -> Int32 = "moui_macos_cpu_presenter_stable_layer_test"

///|
extern "C" fn macos_cpu_presenter_partial_present_test() -> Int32 = "moui_macos_cpu_presenter_partial_present_test"

///|
extern "C" fn macos_accessibility_view_adapter_test() -> Int32 = "moui_macos_accessibility_view_adapter_test"

///|
test "macOS GPU surface uses a transparent reorderable presenter sibling" {
  assert_eq(macos_gpu_surface_presenter_test(), 1)
}

///|
test "macOS GPU presenter hit-tests only the local overlay rectangle" {
  assert_eq(macos_gpu_surface_partial_overlay_hit_test(), 1)
}

///|
test "macOS presenters gate drags to the declared region and clear safely" {
  assert_eq(macos_drag_region_test(), 1)
}

///|
test "macOS CPU presenter swaps stable layer contents without NSImageView" {
  assert_eq(macos_cpu_presenter_stable_layer_test(), 1)
}

///|
test "macOS CPU presenter updates one resident IOSurface and forces full after purge" {
  assert_eq(macos_cpu_presenter_partial_present_test(), 1)
}

///|
test "macOS platform view sync brackets native overlay transitions" {
  let regular = @core.DrawFrame::new(
    commands=[],
    damage=@core.DamageRegion::empty(),
  )
  assert_true(macos_platform_views_sync_before_render(regular))
  let overlay = @core.DrawFrame::new(
    commands=[],
    overlay_bounds=Some(
      @core.Rect::new(x=0.0, y=0.0, width=320.0, height=200.0),
    ),
    damage=@core.DamageRegion::empty(),
  )
  assert_false(macos_platform_views_sync_before_render(overlay))
}

///|
test "macOS accessibility adapter exposes content-view children to AppKit" {
  assert_eq(macos_accessibility_view_adapter_test(), 1)
}

///|
test "macos host options carry the native window background" {
  let color = @core.Color::rgba(r=0.1, g=0.2, b=0.3, a=1.0)
  let options = MacosHostAppOptions::new(window_background=Some(color))
  assert_true(options.window_background() == Some(color))
}

///|
test "macos global shortcut key mapping covers required desktop keys" {
  let keys = [
    "a", "z", "0", "9", "f1", "f10", "f12", "f20", "f21", "f24", "space", "return",
    "enter", "escape", "tab", "backspace", "delete", "insert", "home", "end", "pageup",
    "pagedown", "left", "right", "up", "down", ",", ".", "/", ";", "=", "-", "`",
  ]
  for key in keys {
    assert_true(macos_global_shortcut_key_code(key) is Some(_))
  }
  assert_eq(macos_global_shortcut_key_code("f10"), Some(0x6D))
  assert_eq(macos_global_shortcut_key_code("f12"), Some(0x6F))
  assert_true(macos_global_shortcut_key_code("unsupported-key") is None)
}

///|
test "macos global shortcut modifier mask maps each bit" {
  assert_eq(
    macos_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=true, control=false, alt=false, meta=false),
    ),
    1,
  )
  assert_eq(
    macos_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=false, control=true, alt=false, meta=false),
    ),
    2,
  )
  assert_eq(
    macos_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=false, control=false, alt=true, meta=false),
    ),
    4,
  )
  assert_eq(
    macos_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=false, control=false, alt=false, meta=true),
    ),
    8,
  )
  assert_eq(
    macos_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=true, control=true, alt=true, meta=true),
    ),
    15,
  )
}

///|
test "macOS autostart native codes map to channel responses" {
  assert_eq(macos_autostart_response(1, "status"), Ok("enabled"))
  assert_eq(macos_autostart_response(0, "status"), Ok("disabled"))
  assert_eq(macos_autostart_response(2, "status"), Ok("requires-approval"))
  match macos_autostart_response(-1, "status") {
    Unavailable(message) => assert_true(message.contains("main-thread"))
    _ => fail("expected macOS autostart -1 to be unavailable")
  }
  match macos_autostart_response(-2, "set") {
    Error(message) => assert_true(message.contains("request rejected"))
    _ => fail("expected macOS autostart -2 to be rejected")
  }
  match macos_autostart_response(99, "set") {
    Error(message) => assert_true(message.contains("failed"))
    _ => fail("expected unknown macOS autostart code to fail")
  }
}
