///|
fn linux_titlebar_atspi_test_plan_button(
  plan : LinuxTitlebarAtspiPlan,
  button : LinuxTitlebarButton,
) -> LinuxTitlebarAtspiNodePlan? {
  for node in plan.buttons {
    if node.action is Some(candidate) && candidate == button {
      return Some(node)
    }
  }
  None
}

///|
test "titlebar at-spi plan exposes stable IDs names roles and enabled state" {
  let plan = linux_titlebar_atspi_plan(400.0, 32.0, false).unwrap()
  assert_eq(plan.container.node_id, LINUX_TITLEBAR_ATSPI_CONTAINER_ID)
  assert_eq(plan.container.role, "panel")
  assert_eq(plan.container.name, "Window controls")
  assert_eq(plan.container.action, None)
  assert_eq(plan.container.children, [
    LINUX_TITLEBAR_ATSPI_CLOSE_ID,
    LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID,
    LINUX_TITLEBAR_ATSPI_MINIMIZE_ID,
  ])
  let close = linux_titlebar_atspi_test_plan_button(plan, Close).unwrap()
  let maximize = linux_titlebar_atspi_test_plan_button(plan, Maximize).unwrap()
  let minimize = linux_titlebar_atspi_test_plan_button(plan, Minimize).unwrap()
  assert_eq(close.node_id, LINUX_TITLEBAR_ATSPI_CLOSE_ID)
  assert_eq(maximize.node_id, LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID)
  assert_eq(minimize.node_id, LINUX_TITLEBAR_ATSPI_MINIMIZE_ID)
  assert_eq(close.name, "Close")
  assert_eq(maximize.name, "Maximize")
  assert_eq(minimize.name, "Minimize")
  assert_eq(close.role, "push button")
  assert_true(close.enabled)
  assert_true(maximize.enabled)
  assert_true(minimize.enabled)
  assert_eq(close.action, Some(Close))
  // The reserved range is clearly separated from ordinary small node IDs and
  // stays stable across calls and state changes.
  for
    id in [
      LINUX_TITLEBAR_ATSPI_CONTAINER_ID,
      LINUX_TITLEBAR_ATSPI_CLOSE_ID,
      LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID,
      LINUX_TITLEBAR_ATSPI_MINIMIZE_ID,
    ] {
    assert_true(linux_titlebar_atspi_reserved_id(id))
    assert_true(id > 18446744073709550000UL)
  }
  assert_false(linux_titlebar_atspi_reserved_id(42UL))
  assert_eq(linux_titlebar_atspi_button_for_id(close.node_id), Some(Close))
  assert_eq(
    linux_titlebar_atspi_button_for_id(maximize.node_id),
    Some(Maximize),
  )
  assert_eq(
    linux_titlebar_atspi_button_for_id(minimize.node_id),
    Some(Minimize),
  )
  assert_eq(linux_titlebar_atspi_button_for_id(plan.container.node_id), None)
}

///|
test "titlebar at-spi publish gate omits detached server-side and buttonless windows" {
  assert_true(
    linux_titlebar_atspi_window_plan(false, true, 400.0, 32.0, false) is None,
  )
  assert_true(
    linux_titlebar_atspi_window_plan(true, false, 400.0, 32.0, false) is None,
  )
  assert_true(
    linux_titlebar_atspi_window_plan(true, true, 400.0, 32.0, false) is Some(_),
  )
  let no_buttons : LinuxTitlebarSemanticsPolicy = {
    right_side: true,
    show_close: false,
    show_minimize: false,
    show_maximize: false,
    enabled: true,
  }
  assert_true(
    linux_titlebar_atspi_window_plan(
      true,
      true,
      400.0,
      32.0,
      false,
      semantics_policy=no_buttons,
    )
    is None,
  )
}

///|
test "titlebar at-spi frames match painted and clickable slot geometry" {
  let width = 400.0
  let height = 32.0
  let plan = linux_titlebar_atspi_plan(width, height, false).unwrap()
  let close = linux_titlebar_atspi_test_plan_button(plan, Close).unwrap()
  let maximize = linux_titlebar_atspi_test_plan_button(plan, Maximize).unwrap()
  let minimize = linux_titlebar_atspi_test_plan_button(plan, Minimize).unwrap()
  assert_eq(close.frame, linux_titlebar_button_slot_rect(width, height, 0))
  assert_eq(maximize.frame, linux_titlebar_button_slot_rect(width, height, 1))
  assert_eq(minimize.frame, linux_titlebar_button_slot_rect(width, height, 2))
  assert_eq(
    plan.container.frame,
    @core.Rect::new(x=0.0, y=0.0, width~, height=32.0),
  )
}

