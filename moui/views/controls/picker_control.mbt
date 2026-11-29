///|
priv struct PickerOption {
  id : String
  label : String
  disabled : Bool
}

///|
fn PickerOption::new(
  id~ : String,
  label~ : String,
  disabled~ : Bool = false,
) -> PickerOption {
  { id, label, disabled, }
}

///|
fn PickerOption::id(self : PickerOption) -> String {
  self.id
}

///|
fn PickerOption::label(self : PickerOption) -> String {
  self.label
}

///|
fn PickerOption::disabled(self : PickerOption) -> Bool {
  self.disabled
}

///|
fn[Msg] picker_control(
  items~ : Array[PickerOption],
  selected~ : @core.ControlledValue[String, Msg],
  expanded~ : Bool,
  on_expanded_change~ : (Bool) -> Msg,
  placeholder~ : String,
  disabled~ : Bool = false,
  invalid~ : Bool = false,
  theme? : @core.Theme,
  style? : @style.PickerStyle,
  max_height~ : Double,
  kind~ : String = "Picker",
  key~ : String? = None,
) -> @core.View[Msg] {
  let items_snapshot = items.copy()
  let selected_snapshot = selected.value()
  let trigger = @core.View::from_node(
    PickerTrigger::{
      items: items_snapshot,
      selected: selected_snapshot,
      placeholder,
      theme,
      style,
      expanded,
      disabled,
      invalid,
      on_expanded_change,
      kind,
      key,
    },
    event=(node, ctx) => picker_trigger_event(node, ctx),
    semantics_actions=node => {
      [
        @core.ViewSemanticsActionHandler::activate(_ctx => {
          @core.ViewSemanticsActionResult::message(
            (node.on_expanded_change)(!node.expanded),
          )
        }),
      ]
    },
  )
  let popup_theme = theme.unwrap_or(@core.Theme::neutral())
  let popup_style = match style {
    Some(value) => value
    None => @style.PickerStyle::default(theme=popup_theme)
  }
  let popup_content = @core.View::from_node(
    PickerPopup::{
      items: items_snapshot,
      selected: selected_snapshot,
      on_select: id => selected.changed(id),
      close: on_expanded_change(false),
      theme: popup_theme,
      style: popup_style,
      max_height,
    },
    children=_node => {
      let rows : Array[@core.View[Msg]] = []
      for item in items_snapshot {
        rows.push(
          @core.View::from_node(PickerRow::{
            id: item.id(),
            label: item.label(),
            is_selected: item.id() == selected_snapshot,
            disabled: item.disabled(),
            width: 0.0,
            theme: popup_theme,
            foreground: popup_style.foreground,
          }),
        )
      }
      rows
    },
    event=(node, ctx) => picker_popup_event(node, ctx),
  ).focus_trap()
  let popup = @presentation.PresentationSpec::new(
    id="picker-popup",
    kind=Popover,
    content=popup_content,
    anchor=HostBase,
    placement=Some(
      @presentation.PresentationPlacement::new(
        candidates=[BelowStart, AboveStart],
        viewport_insets=@core.Insets::all(0.0),
      ),
    ),
    modality=NonModal,
    dismiss=@presentation.PresentationDismissPolicy::new(
      outside_tap=true,
      escape=true,
      system_back=true,
      host_close=true,
      message=Some(on_expanded_change(false)),
    ),
    transition=Fade,
    presented=expanded,
    match_anchor_width=true,
  )
  @presentation.popup_host_fill(trigger, [popup])
}

///|
/// The picker trigger. Opening/closing is app-owned presentation state; the
/// popup itself lives in `popup_host`, not in this node's child layout.
priv struct PickerTrigger[Msg] {
  items : Array[PickerOption]
  selected : String
  placeholder : String
  theme : @core.Theme?
  style : @style.PickerStyle?
  expanded : Bool
  disabled : Bool
  invalid : Bool
  on_expanded_change : (Bool) -> Msg
  kind : String
  key : String?
}

///|
impl[Msg] @core.ViewNode for PickerTrigger[Msg] with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl[Msg] @core.ViewNode for PickerTrigger[Msg] with fn layout(_self, ctx) {
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(@core.Size::new(width=200.0, height=40.0)),
  )
}

///|
impl[Msg] @core.ViewNode for PickerTrigger[Msg] with fn paint(self, ctx) {
  let resolved_theme = ctx.effective_theme(pinned=self.theme)
  let resolved_style = match self.style {
    Some(value) => value
    None => @style.PickerStyle::default(theme=resolved_theme)
  }
  let disabled_mode = self.disabled ||
    ctx.state.disabled ||
    !ctx.environment.enabled
  let commands : Array[@core.DrawCommand] = []
  append_picker_commands(
    commands,
    frame=ctx.frame,
    items=self.items,
    selected_id=self.selected,
    placeholder=self.placeholder,
    font=resolved_style.font,
    foreground=resolved_style.foreground,
    background=resolved_style.background,
    corner_radius=resolved_style.radius,
    expanded=self.expanded,
    theme=resolved_theme,
    disabled=disabled_mode,
    invalid=self.invalid && !disabled_mode,
    focused=ctx.focused && !disabled_mode,
    hovered=ctx.state.hovered && !disabled_mode,
    pressed=ctx.state.pressed && !disabled_mode,
  )
  { ..@core.ViewPaintPlan::empty(), commands, }
}

