///|
test "linux host options carry optional scene resolver and smoke options stay separate" {
  let request = @host.WindowOpenRequest::new(
    title="Inspector",
    scene=@host.WindowScene::new(scene_id="inspector"),
    metrics=@core.SurfaceMetrics::from_logical(
      size=@core.Size::new(width=320.0, height=240.0),
    ),
  )
  match LinuxHostAppOptions::new().scene_resolver.resolve(request) {
    SceneRejected(message) =>
      inspect(message, content="window scene resolver is unavailable")
    _ => fail("expected default Linux scene resolver rejection")
  }
  assert_false(LinuxHostSmokeOptions::new().first_frame_smoke_auto_exit)
  inspect(LinuxHostSmokeOptions::new().accessibility_probe_exit_ms, content="0")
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
  let options = LinuxHostAppOptions::new(
    scene_resolver=resolver,
    event_sources=Some(@apphost.HostPlatformEventSources::new()),
  )
  let smoke_options = LinuxHostSmokeOptions::new(
    first_frame_smoke_auto_exit=true,
    accessibility_probe_exit_ms=9000,
  )
  assert_true(smoke_options.first_frame_smoke_auto_exit)
  inspect(smoke_options.accessibility_probe_exit_ms, content="9000")
  match options.event_sources {
    Some(sources) => {
      inspect(sources.host_events().active_handler_count(), content="0")
      inspect(sources.window_events().active_handler_count(), content="0")
    }
    None => fail("expected configured Linux platform event sources")
  }
  match options.scene_resolver.resolve(request) {
    SceneResolved({ runtime, .. }) =>
      assert_true(runtime.size() == @core.Size::new(width=320.0, height=240.0))
    _ => fail("expected configured Linux scene resolver")
  }
}

///|
test "linux at-spi binding publishes semantics dispatches actions and disposes" {
  let invoked = Ref(0)
  let runtime = @apphost.AppRuntime::new_view(
    root=(@views.button("Apply", on_click=()) : @core.View[Unit]),
    size=@core.Size::new(width=120.0, height=80.0),
  )
  let snapshot = match runtime.read_semantics() {
    Ok(Full(snapshot)) => snapshot
    _ => abort("expected full committed semantics")
  }
  let mut target : @core.SemanticsNode? = None
  for node in snapshot.nodes() {
    if node.actions.any(action => action == Activate) {
      target = Some(node)
    }
  }
  let target = target.unwrap()
  let binding = LinuxATSPIBinding::new(dispatch=request => {
    if request.target == ByNodeId(target.node_id) &&
      request.precondition == Exact(snapshot.generation()) &&
      request.action == Activate {
      invoked.val = invoked.val + 1
      Handled({
        before: snapshot.generation(),
        after: snapshot.generation(),
        pending_work: false,
      })
    } else {
      Rejected(TargetNotFound(request.target))
    }
  })
  let published = binding.publish_semantics(Full(snapshot))
  inspect(published.native_binding_ready, content="false")
  assert_true(published.published_node_count >= 1)
  inspect(published.disposed, content="false")
  match
    binding.perform_action(
      @accesskit_bridge.accesskit_semantics_action_request(
        node_id=target.node_id,
        generation=snapshot.generation(),
        action=Activate,
      ),
    ) {
    Handled(_) => ()
    _ => fail("expected Linux AT-SPI action dispatch")
  }
  inspect(invoked.val, content="1")
  inspect(binding.diagnostics().action_dispatch_count, content="1")
  let disposed = binding.dispose()
  inspect(disposed.published_node_count, content="0")
  inspect(disposed.disposed, content="true")
  match
    binding.perform_action(
      @accesskit_bridge.accesskit_semantics_action_request(
        node_id=target.node_id,
        generation=snapshot.generation(),
        action=Activate,
      ),
    ) {
    BridgeUnavailable(message) =>
      inspect(message, content="Linux AT-SPI binding is disposed")
    _ => fail("expected disposed Linux AT-SPI binding to reject actions")
  }
}

