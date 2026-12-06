///|
test "app service adapter sends tray actions and icon and exposes tray events" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let tray_events = @app_services.TrayEventSource::new()
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) => {
            requests.push(value)
            PlatformChannel(Ok(""))
          }
          _ => Unavailable("unexpected")
        }
      },
    ),
    tray_events=Some(tray_events),
  )
  let item = @app_services.TrayItem::new(
    id="tray",
    label="MoUI",
    tooltip="Status",
    actions=[
      @app_services.TrayAction::new(id="open", label="Open"),
      @app_services.TrayAction::new(id="quit", label="Quit"),
    ],
    icon=Some("/tmp/moui.png"),
  )
  ignore(services.platform().tray().set(item).start(_ => ()))
  ignore(services.platform().tray().remove("tray").start(_ => ()))
  assert_eq(requests.length(), 2)
  assert_eq(requests[0].operation, "tray.set")
  assert_true(requests[0].payload.contains("\"actions\""))
  assert_true(requests[0].payload.contains("\"open\""))
  assert_true(requests[0].payload.contains("\"icon\""))
  assert_true(requests[0].payload.contains("/tmp/moui.png"))
  assert_eq(requests[1].operation, "tray.remove")
  assert_eq(requests[1].payload, "\"tray\"")
  let events : Array[@app_services.TrayEvent] = []
  match services.platform().tray_events() {
    Some(source) => {
      let subscription = source.subscription(map=event => event)
      ignore(
        subscription.runtime_sources()[0].start(event => events.push(event)),
      )
    }
    None => fail("expected tray event source")
  }
  let event = @app_services.TrayEvent::new(
    id="tray",
    kind=@app_services.TrayEventKind::Action,
    action_id=Some("open"),
  )
  assert_eq(tray_events.publish(event), 1)
  assert_eq(events, [event])
}