///|
impl[Msg] @core.ViewNode for PickerTrigger[Msg] with fn semantics(self) {
  @core.ViewSemanticsInfo::new(
    composition=Boundary,
    role=ComboBox,
    label=self.placeholder,
    value=picker_selected_label(self.items, self.selected, self.placeholder),
    disabled=self.disabled,
    expanded=self.expanded,
    invalid=self.invalid,
  )
}

///|
impl[Msg] @core.ViewNode for PickerTrigger[Msg] with fn focusable(_self) {
  true
}

///|
fn[Msg] picker_trigger_event(
  node : PickerTrigger[Msg],
  ctx : @core.ViewEventContext,
) -> @core.ViewEventResult[Msg] {
  if node.disabled || ctx.state.disabled || !ctx.environment.enabled {
    return @core.ViewEventResult::ignored()
  }
  match ctx.event {
    Pointer(event) if event.button == 0 => {
      let inside = ctx.frame.contains(event.position)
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
          control="picker",
        ).without_slot(@common.pressable_transition_slot("picker"))
      } else if changed {
        @common.pressable_state_with_transition(
          ctx.state,
          current,
          next,
          ctx.now_ms,
          control="picker",
        )
      } else {
        ctx.state
      }
      if activated {
        @common.view_event_result(
          changed=true,
          activated=true,
          focused=true,
          captured=true,
          state=Some(next_state),
          dirty=ViewPaintDirty,
          messages=[(node.on_expanded_change)(!node.expanded)],
        )
      } else {
        @common.view_event_result(
          changed~,
          focused=inside && event.phase == Down,
          captured=inside || changed,
          state=if changed { Some(next_state) } else { None },
          dirty=if changed { ViewPaintDirty } else { ViewClean },
        )
      }
    }
    Keyboard(event) if event.pressed => {
      let key = if event.key != "" { event.key } else { event.code }
      let activate = key == "Enter" ||
        key == "Space" ||
        key == " " ||
        key == "NumpadEnter"
      let open_with_arrow = !node.expanded &&
        (key == "ArrowDown" || key == "Down" || key == "ArrowUp" || key == "Up")
      if activate || open_with_arrow {
        @common.view_event_result(
          changed=true,
          activated=true,
          focused=true,
          captured=true,
          messages=[(node.on_expanded_change)(!node.expanded)],
          dirty=ViewPaintDirty,
        )
      } else {
        @core.ViewEventResult::ignored()
      }
    }
    _ => @core.ViewEventResult::ignored()
  }
}

///|
/// Popup-owned transient state: active row, scroll offset, and the pointer
/// gesture. One slot keeps layout, paint, and event handling on the same
/// values; `touched` distinguishes "never interacted" (auto-reveal the
/// selected row) from "user scrolled back to the top".
priv struct PickerPopupState {
  active : Int32
  offset_y : Double
  touched : Bool
  pressed : Bool
  dragging : Bool
  origin_y : Double
  origin_offset : Double
  pressed_index : Int32
  pointer_id : Int32
}

///|
impl @core.ViewStateValue for PickerPopupState with fn view_state_type_key() {
  @core.DeclarationKey::string("moui.views.PickerPopupState.v1")
}

///|
impl @core.ViewStateValue for PickerPopupState with fn encode_view_state(self) {
  let output = Buffer(capacity=40)
  output.write_byte(1)
  output.write_int_be(self.active)
  output.write_double_be(self.offset_y)
  output.write_byte(if self.touched { 1 } else { 0 })
  output.write_byte(if self.pressed { 1 } else { 0 })
  output.write_byte(if self.dragging { 1 } else { 0 })
  output.write_double_be(self.origin_y)
  output.write_double_be(self.origin_offset)
  output.write_int_be(self.pressed_index)
  output.write_int_be(self.pointer_id)
  output.to_bytes()
}

///|
impl @core.ViewStateValue for PickerPopupState with fn decode_view_state(
  _self,
  bytes,
) {
  if bytes.length() != 40 || bytes[0] != 1 {
    return None
  }
  let active = @core.ViewStateValue::decode_view_state(0, bytes[1:5].to_owned()).unwrap_or(
    -1,
  )
  let offset_y = @core.ViewStateValue::decode_view_state(
    0.0,
    bytes[5:13].to_owned(),
  ).unwrap_or(0.0)
  let origin_y = @core.ViewStateValue::decode_view_state(
    0.0,
    bytes[16:24].to_owned(),
  ).unwrap_or(0.0)
  let origin_offset = @core.ViewStateValue::decode_view_state(
    0.0,
    bytes[24:32].to_owned(),
  ).unwrap_or(0.0)
  let pressed_index = @core.ViewStateValue::decode_view_state(
    0,
    bytes[32:36].to_owned(),
  ).unwrap_or(-1)
  let pointer_id = @core.ViewStateValue::decode_view_state(
    0,
    bytes[36:40].to_owned(),
  ).unwrap_or(0)
  Some({
    active,
    offset_y,
    touched: bytes[13] == 1,
    pressed: bytes[14] == 1,
    dragging: bytes[15] == 1,
    origin_y,
    origin_offset,
    pressed_index,
    pointer_id,
  })
}

