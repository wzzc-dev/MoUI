///|
/// Property-level, app-driven spring animation. Each modifier owns one
/// `ViewStateSlot`, so its `SpringState` survives view rebuilds and layout
/// passes, and a target change hands the current velocity to the new target
/// instead of restarting from rest.
///
/// Paint samples the current slot value and wraps the child subtree in the
/// matching transform/opacity scope. `animating` stays true until
/// `SpringState::settled`, which lets the runtime stop requesting frames once
/// the motion finishes.

///|
priv enum SpringProperty {
  Offset
  Opacity
  Scale
}

///|
fn spring_property_tag(property : SpringProperty) -> String {
  match property {
    Offset => "offset"
    Opacity => "opacity"
    Scale => "scale"
  }
}

///|
#derive(Eq)
priv struct SpringSlotState {
  value_x : Double
  velocity_x : Double
  value_y : Double
  velocity_y : Double
  target_x : Double
  target_y : Double
  last_ms : Double
}

///|
impl ViewStateValue for SpringSlotState with fn view_state_type_key() {
  DeclarationKey::string("moui.core.SpringSlotState.v1")
}

///|
impl ViewStateValue for SpringSlotState with fn encode_view_state(self) {
  let output = Buffer(capacity=56)
  output.write_double_be(self.value_x)
  output.write_double_be(self.velocity_x)
  output.write_double_be(self.value_y)
  output.write_double_be(self.velocity_y)
  output.write_double_be(self.target_x)
  output.write_double_be(self.target_y)
  output.write_double_be(self.last_ms)
  output.to_bytes()
}

///|
impl ViewStateValue for SpringSlotState with fn decode_view_state(_self, bytes) {
  if bytes.length() != 56 {
    None
  } else {
    let value_x = ViewStateValue::decode_view_state(0.0, bytes[0:8].to_owned())
    let velocity_x = ViewStateValue::decode_view_state(
      0.0,
      bytes[8:16].to_owned(),
    )
    let value_y = ViewStateValue::decode_view_state(
      0.0,
      bytes[16:24].to_owned(),
    )
    let velocity_y = ViewStateValue::decode_view_state(
      0.0,
      bytes[24:32].to_owned(),
    )
    let target_x = ViewStateValue::decode_view_state(
      0.0,
      bytes[32:40].to_owned(),
    )
    let target_y = ViewStateValue::decode_view_state(
      0.0,
      bytes[40:48].to_owned(),
    )
    let last_ms = ViewStateValue::decode_view_state(
      0.0,
      bytes[48:56].to_owned(),
    )
    match
      (value_x, velocity_x, value_y, velocity_y, target_x, target_y, last_ms) {
      (
        Some(value_x),
        Some(velocity_x),
        Some(value_y),
        Some(velocity_y),
        Some(target_x),
        Some(target_y),
        Some(last_ms),
      ) =>
        Some({
          value_x,
          velocity_x,
          value_y,
          velocity_y,
          target_x,
          target_y,
          last_ms,
        })
      _ => None
    }
  }
}

///|
fn spring_slot(
  property : SpringProperty,
  key : String,
) -> ViewStateSlot[SpringSlotState] {
  ViewStateSlot::new(
    key=DeclarationKey::record(type_tag="moui.core.spring.slot.v1", fields=[
      ("property", DeclarationKey::string(spring_property_tag(property))),
      ("key", DeclarationKey::string(key)),
    ]),
    initial={
      value_x: 0.0,
      velocity_x: 0.0,
      value_y: 0.0,
      velocity_y: 0.0,
      target_x: 0.0,
      target_y: 0.0,
      last_ms: 0.0,
    },
  )
}

///|
priv struct SpringModifier {
  property : SpringProperty
  target_x : Double
  target_y : Double
  spec : SpringSpec
  key : String
  reduced_motion : Bool
}

///|
fn SpringModifier::sample(
  self : SpringModifier,
  state : SpringSlotState,
) -> (Double, Double, Bool) {
  if self.reduced_motion {
    return (self.target_x, self.target_y, false)
  }
  let spring_x = SpringState::with_velocity(
    value=state.value_x,
    velocity=state.velocity_x,
  )
  let spring_y = SpringState::with_velocity(
    value=state.value_y,
    velocity=state.velocity_y,
  )
  let target_changed = state.target_x != self.target_x ||
    state.target_y != self.target_y
  let settled = spring_x.settled(target=self.target_x) &&
    spring_y.settled(target=self.target_y)
  if target_changed || !settled {
    (state.value_x, state.value_y, true)
  } else {
    (self.target_x, self.target_y, false)
  }
}

