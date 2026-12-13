///|
test "ISO dates accept only real calendar days" {
  assert_true(is_iso_date_string("2024-02-29"))
  assert_true(is_iso_date_string("2000-02-29"))
  assert_true(is_iso_date_string("0000-01-01"))
  assert_false(is_iso_date_string("1900-02-29"))
  assert_false(is_iso_date_string("2026-02-29"))
  assert_false(is_iso_date_string("2026-02-30"))
  assert_false(is_iso_date_string("2026-13-01"))
  assert_false(is_iso_date_string("2026-1-01"))
  assert_false(is_iso_date_string("2026-01-01T00:00:00Z"))
}

///|
test "ISO timestamps follow the JavaScript Date parse contract" {
  assert_true(is_iso_timestamp_string("2026-12-05T05:18:38Z"))
  assert_true(is_iso_timestamp_string("2026-12-05T05:18:38.123Z"))
  assert_true(is_iso_timestamp_string("2026-01-01T24:00:00Z"))
  assert_true(is_iso_timestamp_string("2026-02-30T00:00:00Z"))
  assert_false(is_iso_timestamp_string("2026-12-05T05:18:38.12Z"))
  assert_false(is_iso_timestamp_string("2026-12-05T05:18:38Z "))
  assert_false(is_iso_timestamp_string("2026-12-05T05:18:38+08:00"))
  assert_false(is_iso_timestamp_string("2026-01-01T24:00:01Z"))
  assert_false(is_iso_timestamp_string("2026-01-01T24:00:00.001Z"))
  assert_false(is_iso_timestamp_string("2026-01-01T23:60:00Z"))
}

///|
test "civil day arithmetic is stable around the epoch" {
  assert_eq(parse_iso_date_days("1970-01-01"), Some(0L))
  assert_eq(parse_iso_date_days("1970-01-02"), Some(1L))
  assert_eq(parse_iso_date_days("1969-12-31"), Some(-1L))
  assert_eq(parse_iso_date_days("2000-03-01"), Some(11017L))
}