///|
fn picker_popup_state_initial() -> PickerPopupState {
  {
    active: -1,
    offset_y: 0.0,
    touched: false,
    pressed: false,
    dragging: false,
    origin_y: 0.0,
    origin_offset: 0.0,
    pressed_index: -1,
    pointer_id: 0,
  }
}

///|
fn picker_popup_state_slot() -> @core.ViewStateSlot[PickerPopupState] {
  @core.ViewStateSlot::new(
    key=@core.DeclarationKey::string("moui.views.picker.popup-state"),
    initial=picker_popup_state_initial(),
  )
}

///|
/// The popup content frame: owns scrolling, hit-testing, active-row
/// navigation, selection messages, and closing. Rows stay pure paint/semantics
/// nodes; their frames are translated by the popup's scroll offset.
priv struct PickerPopup[Msg] {
  items : Array[PickerOption]
  selected : String
  on_select : (String) -> Msg
  close : Msg
  theme : @core.Theme
  style : @style.PickerStyle
  max_height : Double
}

///|
impl[Msg] @core.ViewNode for PickerPopup[Msg] with fn identity(_self) {
  @core.ViewIdentity::new(kind="PickerPopup")
}

///|
impl[Msg] @core.ViewNode for PickerPopup[Msg] with fn layout(self, ctx) {
  let max_width = ctx.constraints.max.width
  let width = if max_width > 0.0 && max_width < 1.0e9 {
    max_width
  } else {
    198.0
  }
  let viewport_height = picker_popup_viewport_height(
    self.items,
    self.max_height,
  )
  let state = ctx.state.read_slot(picker_popup_state_slot())
  let offset = picker_popup_effective_offset(
    state,
    self.items,
    self.selected,
    viewport_height,
  )
  let frames : Array[@core.Rect] = []
  for index in 0..<self.items.length() {
    frames.push(
      @core.Rect::new(
        x=0.0,
        y=picker_popup_padding() +
          index.to_double() * picker_item_height() -
          offset,
        width~,
        height=picker_item_height(),
      ),
    )
  }
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(
      @core.Size::new(width~, height=viewport_height),
    ),
    child_frames=frames,
    clips_children=true,
  )
}

///|
impl[Msg] @core.ViewNode for PickerPopup[Msg] with fn paint(self, ctx) {
  let theme = ctx.effective_theme(pinned=Some(self.theme))
  let rounded = @core.RoundedRect::new(rect=ctx.frame, radius=self.style.radius)
  let shadow = @style.views_ambient_control_theme(theme).surface.overlay_shadow.unwrap_or(
    theme.shadow_scale.md,
  )
  let commands : Array[@core.DrawCommand] = [
    @core.DrawCommand::DrawShadow(
      @core.ShadowSpec::new(
        rect=rounded,
        color=shadow.color,
        offset=shadow.offset,
        blur_radius=shadow.blur_radius,
        spread=shadow.spread,
      ),
    ),
    @core.DrawCommand::FillRoundedRectBrush(rounded, self.style.background),
  ]
  let viewport_height = picker_popup_viewport_height(
    self.items,
    self.max_height,
  )
  let content_height = picker_popup_content_height(self.items)
  let state = ctx.state.read_slot(picker_popup_state_slot())
  let offset = picker_popup_effective_offset(
    state,
    self.items,
    self.selected,
    viewport_height,
  )
  let active = picker_effective_active(self.items, self.selected, state.active)
  match active {
    Some(index) =>
      if !self.items[index].disabled() {
        commands.push(
          FillRoundedRectBrush(
            picker_row_background_rect(ctx.frame, index, offset),
            @core.Brush::solid(theme.palette.on_surface.with_alpha(0.08)),
          ),
        )
      }
    None => ()
  }
  if self.items.is_empty() {
    commands.push(
      DrawText(
        @core.TextRun::new(
          text="No options",
          frame=ctx.frame,
          font=@core.FontSpec::new(size=14.0, weight=400),
          color=theme.palette.muted,
          align=TextCenter,
        ),
      ),
    )
  }
  let overlay : Array[@core.DrawCommand] = []
  if content_height > viewport_height && viewport_height > 0.0 {
    let track_rect = @core.Rect::new(
      x=ctx.frame.origin.x + ctx.frame.size.width - 7.0,
      y=ctx.frame.origin.y + picker_popup_padding(),
      width=3.0,
      height=@common.view_max_double(
        8.0,
        viewport_height - picker_popup_padding() * 2.0,
      ),
    )
    let max_offset = @common.view_max_double(
      0.0,
      content_height - viewport_height,
    )
    let thumb_height = @common.view_max_double(
      20.0,
      track_rect.size.height * viewport_height / content_height,
    )
    let thumb_height = @common.view_min_double(
      track_rect.size.height,
      thumb_height,
    )
    let travel = @common.view_max_double(
      0.0,
      track_rect.size.height - thumb_height,
    )
    let thumb_y = track_rect.origin.y +
      (if max_offset > 0.0 { offset / max_offset * travel } else { 0.0 })
    overlay.push(
      FillRoundedRectBrush(
        @core.RoundedRect::new(rect=track_rect, radius=2.0),
        @core.Brush::solid(theme.palette.outline_variant.with_alpha(0.4)),
      ),
    )
    overlay.push(
      FillRoundedRectBrush(
        @core.RoundedRect::new(
          rect=@core.Rect::new(
            x=track_rect.origin.x,
            y=thumb_y,
            width=track_rect.size.width,
            height=thumb_height,
          ),
          radius=2.0,
        ),
        @core.Brush::solid(theme.palette.primary.with_alpha(0.55)),
      ),
    )
  }
  { ..@core.ViewPaintPlan::empty(), commands, overlay_commands: overlay, }
}

