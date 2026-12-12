///|
priv enum DatePickerDisplayMode {
  Date
  DateAndTime
  Time
}

///|
priv enum DatePickerViewDateState {
  FollowSelection
  Month(Int32, Int32)
}

///|
impl @core.ViewStateValue for DatePickerViewDateState with fn view_state_type_key() {
  @core.DeclarationKey::string("moui.views.DatePickerViewDateState.v1")
}

///|
impl @core.ViewStateValue for DatePickerViewDateState with fn encode_view_state(
  self,
) {
  match self {
    FollowSelection => b"\x00"
    Month(year, month) => {
      let output = Buffer(capacity=9)
      output.write_byte(1)
      output.write_int_be(year)
      output.write_int_be(month)
      output.to_bytes()
    }
  }
}

///|
impl @core.ViewStateValue for DatePickerViewDateState with fn decode_view_state(
  _self,
  bytes,
) {
  if bytes == b"\x00" {
    Some(FollowSelection)
  } else if bytes.length() == 9 && bytes[0] == 1 {
    let year = @core.ViewStateValue::decode_view_state(0, bytes[1:5].to_owned())
    let month = @core.ViewStateValue::decode_view_state(
      0,
      bytes[5:9].to_owned(),
    )
    match (year, month) {
      (Some(year), Some(month)) if month >= 1 && month <= 12 =>
        Some(Month(year, month))
      _ => None
    }
  } else {
    None
  }
}

///|
priv enum DatePickerActiveDayState {
  FollowSelection
  ActiveDay(Int32, Int32, Int32)
}

///|
impl @core.ViewStateValue for DatePickerActiveDayState with fn view_state_type_key() {
  @core.DeclarationKey::string("moui.views.DatePickerActiveDayState.v1")
}

///|
impl @core.ViewStateValue for DatePickerActiveDayState with fn encode_view_state(
  self,
) {
  match self {
    FollowSelection => b"\x00"
    ActiveDay(year, month, day) => {
      let output = Buffer(capacity=13)
      output.write_byte(1)
      output.write_int_be(year)
      output.write_int_be(month)
      output.write_int_be(day)
      output.to_bytes()
    }
  }
}

///|
impl @core.ViewStateValue for DatePickerActiveDayState with fn decode_view_state(
  _self,
  bytes,
) {
  if bytes == b"\x00" {
    Some(FollowSelection)
  } else if bytes.length() == 13 && bytes[0] == 1 {
    let year = @core.ViewStateValue::decode_view_state(0, bytes[1:5].to_owned())
    let month = @core.ViewStateValue::decode_view_state(
      0,
      bytes[5:9].to_owned(),
    )
    let day = @core.ViewStateValue::decode_view_state(0, bytes[9:13].to_owned())
    match (year, month, day) {
      (Some(year), Some(month), Some(day)) if month >= 1 &&
        month <= 12 &&
        day >= 1 &&
        day <= datepicker_days_in_month(year, month) =>
        Some(ActiveDay(year, month, day))
      _ => None
    }
  } else {
    None
  }
}

///|
fn datepicker_view_date_slot() -> @core.ViewStateSlot[DatePickerViewDateState] {
  @core.ViewStateSlot::new(
    key=@core.DeclarationKey::string("moui.views.date-picker.view-date"),
    initial=FollowSelection,
  )
}

///|
fn datepicker_active_day_slot() -> @core.ViewStateSlot[DatePickerActiveDayState] {
  @core.ViewStateSlot::new(
    key=@core.DeclarationKey::string("moui.views.date-picker.active-day"),
    initial=FollowSelection,
  )
}

