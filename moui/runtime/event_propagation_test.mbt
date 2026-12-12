///|
/// End-to-end regression coverage for the explicit event propagation control
/// plane. These tests exercise the public runtime path, not just the result
/// constructors: capture/target/bubble order, stop propagation, prevent-default
/// against captured scroll streams, overlay covering, pointer capture, and the
/// keyboard shortcut-scope priority pass.

///|
priv struct EventProbeNode {
  kind : String
  size : @core.Size
  focusable : Bool
  policy : @core.KeyboardPolicy
}

///|
impl @core.ViewNode for EventProbeNode with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind)
}

///|
impl @core.ViewNode for EventProbeNode with fn layout(self, context) {
  @core.ViewLayoutResult::new(
    size=context.constraints.constrain(self.size),
  )
}

///|
impl @core.ViewNode for EventProbeNode with fn focusable(self) {
  self.focusable
}

///|
impl @core.ViewNode for EventProbeNode with fn keyboard_policy(self) {
  self.policy
}

///|
fn event_probe_view(
  kind~ : String,
  size~ : @core.Size,
  event~ : (@core.ViewEventContext) -> @core.ViewEventResult[String],
  focusable~ : Bool = false,
  policy~ : @core.KeyboardPolicy = @core.KeyboardPolicy::Passthrough,
) -> @core.View[String] {
  @core.View::from_node(
    EventProbeNode::{ kind, size, focusable, policy },
    event=(_node, context) => event(context),
  )
}

///|
fn propagation_phase_text(phase : @core.EventPhase) -> String {
  match phase {
    Capture => "capture"
    Target => "target"
    Bubble => "bubble"
  }
}

///|
fn propagation_pointer(
  runtime : @runtime.AppRuntime,
  position : @core.Point,
  phase : @core.PointerPhase,
) -> @runtime.InputDispatchResult {
  runtime.dispatch_pointer_input(
    @core.PointerEvent::new(position~, phase~),
  )
}

///|
test "pointer dispatch runs capture, target, then bubble with visible phases" {
  let (received, capture) = pointer_capture_messages()
  let phases : Array[String] = []
  let leaf = event_probe_view(
    kind="propagation-leaf",
    size=@core.Size::new(width=60.0, height=30.0),
    event=context => {
      phases.push("target:\{propagation_phase_text(context.phase)}")
      @core.ViewEventResult::observed("target")
    },
  )
  let container = @views.column([leaf], spacing=0.0)
    .on_capture(context => {
      phases.push("capture:\{propagation_phase_text(context.phase)}")
      @core.ViewEventResult::observed("capture")
    })
    .on_event(context => {
      phases.push("bubble:\{propagation_phase_text(context.phase)}")
      @core.ViewEventResult::observed("bubble")
    })
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.column([container], spacing=0.0) : @core.View[String]),
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(capture),
  )
  ignore(runtime.layout())
  ignore(
    propagation_pointer(
      runtime,
      @core.Point::new(x=10.0, y=10.0),
      Down,
    ),
  )
  assert_true(
    phases == ["capture:capture", "target:target", "bubble:bubble"],
  )
  assert_true(received == ["capture", "target", "bubble"])
}

///|
test "capture stop propagation prevents target and bubble delivery" {
  let (received, capture) = pointer_capture_messages()
  let phases : Array[String] = []
  let leaf = event_probe_view(
    kind="stop-capture-leaf",
    size=@core.Size::new(width=60.0, height=30.0),
    event=context => {
      phases.push("target:\{propagation_phase_text(context.phase)}")
      @core.ViewEventResult::observed("target")
    },
  )
  let container = @views.column([leaf], spacing=0.0).on_capture(_context => {
    phases.push("capture")
    @core.ViewEventResult::observed("capture").with_stop_propagation()
  })
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.column([container], spacing=0.0) : @core.View[String]),
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(capture),
  )
  ignore(runtime.layout())
  ignore(
    propagation_pointer(
      runtime,
      @core.Point::new(x=10.0, y=10.0),
      Down,
    ),
  )
  assert_true(phases == ["capture"])
  assert_true(received == ["capture"])
}

