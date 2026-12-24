///|
test "quit intent workflow projects lifecycle exit and event-loop exit once" {
  let lifecycle = workflow_test_lifecycle()
  let source = @services.QuitIntentSource::new()
  let exits = Ref(0)
  assert_true(
    @common.install_quit_intent_handler(Some(source), lifecycle, exit=() => {
      exits.val = exits.val + 1
    }),
  )
  assert_true(source.handler_installed())
  match source.request() {
    Queued => ()
    Unavailable(_) => fail("quit intent must queue after handler installation")
  }
  assert_eq(lifecycle.exit_intent(), None)
  assert_eq(exits.val, 0)
  assert_true(source.drain())
  assert_eq(lifecycle.exit_intent(), Some(0))
  assert_eq(exits.val, 1)
  assert_false(source.drain())
  assert_eq(exits.val, 1)
}

///|
test "quit intent workflow rejects a second host handler" {
  let lifecycle = workflow_test_lifecycle()
  let source = @services.QuitIntentSource::new()
  let exits = Ref(0)
  assert_true(
    @common.install_quit_intent_handler(Some(source), lifecycle, exit=() => {
      exits.val = exits.val + 1
    }),
  )
  let replacement = workflow_test_lifecycle()
  assert_false(
    @common.install_quit_intent_handler(Some(source), replacement, exit=() => {
      exits.val = exits.val + 100
    }),
  )
  assert_eq(replacement.exit_intent(), None)
  match source.request() {
    Queued => ()
    Unavailable(_) => fail("existing host handler must stay active")
  }
  assert_true(source.drain())
  assert_eq(lifecycle.exit_intent(), Some(0))
  assert_eq(exits.val, 1)
}

///|
test "quit intent workflow fails closed for missing and unhosted sources" {
  let missing_lifecycle = workflow_test_lifecycle()
  let missing_exits = Ref(0)
  assert_false(
    @common.install_quit_intent_handler(None, missing_lifecycle, exit=() => {
      missing_exits.val = missing_exits.val + 1
    }),
  )
  assert_eq(missing_lifecycle.exit_intent(), None)
  assert_eq(missing_exits.val, 0)

  let unhosted_lifecycle = workflow_test_lifecycle()
  let source = @services.QuitIntentSource::unavailable()
  let unhosted_exits = Ref(0)
  assert_false(
    @common.install_quit_intent_handler(Some(source), unhosted_lifecycle, exit=() => {
      unhosted_exits.val = unhosted_exits.val + 1
    }),
  )
  match source.request() {
    Queued => fail("unhosted quit intent must not queue")
    Unavailable(reason) =>
      assert_eq(reason, "quit intent is unavailable on this host")
  }
  assert_false(source.drain())
  assert_eq(unhosted_lifecycle.exit_intent(), None)
  assert_eq(unhosted_exits.val, 0)
}