///|
fn[Msg] date_picker_control(
  selected~ : @core.DateValue,
  mode~ : DatePickerDisplayMode,
  expanded~ : Bool,
  on_expanded_change~ : (Bool) -> Msg,
  placeholder~ : String,
  theme? : @core.Theme,
  style? : @style.PickerStyle,
  min_date~ : @core.DateValue? = None,
  max_date~ : @core.DateValue? = None,
  on_select~ : ((@core.DateValue) -> Msg)? = None,
  view_month? : @core.DateValue,
  on_view_month_change? : (@core.DateValue) -> Msg,
  kind~ : String = "DatePicker",
  key~ : String? = None,
) -> @core.View[Msg] {
  let selected_snapshot = selected
  let trigger = @core.View::from_node(
    DatePickerTrigger::{
      selected: selected_snapshot,
      mode,
      placeholder,
      theme,
      style,
      expanded,
      on_expanded_change,
      kind,
      key,
    },
    event=(node, ctx) => datepicker_trigger_event(node, ctx),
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
  let panel = @core.View::from_node(
    DatePickerPanel::{
      selected: selected_snapshot,
      min_date,
      max_date,
      on_select,
      theme,
      style,
      view_month,
      on_view_month_change,
      on_expanded_change,
      day_cells_own_paint: view_month is Some(_),
    },
    children=node => datepicker_day_cells(node),
    event=(node, ctx) => datepicker_panel_event(node, ctx),
  )
  let popup = @presentation.PresentationSpec::new(
    id="datepicker-popup",
    kind=Popover,
    content=panel,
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
  )
  @presentation.popup_host_fill(trigger, [popup])
}

///|
/// The datepicker trigger. The calendar panel lives in `popup_host`, not in
/// this node's child layout, so opening and closing no longer changes parent
/// layout or its place cache.
priv struct DatePickerTrigger[Msg] {
  selected : @core.DateValue
  mode : DatePickerDisplayMode
  placeholder : String
  theme : @core.Theme?
  style : @style.PickerStyle?
  expanded : Bool
  on_expanded_change : (Bool) -> Msg
  kind : String
  key : String?
}

///|
impl[Msg] @core.ViewNode for DatePickerTrigger[Msg] with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl[Msg] @core.ViewNode for DatePickerTrigger[Msg] with fn layout(_self, ctx) {
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(@core.Size::new(width=200.0, height=40.0)),
  )
}

///|
impl[Msg] @core.ViewNode for DatePickerTrigger[Msg] with fn paint(self, ctx) {
  let resolved_theme = ctx.effective_theme(pinned=self.theme)
  let resolved_style = match self.style {
    Some(value) => value
    None => @style.PickerStyle::default(theme=resolved_theme)
  }
  let commands : Array[@core.DrawCommand] = []
  append_datepicker_commands(
    commands,
    frame=ctx.frame,
    selected=self.selected,
    mode=self.mode,
    placeholder=self.placeholder,
    font=resolved_style.font,
    foreground=resolved_style.foreground,
    background=resolved_style.background,
    corner_radius=resolved_style.radius,
    expanded=self.expanded,
    theme=resolved_theme,
  )
  { ..@core.ViewPaintPlan::empty(), commands, }
}

///|
impl[Msg] @core.ViewNode for DatePickerTrigger[Msg] with fn semantics(self) {
  {
    ..@core.ViewSemanticsInfo::leaf(
      role=ComboBox,
      label=self.placeholder,
      value=datepicker_display_value(self.selected, self.mode),
    ),
    expanded: Some(self.expanded),
  }
}

///|
impl[Msg] @core.ViewNode for DatePickerTrigger[Msg] with fn focusable(_self) {
  true
}

///|
fn datepicker_trigger_press_slot() -> @core.ViewStateSlot[Bool] {
  @core.ViewStateSlot::new(
    key=@core.DeclarationKey::string("moui.views.date-picker.trigger-pressed"),
    initial=false,
  )
}

///|

