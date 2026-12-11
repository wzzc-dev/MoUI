///|
/// On/off switch: a sliding track rather than a checkmark box.
///
/// The state is carried by the thumb position and the track fill, so "on" and
/// "off" stay distinguishable at a glance; the previous `toggle` was a checkbox
/// with a `Switch` role, which reads as a checkbox in every screenshot. The
/// node is a concrete `@core.ViewNode` built through `View::from_node`, so no
/// core view enum variant is added.
///
/// Geometry: 36 × 20 track with a full pill radius, a 16 px thumb inset by
/// 2 px, so the thumb travels 16 px between stops.
pub fn[Msg] switch(
  label : String,
  checked~ : Bool,
  on_change~ : (Bool) -> Msg,
  theme? : @core.Theme,
  font? : @core.FontSpec,
  foreground? : @core.Color,
  track_color? : @core.Color,
  height~ : Double = 32.0,
) -> @core.View[Msg] {
  switch_control(
    label~,
    checked=@core.ControlledValue::new(value=checked, changed=on_change),
    theme?,
    font?,
    foreground?,
    track_color?,
    height~,
  )
}

///|
pub fn[Msg] switch_control(
  label~ : String,
  checked~ : @core.ControlledValue[Bool, Msg],
  theme? : @core.Theme,
  font? : @core.FontSpec,
  foreground? : @core.Color,
  track_color? : @core.Color,
  height~ : Double = 32.0,
  kind~ : String = "Switch",
  key~ : String? = None,
) -> @core.View[Msg] {
  let checked_snapshot = checked.value()
  @core.View::from_node(
    Switch::{
      label,
      checked: checked_snapshot,
      theme,
      font,
      foreground,
      track_color,
      height,
      kind,
      key,
    },
    event=(node, ctx) => switch_event(node, ctx, checked),
    semantics_actions=_node => {
      [
        @core.ViewSemanticsActionHandler::activate(_ctx => {
          let next = !checked.value()
          @core.ViewSemanticsActionResult::accepted(dirty=ViewBuildDirty, messages=[
            checked.changed(next),
          ])
        }),
      ]
    },
  )
}

///|
priv struct Switch {
  label : String
  checked : Bool
  theme : @core.Theme?
  font : @core.FontSpec?
  foreground : @core.Color?
  track_color : @core.Color?
  height : Double
  kind : String
  key : String?
}

///|
impl @core.ViewNode for Switch with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl @core.ViewNode for Switch with fn layout(self, ctx) {
  let resolved_theme = ctx.effective_theme(pinned=self.theme)
  let resolved_font = self.font.unwrap_or(resolved_theme.typography.control)
  let label_width = if self.label.length() == 0 {
    0.0
  } else {
    let measured = ctx.text_system.measure_text(
      @core.TextLayoutInput::new(text=self.label, font=resolved_font),
    )
    8.0 + measured.size.width
  }
  // Track + gap + label; the row never shrinks below the track itself.
  let intrinsic_width = 36.0 + label_width
  let intrinsic_height = @common.view_max_double(self.height, 20.0)
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(
      @core.Size::new(width=intrinsic_width, height=intrinsic_height),
    ),
  )
}