///|
impl[Msg] @core.ViewNode for PickerPopup[Msg] with fn semantics(_self) {
  @core.ViewSemanticsInfo::container(composition=Boundary, role=Menu)
}

///|
impl[Msg] @core.ViewNode for PickerPopup[Msg] with fn focusable(_self) {
  true
}

///|
fn[Msg] picker_popup_event(
  node : PickerPopup[Msg],
  ctx : @core.ViewEventContext,
) -> @core.ViewEventResult[Msg] {
  match ctx.event {
    Keyboard(event) if event.pressed => picker_popup_keyboard(node, ctx, event)
    Pointer(event) if event.button == 0 =>
      picker_popup_pointer(node, ctx, event)
    _ => @core.ViewEventResult::ignored()
  }
}

///|
fn[Msg] picker_popup_keyboard(
  node : PickerPopup[Msg],
  ctx : @core.ViewEventContext,
  event : @core.KeyboardEvent,
) -> @core.ViewEventResult[Msg] {
  if event.modifiers.control || event.modifiers.meta || event.modifiers.alt {
    return @core.ViewEventResult::ignored()
  }
  let key = if event.key != "" { event.key } else { event.code }
  let state = ctx.state.read_slot(picker_popup_state_slot())
  let viewport_height = picker_popup_viewport_height(
    node.items,
    node.max_height,
  )
  let content_height = picker_popup_content_height(node.items)
  let base_offset = picker_popup_effective_offset(
    state,
    node.items,
    node.selected,
    viewport_height,
  )
  let active = picker_effective_active(node.items, node.selected, state.active)
  let page_size = @common.view_max_int(
    1,
    (viewport_height / picker_item_height()).to_int() - 1,
  )
  let target = match key {
    "ArrowDown" | "Down" => picker_next_enabled(node.items, active, 1, true)
    "ArrowUp" | "Up" => picker_next_enabled(node.items, active, -1, true)
    "Home" => picker_first_enabled(node.items)
    "End" => picker_last_enabled(node.items)
    "PageDown" => picker_page_target(node.items, active, 1, page_size, false)
    "PageUp" => picker_page_target(node.items, active, -1, page_size, false)
    _ => None
  }
  match target {
    Some(index) => {
      let offset = picker_reveal_offset(
        base_offset, viewport_height, content_height, index,
      )
      let next = {
        ..state,
        active: index,
        offset_y: offset,
        touched: true,
        pressed: false,
        dragging: false,
      }
      let active_changed = match active {
        Some(value) => index != value
        None => true
      }
      @common.view_event_result(
        changed=active_changed || offset != base_offset,
        focused=true,
        captured=true,
        state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
        // Rows are positioned in layout, so a reveal that moves them needs a
        // layout pass rather than a repaint of stale child frames.
        dirty=if offset != base_offset {
          ViewLayoutDirty
        } else {
          ViewPaintDirty
        },
      )
    }
    None => {
      let activate = key == "Enter" ||
        key == "Space" ||
        key == " " ||
        key == "NumpadEnter"
      let tab = key == "Tab"
      if activate {
        match active {
          Some(index) =>
            @common.view_event_result(
              changed=true,
              activated=true,
              focused=true,
              captured=true,
              messages=[(node.on_select)(node.items[index].id()), node.close],
              dirty=ViewPaintDirty,
            )
          None =>
            @common.view_event_result(
              changed=true,
              activated=true,
              focused=true,
              captured=true,
              messages=[node.close],
              dirty=ViewPaintDirty,
            )
        }
      } else if tab {
        @common.view_event_result(
          changed=true,
          focused=true,
          captured=true,
          messages=[node.close],
          dirty=ViewPaintDirty,
        )
      } else {
        let typed = match event.text {
          Some(text) => if text.is_empty() { event.key } else { text }
          None => event.key
        }
        match picker_typeahead(node.items, typed, active) {
          Some(index) => {
            let offset = picker_reveal_offset(
              base_offset, viewport_height, content_height, index,
            )
            let next = {
              ..state,
              active: index,
              offset_y: offset,
              touched: true,
              pressed: false,
              dragging: false,
            }
            @common.view_event_result(
              changed=true,
              focused=true,
              captured=true,
              state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
              dirty=if offset != base_offset {
                ViewLayoutDirty
              } else {
                ViewPaintDirty
              },
            )
          }
          None => @core.ViewEventResult::ignored()
        }
      }
    }
  }
}