///|
test "target stop propagation prevents the parent bubble handler" {
  let (received, capture) = pointer_capture_messages()
  let phases : Array[String] = []
  let leaf = event_probe_view(
    kind="stop-target-leaf",
    size=@core.Size::new(width=60.0, height=30.0),
    event=_context => {
      phases.push("target")
      @core.ViewEventResult::observed("target").with_stop_propagation()
    },
  )
  let container = @views.column([leaf], spacing=0.0).on_event(_context => {
    phases.push("bubble")
    @core.ViewEventResult::observed("bubble")
  })
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.column([container], spacing=0.0) : @core.View[String]),
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(capture),
  )
  ignore(runtime.layout())
  ignore(
    propagation_pointer(
      runtime,
      @core.Point::new(x=10.0, y=10.0),
      Down,
    ),
  )
  assert_true(phases == ["target"])
  assert_true(received == ["target"])
}

///|
test "prevent_default consumes without stopping ordinary bubble delivery" {
  let (received, capture) = pointer_capture_messages()
  let phases : Array[String] = []
  let leaf = event_probe_view(
    kind="prevent-default-leaf",
    size=@core.Size::new(width=60.0, height=30.0),
    event=_context => {
      phases.push("target")
      @core.ViewEventResult::preventing_default()
    },
  )
  let container = @views.column([leaf], spacing=0.0).on_event(_context => {
    phases.push("bubble")
    @core.ViewEventResult::observed("bubble")
  })
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.column([container], spacing=0.0) : @core.View[String]),
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(capture),
  )
  ignore(runtime.layout())
  ignore(
    propagation_pointer(
      runtime,
      @core.Point::new(x=10.0, y=10.0),
      Down,
    ),
  )
  assert_true(phases == ["target", "bubble"])
  assert_true(received == ["bubble"])
}

///|
fn propagation_scroll_runtime(
  move_result : @core.ViewEventResult[String],
  capture_move~ : Bool,
) -> (Array[@core.Point], @runtime.AppRuntime) {
  let offsets : Array[@core.Point] = []
  let button = @views.button(
    "ScrollSurface",
    on_click="scroll-surface-clicked",
    width=180.0,
    height=160.0,
  )
  let surface = if capture_move {
    button.on_capture(context =>
      match context.event {
        Pointer(event) =>
          match event.phase {
            Move => move_result
            _ => @core.ViewEventResult::ignored()
          }
        _ => @core.ViewEventResult::ignored()
      }
    )
  } else {
    button
  }
  let runtime = @runtime.AppRuntime::new_view(
    root=(
      @views.scroll_view(
        @views.column([
          surface,
          @views.text("ScrollFiller", width=180.0, height=320.0),
        ]),
        width=180.0,
        height=100.0,
        on_scroll=Some(offset => {
          offsets.push(offset)
          ""
        }),
      ) : @core.View[String]
    ),
    size=@core.Size::new(width=220.0, height=120.0),
  )
  ignore(runtime.layout())
  (offsets, runtime)
}

///|
fn propagation_captured_drag(
  runtime : @runtime.AppRuntime,
) -> Unit {
  let frame = pointer_frame_of(runtime.draw_commands(), "ScrollSurface")
  let start = @core.Point::new(
    x=frame.origin.x + frame.size.width / 2.0,
    y=frame.origin.y + frame.size.height / 2.0,
  )
  ignore(propagation_pointer(runtime, start, Down))
  ignore(propagation_pointer(runtime, @core.Point::new(x=start.x, y=start.y - 20.0), Move))
  ignore(propagation_pointer(runtime, @core.Point::new(x=start.x, y=start.y - 40.0), Move))
  ignore(propagation_pointer(runtime, @core.Point::new(x=start.x, y=start.y - 40.0), Up))
}

///|
test "captured scroll stream honors prevent_default" {
  let (control_offsets, control) = propagation_scroll_runtime(
    @core.ViewEventResult::ignored(),
    capture_move=false,
  )
  propagation_captured_drag(control)
  assert_true(!control_offsets.is_empty())

  let prevented_result = @core.ViewEventResult::preventing_default()
  let (prevented_offsets, prevented) = propagation_scroll_runtime(
    prevented_result,
    capture_move=true,
  )
  propagation_captured_drag(prevented)
  assert_true(prevented_offsets.is_empty())
}

