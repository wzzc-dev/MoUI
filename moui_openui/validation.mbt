///|
/// Evaluate an OpenUI Lang validation rules object against a form value.
/// Rules are checked in object order; empty values skip every rule except
/// `required`. `openui_validation_error` exposes the first failing key.
pub fn openui_validate_rules(rules : OpenUiValue, value : OpenUiValue) -> Bool {
  openui_validation_error(rules, value) is None
}

///|
/// The first failing validation rule key, in rule object order, or `None` when
/// the value passes. Empty values skip every rule except `required`.
pub fn openui_validation_error(
  rules : OpenUiValue,
  value : OpenUiValue,
) -> String? {
  let fields = match rules {
    OpenUiValue::Object(fields) => fields
    _ => return None
  }
  let empty = openui_validation_is_empty(value)
  let required = match fields.get("required") {
    Some(OpenUiValue::Bool(required)) => required
    _ => false
  }
  if required && empty {
    return Some("required")
  }
  if empty {
    return None
  }
  for key, rule in fields {
    if !openui_validation_rule_passes(key, rule, value) {
      return Some(key)
    }
  }
  None
}

///|
fn openui_validation_is_empty(value : OpenUiValue) -> Bool {
  match value {
    OpenUiValue::Null => true
    OpenUiValue::String(text) => text == ""
    OpenUiValue::Array(items) => items.length() == 0
    OpenUiValue::Object(fields) => fields.is_empty()
    _ => false
  }
}

///|
fn openui_validation_rule_passes(
  key : String,
  rule : OpenUiValue,
  value : OpenUiValue,
) -> Bool {
  match key {
    "required" => true
    "email" =>
      if rule is OpenUiValue::Bool(enabled) && enabled {
        match value {
          OpenUiValue::String(text) => openui_validation_email(text)
          _ => true
        }
      } else {
        true
      }
    "url" =>
      if rule is OpenUiValue::Bool(enabled) && enabled {
        match value {
          OpenUiValue::String(text) => openui_validation_url(text)
          _ => true
        }
      } else {
        true
      }
    "numeric" =>
      if rule is OpenUiValue::Bool(enabled) && enabled {
        openui_validation_numeric(value)
      } else {
        true
      }
    "minLength" =>
      match (value, rule) {
        (OpenUiValue::String(text), OpenUiValue::Number(minimum)) =>
          text.length().to_double() >= minimum
        _ => true
      }
    "maxLength" =>
      match (value, rule) {
        (OpenUiValue::String(text), OpenUiValue::Number(maximum)) =>
          text.length().to_double() <= maximum
        _ => true
      }
    "min" =>
      match rule {
        OpenUiValue::Number(minimum) => value.to_number() >= minimum
        _ => true
      }
    "max" =>
      match rule {
        OpenUiValue::Number(maximum) => value.to_number() <= maximum
        _ => true
      }
    "pattern" =>
      match (value, rule) {
        (OpenUiValue::String(text), OpenUiValue::String(pattern)) =>
          openui_regex_match(pattern, text)
        _ => true
      }
    _ => true
  }
}

///|
fn openui_validation_email(text : String) -> Bool {
  let chars = text.to_array()
  let mut at = -1
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
      return false
    }
    if ch == '@' {
      if at >= 0 {
        return false
      }
      at = index
    }
    index += 1
  }
  if at <= 0 || at >= chars.length() - 1 {
    return false
  }
  let mut dot = -1
  index = at + 1
  while index < chars.length() {
    if chars[index] == '.' {
      dot = index
    }
    index += 1
  }
  dot > at + 1 && dot < chars.length() - 1
}

///|
fn openui_validation_url(text : String) -> Bool {
  let lower = text.to_lower()
  let rest = if lower.has_prefix("https://") {
    text.substring(start=8)
  } else if lower.has_prefix("http://") {
    text.substring(start=7)
  } else {
    return false
  }
  if rest == "" {
    return false
  }
  let mut host_end = rest.length()
  let mut index = 0
  while index < rest.length() {
    let ch = rest.get_char(index).unwrap_or('\u{0}')
    if ch == '/' || ch == '?' || ch == '#' {
      host_end = index
      break
    }
    if ch == ' ' {
      return false
    }
    index += 1
  }
  host_end > 0
}

///|
/// ECMAScript `parseFloat`-like prefix parsing: `12abc` is numeric, `abc` is
/// not. A bare sign or decimal point is not numeric.
fn openui_validation_numeric(value : OpenUiValue) -> Bool {
  match value {
    OpenUiValue::Number(_) => true
    OpenUiValue::String(text) => openui_validation_has_numeric_prefix(text)
    _ => false
  }
}

///|
fn openui_validation_has_numeric_prefix(text : String) -> Bool {
  let chars = text.to_array()
  let mut index = 0
  while index < chars.length() &&
        (chars[index] == ' ' || chars[index] == '\t' || chars[index] == '\n') {
    index += 1
  }
  if index < chars.length() && (chars[index] == '+' || chars[index] == '-') {
    index += 1
  }
  let mut digits = 0
  while index < chars.length() && chars[index] >= '0' && chars[index] <= '9' {
    digits += 1
    index += 1
  }
  if index < chars.length() && chars[index] == '.' {
    index += 1
    while index < chars.length() && chars[index] >= '0' && chars[index] <= '9' {
      digits += 1
      index += 1
    }
  }
  digits > 0
}