///|
fn[Msg] picker_popup_pointer(
  node : PickerPopup[Msg],
  ctx : @core.ViewEventContext,
  event : @core.PointerEvent,
) -> @core.ViewEventResult[Msg] {
  let state = ctx.state.read_slot(picker_popup_state_slot())
  let viewport_height = picker_popup_viewport_height(
    node.items,
    node.max_height,
  )
  let content_height = picker_popup_content_height(node.items)
  let offset = picker_popup_effective_offset(
    state,
    node.items,
    node.selected,
    viewport_height,
  )
  let inside = ctx.frame.contains(event.position)
  match event.phase {
    Move =>
      if event.wheel_delta.x != 0.0 || event.wheel_delta.y != 0.0 {
        let max_offset = @common.view_max_double(
          0.0,
          content_height - viewport_height,
        )
        let next_offset = picker_clamp_offset(
          offset - event.wheel_delta.y,
          max_offset,
        )
        if next_offset == offset {
          @core.ViewEventResult::ignored()
        } else {
          let next = { ..state, offset_y: next_offset, touched: true, }
          @common.view_event_result(
            changed=true,
            focused=true,
            captured=true,
            state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
            // Scrolling translates row frames, so layout must rerun.
            dirty=ViewLayoutDirty,
          )
        }
      } else if state.pressed && state.pointer_id == event.id {
        let dy = state.origin_y - event.position.y
        let dragging = state.dragging || dy.abs() >= 6.0
        if dragging {
          let max_offset = @common.view_max_double(
            0.0,
            content_height - viewport_height,
          )
          let next_offset = picker_clamp_offset(
            state.origin_offset + dy,
            max_offset,
          )
          let next = {
            ..state,
            offset_y: next_offset,
            active: -1,
            touched: true,
            dragging: true,
          }
          @common.view_event_result(
            changed=true,
            focused=true,
            captured=true,
            state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
            // Dragging translates row frames, so layout must rerun.
            dirty=ViewLayoutDirty,
          )
        } else {
          let hovered = picker_item_index_at_position(
            ctx.frame,
            event.position,
            offset,
            node.items,
          )
          let next_active = match hovered {
            Some(index) => if node.items[index].disabled() { -1 } else { index }
            None => -1
          }
          if next_active == state.active {
            @core.ViewEventResult::ignored()
          } else {
            let next = { ..state, active: next_active, touched: true, }
            @common.view_event_result(
              changed=true,
              focused=true,
              captured=true,
              state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
              dirty=ViewPaintDirty,
            )
          }
        }
      } else if inside {
        let hovered = picker_item_index_at_position(
          ctx.frame,
          event.position,
          offset,
          node.items,
        )
        let next_active = match hovered {
          Some(index) => if node.items[index].disabled() { -1 } else { index }
          None => -1
        }
        if next_active == state.active {
          @core.ViewEventResult::ignored()
        } else {
          let next = { ..state, active: next_active, touched: true, }
          @common.view_event_result(
            changed=true,
            focused=true,
            captured=true,
            state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
            dirty=ViewPaintDirty,
          )
        }
      } else {
        @core.ViewEventResult::ignored()
      }
    Down =>
      if inside {
        let pressed_index = match
          picker_item_index_at_position(
            ctx.frame,
            event.position,
            offset,
            node.items,
          ) {
          Some(index) => index
          None => -1
        }
        let next = {
          ..state,
          active: if pressed_index >= 0 && !node.items[pressed_index].disabled() {
            pressed_index
          } else {
            -1
          },
          touched: true,
          pressed: true,
          dragging: false,
          origin_y: event.position.y,
          origin_offset: offset,
          pressed_index,
          pointer_id: event.id,
        }
        @common.view_event_result(
          changed=true,
          focused=true,
          captured=true,
          state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
          dirty=ViewPaintDirty,
        )
      } else {
        @core.ViewEventResult::ignored()
      }
    Up =>
      if state.pressed && state.pointer_id == event.id {
        let selected = if !state.dragging && inside {
          match
            picker_item_index_at_position(
              ctx.frame,
              event.position,
              offset,
              node.items,
            ) {
            Some(index) =>
              if node.items[index].disabled() {
                None
              } else {
                Some(node.items[index].id())
              }
            None => None
          }
        } else {
          None
        }
        let next = {
          ..state,
          pressed: false,
          dragging: false,
          pointer_id: 0,
          pressed_index: -1,
        }
        let messages : Array[Msg] = match selected {
          Some(id) => [(node.on_select)(id), node.close]
          None => []
        }
        @common.view_event_result(
          changed=true,
          activated=selected is Some(_),
          focused=true,
          captured=true,
          state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
          dirty=ViewPaintDirty,
          messages~,
        )
      } else {
        // An Up without its own Down belongs to a gesture the outside-tap
        // barrier already dismissed; it must not select a row.
        @core.ViewEventResult::ignored()
      }
    Cancel | Exit =>
      if state.pressed {
        let next = {
          ..state,
          pressed: false,
          dragging: false,
          pointer_id: 0,
          pressed_index: -1,
        }
        @common.view_event_result(
          changed=true,
          captured=true,
          state=Some(ctx.state.with_slot(picker_popup_state_slot(), next)),
        )
      } else {
        @core.ViewEventResult::ignored()
      }
  }
}