///|
test "captured scroll stream honors stop_propagation" {
  let stopped_result = @core.ViewEventResult::stopped()
  let (offsets, runtime) = propagation_scroll_runtime(
    stopped_result,
    capture_move=true,
  )
  propagation_captured_drag(runtime)
  assert_true(offsets.is_empty())
}

///|
test "overlay covering blocks in-flow capture but outside taps reach it" {
  let received : Array[String] = []
  let base = @views.button(
    "Base",
    on_click="base-clicked",
    width=80.0,
    height=30.0,
  ).on_capture(context =>
    match context.event {
      Pointer(_) => @core.ViewEventResult::observed("base-capture")
      _ => @core.ViewEventResult::ignored()
    }
  )
  let root = @views.overlay_host(base, [
    @views.PresentationSpec::new(
      id="propagation-popup",
      kind=Popover,
      content=@views.button(
        "PopupAction",
        on_click="popup-clicked",
        width=120.0,
        height=30.0,
      ),
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=240.0, height=180.0),
    on_message=Some(message => received.push(message)),
  )
  ignore(runtime.layout())
  pointer_click_label(runtime, "PopupAction")
  assert_true(received.contains("popup-clicked"))
  assert_true(!received.contains("base-capture"))

  received.clear()
  let base_frame = pointer_frame_of(runtime.draw_commands(), "Base")
  let outside = @core.Point::new(
    x=base_frame.origin.x + 2.0,
    y=base_frame.origin.y + 2.0,
  )
  ignore(propagation_pointer(runtime, outside, Down))
  ignore(propagation_pointer(runtime, outside, Up))
  assert_true(received.contains("base-capture"))
  assert_true(received.contains("base-clicked"))
}

///|
test "an active pointer capture bypasses overlay covering" {
  let base_moves : Array[String] = []
  let popup_captures : Array[String] = []
  let base = @views.button(
    "Base",
    on_click="base-clicked",
    width=80.0,
    height=30.0,
  ).on_capture(context =>
    match context.event {
      Pointer(event) if event.phase == Move => {
        base_moves.push("base-move")
        @core.ViewEventResult::observed("base-move")
      }
      _ => @core.ViewEventResult::ignored()
    }
  )
  let popup = @views.button(
    "PopupAction",
    on_click="popup-clicked",
    width=120.0,
    height=30.0,
  ).on_capture(context =>
    match context.event {
      Pointer(event) if event.phase == Move => {
        popup_captures.push("popup-move")
        @core.ViewEventResult::observed("popup-move")
      }
      _ => @core.ViewEventResult::ignored()
    }
  )
  let root = @views.overlay_host(base, [
    @views.PresentationSpec::new(
      id="capture-popup",
      kind=Popover,
      content=popup,
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=240.0, height=180.0),
  )
  ignore(runtime.layout())

  let base_frame = pointer_frame_of(runtime.draw_commands(), "Base")
  let popup_frame = pointer_frame_of(runtime.draw_commands(), "PopupAction")
  let start = @core.Point::new(
    x=base_frame.origin.x + 2.0,
    y=base_frame.origin.y + 2.0,
  )
  ignore(propagation_pointer(runtime, start, Down))
  ignore(
    propagation_pointer(
      runtime,
      @core.Point::new(
        x=popup_frame.origin.x + popup_frame.size.width / 2.0,
        y=popup_frame.origin.y + popup_frame.size.height / 2.0,
      ),
      Move,
    ),
  )
  assert_true(base_moves == ["base-move"])
  assert_true(popup_captures.is_empty())
}

///|
test "keyboard capture runs before the focused target" {
  let received : Array[String] = []
  let target = @views.text("KeyboardTarget", width=60.0, height=24.0)
    .on_key(_event => "keyboard-target")
    .key("keyboard-probe")
  let root = @views.column([target], spacing=0.0).on_capture(context =>
    match context.event {
      Keyboard(_) => @core.ViewEventResult::observed("keyboard-capture")
      _ => @core.ViewEventResult::ignored()
    }
  )
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(message => received.push(message)),
  )
  ignore(runtime.layout())
  assert_true(runtime.focus_key("keyboard-probe"))
  runtime.dispatch_event(
    @core.Keyboard(@core.KeyboardEvent::new(key="x", pressed=true)),
  )
  assert_true(received == ["keyboard-capture", "keyboard-target"])
}

///|
test "keyboard capture stop propagation prevents the focused target" {
  let received : Array[String] = []
  let target = @views.text("KeyboardTarget", width=60.0, height=24.0)
    .on_key(_event => "keyboard-target")
    .key("keyboard-stop-probe")
  let root = @views.column([target], spacing=0.0).on_capture(context =>
    match context.event {
      Keyboard(_) =>
        @core.ViewEventResult::observed("keyboard-capture").with_stop_propagation()
      _ => @core.ViewEventResult::ignored()
    }
  )
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(message => received.push(message)),
  )
  ignore(runtime.layout())
  assert_true(runtime.focus_key("keyboard-stop-probe"))
  runtime.dispatch_event(
    @core.Keyboard(@core.KeyboardEvent::new(key="x", pressed=true)),
  )
  assert_true(received == ["keyboard-capture"])
}