///|
test "titlebar at-spi maximize label follows maximize restore state" {
  let maximized = linux_titlebar_atspi_plan(400.0, 32.0, true).unwrap()
  let maximize = linux_titlebar_atspi_test_plan_button(maximized, Maximize).unwrap()
  assert_eq(maximize.name, "Restore")
  assert_eq(maximize.node_id, LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID)
  let restored = linux_titlebar_atspi_plan(400.0, 32.0, false).unwrap()
  let maximize = linux_titlebar_atspi_test_plan_button(restored, Maximize).unwrap()
  assert_eq(maximize.name, "Maximize")
  assert_eq(maximize.node_id, LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID)
}

///|
test "titlebar at-spi fingerprint tracks frame size and policy side" {
  let base = linux_titlebar_atspi_plan(400.0, 32.0, false).unwrap()
  let resized = linux_titlebar_atspi_plan(520.0, 32.0, false).unwrap()
  let left : LinuxTitlebarSemanticsPolicy = {
    ..LinuxTitlebarSemanticsPolicy::default(),
    right_side: false,
  }
  let flipped = linux_titlebar_atspi_plan(
    400.0,
    32.0,
    false,
    semantics_policy=left,
  ).unwrap()
  let maximized = linux_titlebar_atspi_plan(400.0, 32.0, true).unwrap()
  let base_fingerprint = linux_titlebar_atspi_plan_fingerprint(base)
  assert_true(
    base_fingerprint != linux_titlebar_atspi_plan_fingerprint(resized),
  )
  assert_true(
    base_fingerprint != linux_titlebar_atspi_plan_fingerprint(flipped),
  )
  assert_true(
    base_fingerprint != linux_titlebar_atspi_plan_fingerprint(maximized),
  )
}

///|
test "titlebar at-spi policy hides buttons and can disable controls" {
  let policy : LinuxTitlebarSemanticsPolicy = {
    ..LinuxTitlebarSemanticsPolicy::default(),
    show_maximize: false,
  }
  let plan = linux_titlebar_atspi_plan(
    400.0,
    32.0,
    false,
    semantics_policy=policy,
  ).unwrap()
  assert_true(linux_titlebar_atspi_test_plan_button(plan, Maximize) is None)
  assert_eq(plan.container.children, [
    LINUX_TITLEBAR_ATSPI_CLOSE_ID,
    LINUX_TITLEBAR_ATSPI_MINIMIZE_ID,
  ])
  let disabled : LinuxTitlebarSemanticsPolicy = {
    ..LinuxTitlebarSemanticsPolicy::default(),
    enabled: false,
  }
  let disabled_plan = linux_titlebar_atspi_plan(
    400.0,
    32.0,
    false,
    semantics_policy=disabled,
  ).unwrap()
  assert_false(disabled_plan.container.enabled)
  for button in disabled_plan.buttons {
    assert_false(button.enabled)
  }
  let no_buttons : LinuxTitlebarSemanticsPolicy = {
    right_side: true,
    show_close: false,
    show_minimize: false,
    show_maximize: false,
    enabled: true,
  }
  assert_true(
    linux_titlebar_atspi_plan(400.0, 32.0, false, semantics_policy=no_buttons)
    is None,
  )
}

///|
test "titlebar at-spi left-side policy moves frames without changing IDs" {
  let policy : LinuxTitlebarSemanticsPolicy = {
    ..LinuxTitlebarSemanticsPolicy::default(),
    right_side: false,
  }
  let plan = linux_titlebar_atspi_plan(
    400.0,
    32.0,
    false,
    semantics_policy=policy,
  ).unwrap()
  let close = linux_titlebar_atspi_test_plan_button(plan, Close).unwrap()
  let maximize = linux_titlebar_atspi_test_plan_button(plan, Maximize).unwrap()
  let minimize = linux_titlebar_atspi_test_plan_button(plan, Minimize).unwrap()
  // The left side anchors close to the left edge, then maximize, then
  // minimize, preserving the same slot size and gap.
  assert_eq(close.node_id, LINUX_TITLEBAR_ATSPI_CLOSE_ID)
  assert_true(close.frame.origin.x < maximize.frame.origin.x)
  assert_true(maximize.frame.origin.x < minimize.frame.origin.x)
  assert_eq(close.frame.origin.x, 8.0)
  assert_eq(close.frame.size.width, 28.0)
  assert_eq(close.frame.size.height, 32.0)
}

