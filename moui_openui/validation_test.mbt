///|
fn validation_rules(fields : Array[(String, OpenUiValue)]) -> OpenUiValue {
  OpenUiValue::Object(Map(fields))
}

///|
test "validation required and empty-value handling" {
  let required = validation_rules([("required", OpenUiValue::Bool(true))])
  assert_false(openui_validate_rules(required, OpenUiValue::String("")))
  assert_false(openui_validate_rules(required, OpenUiValue::Array([])))
  assert_true(openui_validate_rules(required, OpenUiValue::String("x")))
  let min_length = validation_rules([("minLength", OpenUiValue::Number(3))])
  assert_true(openui_validate_rules(min_length, OpenUiValue::String("")))
  assert_false(openui_validate_rules(min_length, OpenUiValue::String("ab")))
  assert_true(openui_validate_rules(min_length, OpenUiValue::String("abc")))
}

///|
test "validation email url and numeric rules" {
  let email = validation_rules([("email", OpenUiValue::Bool(true))])
  assert_true(openui_validate_rules(email, OpenUiValue::String("a@b.co")))
  assert_false(openui_validate_rules(email, OpenUiValue::String("a b@c.d")))
  assert_true(openui_validate_rules(email, OpenUiValue::String("")))
  let url = validation_rules([("url", OpenUiValue::Bool(true))])
  assert_true(
    openui_validate_rules(url, OpenUiValue::String("https://openui.com/x")),
  )
  assert_false(openui_validate_rules(url, OpenUiValue::String("openui.com")))
  let numeric = validation_rules([("numeric", OpenUiValue::Bool(true))])
  assert_true(openui_validate_rules(numeric, OpenUiValue::String("12abc")))
  assert_false(openui_validate_rules(numeric, OpenUiValue::String("abc")))
  assert_true(openui_validate_rules(numeric, OpenUiValue::Number(3)))
}

///|
test "validation length and range rules" {
  let min_length = validation_rules([("minLength", OpenUiValue::Number(3))])
  assert_false(openui_validate_rules(min_length, OpenUiValue::String("ab")))
  let max_length = validation_rules([("maxLength", OpenUiValue::Number(3))])
  assert_false(openui_validate_rules(max_length, OpenUiValue::String("abcd")))
  let minimum = validation_rules([("min", OpenUiValue::Number(5))])
  assert_false(openui_validate_rules(minimum, OpenUiValue::Number(4)))
  assert_true(openui_validate_rules(minimum, OpenUiValue::Number(5)))
  let maximum = validation_rules([("max", OpenUiValue::Number(5))])
  assert_false(openui_validate_rules(maximum, OpenUiValue::Number(6)))
  assert_true(openui_validate_rules(maximum, OpenUiValue::Number(5)))
}

///|
test "validation pattern rules use anchored regex matching" {
  let pattern = validation_rules([
    ("pattern", OpenUiValue::String("^[A-Z]{2}\\d{3}$")),
  ])
  assert_true(openui_validate_rules(pattern, OpenUiValue::String("AB123")))
  assert_false(openui_validate_rules(pattern, OpenUiValue::String("ab123")))
  assert_false(openui_validate_rules(pattern, OpenUiValue::String("AB1234")))
  assert_true(openui_validate_rules(pattern, OpenUiValue::String("")))
}

///|
test "validation first failing rule follows object order" {
  let min_then_email = validation_rules([
    ("minLength", OpenUiValue::Number(3)),
    ("email", OpenUiValue::Bool(true)),
  ])
  inspect(
    openui_validation_error(min_then_email, OpenUiValue::String("ab")).unwrap_or(
      "",
    ),
    content="minLength",
  )
  let email_then_min = validation_rules([
    ("email", OpenUiValue::Bool(true)),
    ("minLength", OpenUiValue::Number(3)),
  ])
  inspect(
    openui_validation_error(email_then_min, OpenUiValue::String("ab")).unwrap_or(
      "",
    ),
    content="email",
  )
  assert_true(
    openui_validation_error(min_then_email, OpenUiValue::String("")) is None,
  )
  assert_true(
    openui_validation_error(email_then_min, OpenUiValue::String("ab@c.de"))
    is None,
  )
  let required_email = validation_rules([
    ("required", OpenUiValue::Bool(true)),
    ("email", OpenUiValue::Bool(true)),
  ])
  inspect(
    openui_validation_error(required_email, OpenUiValue::String("")).unwrap_or(
      "",
    ),
    content="required",
  )
}
