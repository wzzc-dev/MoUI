///|
test "linux atspi uses native x11 focus instead of stale cached focus" {
  let active = linux_atspi_window_active(
    true,
    0,
    true,
  )
  assert_false(active)
}

///|
test "linux atspi accepts native x11 focus even when cache is stale" {
  let active = linux_atspi_window_active(
    true,
    1,
    false,
  )
  assert_true(active)
}

///|
test "linux atspi keeps wayland cached focus semantics" {
  let active = linux_atspi_window_active(
    false,
    1,
    false,
  )
  assert_false(active)
}
