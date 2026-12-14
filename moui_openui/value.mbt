///|
/// A component instance produced by evaluating a component call.
pub(all) struct OpenUiComponentValue {
  name : String
  props : Array[(String, OpenUiValue)]
  statement_id : String?
}

///|
/// Actions are values until the host dispatches them. `Action([...])` is a
/// list; one action call is represented as a one-element list.
pub(all) enum OpenUiAction {
  Set(String, OpenUiValue)
  Reset(Array[String])
  Run(String)
  ToAssistant(String, OpenUiValue?)
  OpenUrl(String)
  CopyToClipboard(String)
  Custom(String, Array[OpenUiValue])
}

///|
/// The OpenUI Lang runtime value space.
pub(all) enum OpenUiValue {
  Null
  Bool(Bool)
  Number(Double)
  String(String)
  Array(Array[OpenUiValue])
  Object(Map[String, OpenUiValue])
  Component(OpenUiComponentValue)
  Action(Array[OpenUiAction])
}

///|
pub fn OpenUiValue::is_truthy(self : OpenUiValue) -> Bool {
  match self {
    OpenUiValue::Null => false
    OpenUiValue::Bool(value) => value
    OpenUiValue::Number(value) => value != 0.0 && !value.is_nan()
    OpenUiValue::String(value) => value != ""
    OpenUiValue::Array(_) => true
    OpenUiValue::Object(_) => true
    OpenUiValue::Component(_) => true
    OpenUiValue::Action(_) => true
  }
}

///|
/// ECMAScript-like ToNumber for the subset OpenUI Lang uses.
pub fn OpenUiValue::to_number(self : OpenUiValue) -> Double {
  match self {
    OpenUiValue::Number(value) => value
    OpenUiValue::Bool(value) => if value { 1.0 } else { 0.0 }
    OpenUiValue::String(value) => openui_parse_number(value)
    OpenUiValue::Null => 0.0
    OpenUiValue::Array(_) => 0.0
    OpenUiValue::Object(_) => 0.0
    OpenUiValue::Component(_) => 0.0
    OpenUiValue::Action(_) => 0.0
  }
}

///|
/// Parse a decimal/hex number with ECMAScript-like whitespace and empty-string
/// handling. Unrecognized text is zero, because OpenUI never exposes NaN.
pub fn openui_parse_number(source : String) -> Double {
  let text = source.trim()
  if text == "" {
    return 0.0
  }
  let lower = text.to_lower()
  if lower == "infinity" || lower == "+infinity" {
    return 1.0 / 0.0
  }
  if lower == "-infinity" {
    return -1.0 / 0.0
  }
  let mut index = 0
  let mut sign = 1.0
  let length = text.length()
  if index < length {
    let first = text.get_char(index).unwrap_or('\u{0}')
    if first == '+' || first == '-' {
      if first == '-' {
        sign = -1.0
      }
      index += 1
    }
  }
  if index + 1 < length &&
    text.get_char(index).unwrap_or('\u{0}') == '0' &&
    (
      text.get_char(index + 1).unwrap_or('\u{0}') == 'x' ||
      text.get_char(index + 1).unwrap_or('\u{0}') == 'X'
    ) {
    let mut value = 0.0
    let mut cursor = index + 2
    if cursor >= length {
      return 0.0
    }
    while cursor < length {
      let ch = text.get_char(cursor).unwrap_or('\u{0}')
      let digit = if ch >= '0' && ch <= '9' {
        ch.to_int() - '0'.to_int()
      } else if ch >= 'a' && ch <= 'f' {
        ch.to_int() - 'a'.to_int() + 10
      } else if ch >= 'A' && ch <= 'F' {
        ch.to_int() - 'A'.to_int() + 10
      } else {
        return 0.0
      }
      value = value * 16.0 + digit.to_double()
      cursor += 1
    }
    return sign * value
  }
  let mut digits = 0
  let mut mantissa = 0.0
  while index < length {
    let ch = text.get_char(index).unwrap_or('\u{0}')
    if ch >= '0' && ch <= '9' {
      mantissa = mantissa * 10.0 + (ch.to_int() - '0'.to_int()).to_double()
      digits += 1
      index += 1
    } else {
      break
    }
  }
  let mut fraction = 0.0
  let mut scale = 1.0
  if index < length && text.get_char(index).unwrap_or('\u{0}') == '.' {
    index += 1
    while index < length {
      let ch = text.get_char(index).unwrap_or('\u{0}')
      if ch >= '0' && ch <= '9' {
        fraction = fraction * 10.0 + (ch.to_int() - '0'.to_int()).to_double()
        scale *= 10.0
        digits += 1
        index += 1
      } else {
        break
      }
    }
  }
  if digits == 0 {
    return 0.0
  }
  let mut exponent = 0
  let mut exponent_sign = 1
  if index < length {
    let marker = text.get_char(index).unwrap_or('\u{0}')
    if marker == 'e' || marker == 'E' {
      index += 1
      if index < length {
        let ch = text.get_char(index).unwrap_or('\u{0}')
        if ch == '+' || ch == '-' {
          if ch == '-' {
            exponent_sign = -1
          }
          index += 1
        }
      }
      let mut exponent_digits = 0
      while index < length {
        let ch = text.get_char(index).unwrap_or('\u{0}')
        if ch >= '0' && ch <= '9' {
          exponent = exponent * 10 + ch.to_int() - '0'.to_int()
          exponent_digits += 1
          index += 1
        } else {
          break
        }
      }
      if exponent_digits == 0 {
        return 0.0
      }
    }
  }
  if index != length {
    return 0.0
  }
  let value = sign * (mantissa + fraction / scale)
  let power = exponent * exponent_sign
  value * openui_pow10(power)
}

