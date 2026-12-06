///|

///|
test "desktop route intake queues before ready and flushes once in order" {
  let routes = @app_services.RouteSource::new()
  let received : Array[String] = []
  let subscription = routes.subscription(map=event => {
    received.push(event.source + "|" + event.route())
    Some(event)
  })
  let dispose_subscription = subscription.runtime_sources()[0].start(_ => ())
  let intake = @services.DesktopRouteIntake::new(routes=Some(routes))
  assert_true(intake.submit_initial_args(["-psn_1", "", "/a"]).accepted == 1)
  assert_true(intake.submit_url("moui://open?x=1").accepted == 1)
  assert_true(intake.submit_file("/b").accepted == 1)
  assert_true(intake.pending_count() == 3)
  assert_true(intake.mark_ready() == 3)
  assert_true(intake.mark_ready() == 0)
  assert_true(intake.drain() == 0)
  assert_true(intake.pending_count() == 0)
  assert_true(
    received ==
    [
      "desktop-initial|/a", "desktop-open-url|moui://open?x=1", "desktop-open-file|/b",
    ],
  )
  match dispose_subscription {
    Some(cancel) => cancel()
    None => ()
  }
}

///|
test "desktop route intake ignores empty and flag-only initial arguments" {
  let routes = @app_services.RouteSource::new()
  let intake = @services.DesktopRouteIntake::new(routes=Some(routes))
  let report = intake.submit_initial_args(["", "--inspect", "-psn_1"])
  assert_true(report.accepted == 0)
  assert_true(report.ignored == 3)
  assert_true(intake.pending_count() == 0)
}

///|
test "desktop route intake drops the executable argv prefix" {
  let routes = @app_services.RouteSource::new()
  let received : Array[String] = []
  let subscription = routes.subscription(map=event => {
    received.push(event.route())
    Some(event)
  })
  let dispose_subscription = subscription.runtime_sources()[0].start(_ => ())
  let intake = @services.DesktopRouteIntake::new(routes=Some(routes))
  let launch_args = @services.desktop_process_launch_args([
    "/path/to/app", "/open", "-flag",
  ])
  assert_true(intake.submit_initial_args(launch_args).accepted == 1)
  assert_true(intake.mark_ready() == 1)
  assert_true(received == ["/open"])
  match dispose_subscription {
    Some(cancel) => cancel()
    None => ()
  }
}

///|
test "desktop route intake preserves repeated targets" {
  let routes = @app_services.RouteSource::new()
  let received : Array[String] = []
  let subscription = routes.subscription(map=event => {
    received.push(event.route())
    Some(event)
  })
  let dispose_subscription = subscription.runtime_sources()[0].start(_ => ())
  let intake = @services.DesktopRouteIntake::new(routes=Some(routes))
  ignore(intake.submit_file("/same"))
  ignore(intake.submit_file("/same"))
  assert_true(intake.mark_ready() == 2)
  assert_true(received == ["/same", "/same"])
  match dispose_subscription {
    Some(cancel) => cancel()
    None => ()
  }
}

///|
test "desktop route intake rejects malformed and oversized native payloads" {
  let routes = @app_services.RouteSource::new()
  let intake = @services.DesktopRouteIntake::new(
    routes=Some(routes),
    max_bytes=8,
  )
  let malformed = Bytes::from_array([b'\xff'])
  let report = intake.accept_native_event(1, malformed)
  assert_true(report.rejected == 1)
  assert_true(intake.pending_count() == 0)
  let oversized = Bytes::from_array([
    b'a', b'b', b'c', b'd', b'e', b'f', b'g', b'h', b'i',
  ])
  let report2 = intake.accept_native_event(2, oversized)
  assert_true(report2.rejected == 1)
  assert_true(intake.pending_count() == 0)
}

///|
test "desktop route intake decodes batched native payloads strictly" {
  let routes = @app_services.RouteSource::new()
  let received : Array[String] = []
  let subscription = routes.subscription(map=event => {
    received.push(event.source + "|" + event.route())
    Some(event)
  })
  let dispose_subscription = subscription.runtime_sources()[0].start(_ => ())
  let intake = @services.DesktopRouteIntake::new(routes=Some(routes))
  let batch = @services.encode_desktop_initial_targets(["first", "/second"])
  assert_true(intake.accept_native_event(0, batch).accepted == 2)
  assert_true(intake.mark_ready() == 2)
  assert_true(received == ["desktop-initial|first", "desktop-initial|/second"])
  match dispose_subscription {
    Some(cancel) => cancel()
    None => ()
  }
}

///|
test "desktop route intake rejects a malformed batch without partial publish" {
  let routes = @app_services.RouteSource::new()
  let received : Array[String] = []
  let subscription = routes.subscription(map=event => {
    received.push(event.route())
    Some(event)
  })
  let dispose_subscription = subscription.runtime_sources()[0].start(_ => ())
  let intake = @services.DesktopRouteIntake::new(routes=Some(routes))
  ignore(intake.mark_ready())
  let valid = @services.encode_desktop_initial_targets(["/first"])
  let bytes : Array[Byte] = []
  for index in 0..<valid.length() {
    bytes.push(valid[index])
  }
  // A valid first frame followed by a truncated second frame must fail closed.
  bytes.push(b'\x00')
  bytes.push(b'\x00')
  let report = intake.submit_wire_payload(Bytes::from_array(bytes))
  assert_true(report.accepted == 0)
  assert_true(report.rejected == 1)
  assert_true(received == [])
  match dispose_subscription {
    Some(cancel) => cancel()
    None => ()
  }
}

///|
test "desktop route intake dispose is idempotent and blocks late callbacks" {
  let routes = @app_services.RouteSource::new()
  let received : Array[String] = []
  let subscription = routes.subscription(map=event => {
    received.push(event.route())
    Some(event)
  })
  let dispose_subscription = subscription.runtime_sources()[0].start(_ => ())
  let intake = @services.DesktopRouteIntake::new(routes=Some(routes))
  ignore(intake.submit_file("/queued"))
  intake.dispose()
  intake.dispose()
  assert_true(intake.is_disposed())
  let report = intake.accept_native_event(2, @utf8.encode("/late", bom=false))
  assert_true(report.rejected == 1)
  assert_true(intake.mark_ready() == 0)
  assert_true(received == [])
  match dispose_subscription {
    Some(cancel) => cancel()
    None => ()
  }
}

///|
test "desktop route intake without a route source fails closed" {
  let intake = @services.DesktopRouteIntake::new()
  let report = intake.submit_url("moui://x")
  assert_true(report.rejected == 1)
  assert_true(report.diagnostic == "route source is not configured")
  assert_true(intake.pending_count() == 0)
}

///|
test "desktop route intake classifies initial URL-like arguments as routes" {
  let routes = @app_services.RouteSource::new()
  let received : Array[String] = []
  let subscription = routes.subscription(map=event => {
    received.push(event.source + "|" + event.route())
    Some(event)
  })
  let dispose_subscription = subscription.runtime_sources()[0].start(_ => ())
  let intake = @services.DesktopRouteIntake::new(routes=Some(routes))
  ignore(intake.submit_initial_args(["moui://item/1?tab=open", "C:\\file.txt"]))
  assert_true(intake.mark_ready() == 2)
  assert_true(
    received ==
    ["desktop-initial|moui://item/1?tab=open", "desktop-initial|C:\\file.txt"],
  )
  match dispose_subscription {
    Some(cancel) => cancel()
    None => ()
  }
}
