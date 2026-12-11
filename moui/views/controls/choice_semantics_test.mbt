///|
test "checkbox exposes role value and checked on the control node" {
  let box : @core.View[Unit] = @checkbox.checkbox("Accept", checked=true, on_change=_value => {
    ()
  })
  let info = box.semantics()
  assert_true(info.role == Some(Checkbox))
  assert_true(info.checked is Some(Checked))
  assert_eq(info.value, Some("true"))
  assert_eq(info.label, Some("Accept"))
}

///|
test "toggle and radio expose public semantics roles" {
  let toggle : @core.View[Unit] = @checkbox.toggle("Dark mode", true, on_change=_value => {
    ()
  })
  let switch_info = toggle.semantics()
  assert_true(switch_info.role == Some(Switch))
  assert_true(switch_info.checked is Some(Checked))
  // `toggle` is a leaf switch node, not a checkbox with a replaced role.
  assert_eq(toggle.identity().kind, "Switch")
  assert_eq(toggle.children().length(), 0)

  let option : @core.View[Unit] = @checkbox.radio("Option A", true, on_change=_value => {
    ()
  })
  assert_true(option.semantics().role == Some(Radio))
  assert_true(option.children().length() == 1)
  let option_child = option.children()[0].semantics()
  assert_true(option_child.role == Some(Checkbox))
  assert_true(option_child.checked is Some(Checked))
}
