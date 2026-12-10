///|
test "iso dates parse only as real calendar days" {
  assert_true(parse_iso_date("2026-12-10") is Some(_))
  assert_true(parse_iso_date("2024-02-29") is Some(_))
  assert_true(parse_iso_date("2026-02-29") is None)
  assert_true(parse_iso_date("2026-13-01") is None)
  assert_true(parse_iso_date("2026-00-10") is None)
  assert_true(parse_iso_date("2026-12-32") is None)
  assert_true(parse_iso_date("2026-1-01") is None)
  assert_true(parse_iso_date("2026/12/10") is None)
  assert_true(parse_iso_date("") is None)
}

///|
test "civil day arithmetic counts real days" {
  let epoch = days_from_civil(1970, 1, 1)
  assert_eq(epoch, 0)
  assert_eq(days_from_civil(1970, 1, 2) - epoch, 1)
  assert_eq(days_from_civil(2026, 12, 10) - days_from_civil(2026, 9, 11), 90)
}

///|
test "last reviewed reads the date and ignores the trailing note" {
  let text =
    #|# Plan: x
    #|
    #|- **Status**: active
    #|- **Last reviewed**: 2026-12-10 — re-read; no movement since 2026-08-04
    #|- **Goal**: y
  assert_eq(plan_last_reviewed_value(text), Some("2026-12-10"))
  assert_eq(plan_last_reviewed_value("- **Status**: active"), None)
  assert_eq(
    plan_last_reviewed_value("- **Last reviewed**: 2026-12"),
    Some("2026-12"),
  )
}

///|
fn plan_with_reviewed_date(date : String) -> String {
  "# Plan: x\n\n- **Status**: active\n- **Last reviewed**: " + date + "\n"
}

///|
test "freshness fails at the 90-day boundary and on missing or future dates" {
  let today = match parse_iso_date("2026-12-10") {
    Some(days) => days
    None => 0
  }
  assert_true(
    plan_freshness_failure(plan_with_reviewed_date("2026-09-11"), today) is None,
  )
  assert_true(
    plan_freshness_failure(plan_with_reviewed_date("2026-09-10"), today)
    is Some(_),
  )
  assert_true(
    plan_freshness_failure(plan_with_reviewed_date("2026-12-11"), today)
    is Some(_),
  )
  assert_true(
    plan_freshness_failure(plan_with_reviewed_date("not-a-date"), today)
    is Some(_),
  )
  assert_true(
    plan_freshness_failure("- **Status**: active\n- **Goal**: y\n", today)
    is Some(_),
  )
}
