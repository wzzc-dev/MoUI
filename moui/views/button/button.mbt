///|

///|
/// `label_align` positions the label inside the button frame. It defaults to
/// center, the usual button look; a list row that has to read as a column of
/// left-aligned labels (a tree row, a menu row) passes `TextStart`.
///
/// `ellipsis=true` shortens a label that does not fit the button frame at a
/// grapheme boundary and appends `…`, instead of letting the renderer clip it.
/// The semantics label still carries the full text.
///
/// `width`/`height` are optional overrides. Omitted, the button hugs its
/// content horizontally and takes `theme.layout_scale.control_height`
/// vertically, so a preset (Minimal 40, Desktop 32) moves every control
/// together without each call site hardcoding a size.
pub fn[Msg] button(
  text : String,
  on_click? : Msg,
  variant~ : @style.ButtonVariant = Primary,
  size~ : @style.ButtonSize = Medium,
  theme? : @core.Theme,
  style? : @style.ButtonStyle,
  icon~ : @style.IconName? = None,
  width? : Double,
  height? : Double,
  label_align~ : @core.TextAlign = TextCenter,
  ellipsis~ : Bool = false,
) -> @core.View[Msg] {
  button_control(
    text~,
    variant~,
    size~,
    min_size=@core.Size::new(
      width=width.unwrap_or(0.0),
      height=height.unwrap_or(0.0),
    ),
    theme?,
    style?,
    leading_icon=icon,
    on_click~,
    label_align~,
    ellipsis~,
  )
}

///|
fn[Msg] button_control(
  text~ : String,
  variant~ : @style.ButtonVariant,
  size~ : @style.ButtonSize = Medium,
  min_size~ : @core.Size,
  theme? : @core.Theme,
  style? : @style.ButtonStyle,
  leading_icon~ : @style.IconName? = None,
  on_click~ : Msg? = None,
  kind~ : String = "Button",
  key~ : String? = None,
  label_align~ : @core.TextAlign = TextCenter,
  ellipsis~ : Bool = false,
) -> @core.View[Msg] {
  @core.View::from_node(
    Button::{
      text,
      variant,
      size,
      min_size,
      theme,
      style,
      leading_icon,
      label_align,
      ellipsis,
      has_on_click: on_click is Some(_),
      kind,
      key,
    },
    event=(_node, ctx) => button_event(ctx, on_click),
    semantics_actions=_node => {
      match on_click {
        Some(message) =>
          [
            @core.ViewSemanticsActionHandler::activate(_ctx => {
              @core.ViewSemanticsActionResult::message(message)
            }),
          ]
        None => []
      }
    },
  )
}

///|
priv struct Button {
  text : String
  variant : @style.ButtonVariant
  size : @style.ButtonSize
  min_size : @core.Size
  theme : @core.Theme?
  style : @style.ButtonStyle?
  leading_icon : @style.IconName?
  label_align : @core.TextAlign
  ellipsis : Bool
  has_on_click : Bool
  kind : String
  key : String?
}

///|
impl @core.ViewNode for Button with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl @core.ViewNode for Button with fn layout(self, ctx) {
  let resolved_theme = ctx.effective_theme(pinned=self.theme)
  let layout = resolved_theme.layout_scale
  let font = resolved_theme.typography.control
  let padding_horizontal = layout.control_padding_x * self.size.padding_scale()
  let icon_size = font.size
  let icon_gap = padding_horizontal * 0.5
  let icon_block_width = match self.leading_icon {
    Some(_) => icon_size + icon_gap
    None => 0.0
  }
  let measured = ctx.text_system.measure_text(
    @core.TextLayoutInput::new(text=self.text, font~),
  )
  let min_height = if self.min_size.height > 0.0 {
    self.min_size.height
  } else {
    layout.control_height + self.size.height_offset()
  }
  let padding_vertical = @common.view_max_double(
    4.0,
    (min_height - measured.size.height) / 2.0,
  )
  let content_width = @common.view_max_double(
    self.min_size.width,
    icon_block_width + measured.size.width + padding_horizontal * 2.0,
  )
  let content_height = @common.view_max_double(
    min_height,
    measured.size.height + padding_vertical * 2.0,
  )
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(
      @core.Size::new(width=content_width, height=content_height),
    ),
  )
}

