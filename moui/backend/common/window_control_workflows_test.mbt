///|
/// Host workflow for issue #24: app window-control intents become logical
/// `WindowRequest`s, and the lifecycle record's maximize/fullscreen state is
/// mirrored back so app-drawn chrome repaints from what the platform was asked
/// for.

///|
fn window_control_test_metrics() -> @core.SurfaceMetrics {
  @core.SurfaceMetrics::from_logical(
    size=@core.Size::new(width=320.0, height=240.0),
  )
}

///|
test "window control intents become logical window requests" {
  let lifecycle = workflow_test_lifecycle()
  let id = lifecycle
    .window_registry()
    .open(title="controls", metrics=window_control_test_metrics())
  let source = @services.WindowControlSource::new()
  source.set_capabilities(@services.WindowControlCapabilities::all())
  // The lifecycle has no active runtime slot here, so drive the drain helper
  // through the registry-backed request path instead: intent → request.
  let requests : Array[@backend_host.WindowRequest] = []
  source.minimize()
  source.maximize()
  source.restore()
  assert_eq(source.show(), @services.WindowControlShowOutcome::Queued)
  source.toggle_fullscreen()
  source.set_fullscreen(false)
  source.set_decorations(false)
  @common.apply_window_control_requests(source, lifecycle, id)
  lifecycle.drain_window_requests(request => {
    requests.push(request)
    @backend_host.WindowRequestResult::WindowUpdated(id)
  })
  assert_eq(requests, [
    @backend_host.WindowRequest::MinimizeWindow(id),
    @backend_host.WindowRequest::MaximizeWindow(id),
    @backend_host.WindowRequest::RestoreWindow(id),
    @backend_host.WindowRequest::ShowWindow(id),
    @backend_host.WindowRequest::SetFullscreenWindow(id, true),
    @backend_host.WindowRequest::SetFullscreenWindow(id, false),
    @backend_host.WindowRequest::SetDecorationsWindow(id, false),
  ])
}

///|
test "unsupported decorations are dropped without hiding native operations" {
  let lifecycle = workflow_test_lifecycle()
  let id = lifecycle
    .window_registry()
    .open(title="linux-like", metrics=window_control_test_metrics())
  let source = @services.WindowControlSource::new()
  source.set_capabilities({
    minimize: true,
    maximize: true,
    show: false,
    fullscreen: true,
    decorations: false,
  })
  assert_false(source.can_show())
  assert_eq(source.show(), @services.WindowControlShowOutcome::Unavailable)
  source.minimize()
  source.maximize()
  source.restore()
  source.toggle_fullscreen()
  source.set_fullscreen(false)
  source.set_decorations(true)
  let requests : Array[@backend_host.WindowRequest] = []
  @common.apply_window_control_requests(source, lifecycle, id)
  lifecycle.drain_window_requests(request => {
    requests.push(request)
    @backend_host.WindowRequestResult::WindowUpdated(id)
  })
  assert_eq(requests, [
    @backend_host.WindowRequest::MinimizeWindow(id),
    @backend_host.WindowRequest::MaximizeWindow(id),
    @backend_host.WindowRequest::RestoreWindow(id),
    @backend_host.WindowRequest::SetFullscreenWindow(id, true),
    @backend_host.WindowRequest::SetFullscreenWindow(id, false),
  ])
}

///|
test "window control requests update the observed window record" {
  let lifecycle = workflow_test_lifecycle()
  let id = lifecycle
    .window_registry()
    .open(title="record", metrics=window_control_test_metrics())
  let apply = request => {
    ignore(lifecycle.window_registry().apply_request(request))
  }
  let record = () => lifecycle.window_registry().lookup(id)

  apply(@backend_host.WindowRequest::MaximizeWindow(id))
  assert_true(record().unwrap().maximized)
  assert_false(record().unwrap().fullscreen)

  // Entering fullscreen implies "not maximized" for chrome purposes.
  apply(@backend_host.WindowRequest::SetFullscreenWindow(id, true))
  assert_true(record().unwrap().fullscreen)
  assert_false(record().unwrap().maximized)

  // Restore clears both.
  apply(@backend_host.WindowRequest::RestoreWindow(id))
  assert_false(record().unwrap().maximized)
  assert_false(record().unwrap().fullscreen)
}