///|
fn propagation_shortcut_scope(
  kind~ : String,
  on_shortcut~ : (@core.KeyboardEvent) -> @core.ViewEventResult[String],
) -> @core.View[String] {
  event_probe_view(
    kind~,
    size=@core.Size::new(width=60.0, height=20.0),
    policy=@core.KeyboardPolicy::ShortcutScope,
    event=context =>
      match context.event {
        Keyboard(event) if event.key == "K" => on_shortcut(event)
        _ => @core.ViewEventResult::ignored()
      },
  )
}

///|
test "shortcut scope stop propagation blocks sibling scopes" {
  let calls : Array[String] = []
  let received : Array[String] = []
  let first = propagation_shortcut_scope(
    kind="shortcut-scope-stop",
    on_shortcut=_event => {
      calls.push("first")
      @core.ViewEventResult::stopped()
    },
  )
  let second = propagation_shortcut_scope(
    kind="shortcut-scope-sibling",
    on_shortcut=_event => {
      calls.push("second")
      @core.ViewEventResult::observed("second")
    },
  )
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.column([first, second], spacing=0.0) : @core.View[String]),
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(message => received.push(message)),
  )
  runtime.dispatch_event(
    @core.Keyboard(@core.KeyboardEvent::new(key="K", pressed=true)),
  )
  assert_true(calls == ["first"])
  assert_true(received.is_empty())
}

///|
test "shortcut scope without stop still lets the sibling observe" {
  let calls : Array[String] = []
  let received : Array[String] = []
  let first = propagation_shortcut_scope(
    kind="shortcut-scope-pass",
    on_shortcut=_event => {
      calls.push("first")
      @core.ViewEventResult::observed("first")
    },
  )
  let second = propagation_shortcut_scope(
    kind="shortcut-scope-pass-sibling",
    on_shortcut=_event => {
      calls.push("second")
      @core.ViewEventResult::observed("second")
    },
  )
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.column([first, second], spacing=0.0) : @core.View[String]),
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(message => received.push(message)),
  )
  runtime.dispatch_event(
    @core.Keyboard(@core.KeyboardEvent::new(key="K", pressed=true)),
  )
  assert_true(calls == ["first", "second"])
  assert_true(received == ["first", "second"])
}

///|
test "keyboard_shortcut stop_propagation blocks later shortcut scopes" {
  let received : Array[String] = []
  let shortcut = @core.KeyboardShortcut::new(key="j")
  let first = @views.button(
    "ShortcutFirst",
    on_click="first-shortcut",
    width=100.0,
    height=30.0,
  ).keyboard_shortcut(shortcut, stop_propagation=true)
  let second = @views.button(
    "ShortcutSecond",
    on_click="second-shortcut",
    width=100.0,
    height=30.0,
  ).keyboard_shortcut(shortcut, stop_propagation=true)
  let runtime = @runtime.AppRuntime::new_view(
    root=(@views.column([first, second], spacing=0.0) : @core.View[String]),
    size=@core.Size::new(width=200.0, height=120.0),
    on_message=Some(message => received.push(message)),
  )
  runtime.dispatch_event(
    @core.Keyboard(@core.KeyboardEvent::new(key="j", pressed=true)),
  )
  assert_true(received == ["first-shortcut"])
}