///|
fn[Msg] datepicker_trigger_event(
  node : DatePickerTrigger[Msg],
  ctx : @core.ViewEventContext,
) -> @core.ViewEventResult[Msg] {
  match ctx.event {
    Pointer(event) =>
      if event.phase == Down && ctx.frame.contains(event.position) {
        @common.view_event_result(
          changed=true,
          focused=true,
          captured=true,
          state=Some(ctx.state.with_slot(datepicker_trigger_press_slot(), true)),
        )
      } else if event.phase == Up && ctx.frame.contains(event.position) {
        if ctx.state.read_slot(datepicker_trigger_press_slot()) {
          @common.view_event_result(
            changed=true,
            focused=true,
            captured=true,
            state=Some(ctx.state.without_slot(datepicker_trigger_press_slot())),
            messages=[(node.on_expanded_change)(!node.expanded)],
            dirty=ViewPaintDirty,
          )
        } else {
          @core.ViewEventResult::ignored()
        }
      } else if event.phase == Cancel || event.phase == Exit {
        if ctx.state.read_slot(datepicker_trigger_press_slot()) {
          @common.view_event_result(
            changed=true,
            captured=true,
            state=Some(ctx.state.without_slot(datepicker_trigger_press_slot())),
          )
        } else {
          @core.ViewEventResult::ignored()
        }
      } else {
        // Move/Enter between Down and Up must not clear the press latch: a
        // real pointer stream often includes a move inside the button.
        @core.ViewEventResult::ignored()
      }
    Keyboard(event) =>
      if event.pressed &&
        (event.key == "Enter" || event.key == "Space" || event.key == " ") {
        @common.view_event_result(
          changed=true,
          focused=true,
          captured=true,
          messages=[(node.on_expanded_change)(!node.expanded)],
          dirty=ViewPaintDirty,
        )
      } else {
        @core.ViewEventResult::ignored()
      }
    _ => @core.ViewEventResult::ignored()
  }
}

///|
fn append_datepicker_commands(
  commands : Array[@core.DrawCommand],
  frame~ : @core.Rect,
  selected~ : @core.DateValue,
  mode~ : DatePickerDisplayMode,
  placeholder~ : String,
  font~ : @core.FontSpec,
  foreground~ : @core.Color,
  background~ : @core.Brush,
  corner_radius~ : Double,
  expanded~ : Bool,
  theme~ : @core.Theme,
) -> Unit {
  // Use the active theme (threaded from the paint environment) instead of a
  // reconstructed neutral theme, so the field outline and popup track the
  // real color scheme and accent in dark mode.
  let rounded = @core.RoundedRect::new(rect=frame, radius=corner_radius)
  commands.push(FillRoundedRectBrush(rounded, background))
  commands.push(
    StrokeRoundedRectBrush(
      rounded,
      @core.Brush::solid(theme.palette.outline.multiply_alpha(0.6)),
      1.0,
    ),
  )
  let formatted = datepicker_display_value(selected, mode)
  let display_text = if formatted == "" { placeholder } else { formatted }
  commands.push(
    DrawText(
      @core.TextRun::new(
        text=display_text,
        frame=frame.inset(
          @core.Insets::symmetric(horizontal=12.0, vertical=0.0),
        ),
        font~,
        color=foreground,
        align=TextStart,
      ),
    ),
  )
  let arrow_size = 16.0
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
        font=@core.FontSpec::new(size=12.0),
        color=foreground,
      ),
    ),
  )
}

///|
fn[Msg] datepicker_view_change_result(
  node : DatePickerPanel[Msg],
  state : @core.ViewStateContext,
  target : @core.DateValue,
  active : @core.DateValue,
) -> @core.ViewEventResult[Msg] {
  // A pinned view month without a callback is read-only: consume navigation
  // instead of painting a month the caller did not provide.
  if node.view_month is Some(_) && node.on_view_month_change is None {
    return @common.view_event_result(
      changed=true,
      activated=true,
      focused=true,
      captured=true,
      state=Some(state),
    )
  }
  let active_state = datepicker_with_active_date(state, active)
  match node.on_view_month_change {
    Some(handler) =>
      @common.view_event_result(
        changed=true,
        activated=true,
        focused=true,
        captured=true,
        state=Some(active_state),
        dirty=ViewPaintDirty,
        messages=[handler(datepicker_month_anchor(target))],
      )
    None =>
      @common.view_event_result(
        changed=true,
        activated=true,
        focused=true,
        captured=true,
        state=Some(
          active_state.with_slot(
            datepicker_view_date_slot(),
            Month(target.year, target.month),
          ),
        ),
        dirty=ViewPaintDirty,
      )
  }
}

