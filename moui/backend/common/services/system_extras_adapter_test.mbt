///|
fn extras_services(
  responses : Map[String, @backend_host.PlatformChannelResponse],
  requests : Array[@backend_host.PlatformChannelRequest],
) -> @app_services.AppServices {
  @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) => {
            requests.push(value)
            PlatformChannel(
              match responses.get(value.operation) {
                Some(response) => response
                None => Unavailable("unexpected request")
              },
            )
          }
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
}

///|
test "system-volume adapter routes stable operations and decodes state" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let responses : Map[String, @backend_host.PlatformChannelResponse] = Map([
    ("system-volume.get", Ok("{\"level_percent\":40,\"muted\":false}")),
    ("system-volume.set-level", Ok("{\"level_percent\":75,\"muted\":false}")),
    ("system-volume.set-muted", Ok("{\"level_percent\":75,\"muted\":true}")),
  ])
  let services = extras_services(responses, requests)
  let observed : Array[@app_services.SystemVolumeState] = []
  for
    task in [
      services.platform().system_volume().get(),
      services.platform().system_volume().set_level(75),
      services.platform().system_volume().set_muted(true),
    ] {
    ignore(
      task.start(result => {
        match result {
          Success(value) => observed.push(value)
          _ => ()
        }
      }),
    )
  }
  assert_eq(requests.length(), 3)
  assert_eq(requests[0].operation, "system-volume.get")
  assert_eq(requests[1].operation, "system-volume.set-level")
  assert_eq(requests[1].payload, "{\"level_percent\":75}")
  assert_eq(requests[2].operation, "system-volume.set-muted")
  assert_eq(requests[2].payload, "{\"muted\":true}")
  assert_eq(observed.length(), 3)
  assert_eq(observed[0].level_percent, 40)
  assert_eq(observed[1].level_percent, 75)
  assert_true(observed[2].muted)
}

///|
test "system-volume adapter rejects malformed native responses" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let responses : Map[String, @backend_host.PlatformChannelResponse] = Map([
    ("system-volume.get", Ok("{\"level_percent\":40}")),
  ])
  let services = extras_services(responses, requests)
  let result : Ref[
    @app_services.ServiceTaskResult[@app_services.SystemVolumeState]?,
  ] = Ref(None)
  ignore(
    services
    .platform()
    .system_volume()
    .get()
    .start(value => result.val = Some(value)),
  )
  match result.val {
    Some(Failure(error)) => assert_eq(error.code, "invalid-platform-response")
    _ => fail("expected a partial system-volume response to fail")
  }
}

///|
test "display adapter routes display.list and decodes a display array" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let responses : Map[String, @backend_host.PlatformChannelResponse] = Map([
    (
      "display.list",
      Ok(
        "{\"displays\":[{\"id\":\"DP-1\",\"name\":\"Primary\",\"is_primary\":true,\"width\":2560,\"height\":1440,\"scale_percent\":150,\"refresh_millihz\":165000,\"work_area\":{\"x\":-1920,\"y\":0,\"width\":2560,\"height\":1400}}]}",
      ),
    ),
  ])
  let services = extras_services(responses, requests)
  let result : Ref[
    @app_services.ServiceTaskResult[Array[@app_services.DisplayInfo]]?,
  ] = Ref(None)
  ignore(
    services
    .platform()
    .display_info()
    .list()
    .start(value => result.val = Some(value)),
  )
  assert_eq(requests.length(), 1)
  assert_eq(requests[0].operation, "display.list")
  assert_eq(requests[0].payload, "{}")
  match result.val {
    Some(Success(displays)) => {
      assert_eq(displays.length(), 1)
      assert_eq(displays[0].id, "DP-1")
      assert_eq(displays[0].work_area.x, -1920)
    }
    _ => fail("expected a successful display list")
  }
}

///|
test "power adapter routes status and inhibition and decodes state" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let responses : Map[String, @backend_host.PlatformChannelResponse] = Map([
    (
      "power.status",
      Ok("{\"on_ac\":false,\"battery_percent\":64,\"sleep_inhibited\":false}"),
    ),
    (
      "power.set-sleep-inhibited",
      Ok("{\"on_ac\":false,\"battery_percent\":64,\"sleep_inhibited\":true}"),
    ),
  ])
  let services = extras_services(responses, requests)
  let observed : Array[@app_services.PowerStatus] = []
  for
    task in [
      services.platform().power().status(),
      services.platform().power().set_sleep_inhibited(true),
    ] {
    ignore(
      task.start(result => {
        match result {
          Success(value) => observed.push(value)
          _ => ()
        }
      }),
    )
  }
  assert_eq(requests.length(), 2)
  assert_eq(requests[0].operation, "power.status")
  assert_eq(requests[1].operation, "power.set-sleep-inhibited")
  assert_eq(requests[1].payload, "{\"inhibited\":true}")
  assert_eq(observed.length(), 2)
  assert_eq(observed[0].battery_percent, Some(64))
  assert_true(observed[1].sleep_inhibited)
}

///|
test "power adapter preserves unavailable and invalid platform responses" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let responses : Map[String, @backend_host.PlatformChannelResponse] = Map([
    ("power.status", Unavailable("login1 is unavailable")),
    ("power.set-sleep-inhibited", Ok("{}")),
  ])
  let services = extras_services(responses, requests)
  let status : Ref[@app_services.ServiceTaskResult[@app_services.PowerStatus]?] = Ref(
    None,
  )
  ignore(
    services
    .platform()
    .power()
    .status()
    .start(value => status.val = Some(value)),
  )
  match status.val {
    Some(Failure(error)) => {
      assert_eq(error.code, "unavailable")
      assert_eq(error.message, "login1 is unavailable")
    }
    _ => fail("expected an unavailable power status")
  }
  let set : Ref[@app_services.ServiceTaskResult[@app_services.PowerStatus]?] = Ref(
    None,
  )
  ignore(
    services
    .platform()
    .power()
    .set_sleep_inhibited(true)
    .start(value => set.val = Some(value)),
  )
  match set.val {
    Some(Failure(error)) => assert_eq(error.code, "invalid-platform-response")
    _ => fail("expected an invalid power response to fail")
  }
}