///|
fn append_picker_commands(
  commands : Array[@core.DrawCommand],
  frame~ : @core.Rect,
  items~ : Array[PickerOption],
  selected_id~ : String,
  placeholder~ : String,
  font~ : @core.FontSpec,
  foreground~ : @core.Color,
  background~ : @core.Brush,
  corner_radius~ : Double,
  expanded~ : Bool,
  theme~ : @core.Theme,
  disabled~ : Bool,
  invalid~ : Bool,
  focused~ : Bool,
  hovered~ : Bool,
  pressed~ : Bool,
) -> Unit {
  let rounded = @core.RoundedRect::new(rect=frame, radius=corner_radius)
  commands.push(FillRoundedRectBrush(rounded, background))
  if hovered || pressed {
    let layer = if pressed {
      theme.palette.on_surface.with_alpha(0.08)
    } else {
      theme.palette.on_surface.with_alpha(0.04)
    }
    commands.push(FillRoundedRectBrush(rounded, @core.Brush::solid(layer)))
  }
  if disabled {
    commands.push(
      FillRoundedRectBrush(
        rounded,
        @core.Brush::solid(theme.palette.surface.with_alpha(0.55)),
      ),
    )
  }
  let border_color = if invalid {
    theme.palette.error
  } else {
    theme.palette.outline.multiply_alpha(0.6)
  }
  commands.push(
    StrokeRoundedRectBrush(
      rounded,
      @core.Brush::solid(border_color),
      if invalid {
        2.0
      } else {
        1.0
      },
    ),
  )
  if focused {
    commands.push(
      StrokeRoundedRect(
        @core.RoundedRect::new(
          rect=frame.inset(@core.Insets::all(1.0)),
          radius=corner_radius,
        ),
        theme.palette.focus,
        2.0,
      ),
    )
  }
  let selected_label = picker_selected_label(items, selected_id, placeholder)
  let text_color = if disabled {
    theme.palette.muted
  } else if picker_has_selection(items, selected_id) {
    foreground
  } else {
    theme.palette.muted
  }
  let text_frame = @core.Rect::new(
    x=frame.origin.x + 12.0,
    y=frame.origin.y,
    width=@common.view_max_double(0.0, frame.size.width - 40.0),
    height=frame.size.height,
  )
  commands.push(
    DrawText(
      @core.TextRun::new(
        text=selected_label,
        frame=text_frame,
        font~,
        color=text_color,
        align=TextStart,
      ),
    ),
  )
  let arrow_size = 12.0
  let arrow_frame = @core.Rect::new(
    x=frame.origin.x + frame.size.width - arrow_size - 12.0,
    y=frame.origin.y + (frame.size.height - arrow_size) / 2.0,
    width=arrow_size,
    height=arrow_size,
  )
  commands.push(
    DrawText(
      @core.TextRun::new(
        text=if expanded { "▲" } else { "▼" },
        frame=arrow_frame,
        font=@core.FontSpec::new(size=arrow_size * 0.9, weight=400),
        color=text_color,
        align=TextCenter,
      ),
    ),
  )
}

///|
fn picker_has_selection(
  items : Array[PickerOption],
  selected_id : String,
) -> Bool {
  for item in items {
    if item.id() == selected_id {
      return true
    }
  }
  false
}

///|
fn picker_selected_label(
  items : Array[PickerOption],
  selected_id : String,
  placeholder : String,
) -> String {
  let mut label = placeholder
  for item in items {
    if item.id() == selected_id {
      label = item.label()
      break
    }
  }
  label
}

///|
fn picker_item_height() -> Double {
  36.0
}

///|
fn picker_popup_padding() -> Double {
  4.0
}

