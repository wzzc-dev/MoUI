///|
test "checkbox exposes role value and checked state" {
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
test "unchecked checkbox reports checked false" {
  let box : @core.View[Unit] = @checkbox.checkbox("Opt-in", checked=false, on_change=_value => {
    ()
  })
  let info = box.semantics()
  assert_true(info.role == Some(Checkbox))
  assert_true(info.checked is Some(Unchecked))
  assert_eq(info.value, Some("false"))
}

///|
test "toggle paints a switch leaf with checked semantics" {
  let toggle : @core.View[Unit] = @checkbox.toggle("Dark mode", true, on_change=_value => {
    ()
  })
  let info = toggle.semantics()
  assert_true(info.role == Some(Switch))
  assert_true(info.checked is Some(Checked))
  assert_eq(info.value, Some("true"))
  assert_eq(info.label, Some("Dark mode"))
  // The state lives on the switch node itself: nothing wraps a checkbox, so
  // assistive tech reads one switch rather than a switch around a checkbox.
  assert_eq(toggle.children().length(), 0)
}
