///|
/// Regression coverage for the explicit event propagation control plane:
/// result defaults stay routing-compatible, the phase is visible to handlers,
/// and the capture/bubble modifier hooks deliver the typed result unchanged.

///|
priv struct EventPropagationTestNode {}

///|
impl @core.ViewNode for EventPropagationTestNode with fn identity(_self) {
  @core.ViewIdentity::new(kind="event-propagation-test")
}

///|
impl @core.ViewNode for EventPropagationTestNode with fn layout(
  _self,
  context,
) {
  @core.ViewLayoutResult::new(
    size=context.constraints.constrain(@core.Size::new(width=40.0, height=20.0)),
  )
}

///|
fn event_propagation_test_context(
  event : @core.AppEvent,
) -> @core.ViewEventContext {
  {
    frame: @core.Rect::new(x=0.0, y=0.0, width=40.0, height=20.0),
    child_frames: [],
    event,
    phase: @core.EventPhase::Bubble,
    focused: false,
    state: {
      focused: false,
      hovered: false,
      pressed: false,
      selected: false,
      checked: false,
      expanded: false,
      disabled: false,
      slots: @core.ViewStateSlots::empty(),
    },
    text_control: {
      caret: 0,
      selection: None,
      text_selection_anchor: None,
      goal_column: None,
      reveal: None,
      text_selection_origin: None,
      composition: None,
      composition_cursor: None,
      undo_stack: [],
      redo_stack: [],
    },
    text_system: @core.TextSystem::fallback(),
    environment: @core.Environment::neutral(),
    style: @core.ViewStyle::empty(),
    now_ms: 0.0,
  }
}

///|
test "event propagation result defaults preserve legacy routing" {
  let ignored : @core.ViewEventResult[String] = @core.ViewEventResult::ignored()
  assert_false(ignored.handled)
  assert_false(ignored.stop_propagation)
  assert_false(ignored.prevent_default)

  let message = @core.ViewEventResult::message("clicked")
  assert_true(message.changed)
  assert_true(message.activated)
  assert_true(message.captured)
  assert_true(message.handled)
  assert_false(message.stop_propagation)
  assert_false(message.prevent_default)
  assert_true(message.messages == ["clicked"])

  let observed = @core.ViewEventResult::observed("seen")
  assert_true(observed.handled)
  assert_false(observed.activated)
  assert_false(observed.captured)
  assert_false(observed.stop_propagation)
  assert_false(observed.prevent_default)

  let stopped : @core.ViewEventResult[String] = @core.ViewEventResult::stopped()
  assert_true(stopped.handled)
  assert_true(stopped.stop_propagation)
  assert_false(stopped.prevent_default)

  let prevented : @core.ViewEventResult[String] =
    @core.ViewEventResult::preventing_default()
  assert_true(prevented.handled)
  assert_false(prevented.stop_propagation)
  assert_true(prevented.prevent_default)

  let chained : @core.ViewEventResult[String] = @core.ViewEventResult::ignored()
    .with_handled()
    .with_stop_propagation()
    .with_prevent_default()
  assert_true(chained.handled)
  assert_true(chained.stop_propagation)
  assert_true(chained.prevent_default)
}

///|
test "on_capture and on_event run separate handlers without double dispatch" {
  let capture_phases : Array[@core.EventPhase] = []
  let bubble_phases : Array[@core.EventPhase] = []
  let event_context = event_propagation_test_context(
    Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=4.0, y=4.0),
        phase=Down,
      ),
    ),
  )
  let capture_view : @core.View[String] = @core.View::from_node(
    EventPropagationTestNode::{},
  ).on_capture(context => {
    capture_phases.push(context.phase)
    @core.ViewEventResult::observed("capture")
  })
  let capture = capture_view.capture_event({
    ..event_context,
    phase: @core.EventPhase::Capture,
  })
  assert_true(capture.handled)
  assert_false(capture.activated)
  assert_true(capture.messages == ["capture"])
  assert_true(capture_phases == [@core.EventPhase::Capture])
  // The ordinary event hook is inert: capture and bubble are separate hooks.
  assert_false(capture_view.event(event_context).handled)

  let event_view : @core.View[String] = @core.View::from_node(
    EventPropagationTestNode::{},
  ).on_event(context => {
    bubble_phases.push(context.phase)
    @core.ViewEventResult::observed("bubble")
  })
  let bubble = event_view.event(event_context)
  assert_true(bubble.handled)
  assert_true(bubble.messages == ["bubble"])
  assert_true(bubble_phases == [@core.EventPhase::Bubble])
  assert_false(event_view.capture_event(event_context).handled)
}
