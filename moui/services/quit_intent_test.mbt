///|
test "hosted quit intent fails closed before the host installs a handler" {
  let source = @services.QuitIntentSource::new()
  assert_false(source.handler_installed())
  match source.request() {
    Queued => fail("quit intent must not queue before handler installation")
    Unavailable(reason) => assert_eq(reason, "quit handler is not installed")
  }
  assert_false(source.drain())
}

///|
test "installed quit intent coalesces requests into one host drain" {
  let source = @services.QuitIntentSource::new()
  let exits = Ref(0)
  assert_true(source.install_host_handler(() => exits.val = exits.val + 1))
  assert_true(source.handler_installed())
  assert_false(source.install_host_handler(() => exits.val = exits.val + 100))
  match source.request() {
    Queued => ()
    Unavailable(_) => fail("installed quit intent must queue")
  }
  match source.request() {
    Queued => ()
    Unavailable(_) => fail("installed quit intent must coalesce")
  }
  assert_eq(exits.val, 0)
  assert_true(source.drain())
  assert_eq(exits.val, 1)
  assert_false(source.drain())
  assert_eq(exits.val, 1)
  match source.request() {
    Queued => ()
    Unavailable(_) => fail("repeated quit intent after drain must queue")
  }
  assert_true(source.drain())
  assert_eq(exits.val, 2)
}

///|
test "unhosted quit intent rejects installation and requests" {
  let source = @services.QuitIntentSource::unavailable()
  assert_false(source.handler_installed())
  assert_false(source.install_host_handler(() => ()))
  match source.request() {
    Queued => fail("unhosted quit intent must not queue")
    Unavailable(reason) =>
      assert_eq(reason, "quit intent is unavailable on this host")
  }
  assert_false(source.drain())
}

///|
test "platform services default fails closed and exposes the injected source" {
  let defaults = @services.PlatformServices::new()
  match defaults.quit_intent().request() {
    Queued => fail("default quit intent must fail closed")
    Unavailable(reason) =>
      assert_eq(reason, "quit intent is unavailable on this host")
  }
  assert_false(defaults.quit_intent().drain())

  let source = @services.QuitIntentSource::new()
  let services = @services.PlatformServices::new(quit_intent=source)
  assert_false(services.quit_intent().handler_installed())
  let exits = Ref(0)
  assert_true(
    services.quit_intent().install_host_handler(() => exits.val = exits.val + 1),
  )
  assert_true(source.handler_installed())
  match services.quit_intent().request() {
    Queued => ()
    Unavailable(_) => fail("injected platform quit intent must queue")
  }
  assert_true(source.drain())
  assert_eq(exits.val, 1)
}
