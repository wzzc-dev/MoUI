///|
test "Linux X11 publishes show and drops unguaranteed decorations" {
  assert_eq(linux_window_control_capabilities_for_x11(true), {
    minimize: true,
    maximize: true,
    show: true,
    fullscreen: true,
    decorations: false,
  })
}

///|
test "Linux Wayland does not claim show or decorations guarantees" {
  assert_eq(linux_window_control_capabilities_for_x11(false), {
    minimize: true,
    maximize: true,
    show: false,
    fullscreen: true,
    decorations: false,
  })
}
