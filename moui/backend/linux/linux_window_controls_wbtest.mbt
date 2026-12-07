///|
test "Linux publishes native operations but not unguaranteed decorations" {
  assert_eq(linux_window_control_capabilities(), {
    minimize: true,
    maximize: true,
    fullscreen: true,
    decorations: false,
  })
}