///|
test "linux native at-spi actions target latest committed node with payload" {
  let numeric = linux_atspi_decode_action(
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
    fail("expected decoded AT-SPI numeric action")
  }
  inspect(node_id.to_wire(), content="42")
  inspect(value, content="37.5")

  let selection = linux_atspi_decode_action(
    b"{\"node_id\":\"43\",\"generation\":\"8\",\"kind\":\"set_selection\",\"value\":\"3,9\"}",
  )
  guard selection is Some({ action: SetSelection(range), .. }) else {
    fail("expected decoded AT-SPI selection action")
  }
  inspect(range.start, content="3")
  inspect(range.end, content="9")
}

///|
test "linux native at-spi action decoder rejects stale wire shapes" {
  assert_eq(linux_atspi_decode_action(b""), None)
  assert_eq(
    linux_atspi_decode_action(
      b"{\"node_id\":\"x\",\"generation\":\"7\",\"kind\":\"activate\",\"value\":\"\"}",
    ),
    None,
  )
  assert_eq(
    linux_atspi_decode_action(
      b"{\"node_id\":\"42\",\"generation\":\"7\",\"kind\":\"set_selection\",\"value\":\"9,3,1\"}",
    ),
    None,
  )
  assert_eq(
    linux_atspi_decode_action(
      b"{\"node_id\":\"42\",\"generation\":\"7\",\"kind\":\"unknown\",\"value\":\"\"}",
    ),
    None,
  )
}

///|
test "linux global shortcut trigger maps keys and every modifier combination" {
  assert_eq(linux_global_shortcut_trigger_key("a"), Some("A"))
  assert_eq(linux_global_shortcut_trigger_key("7"), Some("7"))
  assert_eq(linux_global_shortcut_trigger_key("f12"), Some("F12"))
  assert_eq(linux_global_shortcut_trigger_key("left"), Some("LEFT"))
  assert_eq(linux_global_shortcut_trigger_key("pagedown"), Some("PAGEDOWN"))
  assert_eq(linux_global_shortcut_trigger_key("unsupported-key"), None)
  let cases : Array[(Bool, Bool, Bool, Bool, Int32, String)] = [
    (false, false, false, false, 0, ""),
    (true, false, false, false, 1, "SHIFT+A"),
    (false, true, false, false, 2, "CTRL+A"),
    (false, false, true, false, 4, "ALT+A"),
    (false, false, false, true, 8, "SUPER+A"),
    (true, true, false, false, 3, "CTRL+SHIFT+A"),
    (true, false, true, false, 5, "ALT+SHIFT+A"),
    (true, false, false, true, 9, "SHIFT+SUPER+A"),
    (false, true, true, false, 6, "CTRL+ALT+A"),
    (false, true, false, true, 10, "CTRL+SUPER+A"),
    (false, false, true, true, 12, "ALT+SUPER+A"),
    (true, true, true, false, 7, "CTRL+ALT+SHIFT+A"),
    (true, true, false, true, 11, "CTRL+SHIFT+SUPER+A"),
    (true, false, true, true, 13, "ALT+SHIFT+SUPER+A"),
    (false, true, true, true, 14, "CTRL+ALT+SUPER+A"),
    (true, true, true, true, 15, "CTRL+ALT+SHIFT+SUPER+A"),
  ]
  for pair in cases {
    let (shift, control, alt, meta, expected_mask, expected_trigger) = pair
    let modifiers = @core.KeyModifiers::new(shift~, control~, alt~, meta~)
    assert_eq(linux_global_shortcut_modifier_mask(modifiers), expected_mask)
    let shortcut = @services.GlobalShortcut::new(
      id="toggle",
      shortcut=@core.KeyboardShortcut::new(key="a", modifiers~),
    )
    if expected_mask == 0 {
      assert_eq(linux_global_shortcut_trigger(shortcut), None)
    } else {
      assert_eq(linux_global_shortcut_trigger(shortcut), Some(expected_trigger))
    }
  }
}
