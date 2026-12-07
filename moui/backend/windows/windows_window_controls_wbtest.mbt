///|
test "Windows publishes every implemented window-control operation" {
  assert_eq(
    windows_window_control_capabilities(),
    @services.WindowControlCapabilities::all(),
  )
}
