///|
test "single instance options default to disabled policy" {
  let options = @services.SingleInstanceOptions::new()
  assert_false(options.enabled)
  assert_eq(options.key, "")
  assert_eq(@services.SingleInstanceOptions::disabled(), options)
}

///|
test "single instance options enable with an explicit key" {
  let options = @services.SingleInstanceOptions::enabled(key="dev.example.app")
  assert_true(options.enabled)
  assert_eq(options.key, "dev.example.app")
  assert_eq(
    options,
    @services.SingleInstanceOptions::new(enabled=true, key="dev.example.app"),
  )
}
