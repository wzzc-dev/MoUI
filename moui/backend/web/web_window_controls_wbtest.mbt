///|
test "Web publishes fullscreen only and does not claim show" {
  assert_eq(web_window_control_capabilities(), {
    minimize: false,
    maximize: false,
    show: false,
    fullscreen: true,
    decorations: false,
  })
}
