///|
fn window_state_test_ok(
  response : @backend_host.PlatformChannelResponse,
) -> String {
  match response {
    Ok(value) => value
    _ => abort("expected a successful window-state response")
  }
}

///|
test "window-state operation distinguishes missing and empty snapshots" {
  let store : Map[String, String] = Map([])
  let read = key => Ok(store.get(key))
  let write = (key, value) => {
    store[key] = value
    Ok(())
  }
  let remove = key => {
    ignore(store.remove(key))
    Ok(())
  }
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.read", "\"main\"", "com.example.app", read, write, remove,
      ),
    ),
    "null",
  )
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.write", "{\"windowId\":\"main\",\"snapshot\":\"\"}", "com.example.app",
        read, write, remove,
      ),
    ),
    "",
  )
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.read", "\"main\"", "com.example.app", read, write, remove,
      ),
    ),
    "\"\"",
  )
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.write", "{\"windowId\":\"main\",\"snapshot\":\"{\\\"x\\\":1}\"}",
        "com.example.app", read, write, remove,
      ),
    ),
    "",
  )
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.read", "\"main\"", "com.example.app", read, write, remove,
      ),
    ),
    "\"{\\\"x\\\":1}\"",
  )
}

///|
test "window-state operation removes idempotently and isolates app namespaces" {
  let store : Map[String, String] = Map([])
  let read = key => Ok(store.get(key))
  let write = (key, value) => {
    store[key] = value
    Ok(())
  }
  let remove = key => {
    ignore(store.remove(key))
    Ok(())
  }
  ignore(
    @services.dispatch_window_state_operation(
      "window-state.write", "{\"windowId\":\"main\",\"snapshot\":\"snapshot-a\"}",
      "com.example.a", read, write, remove,
    ),
  )
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.read", "\"main\"", "com.example.b", read, write, remove,
      ),
    ),
    "null",
  )
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.remove", "\"main\"", "com.example.a", read, write, remove,
      ),
    ),
    "",
  )
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.read", "\"main\"", "com.example.a", read, write, remove,
      ),
    ),
    "null",
  )
  assert_eq(
    window_state_test_ok(
      @services.dispatch_window_state_operation(
        "window-state.remove", "\"missing\"", "com.example.a", read, write, remove,
      ),
    ),
    "",
  )
}

///|
test "window-state operation fails closed before or through the store" {
  let store : Map[String, String] = Map([])
  let read = key => Ok(store.get(key))
  let write = (key, value) => {
    store[key] = value
    Ok(())
  }
  let remove = key => {
    ignore(store.remove(key))
    Ok(())
  }
  match
    @services.dispatch_window_state_operation(
      "window-state.write", "{}", "com.example.app", read, write, remove,
    ) {
    Error(message) => assert_true(message.contains("window-state.write"))
    _ => fail("expected an invalid write payload to fail")
  }
  assert_true(store.is_empty())
  match
    @services.dispatch_window_state_operation(
      "window-state.read",
      "\"main\"",
      "com.example.app",
      _key => Err("injected read failure"),
      write,
      remove,
    ) {
    Error(message) => assert_eq(message, "injected read failure")
    _ => fail("expected an injected read failure")
  }
  match
    @services.dispatch_window_state_operation(
      "window-state.write",
      "{\"windowId\":\"main\",\"snapshot\":\"x\"}",
      "com.example.app",
      read,
      (_key, _value) => Err("injected write failure"),
      remove,
    ) {
    Error(message) => assert_eq(message, "injected write failure")
    _ => fail("expected an injected write failure")
  }
  match
    @services.dispatch_window_state_operation(
      "window-state.remove",
      "\"main\"",
      "com.example.app",
      read,
      write,
      _key => Err("injected remove failure"),
    ) {
    Error(message) => assert_eq(message, "injected remove failure")
    _ => fail("expected an injected remove failure")
  }
  match
    @services.dispatch_window_state_operation(
      "window-state.unknown", "\"main\"", "com.example.app", read, write, remove,
    ) {
    Unavailable(message) => assert_true(message.contains("not implemented"))
    _ => fail("expected an unknown window-state operation to be unavailable")
  }
}

///|
test "window-state operation rejects payload key failures without storage" {
  let called = Ref(false)
  let read = _key => {
    called.val = true
    Ok(None)
  }
  let write = (_key, _value) => {
    called.val = true
    Ok(())
  }
  let remove = _key => {
    called.val = true
    Ok(())
  }
  match
    @services.dispatch_window_state_operation(
      "window-state.read", "\" \"", "com.example.app", read, write, remove,
    ) {
    Error(message) => assert_true(message.contains("window-state.read"))
    _ => fail("expected a whitespace window id to fail")
  }
  match
    @services.dispatch_window_state_operation(
      "window-state.read", "\"main\"", "", read, write, remove,
    ) {
    Error(message) => assert_true(message.contains("stable id"))
    _ => fail("expected an empty stable id to fail")
  }
  assert_false(called.val)
}