///|
fn openui_pow10(exponent : Int32) -> Double {
  let mut result = 1.0
  let count = if exponent < 0 { -exponent } else { exponent }
  for _ in 0..<count {
    result = result * 10.0
  }
  if exponent < 0 {
    1.0 / result
  } else {
    result
  }
}

///|
/// Render a value as text for Text/Table/assistant surfaces.
pub fn OpenUiValue::to_text(self : OpenUiValue) -> String {
  match self {
    OpenUiValue::Null => ""
    OpenUiValue::Bool(value) => if value { "true" } else { "false" }
    OpenUiValue::Number(value) => value.to_string()
    OpenUiValue::String(value) => value
    OpenUiValue::Array(items) => {
      let parts : Array[String] = []
      for item in items {
        parts.push(item.to_text())
      }
      "[" + parts.join(", ") + "]"
    }
    OpenUiValue::Object(fields) => {
      let parts : Array[String] = []
      for key, value in fields {
        parts.push(key + ": " + value.to_text())
      }
      "{" + parts.join(", ") + "}"
    }
    OpenUiValue::Component(component) => component.name
    OpenUiValue::Action(_) => "[action]"
  }
}

///|
/// A stable structural rendering used by tests, diagnostics, and debugging.
pub fn OpenUiValue::to_debug_text(self : OpenUiValue) -> String {
  match self {
    OpenUiValue::Null => "null"
    OpenUiValue::Bool(value) => if value { "true" } else { "false" }
    OpenUiValue::Number(value) => value.to_string()
    OpenUiValue::String(value) => "\"" + value + "\""
    OpenUiValue::Array(items) => {
      let parts : Array[String] = []
      for item in items {
        parts.push(item.to_debug_text())
      }
      "[" + parts.join(",") + "]"
    }
    OpenUiValue::Object(fields) => {
      let parts : Array[String] = []
      for key, value in fields {
        parts.push(key + ":" + value.to_debug_text())
      }
      "{" + parts.join(",") + "}"
    }
    OpenUiValue::Component(component) => "@" + component.name
    OpenUiValue::Action(actions) => {
      let parts : Array[String] = []
      for action in actions {
        parts.push(action.name())
      }
      "Action([" + parts.join(",") + "])"
    }
  }
}

///|
pub fn OpenUiComponentValue::prop(
  self : OpenUiComponentValue,
  name : String,
) -> OpenUiValue? {
  for pair in self.props {
    if pair.0 == name {
      return Some(pair.1)
    }
  }
  None
}

///|
pub fn OpenUiComponentValue::prop_or_null(
  self : OpenUiComponentValue,
  name : String,
) -> OpenUiValue {
  match self.prop(name) {
    Some(value) => value
    None => OpenUiValue::Null
  }
}

///|
pub fn OpenUiAction::name(self : OpenUiAction) -> String {
  match self {
    OpenUiAction::Set(_, _) => "Set"
    OpenUiAction::Reset(_) => "Reset"
    OpenUiAction::Run(_) => "Run"
    OpenUiAction::ToAssistant(_, _) => "ToAssistant"
    OpenUiAction::OpenUrl(_) => "OpenUrl"
    OpenUiAction::CopyToClipboard(_) => "CopyToClipboard"
    OpenUiAction::Custom(name, _) => name
  }
}

///|
pub fn OpenUiValue::as_array(self : OpenUiValue) -> Array[OpenUiValue]? {
  match self {
    OpenUiValue::Array(items) => Some(items)
    _ => None
  }
}

///|
pub fn OpenUiValue::as_string(self : OpenUiValue) -> String? {
  match self {
    OpenUiValue::String(value) => Some(value)
    _ => None
  }
}

///|
pub fn OpenUiValue::as_number(self : OpenUiValue) -> Double? {
  match self {
    OpenUiValue::Number(value) => Some(value)
    _ => None
  }
}

///|
pub fn OpenUiValue::as_component(self : OpenUiValue) -> OpenUiComponentValue? {
  match self {
    OpenUiValue::Component(component) => Some(component)
    _ => None
  }
}

///|
pub fn OpenUiValue::object_get(self : OpenUiValue, key : String) -> OpenUiValue {
  match self {
    OpenUiValue::Object(fields) =>
      match fields.get(key) {
        Some(value) => value
        None => OpenUiValue::Null
      }
    OpenUiValue::Component(component) => component.prop_or_null(key)
    _ => OpenUiValue::Null
  }
}
