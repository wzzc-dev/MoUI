///|
/// Pure calendar math, visible-month state helpers, day geometry, and the
/// private day-cell node. Kept separate from the DatePicker control shell so
/// the public constructor and panel event handling stay within the source-file
/// budget.

///|
/// The visible month is controlled by `view_month` when the caller supplies
/// it. Without it the panel keeps the legacy state-slot view month. Day cells
/// are static `View` children, so callers that need accessible cells to follow
/// month navigation must feed `on_view_month_change` back into `view_month`;
/// the slot remains the no-callback visual fallback.
fn datepicker_view_date(
  state : @core.ViewStateContext,
  selected : @core.DateValue,
  view_month : @core.DateValue?,
) -> @core.DateValue {
  match view_month {
    Some(value) => { ..selected, year: value.year, month: value.month, }
    None =>
      match state.read_slot(datepicker_view_date_slot()) {
        Month(year, month) => { ..selected, year, month, }
        FollowSelection => selected
      }
  }
}

///|
fn[Msg] datepicker_children_view_date(
  node : DatePickerPanel[Msg],
) -> @core.DateValue {
  match node.view_month {
    Some(value) => { ..node.selected, year: value.year, month: value.month, }
    None => node.selected
  }
}

///|
fn[Msg] datepicker_mode_view_date(
  node : DatePickerPanel[Msg],
  state : @core.ViewStateContext,
) -> @core.DateValue {
  datepicker_view_date(state, node.selected, node.view_month)
}

///|
fn datepicker_active_date(
  state : @core.ViewStateContext,
  selected : @core.DateValue,
  view_date : @core.DateValue,
) -> @core.DateValue {
  match state.read_slot(datepicker_active_day_slot()) {
    ActiveDay(year, month, day) if year == view_date.year &&
      month == view_date.month => { ..selected, year, month, day, }
    _ =>
      if selected.year == view_date.year && selected.month == view_date.month {
        selected
      } else {
        { ..selected, year: view_date.year, month: view_date.month, day: 1, }
      }
  }
}

///|
fn datepicker_with_active_date(
  state : @core.ViewStateContext,
  active : @core.DateValue,
) -> @core.ViewStateContext {
  state.with_slot(
    datepicker_active_day_slot(),
    ActiveDay(active.year, active.month, active.day),
  )
}

///|
fn datepicker_month_anchor(value : @core.DateValue) -> @core.DateValue {
  { ..value, day: 1, hour: 0, minute: 0, second: 0, }
}

///|
fn datepicker_left_nav_frame(panel_frame : @core.Rect) -> @core.Rect {
  let button_size = datepicker_nav_button_size()
  @core.Rect::new(
    x=panel_frame.origin.x + 8.0,
    y=panel_frame.origin.y + (datepicker_header_height() - button_size) / 2.0,
    width=button_size,
    height=button_size,
  )
}

///|
fn datepicker_right_nav_frame(panel_frame : @core.Rect) -> @core.Rect {
  let button_size = datepicker_nav_button_size()
  @core.Rect::new(
    x=panel_frame.origin.x + panel_frame.size.width - button_size - 8.0,
    y=panel_frame.origin.y + (datepicker_header_height() - button_size) / 2.0,
    width=button_size,
    height=button_size,
  )
}

///|
fn datepicker_day_at_position(
  panel_frame : @core.Rect,
  position : @core.Point,
  view_date : @core.DateValue,
) -> Int32? {
  let start_y = panel_frame.origin.y +
    datepicker_header_height() +
    datepicker_day_header_height()
  if position.y < start_y {
    return None
  }
  let day_cell_width = panel_frame.size.width / 7.0
  let clicked_x = position.x - panel_frame.origin.x
  let clicked_y = position.y - start_y
  let col = (clicked_x / day_cell_width).to_int()
  let row = (clicked_y / datepicker_cell_height()).to_int()
  let total_index = row * 7 + col
  let first_day_weekday = datepicker_first_weekday_of_month_sunday0(
    view_date.year,
    view_date.month,
  )
  let day = total_index - first_day_weekday + 1
  let days_in_month_count = datepicker_days_in_month(
    view_date.year,
    view_date.month,
  )
  if day >= 1 && day <= days_in_month_count {
    Some(day)
  } else {
    None
  }
}

///|
fn datepicker_previous_month(value : @core.DateValue) -> @core.DateValue {
  if value.month == 1 {
    { ..value, year: value.year - 1, month: 12, }
  } else {
    { ..value, month: value.month - 1, }
  }
}

///|
fn datepicker_next_month(value : @core.DateValue) -> @core.DateValue {
  if value.month == 12 {
    { ..value, year: value.year + 1, month: 1, }
  } else {
    { ..value, month: value.month + 1, }
  }
}

