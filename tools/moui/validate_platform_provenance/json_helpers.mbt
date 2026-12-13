///|
fn json_is_object(value : Json) -> Bool {
  match value {
    Json::Object(_) => true
    _ => false
  }
}

///|
fn json_is_object_like(value : Json) -> Bool {
  match value {
    Json::Object(_) | Json::Array(_) => true
    _ => false
  }
}

///|
fn json_fields(value : Json) -> Map[String, Json] {
  match value {
    Json::Object(fields) => fields
    _ => Map([])
  }
}

///|
fn json_field(value : Json, key : String) -> Json? {
  match value {
    Json::Object(fields) => fields.get(key)
    _ => None
  }
}

///|
fn json_nested_field(value : Json?, key : String) -> Json? {
  match value {
    Some(inner) => json_field(inner, key)
    None => None
  }
}

///|
fn json_string_field(value : Json, key : String) -> String? {
  match json_field(value, key) {
    Some(Json::String(text)) => Some(text)
    _ => None
  }
}

///|
fn json_string_value(value : Json?) -> String? {
  match value {
    Some(Json::String(text)) => Some(text)
    _ => None
  }
}

///|
fn json_array_field(value : Json, key : String) -> Array[Json] {
  match json_field(value, key) {
    Some(Json::Array(items)) => items
    _ => []
  }
}

///|
fn js_number_text(number : Double) -> String {
  if number.is_nan() {
    "NaN"
  } else if number == number.trunc() &&
    number >= -9_000_000_000_000_000.0 &&
    number <= 9_000_000_000_000_000.0 {
    number.to_int64().to_string()
  } else {
    number.to_string()
  }
}

///|
fn json_string_of(value : Json?) -> String {
  match value {
    None => "undefined"
    Some(Json::String(text)) => text
    Some(Json::Number(number, repr=_)) => js_number_text(number)
    Some(Json::True) => "true"
    Some(Json::False) => "false"
    Some(Json::Null) => "null"
    Some(Json::Array(items)) =>
      items.map(item => json_string_of(Some(item))).join(",")
    Some(Json::Object(_)) => "[object Object]"
  }
}

///|
fn json_string_or_empty(value : Json?) -> String {
  match value {
    None | Some(Json::Null) => ""
    _ => json_string_of(value)
  }
}

///|
fn json_found(value : Json?) -> String {
  match value {
    None | Some(Json::Null) => "<missing>"
    _ => json_string_of(value)
  }
}

///|
fn json_strict_equal(left : Json?, right : Json?) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(Json::String(a)), Some(Json::String(b))) => a == b
    (Some(Json::Number(a, repr=_)), Some(Json::Number(b, repr=_))) => a == b
    (Some(Json::True), Some(Json::True)) => true
    (Some(Json::False), Some(Json::False)) => true
    (Some(Json::Null), Some(Json::Null)) => true
    _ => false
  }
}

///|
fn is_non_empty_string(value : Json?) -> Bool {
  match value {
    Some(Json::String(text)) => text.trim().to_owned().length() > 0
    _ => false
  }
}

///|
fn is_string_value(value : Json?) -> Bool {
  match value {
    Some(Json::String(_)) => true
    _ => false
  }
}

///|
fn is_actionable_string_at_least(value : Json?, minimum_length : Int32) -> Bool {
  match value {
    Some(Json::String(text)) => {
      let trimmed = text.trim().to_owned()
      trimmed.length() >= minimum_length &&
      !actionable_placeholder_words().contains(trimmed.to_lower())
    }
    _ => false
  }
}

///|
fn is_actionable_string(value : Json?) -> Bool {
  is_actionable_string_at_least(value, 1)
}

///|
fn is_ascii_digit_text(text : String) -> Bool {
  if text.length() == 0 {
    return false
  }
  for ch in text {
    if !ch.is_ascii_digit() {
      return false
    }
  }
  true
}

///|
fn is_git_sha(text : String) -> Bool {
  if text.length() < 7 || text.length() > 40 {
    return false
  }
  for ch in text {
    if !(ch.is_ascii_digit() || (ch >= 'a' && ch <= 'f')) {
      return false
    }
  }
  true
}

///|
fn is_schema_one(value : Json) -> Bool {
  match json_field(value, "schemaVersion") {
    Some(Json::Number(number, repr=_)) => number == 1.0
    _ => false
  }
}