///|
fn picker_popup_content_height(items : Array[PickerOption]) -> Double {
  if items.is_empty() {
    0.0
  } else {
    picker_popup_padding() * 2.0 +
    items.length().to_double() * picker_item_height()
  }
}

///|
fn picker_popup_viewport_height(
  items : Array[PickerOption],
  max_height : Double,
) -> Double {
  if items.is_empty() {
    40.0
  } else {
    @common.view_min_double(
      @common.view_max_double(40.0, max_height),
      picker_popup_content_height(items),
    )
  }
}

///|
fn picker_popup_effective_offset(
  state : PickerPopupState,
  items : Array[PickerOption],
  selected : String,
  viewport_height : Double,
) -> Double {
  let content_height = picker_popup_content_height(items)
  let max_offset = @common.view_max_double(
    0.0,
    content_height - viewport_height,
  )
  let raw = if state.touched {
    state.offset_y
  } else {
    match picker_effective_active(items, selected, state.active) {
      Some(index) =>
        picker_reveal_offset(0.0, viewport_height, content_height, index)
      None => 0.0
    }
  }
  picker_clamp_offset(raw, max_offset)
}

///|
fn picker_clamp_offset(offset : Double, max_offset : Double) -> Double {
  @common.view_min_double(max_offset, @common.view_max_double(0.0, offset))
}

///|
fn picker_reveal_offset(
  offset : Double,
  viewport_height : Double,
  content_height : Double,
  index : Int32,
) -> Double {
  let max_offset = @common.view_max_double(
    0.0,
    content_height - viewport_height,
  )
  let top = picker_popup_padding() + index.to_double() * picker_item_height()
  let bottom = top + picker_item_height()
  let mut next = picker_clamp_offset(offset, max_offset)
  if top < next {
    next = top
  } else if bottom > next + viewport_height {
    next = bottom - viewport_height
  }
  picker_clamp_offset(next, max_offset)
}

///|
fn picker_enabled_at(items : Array[PickerOption], index : Int32) -> Bool {
  index >= 0 && index < items.length() && !items[index].disabled()
}

///|
fn picker_first_enabled(items : Array[PickerOption]) -> Int32? {
  for index in 0..<items.length() {
    if !items[index].disabled() {
      return Some(index)
    }
  }
  None
}

///|
fn picker_last_enabled(items : Array[PickerOption]) -> Int32? {
  let mut index = items.length() - 1
  while index >= 0 {
    if !items[index].disabled() {
      return Some(index)
    }
    index = index - 1
  }
  None
}

///|
fn picker_selected_index(
  items : Array[PickerOption],
  selected : String,
) -> Int32? {
  for index in 0..<items.length() {
    if items[index].id() == selected {
      return Some(index)
    }
  }
  None
}

///|
fn picker_effective_active(
  items : Array[PickerOption],
  selected : String,
  active : Int32,
) -> Int32? {
  if picker_enabled_at(items, active) {
    Some(active)
  } else {
    match picker_selected_index(items, selected) {
      Some(index) =>
        if picker_enabled_at(items, index) {
          Some(index)
        } else {
          picker_first_enabled(items)
        }
      None => picker_first_enabled(items)
    }
  }
}

///|
fn picker_next_enabled(
  items : Array[PickerOption],
  from : Int32?,
  direction : Int32,
  wrap : Bool,
) -> Int32? {
  let count = items.length()
  if count == 0 {
    return None
  }
  let step = if direction > 0 { 1 } else { -1 }
  let mut index = match from {
    Some(value) => value
    None => if step > 0 { -1 } else { count }
  }
  for _ in 0..<count {
    index = index + step
    if index < 0 {
      if wrap {
        index = count - 1
      } else {
        return None
      }
    } else if index >= count {
      if wrap {
        index = 0
      } else {
        return None
      }
    }
    if !items[index].disabled() {
      return Some(index)
    }
  }
  None
}

///|
fn picker_page_target(
  items : Array[PickerOption],
  from : Int32?,
  direction : Int32,
  page_size : Int32,
  wrap : Bool,
) -> Int32? {
  let mut current = from
  let mut moved = false
  for _ in 0..<@common.view_max_int(1, page_size) {
    match picker_next_enabled(items, current, direction, wrap) {
      Some(next) => {
        current = Some(next)
        moved = true
      }
      None => {
        if moved {
          return current
        }
        return None
      }
    }
  }
  current
}

///|
fn picker_typeahead(
  items : Array[PickerOption],
  typed : String,
  active : Int32?,
) -> Int32? {
  let count = items.length()
  if count == 0 || typed.to_array().length() != 1 {
    return None
  }
  let needle = typed.to_lower()
  let start = match active {
    Some(index) => if index >= 0 && index < count { index + 1 } else { 0 }
    None => 0
  }
  for offset = 0; offset < count; offset = offset + 1 {
    let index = (start + offset) % count
    if !items[index].disabled() &&
      items[index].label().to_lower().has_prefix(needle) {
      return Some(index)
    }
  }
  None
}

