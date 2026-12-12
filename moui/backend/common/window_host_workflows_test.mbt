///|
fn workflow_test_lifecycle() -> @window_lifecycle.WindowLifecycle {
  @window_lifecycle.WindowLifecycle::new(
    requests=@window_lifecycle.WindowRequestQueue::new().requests(),
    scene_resolver=@window_lifecycle.WindowSceneResolver::unavailable(),
  )
}

///|
fn workflow_open_window(
  lifecycle : @window_lifecycle.WindowLifecycle,
  title : String,
) -> @backend_host.WindowId {
  let metrics = @core.SurfaceMetrics::from_logical(
    size=@core.Size::new(width=320.0, height=240.0),
  )
  let id = lifecycle.window_registry().open(title~, metrics~)
  let record = match lifecycle.window_registry().lookup(id) {
    Some(record) => record
    None => abort("test window must be registered")
  }
  let runtime = @apphost.AppRuntime::new_view(
    root=(@views.empty() : @core.View[Unit]),
    size=metrics.logical_size,
  )
  let driver = @apphost.HostRuntimeDriver::new(runtime~, schedule_redraw=() => {
    ()
  })
  if !lifecycle.register_runtime_slot(
      @window_lifecycle.WindowRuntimeSlot::from_driver(record~, driver~),
    ) {
    abort("test runtime slot must be registered")
  }
  id
}

///|
fn workflow_test_actions(
  trace : Array[String],
  redraws~ : Ref[Int32]? = None,
) -> @window_lifecycle.WindowSurfaceActions {
  @window_lifecycle.WindowSurfaceActions::new(
    focus=() => (),
    request_resize=metrics => metrics,
    sync_observed_resize=metrics => metrics,
    set_minimized=_ => (),
    set_visible=_ => (),
    set_maximized=_ => (),
    set_fullscreen=_ => (),
    set_decorations=_ => (),
    set_cursor=_ => (),
    request_redraw=() => {
      match redraws {
        Some(count) => count.val = count.val + 1
        None => ()
      }
    },
    request_ime_update=_ => (),
    drop=() => trace.push("native-surface"),
    native_view_handle=() => None,
    dispose_platform_views=() => trace.push("platform-views"),
  )
}

///|
fn workflow_test_renderer(
  trace : Array[String],
  with_image~ : Bool = false,
  applied~ : Ref[Int32]? = None,
) -> @render.RendererSession {
  @render.RendererSession::new(
    resize=_ => (),
    render_frame=_ => @render.RenderFrameResult::new(presented=true),
    text_system=() => @core.TextSystem::fallback(),
    image_records=() => {
      if with_image {
        [@render.ImageResourceRecord::loading("asset.png")]
      } else {
        []
      }
    },
    apply_image_load_completion=_ => {
      match applied {
        Some(count) => count.val = count.val + 1
        None => ()
      }
      true
    },
    image_decoder=if with_image {
      Some(
        @render.RendererImageDecoder::new(decode=(source, _bytes) => {
          @render.ImageResourceLoadCompletion::ready(source, width=1, height=1)
        }),
      )
    } else {
      None
    },
    dispose=() => trace.push("renderer"),
  )
}

///|
test "duplicate window attach disposes only the rejected renderer session" {
  let lifecycle = workflow_test_lifecycle()
  let frames = @window_frame.WindowFrameStates::new()
  let images = @window_image.WindowImageTaskStates::new()
  let id = workflow_open_window(lifecycle, "main")
  let accepted_trace : Array[String] = []
  let rejected_trace : Array[String] = []
  assert_true(
    @common.attach_window_surface(
      lifecycle,
      frames,
      images,
      id,
      workflow_test_renderer(accepted_trace),
      workflow_test_actions(accepted_trace),
    ),
  )
  assert_false(
    @common.attach_window_surface(
      lifecycle,
      frames,
      images,
      id,
      workflow_test_renderer(rejected_trace),
      workflow_test_actions(rejected_trace),
    ),
  )
  assert_eq(accepted_trace, [])
  assert_eq(rejected_trace, ["renderer"])
  inspect(frames.count(), content="1")
  inspect(images.count(), content="1")
}

///|
test "last window close follows owner teardown order exactly once" {
  let lifecycle = workflow_test_lifecycle()
  let frames = @window_frame.WindowFrameStates::new()
  let images = @window_image.WindowImageTaskStates::new()
  let trace : Array[String] = []
  let renderer = workflow_test_renderer(trace, with_image=true)
  let starter = @window_image.WindowImageTaskStarter::new(start=(
    _request,
    _complete,
  ) => Some(() => trace.push("image-cancel")))
  let services = @window_services.WindowServiceState::new(
    bridge=@backend_host.HostServiceBridge::unavailable(),
    dispose=() => trace.push("services"),
  )
  let id = workflow_open_window(lifecycle, "main")
  assert_true(
    @common.attach_window_surface(
      lifecycle,
      frames,
      images,
      id,
      renderer,
      workflow_test_actions(trace),
      image_task_starter=starter,
    ),
  )
  ignore(
    @common.run_window_redraw(
      lifecycle,
      frames,
      images,
      @window_input.WindowInputState::new(),
      id,
      render=(renderer, _slot, submission) => renderer.render_frame(submission),
    ),
  )
  trace.clear()
  let input = @window_input.WindowInputState::new()
  @common.dispose_window(lifecycle, frames, images, services, id, input~)
  @common.dispose_window(lifecycle, frames, images, services, id, input~)
  assert_eq(trace, [
    "image-cancel", "services", "renderer", "platform-views", "native-surface",
  ])
  assert_false(services.is_open())
  assert_true(lifecycle.runtime_slots_empty())
  inspect(frames.count(), content="0")
  inspect(images.count(), content="0")
}