///|
fn datepicker_shift_month(
  value : @core.DateValue,
  delta : Int32,
) -> @core.DateValue {
  let mut year = value.year
  let mut month = value.month + delta
  while month > 12 {
    month = month - 12
    year = year + 1
  }
  while month < 1 {
    month = month + 12
    year = year - 1
  }
  let day = value.day.min(datepicker_days_in_month(year, month))
  { ..value, year, month, day, }
}

///|
fn datepicker_add_days(
  value : @core.DateValue,
  delta : Int32,
) -> @core.DateValue {
  let mut year = value.year
  let mut month = value.month
  let mut day = value.day + delta
  while day > datepicker_days_in_month(year, month) {
    day = day - datepicker_days_in_month(year, month)
    if month == 12 {
      year = year + 1
      month = 1
    } else {
      month = month + 1
    }
  }
  while day < 1 {
    if month == 1 {
      year = year - 1
      month = 12
    } else {
      month = month - 1
    }
    day = day + datepicker_days_in_month(year, month)
  }
  { ..value, year, month, day, }
}

///|
fn datepicker_week_start(value : @core.DateValue) -> @core.DateValue {
  let first_day_weekday = datepicker_first_weekday_of_month_sunday0(
    value.year,
    value.month,
  )
  let column = (first_day_weekday + value.day - 1) % 7
  { ..value, day: (value.day - column).max(1), }
}

///|
fn datepicker_week_end(value : @core.DateValue) -> @core.DateValue {
  let first_day_weekday = datepicker_first_weekday_of_month_sunday0(
    value.year,
    value.month,
  )
  let column = (first_day_weekday + value.day - 1) % 7
  let days_in_month_count = datepicker_days_in_month(value.year, value.month)
  { ..value, day: (value.day + (6 - column)).min(days_in_month_count), }
}

///|
fn datepicker_month_row_count(
  first_day_weekday : Int32,
  days_in_month_count : Int32,
) -> Int32 {
  (first_day_weekday + days_in_month_count - 1) / 7 + 1
}

///|
fn datepicker_day_local_frame(
  panel_size : @core.Size,
  view_date : @core.DateValue,
  day : Int32,
) -> @core.Rect {
  let first_day_weekday = datepicker_first_weekday_of_month_sunday0(
    view_date.year,
    view_date.month,
  )
  let total_index = first_day_weekday + day - 1
  let column = total_index % 7
  let row = total_index / 7
  let cell_width = panel_size.width / 7.0
  @core.Rect::new(
    x=column.to_double() * cell_width,
    y=datepicker_header_height() +
      datepicker_day_header_height() +
      row.to_double() * datepicker_cell_height(),
    width=cell_width,
    height=datepicker_cell_height(),
  )
}

///|
fn datepicker_day_frame(
  panel_frame : @core.Rect,
  view_date : @core.DateValue,
  day : Int32,
) -> @core.Rect {
  let local_frame = datepicker_day_local_frame(panel_frame.size, view_date, day)
  @core.Rect::new(
    x=panel_frame.origin.x + local_frame.origin.x,
    y=panel_frame.origin.y + local_frame.origin.y,
    width=local_frame.size.width,
    height=local_frame.size.height,
  )
}

///|
fn datepicker_day_frames(
  panel_size : @core.Size,
  view_date : @core.DateValue,
) -> Array[@core.Rect] {
  let frames : Array[@core.Rect] = []
  let days_in_month_count = datepicker_days_in_month(
    view_date.year,
    view_date.month,
  )
  for day in 1..<=days_in_month_count {
    frames.push(datepicker_day_local_frame(panel_size, view_date, day))
  }
  frames
}

///|
fn datepicker_compare_int(left : Int32, right : Int32) -> Int32 {
  if left < right {
    -1
  } else if left > right {
    1
  } else {
    0
  }
}

///|
fn datepicker_compare_value(
  left : @core.DateValue,
  right : @core.DateValue,
) -> Int32 {
  let year = datepicker_compare_int(left.year, right.year)
  if year != 0 {
    year
  } else {
    let month = datepicker_compare_int(left.month, right.month)
    if month != 0 {
      month
    } else {
      let day = datepicker_compare_int(left.day, right.day)
      if day != 0 {
        day
      } else {
        let hour = datepicker_compare_int(left.hour, right.hour)
        if hour != 0 {
          hour
        } else {
          let minute = datepicker_compare_int(left.minute, right.minute)
          if minute != 0 {
            minute
          } else {
            datepicker_compare_int(left.second, right.second)
          }
        }
      }
    }
  }
}

///|
fn datepicker_value_in_range(
  value : @core.DateValue,
  min_date : @core.DateValue?,
  max_date : @core.DateValue?,
) -> Bool {
  let after_min = match min_date {
    Some(min_date) => datepicker_compare_value(value, min_date) >= 0
    None => true
  }
  let before_max = match max_date {
    Some(max_date) => datepicker_compare_value(value, max_date) <= 0
    None => true
  }
  after_min && before_max
}