///|
impl @core.ViewNode for Switch with fn paint(self, ctx) {
  let resolved_theme = ctx.effective_theme(pinned=self.theme)
  let resolved_font = self.font.unwrap_or(resolved_theme.typography.control)
  let resolved_foreground = self.foreground.unwrap_or(
    resolved_theme.palette.foreground,
  )
  let track_color = self.track_color.unwrap_or(resolved_theme.palette.primary)
  let disabled = ctx.state.disabled || !ctx.environment.enabled
  let transparent = @core.Color::transparent()
  let (state_overlay, animating) = if disabled {
    (transparent, false)
  } else {
    @common.pressable_transition_color(
      ctx,
      control="switch",
      normal=transparent,
      hovered=resolved_foreground.multiply_alpha(0.06),
      pressed=resolved_foreground.multiply_alpha(0.10),
    )
  }
  let commands : Array[@core.DrawCommand] = []
  if state_overlay.a > 0.0 {
    commands.push(
      FillRoundedRect(
        @core.RoundedRect::new(
          rect=ctx.frame,
          radius=resolved_theme.radius_scale.sm,
        ),
        state_overlay,
      ),
    )
  }
  let track_height = 20.0
  let track_width = 36.0
  let track_y = ctx.frame.origin.y +
    @common.view_max_double(0.0, (ctx.frame.size.height - track_height) / 2.0)
  let track_rect = @core.Rect::new(
    x=ctx.frame.origin.x,
    y=track_y,
    width=track_width,
    height=track_height,
  )
  let track_radius = track_height / 2.0
  // Off is a neutral grey rail rather than `surface_variant`: at 0.937 the
  // white thumb sits on a near-identical tone and the control reads as an
  // empty outline. Dark keeps `surface_variant` because its page is dark.
  let off_track = match resolved_theme.scheme {
    Light => resolved_theme.palette.outline_variant
    Dark => resolved_theme.palette.surface_variant
  }
  let fill = if self.checked { track_color } else { off_track }
  let fill = if disabled { fill.multiply_alpha(0.55) } else { fill }
  commands.push(
    FillRoundedRect(
      @core.RoundedRect::new(rect=track_rect, radius=track_radius),
      fill,
    ),
  )
  if ctx.focused && !disabled {
    commands.push(
      StrokeRoundedRect(
        @core.RoundedRect::new(
          rect=@core.Rect::new(
            x=track_rect.origin.x - 3.0,
            y=track_rect.origin.y - 3.0,
            width=track_rect.size.width + 6.0,
            height=track_rect.size.height + 6.0,
          ),
          radius=track_radius + 3.0,
        ),
        resolved_theme.palette.focus,
        2.0,
      ),
    )
  }
  let thumb_side = 16.0
  let inset = (track_height - thumb_side) / 2.0
  let thumb_x = if self.checked {
    track_rect.origin.x + track_width - thumb_side - inset
  } else {
    track_rect.origin.x + inset
  }
  let thumb_rect = @core.Rect::new(
    x=thumb_x,
    y=track_y + inset,
    width=thumb_side,
    height=thumb_side,
  )
  // The thumb is the face on the rail, not a themed role: Light's `surface`
  // and Dark's `on_surface` are both the near-white the rail expects, while
  // `on_primary` would turn the thumb dark on Dark's bright primary rail.
  let thumb_color = match resolved_theme.scheme {
    Light => resolved_theme.palette.surface
    Dark => resolved_theme.palette.on_surface
  }
  commands.push(
    FillRoundedRect(
      @core.RoundedRect::new(rect=thumb_rect, radius=thumb_side / 2.0),
      if disabled {
        thumb_color.multiply_alpha(0.85)
      } else {
        thumb_color
      },
    ),
  )
  let label_color = if disabled {
    resolved_foreground.multiply_alpha(0.38)
  } else {
    resolved_foreground
  }
  commands.push(
    DrawText(
      @core.TextRun::new(
        text=self.label,
        frame=@core.Rect::new(
          x=track_rect.origin.x + track_width + 8.0,
          y=ctx.frame.origin.y,
          width=@common.view_max_double(
            0.0,
            ctx.frame.size.width - track_width - 8.0,
          ),
          height=ctx.frame.size.height,
        ),
        font=resolved_font,
        color=label_color,
        align=TextStart,
      ),
    ),
  )
  if animating {
    @core.ViewPaintPlan::animating_commands(commands)
  } else {
    @core.ViewPaintPlan::commands(commands)
  }
}

///|
impl @core.ViewNode for Switch with fn semantics(self) {
  @core.ViewSemanticsInfo::leaf(
    role=Switch,
    label=self.label,
    value=if self.checked { "true" } else { "false" },
    checked=if self.checked { Checked } else { Unchecked },
  )
}

///|
impl @core.ViewNode for Switch with fn focusable(_self) {
  true
}

///|
fn[Msg] switch_event(
  _node : Switch,
  ctx : @core.ViewEventContext,
  checked : @core.ControlledValue[Bool, Msg],
) -> @core.ViewEventResult[Msg] {
  match ctx.event {
    Pointer(event) =>
      if event.phase == Up && ctx.frame.contains(event.position) {
        let next = !checked.value()
        @common.view_event_result(
          changed=true,
          activated=true,
          captured=true,
          dirty=ViewBuildDirty,
          messages=[checked.changed(next)],
        )
      } else {
        @core.ViewEventResult::ignored()
      }
    Keyboard(event) =>
      if event.pressed &&
        (event.key == "Enter" || event.key == "Space" || event.key == " ") {
        let next = !checked.value()
        @common.view_event_result(
          changed=true,
          activated=true,
          captured=true,
          dirty=ViewBuildDirty,
          messages=[checked.changed(next)],
        )
      } else {
        @core.ViewEventResult::ignored()
      }
    _ => @core.ViewEventResult::ignored()
  }
}