///|
test "window control source mirrors the lifecycle record" {
  let lifecycle = workflow_test_lifecycle()
  let id = workflow_open_window(lifecycle, "mirror")
  let source = @services.WindowControlSource::new()
  @common.sync_window_controls(
    Some(source),
    lifecycle,
    @services.WindowControlCapabilities::all(),
  )
  assert_eq(source.capabilities(), @services.WindowControlCapabilities::all())
  assert_false(source.maximized())

  ignore(
    lifecycle
    .window_registry()
    .apply_request(@backend_host.WindowRequest::MaximizeWindow(id)),
  )
  @common.sync_window_controls(
    Some(source),
    lifecycle,
    @services.WindowControlCapabilities::all(),
  )
  assert_true(source.maximized())
}

///|
fn window_control_test_actions(
  trace : Array[String],
) -> @window_lifecycle.WindowSurfaceActions {
  @window_lifecycle.WindowSurfaceActions::new(
    focus=() => (),
    request_resize=metrics => metrics,
    sync_observed_resize=metrics => metrics,
    set_minimized=minimized => {
      trace.push(if minimized { "minimize:true" } else { "minimize:false" })
    },
    set_visible=visible => {
      trace.push(if visible { "visible:true" } else { "visible:false" })
    },
    set_maximized=maximized => {
      trace.push(if maximized { "maximize:true" } else { "maximize:false" })
    },
    set_fullscreen=fullscreen => {
      trace.push(
        if fullscreen {
          "fullscreen:true"
        } else {
          "fullscreen:false"
        },
      )
    },
    set_decorations=decorated => {
      trace.push(
        if decorated {
          "decorations:true"
        } else {
          "decorations:false"
        },
      )
    },
    set_cursor=_ => (),
    request_redraw=() => trace.push("redraw"),
    request_ime_update=_ => (),
    drop=() => (),
    native_view_handle=() => None,
    dispose_platform_views=() => (),
  )
}

///|
fn window_control_apply_request(
  lifecycle : @window_lifecycle.WindowLifecycle,
  request : @backend_host.WindowRequest,
) -> @backend_host.WindowRequestResult {
  @common.apply_window_request(
    lifecycle,
    @window_input.WindowInputState::new(),
    @window_services.WindowServiceState::new(
      bridge=@backend_host.HostServiceBridge::unavailable(),
    ),
    request,
    open_window=_ => {
      @backend_host.WindowRequestResult::WindowRejected(
        "unexpected open window request",
      )
    },
    dispose_window=_ => (),
    exit=() => (),
  )
}

///|
test "each window control request maps to its native surface action" {
  let lifecycle = workflow_test_lifecycle()
  let id = workflow_open_window(lifecycle, "surface actions")
  let trace : Array[String] = []
  assert_true(lifecycle.attach_surface(id, window_control_test_actions(trace)))
  let requests = [
    @backend_host.WindowRequest::MinimizeWindow(id),
    @backend_host.WindowRequest::MaximizeWindow(id),
    @backend_host.WindowRequest::RestoreWindow(id),
    @backend_host.WindowRequest::ShowWindow(id),
    @backend_host.WindowRequest::SetFullscreenWindow(id, true),
    @backend_host.WindowRequest::SetFullscreenWindow(id, false),
    @backend_host.WindowRequest::SetDecorationsWindow(id, false),
    @backend_host.WindowRequest::SetDecorationsWindow(id, true),
  ]
  for request in requests {
    match window_control_apply_request(lifecycle, request) {
      @backend_host.WindowRequestResult::WindowUpdated(updated) =>
        assert_true(updated == id)
      _ => fail("expected accepted window control request")
    }
  }
  assert_eq(trace, [
    "minimize:true", "maximize:true", "maximize:false", "fullscreen:false", "minimize:false",
    "visible:true", "fullscreen:true", "fullscreen:false", "maximize:false", "decorations:false",
    "decorations:true",
  ])
}

///|
test "restore leaves minimized state while show clears it" {
  let lifecycle = workflow_test_lifecycle()
  let id = workflow_open_window(lifecycle, "unminimize semantics")
  let trace : Array[String] = []
  assert_true(lifecycle.attach_surface(id, window_control_test_actions(trace)))
  let record = () => lifecycle.window_registry().lookup(id)

  match
    window_control_apply_request(
      lifecycle,
      @backend_host.WindowRequest::MinimizeWindow(id),
    ) {
    @backend_host.WindowRequestResult::WindowUpdated(updated) =>
      assert_true(updated == id)
    _ => fail("expected minimize to update the window")
  }
  assert_true(record().unwrap().phase == WindowMinimized)

  match
    window_control_apply_request(
      lifecycle,
      @backend_host.WindowRequest::RestoreWindow(id),
    ) {
    @backend_host.WindowRequestResult::WindowUpdated(updated) =>
      assert_true(updated == id)
    _ => fail("expected restore to update the window")
  }
  assert_true(record().unwrap().phase == WindowMinimized)
  assert_false(record().unwrap().maximized)
  assert_false(record().unwrap().fullscreen)
  assert_eq(trace, ["minimize:true", "maximize:false", "fullscreen:false"])

  trace.clear()
  match
    window_control_apply_request(
      lifecycle,
      @backend_host.WindowRequest::ShowWindow(id),
    ) {
    @backend_host.WindowRequestResult::WindowUpdated(updated) =>
      assert_true(updated == id)
    _ => fail("expected show to update the window")
  }
  assert_true(record().unwrap().phase == WindowVisible)
  assert_eq(trace, ["minimize:false", "visible:true"])
}