///|
fn[Msg] datepicker_active_result(
  state : @core.ViewStateContext,
  active : @core.DateValue,
) -> @core.ViewEventResult[Msg] {
  @common.view_event_result(
    changed=true,
    activated=true,
    focused=true,
    captured=true,
    state=Some(datepicker_with_active_date(state, active)),
    dirty=ViewPaintDirty,
  )
}

///|
fn[Msg] datepicker_selection_result(
  node : DatePickerPanel[Msg],
  state : @core.ViewStateContext,
  value : @core.DateValue,
) -> @core.ViewEventResult[Msg] {
  let next_state = datepicker_with_active_date(state, value)
  if !datepicker_value_in_range(value, node.min_date, node.max_date) {
    return @common.view_event_result(
      changed=true,
      focused=true,
      captured=true,
      state=Some(next_state),
    )
  }
  match node.on_select {
    Some(handler) =>
      @common.view_event_result(
        changed=true,
        focused=true,
        captured=true,
        state=Some(next_state),
        dirty=ViewPaintDirty,
        messages=[handler(value), (node.on_expanded_change)(false)],
      )
    None =>
      @common.view_event_result(
        changed=true,
        focused=true,
        captured=true,
        state=Some(next_state),
      )
  }
}

///|
fn[Msg] datepicker_panel_pointer_event(
  node : DatePickerPanel[Msg],
  ctx : @core.ViewEventContext,
  event : @core.PointerEvent,
) -> @core.ViewEventResult[Msg] {
  let view_date = datepicker_mode_view_date(node, ctx.state)
  if event.phase == Down && ctx.frame.contains(event.position) {
    return @common.view_event_result(changed=true, focused=true, captured=true)
  }
  if event.phase != Up {
    return @core.ViewEventResult::ignored()
  }
  if datepicker_left_nav_frame(ctx.frame).contains(event.position) {
    let target = datepicker_previous_month(view_date)
    let active = {
      ..node.selected,
      year: target.year,
      month: target.month,
      day: 1,
    }
    datepicker_view_change_result(node, ctx.state, target, active)
  } else if datepicker_right_nav_frame(ctx.frame).contains(event.position) {
    let target = datepicker_next_month(view_date)
    let active = {
      ..node.selected,
      year: target.year,
      month: target.month,
      day: 1,
    }
    datepicker_view_change_result(node, ctx.state, target, active)
  } else {
    match datepicker_day_at_position(ctx.frame, event.position, view_date) {
      Some(day) => {
        let target = {
          ..node.selected,
          year: view_date.year,
          month: view_date.month,
          day,
        }
        datepicker_selection_result(node, ctx.state, target)
      }
      None =>
        if ctx.frame.contains(event.position) {
          @common.view_event_result(changed=true, focused=true, captured=true)
        } else {
          @core.ViewEventResult::ignored()
        }
    }
  }
}

///|
fn[Msg] datepicker_panel_keyboard_event(
  node : DatePickerPanel[Msg],
  ctx : @core.ViewEventContext,
  event : @core.KeyboardEvent,
) -> @core.ViewEventResult[Msg] {
  if !event.pressed {
    return @core.ViewEventResult::ignored()
  }
  let view_date = datepicker_mode_view_date(node, ctx.state)
  let active = datepicker_active_date(ctx.state, node.selected, view_date)
  let target = match event.key {
    "ArrowLeft" => Some(datepicker_add_days(active, -1))
    "ArrowRight" => Some(datepicker_add_days(active, 1))
    "ArrowUp" => Some(datepicker_add_days(active, -7))
    "ArrowDown" => Some(datepicker_add_days(active, 7))
    "Home" => Some(datepicker_week_start(active))
    "End" => Some(datepicker_week_end(active))
    "PageUp" => Some(datepicker_shift_month(active, -1))
    "PageDown" => Some(datepicker_shift_month(active, 1))
    "Enter" | "Space" | " " =>
      return datepicker_selection_result(node, ctx.state, active)
    _ => None
  }
  match target {
    Some(target) =>
      if target.year != view_date.year || target.month != view_date.month {
        datepicker_view_change_result(node, ctx.state, target, target)
      } else {
        datepicker_active_result(ctx.state, target)
      }
    None => @core.ViewEventResult::ignored()
  }
}

