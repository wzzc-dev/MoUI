///|
/// Age limit for an active plan's `- **Last reviewed**: YYYY-MM-DD` field.
/// Stale plans are not special-cased: re-read the plan and restate the date,
/// or retire it into `docs/plans/done/INDEX.md` in the same change.
let plan_freshness_max_age_days : Int32 = 90

///|
let plan_reviewed_marker : String = "- **Last reviewed**:"

///|
fn is_leap_year(year : Int32) -> Bool {
  (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

///|
fn plan_month_days(year : Int32, month : Int32) -> Int32 {
  match month {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if is_leap_year(year) { 29 } else { 28 }
    _ => 0
  }
}

///|
/// Days since 1970-01-01 for a civil date (Howard Hinnant's algorithm), so two
/// dates compare without pulling a date library into the tool.
fn days_from_civil(year : Int32, month : Int32, day : Int32) -> Int32 {
  let shifted_year = if month <= 2 { year - 1 } else { year }
  let era_base = if shifted_year >= 0 {
    shifted_year
  } else {
    shifted_year - 399
  }
  let era = era_base / 400
  let year_of_era = shifted_year - era * 400
  let shifted_month = if month > 2 { month - 3 } else { month + 9 }
  let day_of_year = (153 * shifted_month + 2) / 5 + day - 1
  let day_of_era = year_of_era * 365 +
    year_of_era / 4 -
    year_of_era / 100 +
    day_of_year
  era * 146097 + day_of_era - 719468
}

///|
fn parse_iso_date(text : String) -> Int32? {
  if text.length() != 10 {
    return None
  }
  let chars : Array[Char] = []
  for ch in text {
    chars.push(ch)
  }
  if chars.length() != 10 {
    return None
  }
  if chars[4] != '-' || chars[7] != '-' {
    return None
  }
  let mut digits_ok = true
  let mut index = 0
  while index < 10 {
    if index != 4 && index != 7 && !chars[index].is_ascii_digit() {
      digits_ok = false
    }
    index += 1
  }
  if !digits_ok {
    return None
  }
  let zero = '0'.to_int()
  let year = (chars[0].to_int() - zero) * 1000 +
    (chars[1].to_int() - zero) * 100 +
    (chars[2].to_int() - zero) * 10 +
    (chars[3].to_int() - zero)
  let month = (chars[5].to_int() - zero) * 10 + (chars[6].to_int() - zero)
  let day = (chars[8].to_int() - zero) * 10 + (chars[9].to_int() - zero)
  if month < 1 || month > 12 {
    return None
  }
  if day < 1 || day > plan_month_days(year, month) {
    return None
  }
  Some(days_from_civil(year, month, day))
}

///|
fn plan_last_reviewed_value(text : String) -> String? {
  for line in text.split("\n") {
    let value = line.to_owned().trim().to_owned()
    match value.find(plan_reviewed_marker) {
      Some(0) => {
        let rest = value[plan_reviewed_marker.length():].trim().to_owned()
        if rest.length() >= 10 {
          return Some(rest[:10].to_owned())
        }
        return Some(rest)
      }
      _ => ()
    }
  }
  None
}

///|
fn plan_freshness_failure(text : String, today_days : Int32) -> String? {
  let value = match plan_last_reviewed_value(text) {
    Some(value) => value
    None =>
      return Some(
        "missing `" +
        plan_reviewed_marker +
        " YYYY-MM-DD`; add it when you review the plan",
      )
  }
  let days = match parse_iso_date(value) {
    Some(days) => days
    None =>
      return Some(
        "`Last reviewed` is not a valid YYYY-MM-DD date: '" + value + "'",
      )
  }
  let age = today_days - days
  if age < 0 {
    return Some("`Last reviewed` is in the future: " + value)
  }
  if age > plan_freshness_max_age_days {
    return Some(
      "`Last reviewed` is " +
      age.to_string() +
      " days old (limit " +
      plan_freshness_max_age_days.to_string() +
      "); re-read the plan and restate the date, or retire it into done/INDEX.md",
    )
  }
  None
}

///|
fn push_plan_freshness_checks(
  repo_root : String,
  today : String,
  failures : Array[String],
) -> Unit {
  let today_days = match parse_iso_date(today) {
    Some(days) => days
    None => {
      failures.push(
        "plan freshness: --today must be a valid YYYY-MM-DD date, got '" +
        today +
        "'",
      )
      return
    }
  }
  for file in plan_files(repo_root, "active", failures) {
    match read_repo_text(repo_root, "docs/plans/" + file) {
      Ok(text) =>
        match plan_freshness_failure(text, today_days) {
          Some(message) => failures.push("docs/plans/" + file + ": " + message)
          None => ()
        }
      Err(message) => failures.push(message)
    }
  }
}