///|
test "native observed state mirrors to the app and triggers one repaint" {
  let lifecycle = workflow_test_lifecycle()
  let id = workflow_open_window(lifecycle, "native observation")
  let trace : Array[String] = []
  assert_true(lifecycle.attach_surface(id, window_control_test_actions(trace)))
  let source = @services.WindowControlSource::new()
  @common.sync_window_controls(
    Some(source),
    lifecycle,
    @services.WindowControlCapabilities::all(),
  )
  assert_eq(source.revision(), 1)
  assert_eq(trace, ["redraw"])
  assert_false(source.maximized())

  trace.clear()
  lifecycle.record_observed_window_state(id, maximized=true, fullscreen=false)
  @common.sync_window_controls(
    Some(source),
    lifecycle,
    @services.WindowControlCapabilities::all(),
  )
  assert_true(source.maximized())
  assert_false(source.fullscreen())
  assert_eq(source.revision(), 2)
  assert_eq(trace, ["redraw"])

  trace.clear()
  lifecycle.record_observed_window_state(id, maximized=true, fullscreen=true)
  @common.sync_window_controls(
    Some(source),
    lifecycle,
    @services.WindowControlCapabilities::all(),
  )
  assert_false(source.maximized())
  assert_true(source.fullscreen())
  assert_eq(source.revision(), 3)
  assert_eq(trace, ["redraw"])

  trace.clear()
  @common.sync_window_controls(
    Some(source),
    lifecycle,
    @services.WindowControlCapabilities::all(),
  )
  assert_eq(source.revision(), 3)
  assert_eq(trace, [])
}

///|
test "missing and closed window controls fail closed without native actions" {
  let lifecycle = workflow_test_lifecycle()
  let missing = @backend_host.WindowId::new(404)
  match
    window_control_apply_request(
      lifecycle,
      @backend_host.WindowRequest::MaximizeWindow(missing),
    ) {
    @backend_host.WindowRequestResult::WindowRejected(message) =>
      assert_true(message.contains("no active platform window"))
    _ => fail("expected missing window request rejection")
  }

  let id = workflow_open_window(lifecycle, "closed")
  let trace : Array[String] = []
  assert_true(lifecycle.attach_surface(id, window_control_test_actions(trace)))
  assert_true(lifecycle.window_registry().close(id))
  match
    window_control_apply_request(
      lifecycle,
      @backend_host.WindowRequest::MaximizeWindow(id),
    ) {
    @backend_host.WindowRequestResult::WindowRejected(_) => ()
    _ => fail("expected closed window request rejection")
  }
  assert_eq(trace, [])

  let source = @services.WindowControlSource::new()
  source.set_capabilities(@services.WindowControlCapabilities::all())
  source.maximize()
  @common.apply_window_control_requests(source, lifecycle, id)
  let queued : Array[@backend_host.WindowRequest] = []
  lifecycle.drain_window_requests(request => {
    queued.push(request)
    @backend_host.WindowRequestResult::WindowUpdated(id)
  })
  assert_eq(queued, [])
  assert_true(source.drain().is_empty())
}

///|
test "unhosted window control source never reaches a request queue" {
  let lifecycle = workflow_test_lifecycle()
  let id = workflow_open_window(lifecycle, "unhosted")
  let source = @services.WindowControlSource::unavailable()
  source.maximize()
  @common.sync_window_controls(
    Some(source),
    lifecycle,
    @services.WindowControlCapabilities::none(),
  )
  let requests : Array[@backend_host.WindowRequest] = []
  lifecycle.drain_window_requests(request => {
    requests.push(request)
    @backend_host.WindowRequestResult::WindowUpdated(id)
  })
  assert_true(requests.is_empty())
  assert_true(id == id)
}