///|
test "titlebar at-spi tracks committed ID collisions across snapshots and deltas" {
  let full = linux_titlebar_atspi_reserved_committed_ids([
    1UL,
    LINUX_TITLEBAR_ATSPI_CLOSE_ID,
    18446744073709551399UL,
  ])
  assert_eq(full, [LINUX_TITLEBAR_ATSPI_CLOSE_ID, 18446744073709551399UL])
  let with_container = linux_titlebar_atspi_merge_reserved_committed_ids(
    full,
    [],
    [LINUX_TITLEBAR_ATSPI_CONTAINER_ID],
  )
  assert_true(with_container.contains(LINUX_TITLEBAR_ATSPI_CONTAINER_ID))
  let cleared = linux_titlebar_atspi_merge_reserved_committed_ids(
    with_container,
    [LINUX_TITLEBAR_ATSPI_CLOSE_ID],
    [],
  )
  assert_false(cleared.contains(LINUX_TITLEBAR_ATSPI_CLOSE_ID))
  assert_true(cleared.contains(LINUX_TITLEBAR_ATSPI_CONTAINER_ID))
  let resolved = linux_titlebar_atspi_merge_reserved_committed_ids(
    cleared,
    [LINUX_TITLEBAR_ATSPI_CONTAINER_ID, 18446744073709551399UL],
    [],
  )
  assert_eq(resolved.length(), 0)
}

///|
test "titlebar at-spi collision cleanup preserves committed nodes and relationships" {
  let cleanup = linux_titlebar_atspi_cleanup_plan([
    LINUX_TITLEBAR_ATSPI_CONTAINER_ID,
    LINUX_TITLEBAR_ATSPI_CLOSE_ID,
  ])
  assert_false(cleanup.unlink_container)
  assert_false(cleanup.remove_ids.contains(LINUX_TITLEBAR_ATSPI_CONTAINER_ID))
  assert_false(cleanup.remove_ids.contains(LINUX_TITLEBAR_ATSPI_CLOSE_ID))
  assert_true(cleanup.remove_ids.contains(LINUX_TITLEBAR_ATSPI_MINIMIZE_ID))
  assert_true(cleanup.remove_ids.contains(LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID))
  let unlinked = linux_titlebar_atspi_cleanup_plan([])
  assert_true(unlinked.unlink_container)
  assert_eq(unlinked.remove_ids.length(), 4)
}

///|
test "titlebar at-spi dispose cleanup removes every synthetic node" {
  let ids = linux_titlebar_atspi_cleanup_ids()
  assert_eq(ids.length(), 4)
  for
    id in [
      LINUX_TITLEBAR_ATSPI_CONTAINER_ID,
      LINUX_TITLEBAR_ATSPI_CLOSE_ID,
      LINUX_TITLEBAR_ATSPI_MAXIMIZE_ID,
      LINUX_TITLEBAR_ATSPI_MINIMIZE_ID,
    ] {
    assert_true(ids.contains(id))
  }
}

///|
test "titlebar at-spi AT-SPI payload routes each synthetic button to the pointer WindowRequest" {
  let generation = @core.SemanticsGeneration::new(7UL)
  let window_id = @host.WindowId::new(23)
  let decorations = LinuxClientDecorationState::new(active=true)
  let width = 400.0
  let height = 32.0
  for maximized in [false, true] {
    let plan = linux_titlebar_atspi_plan(width, height, maximized).unwrap()
    for node in plan.buttons {
      let button = node.action.unwrap()
      let point = @core.Point::new(
        x=node.frame.origin.x + node.frame.size.width / 2.0,
        y=node.frame.origin.y + node.frame.size.height / 2.0,
      )
      let pressed = linux_titlebar_pointer_action(
        decorations,
        width,
        point,
        @core.PointerPhase::Down,
        0,
        None,
      )
      let pointer_button = match pressed {
        Press(button) => button
        _ => fail("pointer press did not land on a titlebar button")
      }
      let activated = linux_titlebar_pointer_action(
        decorations,
        width,
        point,
        @core.PointerPhase::Up,
        0,
        Some(pointer_button),
      )
      let from_pointer = match activated {
        Activate(button) => button
        _ => fail("pointer release did not activate the titlebar button")
      }
      // This is the exact JSON shape the native GDBus Action.DoAction handler
      // queues for a real AT-SPI client.
      let payload = @utf8.encode(
        "{\"node_id\":\"\{node.node_id}\",\"generation\":\"\{generation.value()}\",\"kind\":\"activate\",\"value\":\"\"}",
        bom=false,
      )
      let request = linux_atspi_decode_action(payload).unwrap()
      let from_atspi = match linux_atspi_route_action(request, true) {
        Titlebar(button) => button
        _ => fail("synthetic AT-SPI action was not routed to titlebar chrome")
      }
      assert_eq(from_atspi, from_pointer)
      assert_eq(from_atspi, button)
      assert_eq(
        linux_titlebar_button_window_request(window_id, from_atspi, maximized).unwrap(),
        linux_titlebar_button_window_request(window_id, from_pointer, maximized).unwrap(),
      )
    }
  }
}