///|
fn datepicker_mode_key(mode : DatePickerDisplayMode) -> @core.DeclarationKey {
  @core.DeclarationKey::int(
    match mode {
      Date => 0
      DateAndTime => 1
      Time => 2
    },
  )
}

///|
fn datepicker_value_key(value : @core.DateValue) -> @core.DeclarationKey {
  @common.view_record_key("DateValue", [
    ("year", @core.DeclarationKey::int(value.year)),
    ("month", @core.DeclarationKey::int(value.month)),
    ("day", @core.DeclarationKey::int(value.day)),
    ("hour", @core.DeclarationKey::int(value.hour)),
    ("minute", @core.DeclarationKey::int(value.minute)),
    ("second", @core.DeclarationKey::int(value.second)),
  ])
}

///|
fn datepicker_display_value(
  value : @core.DateValue,
  mode : DatePickerDisplayMode,
) -> String {
  match mode {
    Date => value.format_date()
    DateAndTime => value.format_date_time()
    Time => value.format_time()
  }
}

///|
/// The calendar popup as a real child subtree. Controlled callers pass
/// `view_month` and rebuild through `on_view_month_change`, which keeps the
/// static day-cell children in sync with the visible month. Without a callback
/// the panel falls back to the visual grid and the month slot; day semantics
/// then stay at the month captured when the view was built.
priv struct DatePickerPanel[Msg] {
  selected : @core.DateValue
  min_date : @core.DateValue?
  max_date : @core.DateValue?
  on_select : ((@core.DateValue) -> Msg)?
  theme : @core.Theme?
  style : @style.PickerStyle?
  view_month : @core.DateValue?
  on_view_month_change : ((@core.DateValue) -> Msg)?
  on_expanded_change : (Bool) -> Msg
  day_cells_own_paint : Bool
}

///|
impl[Msg] @core.ViewNode for DatePickerPanel[Msg] with fn identity(_self) {
  @core.ViewIdentity::new(kind="DatePickerPanel")
}

///|
impl[Msg] @core.ViewNode for DatePickerPanel[Msg] with fn focusable(_self) {
  true
}

///|
impl[Msg] @core.ViewNode for DatePickerPanel[Msg] with fn child_constraints(
  _self,
  _constraints,
) {
  @core.Constraints::unbounded()
}

///|
impl[Msg] @core.ViewNode for DatePickerPanel[Msg] with fn layout(self, ctx) {
  let size = ctx.constraints.constrain(
    @core.Size::new(
      width=datepicker_popup_width(0.0),
      height=datepicker_popup_height(),
    ),
  )
  let view_date = if self.day_cells_own_paint {
    datepicker_mode_view_date(self, ctx.state)
  } else {
    datepicker_children_view_date(self)
  }
  @core.ViewLayoutResult::new(
    size~,
    child_frames=datepicker_day_frames(size, view_date),
    child_frames_tight=true,
  )
}

///|
fn[Msg] datepicker_panel_event(
  node : DatePickerPanel[Msg],
  ctx : @core.ViewEventContext,
) -> @core.ViewEventResult[Msg] {
  match ctx.event {
    Pointer(event) => datepicker_panel_pointer_event(node, ctx, event)
    Keyboard(event) => datepicker_panel_keyboard_event(node, ctx, event)
    _ => @core.ViewEventResult::ignored()
  }
}