///|
fn datepicker_first_weekday_of_month_sunday0(
  year : Int32,
  month : Int32,
) -> Int32 {
  let q = 1
  let zeller_month = if month < 3 { month + 12 } else { month }
  let zeller_year = if month < 3 { year - 1 } else { year }
  let k = zeller_year % 100
  let j = zeller_year / 100
  let h = (q + 13 * (zeller_month + 1) / 5 + k + k / 4 + j / 4 + 5 * j) % 7
  if h == 0 {
    6
  } else {
    h - 1
  }
}

///|
fn datepicker_is_leap_year(year : Int32) -> Bool {
  year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
}

///|
fn datepicker_days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if datepicker_is_leap_year(year) { 29 } else { 28 }
    _ => 31
  }
}

///|
fn datepicker_padded_two(value : Int32) -> String {
  if value < 10 {
    "0\{value}"
  } else {
    value.to_string()
  }
}

///|
fn datepicker_iso_date(value : @core.DateValue) -> String {
  "\{value.year}-\{datepicker_padded_two(value.month)}-\{datepicker_padded_two(value.day)}"
}

///|
fn datepicker_iso_month(value : @core.DateValue) -> String {
  "\{value.year}-\{datepicker_padded_two(value.month)}"
}

///|
fn datepicker_month_semantics_label(value : @core.DateValue) -> String {
  "\{datepicker_iso_month(value)} Calendar"
}

///|
fn datepicker_header_height() -> Double {
  50.0
}

///|
fn datepicker_day_header_height() -> Double {
  36.0
}

///|
fn datepicker_cell_height() -> Double {
  36.0
}

///|
fn datepicker_nav_button_size() -> Double {
  32.0
}

///|
fn datepicker_popup_width(anchor_width : Double) -> Double {
  @common.view_max_double(anchor_width, 280.0)
}

///|
fn datepicker_popup_height() -> Double {
  350.0
}

///|
priv struct DatePickerDayCell {
  date : @core.DateValue // declaration-exempt: identity and semantics label; uncacheable node
  selected : Bool // declaration-exempt: semantics and paint state; uncacheable node
  disabled : Bool // declaration-exempt: semantics and paint state; uncacheable node
  paints_content : Bool // declaration-exempt: visual fallback mode; uncacheable node
  row_index : Int32 // declaration-exempt: collection semantics; uncacheable node
  column_index : Int32 // declaration-exempt: collection semantics; uncacheable node
  row_count : Int32 // declaration-exempt: collection semantics; uncacheable node
  theme : @core.Theme? // declaration-exempt: consumed only by the uncacheable paint channel
  style : @style.PickerStyle? // declaration-exempt: consumed only by the uncacheable paint channel
}

///|
impl @core.ViewNode for DatePickerDayCell with fn identity(self) {
  @core.ViewIdentity::new(
    kind="DatePickerDayCell",
    key=Some("datepicker-day-\{datepicker_iso_date(self.date)}"),
  )
}

///|
impl @core.ViewNode for DatePickerDayCell with fn layout(_self, ctx) {
  @core.ViewLayoutResult::new(size=ctx.constraints.min)
}

///|
impl @core.ViewNode for DatePickerDayCell with fn paint(self, ctx) {
  if !self.paints_content {
    return @core.ViewPaintPlan::empty()
  }
  let resolved_theme = ctx.effective_theme(pinned=self.theme)
  let resolved_style = match self.style {
    Some(value) => value
    None => @style.PickerStyle::default(theme=resolved_theme)
  }
  let commands : Array[@core.DrawCommand] = []
  let cell_rounded = @core.RoundedRect::new(
    rect=ctx.frame.inset(@core.Insets::all(4.0)),
    radius=18.0,
  )
  if self.selected {
    commands.push(FillRoundedRect(cell_rounded, resolved_theme.palette.primary))
  }
  let day_color = if self.selected {
    resolved_theme.palette.on_primary
  } else if self.disabled {
    resolved_style.foreground.with_alpha(0.28)
  } else {
    resolved_style.foreground
  }
  commands.push(
    DrawText(
      @core.TextRun::new(
        text="\{self.date.day}",
        frame=ctx.frame,
        font=@core.FontSpec::new(size=14.0),
        color=day_color,
      ),
    ),
  )
  @core.ViewPaintPlan::commands(commands)
}

///|
impl @core.ViewNode for DatePickerDayCell with fn semantics(self) {
  @core.ViewSemanticsInfo::new(
    composition=Boundary,
    role=Cell,
    label=datepicker_iso_date(self.date),
    selected=self.selected,
    disabled=self.disabled,
    collection=@core.SemanticsCollectionInfo::new(
      row_index=self.row_index,
      row_count=self.row_count,
      column_index=self.column_index,
      column_count=7,
      set_size=datepicker_days_in_month(self.date.year, self.date.month),
      set_position=self.date.day - 1,
    ),
  )
}