///|
fn picker_item_index_at_position(
  frame : @core.Rect,
  position : @core.Point,
  offset : Double,
  items : Array[PickerOption],
) -> Int32? {
  let content_y = position.y - frame.origin.y - picker_popup_padding() + offset
  if content_y < 0.0 {
    return None
  }
  let index = (content_y / picker_item_height()).to_int()
  if index >= 0 && index < items.length() {
    Some(index)
  } else {
    None
  }
}

///|
fn picker_row_background_rect(
  frame : @core.Rect,
  index : Int32,
  offset : Double,
) -> @core.RoundedRect {
  @core.RoundedRect::new(
    rect=@core.Rect::new(
      x=frame.origin.x + 4.0,
      y=frame.origin.y +
        picker_popup_padding() +
        index.to_double() * picker_item_height() -
        offset +
        2.0,
      width=@common.view_max_double(0.0, frame.size.width - 8.0),
      height=picker_item_height() - 4.0,
    ),
    radius=4.0,
  )
}

///|
fn picker_items_key(items : Array[PickerOption]) -> @core.DeclarationKey {
  @core.DeclarationKey::array(
    items.map(item => {
      @common.view_record_key("PickerOption", [
        ("id", @core.DeclarationKey::string(item.id())),
        ("label", @core.DeclarationKey::string(item.label())),
        ("disabled", @core.DeclarationKey::bool(item.disabled())),
      ])
    }),
  )
}

///|
/// A non-activating popup option row. Pointer selection, scrolling, and
/// keyboard navigation stay on the popup node; the row paints its own
/// selected/disabled state and exposes Option semantics.
priv struct PickerRow {
  id : String
  label : String
  is_selected : Bool
  disabled : Bool
  width : Double
  theme : @core.Theme // declaration-exempt: consumed only by the Uncacheable paint channel
  foreground : @core.Color // declaration-exempt: consumed only by the Uncacheable paint channel
}

///|
impl @core.ViewNode for PickerRow with fn identity(self) {
  @core.ViewIdentity::new(kind="PickerRow", key=Some(self.id))
}

///|
/// Rows keep a stable identity while their selection flips during wheel
/// scrolling, so every channel must key on the mutable state; the resolved
/// theme has no cheap key and keeps paint uncacheable (views convention).

///|
impl @core.ViewNode for PickerRow with fn layout(self, ctx) {
  let max_width = ctx.constraints.max.width
  let width = if max_width > 0.0 && max_width < 1.0e9 {
    max_width
  } else {
    self.width
  }
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(
      @core.Size::new(width~, height=picker_item_height()),
    ),
  )
}

///|
impl @core.ViewNode for PickerRow with fn paint(self, ctx) {
  let commands : Array[@core.DrawCommand] = []
  if self.is_selected {
    commands.push(
      FillRoundedRectBrush(
        @core.RoundedRect::new(
          rect=@core.Rect::new(
            x=ctx.frame.origin.x + 4.0,
            y=ctx.frame.origin.y + 2.0,
            width=@common.view_max_double(0.0, ctx.frame.size.width - 8.0),
            height=ctx.frame.size.height - 4.0,
          ),
          radius=4.0,
        ),
        @core.Brush::solid(self.theme.palette.primary.with_alpha(0.1)),
      ),
    )
  }
  let text_color = if self.disabled {
    self.theme.palette.muted
  } else if self.is_selected {
    self.theme.palette.primary
  } else {
    self.foreground
  }
  let right_inset = if self.is_selected { 30.0 } else { 12.0 }
  let text_frame = @core.Rect::new(
    x=ctx.frame.origin.x + 12.0,
    y=ctx.frame.origin.y,
    width=@common.view_max_double(
      0.0,
      ctx.frame.size.width - 12.0 - right_inset,
    ),
    height=ctx.frame.size.height,
  )
  commands.push(
    DrawText(
      @core.TextRun::new(
        text=self.label,
        frame=text_frame,
        font=@core.FontSpec::new(size=14.0, weight=400),
        color=text_color,
        align=TextStart,
      ),
    ),
  )
  if self.is_selected {
    let check_frame = @core.Rect::new(
      x=ctx.frame.origin.x + ctx.frame.size.width - 26.0,
      y=ctx.frame.origin.y,
      width=14.0,
      height=ctx.frame.size.height,
    )
    commands.push(
      DrawText(
        @core.TextRun::new(
          text="✓",
          frame=check_frame,
          font=@core.FontSpec::new(size=12.0, weight=500),
          color=text_color,
          align=TextCenter,
        ),
      ),
    )
  }
  { ..@core.ViewPaintPlan::empty(), commands, }
}

///|
impl @core.ViewNode for PickerRow with fn semantics(self) {
  @core.ViewSemanticsInfo::new(
    composition=Boundary,
    role=Option,
    label=self.label,
    selected=self.is_selected,
    disabled=self.disabled,
  )
}