///|
test "titlebar at-spi router leaves ordinary runtime payloads on runtime semantics" {
  let payload = @utf8.encode(
    "{\"node_id\":\"42\",\"generation\":\"9\",\"kind\":\"activate\",\"value\":\"\"}",
    bom=false,
  )
  let request = linux_atspi_decode_action(payload).unwrap()
  match linux_atspi_route_action(request, true) {
    Runtime(routed) => {
      assert_eq(routed.target, ByNodeId(@core.SemanticsNodeId::new(42UL)))
      assert_eq(routed.action, Activate)
      assert_eq(routed.precondition, Latest)
    }
    _ =>
      fail("ordinary runtime action was diverted away from runtime semantics")
  }
}

///|
test "titlebar at-spi collision routes reserved runtime nodes normally" {
  let payload = @utf8.encode(
    "{\"node_id\":\"18446744073709551361\",\"generation\":\"9\",\"kind\":\"activate\",\"value\":\"\"}",
    bom=false,
  )
  let request = linux_atspi_decode_action(payload).unwrap()
  match linux_atspi_route_action(request, false) {
    Runtime(routed) => {
      assert_eq(
        routed.target,
        ByNodeId(@core.SemanticsNodeId::new(LINUX_TITLEBAR_ATSPI_CLOSE_ID)),
      )
      assert_eq(routed.action, Activate)
    }
    _ => fail("reserved runtime node was diverted to synthetic titlebar chrome")
  }
  match linux_atspi_route_action(request, true) {
    Titlebar(button) => assert_eq(button, Close)
    _ => fail("published synthetic titlebar action was not routed")
  }
}

///|
test "titlebar at-spi actions route through the pointer window request path" {
  let window_id = @host.WindowId::new(17)
  let decorations = LinuxClientDecorationState::new(active=true)
  let width = 400.0
  let height = 32.0
  for maximized in [false, true] {
    let plan = linux_titlebar_atspi_plan(width, height, maximized).unwrap()
    for node in plan.buttons {
      let button = node.action.unwrap()
      let point = @core.Point::new(
        x=node.frame.origin.x + node.frame.size.width / 2.0,
        y=node.frame.origin.y + node.frame.size.height / 2.0,
      )
      let pressed = linux_titlebar_pointer_action(
        decorations,
        width,
        point,
        @core.PointerPhase::Down,
        0,
        None,
      )
      let pointer_button = match pressed {
        Press(button) => button
        _ => fail("pointer press did not land on a titlebar button")
      }
      let activated = linux_titlebar_pointer_action(
        decorations,
        width,
        point,
        @core.PointerPhase::Up,
        0,
        Some(pointer_button),
      )
      let from_pointer = match activated {
        Activate(button) => button
        _ => fail("pointer release did not activate the titlebar button")
      }
      // AT-SPI DoAction only says "activate"; the node ID is the only button
      // identity the native side needs.
      let from_atspi = linux_titlebar_atspi_button_for_id(node.node_id).unwrap()
      assert_eq(from_atspi, from_pointer)
      assert_eq(from_atspi, button)
      assert_eq(
        linux_titlebar_button_window_request(window_id, from_atspi, maximized),
        linux_titlebar_button_window_request(window_id, from_pointer, maximized),
      )
      match
        linux_titlebar_button_window_request(window_id, from_atspi, maximized).unwrap() {
        CloseWindow(id) if button == Close => assert_eq(id, window_id)
        MinimizeWindow(id) if button == Minimize => assert_eq(id, window_id)
        MaximizeWindow(id) if button == Maximize && !maximized =>
          assert_eq(id, window_id)
        RestoreWindow(id) if button == Maximize && maximized =>
          assert_eq(id, window_id)
        _ => fail("unexpected titlebar WindowRequest")
      }
    }
  }
}
