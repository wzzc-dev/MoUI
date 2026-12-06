///|
test "windows menu command payload records utf8 byte lengths" {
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
test "windows host decodes pointer movement and clicks in logical coordinates" {
  let scale_factor = 1.5
  let physical_position = @dpi.PhysicalPositionF64::PhysicalPositionF64(
    150.0, 120.0,
  )
  let logical_position = @core.Point::new(x=100.0, y=80.0)
  let moved = windows_window_event_to_host(
    PointerMoved(None, physical_position, true, Mouse),
    logical_position,
    @core.KeyModifiers::none(),
    scale_factor~,
  )
  match moved {
    Some(Pointer({ position, phase: Move, .. })) =>
      assert_true(position == logical_position)
    _ => fail("expected logical Windows pointer move")
  }
  let pressed = windows_window_event_to_host(
    PointerButton(None, Pressed, physical_position, true, Mouse(Left)),
    logical_position,
    @core.KeyModifiers::none(),
    scale_factor~,
  )
  match pressed {
    Some(Pointer({ position, phase: Down, .. })) =>
      assert_true(position == logical_position)
    _ => fail("expected logical Windows pointer down")
  }
}

///|
test "windows host options carry optional scene resolver and smoke options stay separate" {
  let request = @host.WindowOpenRequest::new(
    title="Inspector",
    scene=@host.WindowScene::new(scene_id="inspector"),
    metrics=@core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=320.0, height=240.0),
    ),
  )
  match WindowsHostAppOptions::new().scene_resolver.resolve(request) {
    SceneRejected(message) =>
      inspect(message, content="window scene resolver is unavailable")
    _ => fail("expected default Windows scene resolver rejection")
  }
  assert_false(WindowsHostSmokeOptions::new().first_frame_smoke_auto_exit)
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
  let options = WindowsHostAppOptions::new(
    scene_resolver=resolver,
    event_sources=Some(@apphost.HostPlatformEventSources::new()),
  )
  let smoke_options = WindowsHostSmokeOptions::new(
    first_frame_smoke_auto_exit=true,
  )
  assert_true(smoke_options.first_frame_smoke_auto_exit)
  match options.event_sources {
    Some(sources) => {
      inspect(sources.host_events().active_handler_count(), content="0")
      inspect(sources.window_events().active_handler_count(), content="0")
    }
    None => fail("expected configured Windows platform event sources")
  }
  match options.scene_resolver.resolve(request) {
    SceneResolved({ runtime, .. }) =>
      assert_true(runtime.size() == @core.Size::new(width=320.0, height=240.0))
    _ => fail("expected configured Windows scene resolver")
  }
}

///|
test "windows autostart value name prefers AUMID and falls back to logical id" {
  let preferred = @services.AppIdentity::new(
    logical_id="com.example.MoUI",
    windows_aumid=Some("Example.MoUI_123"),
  )
  assert_eq(
    windows_autostart_value_name(Some(preferred)),
    Some("Example.MoUI_123"),
  )
  let blank_aumid = @services.AppIdentity::new(
    logical_id="com.example.MoUI",
    windows_aumid=Some("   "),
  )
  assert_eq(
    windows_autostart_value_name(Some(blank_aumid)),
    Some("com.example.MoUI"),
  )
  assert_eq(
    windows_autostart_value_name(
      Some(@services.AppIdentity::new(logical_id="")),
    ),
    None,
  )
  assert_eq(windows_autostart_value_name(None), None)
}

///|
test "windows autostart executable prefix normalization and quoting" {
  assert_eq(
    windows_autostart_normalize_executable_path("\\\\?\\C:\\Apps\\MoUI.exe"),
    "C:\\Apps\\MoUI.exe",
  )
  assert_eq(
    windows_autostart_normalize_executable_path(
      "\\\\?\\UNC\\server\\share\\MoUI.exe",
    ),
    "\\\\server\\share\\MoUI.exe",
  )
  assert_eq(
    windows_autostart_quote_executable_path("C:\\Apps\\MoUI.exe"),
    Some("\"C:\\Apps\\MoUI.exe\""),
  )
  assert_eq(windows_autostart_quote_executable_path(""), None)
  assert_eq(windows_autostart_quote_executable_path("C:\\bad\"path.exe"), None)
}