///|
impl @core.ViewNode for Button with fn paint(self, ctx) {
  let resolved_theme = ctx.effective_theme(pinned=self.theme)
  let resolved_style = match self.style {
    Some(value) => value
    None =>
      self.variant.style(@style.views_ambient_control_theme(resolved_theme))
  }
  let disabled_mode = ctx.state.disabled || !ctx.environment.enabled
  let normal = if disabled_mode {
    resolved_style.disabled
  } else {
    resolved_style.normal
  }
  let hovered = resolved_style.hovered
  let pressed = resolved_style.pressed
  let font = resolved_theme.typography.control
  let foreground = normal.foreground
  let padding_horizontal = resolved_theme.layout_scale.control_padding_x *
    self.size.padding_scale()
  let icon_size = font.size
  let icon_gap = padding_horizontal * 0.5
  let icon_block_width = match self.leading_icon {
    Some(_) => icon_size + icon_gap
    None => 0.0
  }
  let current_state = if disabled_mode {
    @core.PressableState::Normal
  } else if ctx.state.pressed {
    @core.PressableState::Pressed
  } else if ctx.state.hovered {
    @core.PressableState::Hovered
  } else {
    @core.PressableState::Normal
  }
  // Pressed feedback is immediate; hover/release transitions stay at or below
  // 150 ms. A menu trigger must not spend the press interval fading toward a
  // color while its popup is already waiting to open.
  let transition_duration_ms = if current_state is Pressed {
    0.0
  } else {
    resolved_theme.motion.fast_ms.min(150.0)
  }
  let transition_easing = resolved_theme.motion.easing
  let transition = @common.pressable_transition(ctx.state, control="button")
  let (background_brush, animating) = match transition {
    Some((from_state, start_ms)) =>
      if ctx.environment.reduced_motion || transition_duration_ms <= 0.0 {
        (
          @common.pressable_state_brush(
            current_state,
            normal.background,
            hovered.background,
            pressed.background,
          ),
          false,
        )
      } else if ctx.now_ms <= 0.0 {
        // The transition was recorded before the host clock started. Paint the
        // from-state and keep the animation latched so the first real tick can
        // advance it. Returning the terminal state here would either skip the
        // transition or make it flash backwards on the next frame.
        (
          @common.pressable_state_brush(
            from_state,
            normal.background,
            hovered.background,
            pressed.background,
          ),
          true,
        )
      } else {
        let raw_progress = (ctx.now_ms - start_ms) / transition_duration_ms
        if raw_progress >= 1.0 {
          (
            @common.pressable_state_brush(
              current_state,
              normal.background,
              hovered.background,
              pressed.background,
            ),
            false,
          )
        } else if raw_progress <= 0.0 {
          (
            @common.pressable_state_brush(
              from_state,
              normal.background,
              hovered.background,
              pressed.background,
            ),
            true,
          )
        } else {
          let from_color = @common.pressable_state_color(
            @common.pressable_state_brush(
              from_state,
              normal.background,
              hovered.background,
              pressed.background,
            ),
          )
          let to_color = @common.pressable_state_color(
            @common.pressable_state_brush(
              current_state,
              normal.background,
              hovered.background,
              pressed.background,
            ),
          )
          let blended = @core.animated_color(
            from=from_color,
            to=to_color,
            progress=raw_progress,
            easing=transition_easing,
          )
          (@core.Brush::solid(blended), true)
        }
      }
    None =>
      (
        @common.pressable_state_brush(
          current_state,
          normal.background,
          hovered.background,
          pressed.background,
        ),
        false,
      )
  }
  let commands : Array[@core.DrawCommand] = []
  @style.append_control_background(
    ctx,
    commands,
    background_brush,
    normal.border,
    normal.shadow,
    normal.radius,
  )
  // Keyboard focus is a ring, not a fill: the state layer alone is too subtle
  // at control sizes, and a ring does not change the button's box.
  if ctx.focused && !disabled_mode {
    commands.push(
      StrokeRoundedRect(
        @core.RoundedRect::new(
          rect=ctx.frame.inset(@core.Insets::all(1.0)),
          radius=normal.radius,
        ),
        resolved_theme.palette.focus,
        2.0,
      ),
    )
  }
  let text_origin_x = ctx.frame.origin.x + padding_horizontal + icon_block_width
  let text_frame = @core.Rect::new(
    x=text_origin_x,
    y=ctx.frame.origin.y,
    width=@common.view_max_double(
      0.0,
      ctx.frame.size.width -
      padding_horizontal -
      icon_block_width -
      padding_horizontal,
    ),
    height=ctx.frame.size.height,
  )
  match self.leading_icon {
    Some(name) => {
      let icon_origin_x = ctx.frame.origin.x + padding_horizontal
      let icon_origin_y = ctx.frame.origin.y +
        (ctx.frame.size.height - icon_size) / 2.0
      let scale = icon_size / 24.0
      let scaled = @icon.icon_scale_verbs(
        @icon.icon_path(name),
        icon_origin_x,
        icon_origin_y,
        scale,
      )
      commands.push(
        DrawPath(
          @core.PathSpec::new(
            verbs=scaled,
            stroke=Some(@core.Brush::solid(foreground)),
            stroke_width=1.6,
          ),
        ),
      )
    }
    None => ()
  }
  let rendered = if self.ellipsis {
    @text.text_fit_ellipsis(
      ctx.text_system,
      self.text,
      font,
      text_frame.size.width,
      direction=ctx.environment.layout_direction,
    )
  } else {
    self.text
  }
  commands.push(
    DrawText(
      @core.TextRun::new(
        text=rendered,
        frame=text_frame,
        font~,
        color=foreground,
        align=self.label_align,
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
impl @core.ViewNode for Button with fn semantics(self) {
  @core.ViewSemanticsInfo::leaf(role=Button, label=self.text)
}

///|
impl @core.ViewNode for Button with fn focusable(_self) {
  true
}

///|
fn[Msg] button_event(
  ctx : @core.ViewEventContext,
  on_click : Msg?,
) -> @core.ViewEventResult[Msg] {
  match ctx.event {
    // Primary button only: right-button presses now reach the view tree for
    // per-target context menus and must not press or activate the button.
    Pointer(event) if event.button == 0 => {
      let inside = ctx.frame.contains(event.position)
      // A stale-hover Exit re-dispatches positionally and can carry a
      // position that is still inside this button; such an Exit must not
      // clear press/hover, or the terminating Up never activates.
      let exit_inside = event.phase == Exit && inside
      let current = if ctx.state.pressed {
        @core.PressableState::Pressed
      } else if ctx.state.hovered {
        Hovered
      } else {
        Normal
      }
      let next = if exit_inside {
        current
      } else {
        @common.pressable_next_state(current, inside, event.phase)
      }
      let activated = event.phase == Up && inside && current == Pressed
      let changed = next != current || activated
      // A stale-hover Exit carries the current pointer position; when it
      // lands inside the button the pointer never left, so press/hover must
      // survive it (synthetic Exit cascades re-dispatch positionally and can
      // otherwise clear a button the pointer is still on).
      let is_instant_clear = event.phase == Exit &&
        current != Normal &&
        !inside &&
        !exit_inside
      let next_state = if is_instant_clear {
        @common.pressable_state_with_transition(
          ctx.state,
          current,
          next,
          ctx.now_ms,
          control="button",
        ).without_slot(@common.pressable_transition_slot("button"))
      } else if changed {
        @common.pressable_state_with_transition(
          ctx.state,
          current,
          next,
          ctx.now_ms,
          control="button",
        )
      } else {
        ctx.state
      }
      match (activated, on_click) {
        (true, Some(message)) =>
          @common.view_event_result(
            changed~,
            activated=true,
            captured=true,
            state=Some(next_state),
            dirty=ViewPaintDirty,
            messages=[message],
          )
        (true, None) =>
          @common.view_event_result(
            changed~,
            captured=true,
            state=Some(next_state),
            dirty=ViewPaintDirty,
          )
        (false, _) =>
          @common.view_event_result(
            changed~,
            captured=inside || changed,
            state=if changed { Some(next_state) } else { None },
            dirty=if changed { ViewPaintDirty } else { ViewClean },
          )
      }
    }
    Keyboard(event) =>
      if event.pressed &&
        (event.key == "Enter" || event.key == "Space" || event.key == " ") {
        match on_click {
          Some(message) =>
            @common.view_event_result(
              changed=true,
              activated=true,
              captured=true,
              dirty=ViewPaintDirty,
              messages=[message],
            )
          None =>
            @common.view_event_result(
              changed=true,
              activated=true,
              captured=true,
              dirty=ViewPaintDirty,
            )
        }
      } else {
        @core.ViewEventResult::ignored()
      }
    _ => @core.ViewEventResult::ignored()
  }
}
