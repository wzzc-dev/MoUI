///|
test "macOS publishes native operations but not unguaranteed decorations" {
  assert_eq(macos_window_control_capabilities(), {
    minimize: true,
    maximize: true,
    show: true,
    fullscreen: true,
    decorations: false,
  })
}