///|
test "Windows autostart native codes map to channel responses" {
  assert_eq(windows_autostart_response(1, "status"), Ok("enabled"))
  assert_eq(windows_autostart_response(0, "status"), Ok("disabled"))
  assert_eq(windows_autostart_response(2, "status"), Ok("requires-approval"))
  match windows_autostart_response(-1, "set") {
    Unavailable(message) =>
      assert_true(message.contains("current-user Run key"))
    _ => fail("expected Windows autostart -1 to be unavailable")
  }
  match windows_autostart_response(-2, "set") {
    Error(message) => assert_true(message.contains("request rejected"))
    _ => fail("expected Windows autostart -2 to be rejected")
  }
  match windows_autostart_response(99, "set") {
    Error(message) => assert_true(message.contains("failed"))
    _ => fail("expected unknown Windows autostart code to fail")
  }
}

///|
test "windows UIA actions use latest generation and typed payload" {
  let numeric = windows_decode_accessibility_action(
    b"{\"node_id\":\"42\",\"generation\":\"7\",\"kind\":\"set_numeric_value\",\"value\":\"37.5\"}",
  )
  guard numeric
    is Some(
      {
        target: ByNodeId(node_id),
        action: SetNumericValue(value),
        precondition: Latest,
      },
    ) else {
    fail("expected decoded UIA numeric action")
  }
  inspect(node_id.to_wire(), content="42")
  inspect(value, content="37.5")

  let selection = windows_decode_accessibility_action(
    b"{\"node_id\":\"43\",\"generation\":\"8\",\"kind\":\"set_selection\",\"value\":\"3,9\"}",
  )
  guard selection is Some({ action: SetSelection(range), .. }) else {
    fail("expected decoded UIA selection action")
  }
  inspect(range.start, content="3")
  inspect(range.end, content="9")
}

///|
test "windows UIA action decoder rejects malformed requests" {
  assert_eq(windows_decode_accessibility_action(b""), None)
  assert_eq(
    windows_decode_accessibility_action(
      b"{\"node_id\":\"x\",\"generation\":\"7\",\"kind\":\"activate\",\"value\":\"\"}",
    ),
    None,
  )
  assert_eq(
    windows_decode_accessibility_action(
      b"{\"node_id\":\"42\",\"generation\":\"7\",\"kind\":\"unknown\",\"value\":\"\"}",
    ),
    None,
  )
}

///|
test "windows global shortcut key mapping covers required desktop keys" {
  let keys = [
    "a", "z", "0", "9", "f1", "f10", "f12", "f20", "f21", "f24", "space", "return",
    "enter", "escape", "tab", "backspace", "delete", "insert", "home", "end", "pageup",
    "pagedown", "left", "right", "up", "down", ",", ".", "/", ";", "=", "-", "`",
  ]
  for key in keys {
    assert_true(windows_global_shortcut_key_code(key) is Some(_))
  }
  assert_eq(windows_global_shortcut_key_code("a"), Some(0x41))
  assert_eq(windows_global_shortcut_key_code("f1"), Some(0x70))
  assert_eq(windows_global_shortcut_key_code("f24"), Some(0x87))
  assert_true(windows_global_shortcut_key_code("unsupported-key") is None)
}

///|
test "windows global shortcut modifier mask maps each bit" {
  assert_eq(
    windows_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=true, control=false, alt=false, meta=false),
    ),
    1,
  )
  assert_eq(
    windows_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=false, control=true, alt=false, meta=false),
    ),
    2,
  )
  assert_eq(
    windows_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=false, control=false, alt=true, meta=false),
    ),
    4,
  )
  assert_eq(
    windows_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=false, control=false, alt=false, meta=true),
    ),
    8,
  )
  assert_eq(
    windows_global_shortcut_modifier_mask(
      @core.KeyModifiers::new(shift=true, control=true, alt=true, meta=true),
    ),
    15,
  )
}