///|
test "clean host ticks skip render and present after the first frame" {
  let lifecycle = workflow_test_lifecycle()
  let frames = @window_frame.WindowFrameStates::new()
  let images = @window_image.WindowImageTaskStates::new()
  let trace : Array[String] = []
  let render_count = Ref(0)
  let renderer = @render.RendererSession::new(
    resize=_ => (),
    render_frame=_ => {
      render_count.val = render_count.val + 1
      @render.RenderFrameResult::new(presented=true)
    },
    text_system=() => @core.TextSystem::fallback(),
    present_count=() => render_count.val,
    dispose=() => trace.push("renderer"),
  )
  let id = workflow_open_window(lifecycle, "idle")
  assert_true(
    @common.attach_window_surface(
      lifecycle,
      frames,
      images,
      id,
      renderer,
      workflow_test_actions(trace),
    ),
  )
  let input = @window_input.WindowInputState::new()
  ignore(
    @common.run_window_redraw(lifecycle, frames, images, input, id, render=(
      renderer,
      _slot,
      submission,
    ) => renderer.render_frame(submission)),
  )
  inspect(render_count.val, content="1")
  ignore(
    @common.run_window_redraw(lifecycle, frames, images, input, id, render=(
      renderer,
      _slot,
      submission,
    ) => renderer.render_frame(submission)),
  )
  inspect(render_count.val, content="1")
  match lifecycle.runtime_slot_lookup(id) {
    Some(slot) => assert_false(slot.driver.event_result().redraw_requested)
    None => fail("runtime slot must stay registered")
  }
}

///|
test "explicit input and redraw requests still present a clean runtime" {
  let lifecycle = workflow_test_lifecycle()
  let frames = @window_frame.WindowFrameStates::new()
  let images = @window_image.WindowImageTaskStates::new()
  let trace : Array[String] = []
  let render_count = Ref(0)
  let renderer = @render.RendererSession::new(
    resize=_ => (),
    render_frame=_ => {
      render_count.val = render_count.val + 1
      @render.RenderFrameResult::new(presented=true)
    },
    text_system=() => @core.TextSystem::fallback(),
    present_count=() => render_count.val,
    dispose=() => trace.push("renderer"),
  )
  let id = workflow_open_window(lifecycle, "input")
  assert_true(
    @common.attach_window_surface(
      lifecycle,
      frames,
      images,
      id,
      renderer,
      workflow_test_actions(trace),
    ),
  )
  let input = @window_input.WindowInputState::new()
  let redraw = () => {
    ignore(
      @common.run_window_redraw(lifecycle, frames, images, input, id, render=(
        renderer,
        _slot,
        submission,
      ) => renderer.render_frame(submission)),
    )
  }
  redraw()
  inspect(render_count.val, content="1")
  let slot = match lifecycle.runtime_slot_lookup(id) {
    Some(slot) => slot
    None => fail("runtime slot must stay registered")
  }
  ignore(
    slot.driver.dispatch(
      Pointer(
        @core.PointerEvent::new(
          position=@core.Point::new(x=10.0, y=10.0),
          phase=Move,
        ),
      ),
    ),
  )
  redraw()
  inspect(render_count.val, content="2")
  ignore(slot.driver.dispatch(RedrawRequested))
  redraw()
  inspect(render_count.val, content="3")
  let resized = @core.SurfaceMetrics::from_logical(
    size=@core.Size::new(width=400.0, height=300.0),
  )
  ignore(slot.driver.dispatch(Resized(resized)))
  redraw()
  inspect(render_count.val, content="4")
}

///|
test "closing one of two windows preserves the other owners and services" {
  let lifecycle = workflow_test_lifecycle()
  let frames = @window_frame.WindowFrameStates::new()
  let images = @window_image.WindowImageTaskStates::new()
  let services = @window_services.WindowServiceState::new(
    bridge=@backend_host.HostServiceBridge::unavailable(),
  )
  let first = workflow_open_window(lifecycle, "first")
  let second = workflow_open_window(lifecycle, "second")
  let first_trace : Array[String] = []
  let second_trace : Array[String] = []
  assert_true(
    @common.attach_window_surface(
      lifecycle,
      frames,
      images,
      first,
      workflow_test_renderer(first_trace),
      workflow_test_actions(first_trace),
    ),
  )
  assert_true(
    @common.attach_window_surface(
      lifecycle,
      frames,
      images,
      second,
      workflow_test_renderer(second_trace),
      workflow_test_actions(second_trace),
    ),
  )
  let input = @window_input.WindowInputState::new()
  @common.dispose_window(lifecycle, frames, images, services, first, input~)
  assert_true(services.is_open())
  inspect(frames.count(), content="1")
  inspect(images.count(), content="1")
  assert_true(frames.lookup(second) is Some(_))
  assert_eq(second_trace, [])
}
