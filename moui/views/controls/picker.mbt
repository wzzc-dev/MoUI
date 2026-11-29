///|
pub fn picker_item(
  id : String,
  label : String,
  disabled~ : Bool = false,
) -> @style.PickerItem {
  @style.PickerItem::new(id~, label~, disabled~)
}

///|
fn picker_options(items : Array[@style.PickerItem]) -> Array[PickerOption] {
  let options : Array[PickerOption] = []
  for item in items {
    options.push(
      PickerOption::new(
        id=item.id(),
        label=item.label(),
        disabled=item.disabled(),
      ),
    )
  }
  options
}

///|
pub fn[Msg] picker(
  items : Array[@style.PickerItem],
  selected~ : String,
  on_select~ : (String) -> Msg,
  expanded~ : Bool,
  on_expanded_change~ : (Bool) -> Msg,
  placeholder~ : String = "Select...",
  disabled~ : Bool = false,
  invalid~ : Bool = false,
  theme? : @core.Theme,
  style? : @style.PickerStyle,
  max_height~ : Double = 200.0,
) -> @core.View[Msg] {
  picker_control(
    items=picker_options(items),
    selected=@core.ControlledValue::new(value=selected, changed=on_select),
    expanded~,
    on_expanded_change~,
    placeholder~,
    disabled~,
    invalid~,
    theme?,
    style?,
    max_height~,
  )
}