///|
impl[Msg] @core.ViewNode for DatePickerPanel[Msg] with fn paint(self, ctx) {
  let resolved_theme = ctx.effective_theme(pinned=self.theme)
  let resolved_style = match self.style {
    Some(value) => value
    None => @style.PickerStyle::default(theme=resolved_theme)
  }
  let view_date = datepicker_mode_view_date(self, ctx.state)
  let commands : Array[@core.DrawCommand] = []
  let panel_rounded = @core.RoundedRect::new(
    rect=ctx.frame,
    radius=resolved_theme.radius_scale.lg,
  )
  // Align with popover/menu floating surfaces: prefer the component overlay
  // shadow token, fall back to mid elevation.
  let shadow = @style.views_ambient_control_theme(resolved_theme).surface.overlay_shadow.unwrap_or(
    resolved_theme.shadow_scale.md,
  )
  commands.push(
    DrawShadow(
      @core.ShadowSpec::new(
        rect=panel_rounded,
        color=shadow.color,
        offset=shadow.offset,
        blur_radius=shadow.blur_radius,
        spread=shadow.spread,
      ),
    ),
  )
  commands.push(FillRoundedRectBrush(panel_rounded, resolved_style.background))
  let header_height = datepicker_header_height()
  let header_frame = @core.Rect::new(
    x=ctx.frame.origin.x,
    y=ctx.frame.origin.y,
    width=ctx.frame.size.width,
    height=header_height,
  )
  commands.push(
    DrawText(
      @core.TextRun::new(
        text="\{view_date.year}年\{view_date.month}月",
        frame=header_frame,
        font=@core.FontSpec::new(size=16.0, weight=600),
        color=resolved_style.foreground,
      ),
    ),
  )
  let left_button_frame = datepicker_left_nav_frame(ctx.frame)
  let right_button_frame = datepicker_right_nav_frame(ctx.frame)
  commands.push(
    DrawText(
      @core.TextRun::new(
        text="◀",
        frame=left_button_frame,
        font=@core.FontSpec::new(size=18.0),
        color=resolved_style.foreground,
      ),
    ),
  )
  commands.push(
    DrawText(
      @core.TextRun::new(
        text="▶",
        frame=right_button_frame,
        font=@core.FontSpec::new(size=18.0),
        color=resolved_style.foreground,
      ),
    ),
  )
  let day_header_height = datepicker_day_header_height()
  let day_cell_width = ctx.frame.size.width / 7.0
  let day_names = ["日", "一", "二", "三", "四", "五", "六"]
  for index, day in day_names {
    let day_frame = @core.Rect::new(
      x=ctx.frame.origin.x + index.to_double() * day_cell_width,
      y=ctx.frame.origin.y + header_height,
      width=day_cell_width,
      height=day_header_height,
    )
    commands.push(
      DrawText(
        @core.TextRun::new(
          text=day,
          frame=day_frame,
          font=@core.FontSpec::new(size=12.0, weight=500),
          color=resolved_style.foreground.with_alpha(0.6),
        ),
      ),
    )
  }
  if !self.day_cells_own_paint {
    let cell_height = datepicker_cell_height()
    let start_y = ctx.frame.origin.y + header_height + day_header_height
    let year = view_date.year
    let month = view_date.month
    let first_day_weekday = datepicker_first_weekday_of_month_sunday0(
      year, month,
    )
    let days_in_month_count = datepicker_days_in_month(year, month)
    for day in 1..<=days_in_month_count {
      let total_index = first_day_weekday + day - 1
      let col = total_index % 7
      let row = total_index / 7
      let cell_frame = @core.Rect::new(
        x=ctx.frame.origin.x + col.to_double() * day_cell_width,
        y=start_y + row.to_double() * cell_height,
        width=day_cell_width,
        height=cell_height,
      )
      let is_selected = self.selected.year == year &&
        self.selected.month == month &&
        self.selected.day == day
      let candidate = { ..self.selected, year, month, day, }
      let is_selectable = datepicker_value_in_range(
        candidate,
        self.min_date,
        self.max_date,
      )
      let cell_rounded = @core.RoundedRect::new(
        rect=cell_frame.inset(@core.Insets::all(4.0)),
        radius=18.0,
      )
      if is_selected {
        commands.push(
          FillRoundedRect(cell_rounded, resolved_theme.palette.primary),
        )
      }
      let day_color = if is_selected {
        resolved_theme.palette.on_primary
      } else if !is_selectable {
        resolved_style.foreground.with_alpha(0.28)
      } else {
        resolved_style.foreground
      }
      commands.push(
        DrawText(
          @core.TextRun::new(
            text="\{day}",
            frame=cell_frame,
            font=@core.FontSpec::new(size=14.0),
            color=day_color,
          ),
        ),
      )
    }
  }
  let post_commands : Array[@core.DrawCommand] = []
  let active = datepicker_active_date(ctx.state, self.selected, view_date)
  let active_frame = datepicker_day_frame(ctx.frame, view_date, active.day)
  let active_rounded = @core.RoundedRect::new(
    rect=active_frame.inset(@core.Insets::all(2.0)),
    radius=20.0,
  )
  post_commands.push(
    StrokeRoundedRect(active_rounded, resolved_theme.palette.primary, 2.0),
  )
  { ..@core.ViewPaintPlan::empty(), commands, post_commands, }
}

