// DatePickerMode moved to style/ sub-package.

///|
pub fn[Msg] datepicker(
  selected~ : @core.DateValue,
  on_select~ : (@core.DateValue) -> Msg,
  expanded~ : Bool,
  on_expanded_change~ : (Bool) -> Msg,
  mode~ : @style.DatePickerMode = Date,
  placeholder~ : String = "Select date",
  theme? : @core.Theme,
  style? : @style.PickerStyle,
  min_date~ : @core.DateValue? = None,
  max_date~ : @core.DateValue? = None,
  view_month? : @core.DateValue,
  on_view_month_change? : (@core.DateValue) -> Msg,
) -> @core.View[Msg] {
  // Style is resolved ambient-ly inside date_picker_control so the picker
  // tracks dark-mode / palette changes without the caller rebuilding the tree.
  date_picker_control(
    selected~,
    mode=datepicker_mode_to_view_mode(mode),
    expanded~,
    on_expanded_change~,
    placeholder~,
    theme?,
    style?,
    min_date~,
    max_date~,
    on_select=Some(on_select),
    view_month?,
    on_view_month_change?,
  )
}

///|
fn datepicker_mode_to_view_mode(
  mode : @style.DatePickerMode,
) -> DatePickerDisplayMode {
  match mode {
    Date => Date
    DateAndTime => DateAndTime
    Time => Time
  }
}