///|
fn SpringModifier::advance(
  self : SpringModifier,
  state : SpringSlotState,
  now_ms : Double,
) -> SpringSlotState {
  let delta_ms = if state.last_ms == 0.0 {
    0.0
  } else {
    max_double(now_ms - state.last_ms, 0.0)
  }
  let frame = Frame::new(time_ms=now_ms, delta_ms~)
  let spring_x = SpringState::with_velocity(
    value=state.value_x,
    velocity=state.velocity_x,
  ).advance(target=self.target_x, frame~, spec=self.spec)
  let spring_y = SpringState::with_velocity(
    value=state.value_y,
    velocity=state.velocity_y,
  ).advance(target=self.target_y, frame~, spec=self.spec)
  {
    value_x: spring_x.value(),
    velocity_x: spring_x.velocity(),
    value_y: spring_y.value(),
    velocity_y: spring_y.velocity(),
    target_x: self.target_x,
    target_y: self.target_y,
    last_ms: now_ms,
  }
}

///|
fn[Msg] SpringModifier::to_any_modifier(
  self : SpringModifier,
) -> AnyModifier[Msg] {
  let property = self.property
  let target_x = self.target_x
  let target_y = self.target_y
  let spec = self.spec
  let key = self.key
  let reduced_motion = self.reduced_motion
  let slot = spring_slot(property, key)
  let data = { property, target_x, target_y, spec, key, reduced_motion, }
  let identity_kind = match property {
    Offset => "SpringOffset"
    Opacity => "SpringOpacity"
    Scale => "SpringScale"
  }
  {
    ..noop_modifier(),
    identity_kind,
    declaration: ViewDeclaration::channels(
      layout=Constant,
      paint=Exact(
        DeclarationKey::record(type_tag="moui.core.SpringModifier.v1", fields=[
          ("property", DeclarationKey::string(spring_property_tag(property))),
          ("target_x", DeclarationKey::double(target_x)),
          ("target_y", DeclarationKey::double(target_y)),
          ("damping_ratio", DeclarationKey::double(spec.damping_ratio)),
          ("duration_ms", DeclarationKey::double(spec.duration_ms)),
          ("key", DeclarationKey::string(key)),
          ("reduced_motion", DeclarationKey::bool(reduced_motion)),
        ]),
      ),
      semantics=Constant,
      platform=Constant,
    ),
    layout: fn(ctx) {
      let child_size = match ctx.child_sizes {
        [size, ..] => size
        [] => Size::new(width=0.0, height=0.0)
      }
      let size = ctx.constraints.constrain(child_size)
      ViewLayoutResult::new(size~, child_frames=[
        Rect::new(x=0.0, y=0.0, width=size.width, height=size.height),
      ])
    },
    paint: fn(ctx) {
      let state = ctx.state.read_slot(slot)
      let (value_x, value_y, animating) = data.sample(state)
      let (commands, post_commands) = match property {
        Offset =>
          (
            [PushTransform(Transform2D::translation(dx=value_x, dy=value_y))],
            [PopTransform],
          )
        Opacity =>
          ([PushOpacity(clamp_double(value_x, 0.0, 1.0))], [PopOpacity])
        Scale =>
          (
            [PushTransform(Transform2D::scale(sx=value_x, sy=value_y))],
            [PopTransform],
          )
      }
      {
        commands,
        child_layers: [],
        post_commands,
        overlay_commands: [],
        repaint_boundary: false,
        animating,
      }
    },
    event: fn(ctx) {
      match ctx.event {
        FrameTick(_) => {
          let state = ctx.state.read_slot(slot)
          let next = data.advance(state, ctx.now_ms)
          if next == state {
            ViewEventResult::ignored()
          } else {
            {
              ..ViewEventResult::ignored(),
              changed: true,
              state: Some(ctx.state.with_slot(slot, next)),
              dirty: ViewPaintDirty,
            }
          }
        }
        _ => ViewEventResult::ignored()
      }
    },
  }
}