///|
impl[Msg] @core.ViewNode for DatePickerPanel[Msg] with fn semantics(self) {
  let view_date = datepicker_children_view_date(self)
  let first_day_weekday = datepicker_first_weekday_of_month_sunday0(
    view_date.year,
    view_date.month,
  )
  let days_in_month_count = datepicker_days_in_month(
    view_date.year,
    view_date.month,
  )
  let row_count = datepicker_month_row_count(
    first_day_weekday, days_in_month_count,
  )
  @core.ViewSemanticsInfo::new(
    composition=Boundary,
    role=Grid,
    label=datepicker_month_semantics_label(view_date),
    value=datepicker_iso_month(view_date),
    collection=@core.SemanticsCollectionInfo::new(row_count~, column_count=7),
  )
}

///|
fn[Msg] datepicker_day_cells(
  node : DatePickerPanel[Msg],
) -> Array[@core.View[Msg]] {
  let view_date = datepicker_children_view_date(node)
  let first_day_weekday = datepicker_first_weekday_of_month_sunday0(
    view_date.year,
    view_date.month,
  )
  let days_in_month_count = datepicker_days_in_month(
    view_date.year,
    view_date.month,
  )
  let row_count = datepicker_month_row_count(
    first_day_weekday, days_in_month_count,
  )
  let cells : Array[@core.View[Msg]] = []
  for day in 1..<=days_in_month_count {
    let total_index = first_day_weekday + day - 1
    let column_index = total_index % 7
    let row_index = total_index / 7
    let date = {
      ..node.selected,
      year: view_date.year,
      month: view_date.month,
      day,
    }
    let selected = node.selected.year == view_date.year &&
      node.selected.month == view_date.month &&
      node.selected.day == day
    let disabled = !datepicker_value_in_range(
      date,
      node.min_date,
      node.max_date,
    )
    cells.push(
      @core.View::from_node(
        DatePickerDayCell::{
          date,
          selected,
          disabled,
          paints_content: node.day_cells_own_paint,
          row_index,
          column_index,
          row_count,
          theme: node.theme,
          style: node.style,
        },
        semantics_actions=_cell => {
          [
            @core.ViewSemanticsActionHandler::activate(_ctx => {
              if disabled {
                @core.ViewSemanticsActionResult::rejected()
              } else {
                match node.on_select {
                  Some(handler) =>
                    @core.ViewSemanticsActionResult::accepted(messages=[
                      handler(date),
                      (node.on_expanded_change)(false),
                    ])
                  None => @core.ViewSemanticsActionResult::accepted()
                }
              }
            }),
          ]
        },
      ),
    )
  }
  cells
}
