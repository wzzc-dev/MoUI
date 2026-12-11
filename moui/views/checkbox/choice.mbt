///|
pub fn[Msg] toggle(
  label : String,
  checked : Bool,
  on_change~ : (Bool) -> Msg,
  theme? : @core.Theme,
  foreground? : @core.Color,
  check_color? : @core.Color,
) -> @core.View[Msg] {
  // `toggle` used to be a checkbox wearing a `Switch` role, which still painted
  // a checkmark box. It delegates to the real track-and-thumb switch now, and an
  // absent `check_color?` stays absent so the theme primary fills the on state.
  match check_color {
    Some(color) =>
      switch(
        label,
        checked~,
        on_change~,
        theme?,
        foreground?,
        track_color=color,
      )
    None => switch(label, checked~, on_change~, theme?, foreground?)
  }
}

///|
pub fn[Msg] radio(
  label : String,
  selected : Bool,
  on_change~ : (Bool) -> Msg,
  theme? : @core.Theme,
  foreground? : @core.Color,
  check_color? : @core.Color,
) -> @core.View[Msg] {
  checkbox(
    label,
    checked=selected,
    on_change~,
    theme?,
    foreground?,
    check_color?,
    box_shape=Circle,
    check_style=Dot,
  ).semantics_role(Radio)
}
