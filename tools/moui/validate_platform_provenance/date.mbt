///|
fn is_leap_year(year : Int32) -> Bool {
  (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

///|
fn month_days(year : Int32, month : Int32) -> Int32 {
  match month {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if is_leap_year(year) { 29 } else { 28 }
    _ => 0
  }
}

///|
fn string_chars(text : String) -> Array[Char] {
  let chars : Array[Char] = []
  for ch in text {
    chars.push(ch)
  }
  chars
}

///|
fn digits_at(chars : Array[Char], start : Int32, count : Int32) -> Int32 {
  let zero = '0'.to_int()
  let mut value = 0
  let mut index = 0
  while index < count {
    value = value * 10 + (chars[start + index].to_int() - zero)
    index += 1
  }
  value
}

///|
fn digits_are_ascii(chars : Array[Char], start : Int32, count : Int32) -> Bool {
  let mut index = 0
  while index < count {
    if !chars[start + index].is_ascii_digit() {
      return false
    }
    index += 1
  }
  true
}

///|
fn days_from_civil(year : Int64, month : Int64, day : Int64) -> Int64 {
  let shifted_year = if month <= 2 { year - 1 } else { year }
  let era_base = if shifted_year >= 0 {
    shifted_year
  } else {
    shifted_year - 399
  }
  let era = era_base / 400
  let year_of_era = shifted_year - era * 400
  let shifted_month = if month > 2 { month - 3 } else { month + 9 }
  let day_of_year = (153L * shifted_month + 2L) / 5L + day - 1L
  let day_of_era = year_of_era * 365 +
    year_of_era / 4 -
    year_of_era / 100 +
    day_of_year
  era * 146097 + day_of_era - 719468
}

///|
fn parse_iso_date_days(value : String) -> Int64? {
  let chars = string_chars(value)
  if chars.length() != 10 || chars[4] != '-' || chars[7] != '-' {
    return None
  }
  if !digits_are_ascii(chars, 0, 4) ||
    !digits_are_ascii(chars, 5, 2) ||
    !digits_are_ascii(chars, 8, 2) {
    return None
  }
  let year = digits_at(chars, 0, 4)
  let month = digits_at(chars, 5, 2)
  let day = digits_at(chars, 8, 2)
  if month < 1 || month > 12 || day < 1 || day > month_days(year, month) {
    return None
  }
  Some(days_from_civil(year.to_int64(), month.to_int64(), day.to_int64()))
}

///|
fn is_iso_date_string(value : String) -> Bool {
  parse_iso_date_days(value) is Some(_)
}

///|
fn is_iso_date_value(value : Json?) -> Bool {
  match value {
    Some(Json::String(text)) => is_iso_date_string(text)
    _ => false
  }
}

///|
fn is_iso_timestamp_string(value : String) -> Bool {
  let chars = string_chars(value)
  let has_fraction = chars.length() == 24
  if chars.length() != 20 && !has_fraction {
    return false
  }
  if chars[4] != '-' ||
    chars[7] != '-' ||
    chars[10] != 'T' ||
    chars[13] != ':' ||
    chars[16] != ':' ||
    chars[chars.length() - 1] != 'Z' {
    return false
  }
  if has_fraction && chars[19] != '.' {
    return false
  }
  if !digits_are_ascii(chars, 0, 4) ||
    !digits_are_ascii(chars, 5, 2) ||
    !digits_are_ascii(chars, 8, 2) ||
    !digits_are_ascii(chars, 11, 2) ||
    !digits_are_ascii(chars, 14, 2) ||
    !digits_are_ascii(chars, 17, 2) {
    return false
  }
  if has_fraction && !digits_are_ascii(chars, 20, 3) {
    return false
  }
  let month = digits_at(chars, 5, 2)
  let day = digits_at(chars, 8, 2)
  let hour = digits_at(chars, 11, 2)
  let minute = digits_at(chars, 14, 2)
  let second = digits_at(chars, 17, 2)
  if month < 1 || month > 12 || day < 1 || day > 31 {
    return false
  }
  if hour > 23 {
    if hour != 24 || minute != 0 || second != 0 || has_fraction {
      return false
    }
  }
  if minute > 59 || second > 59 {
    return false
  }
  true
}

///|
fn is_iso_timestamp_value(value : Json?) -> Bool {
  match value {
    Some(Json::String(text)) => is_iso_timestamp_string(text)
    _ => false
  }
}

///|
fn current_epoch_day() -> Int64 {
  (@env.now() / 86_400_000UL).reinterpret_as_int64()
}
