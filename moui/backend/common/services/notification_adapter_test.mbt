///|
test "app service adapter serializes notification actions and exposes event source" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let source = @app_services.NotificationEventSource::new()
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
    notification_events=Some(source),
  )
  assert_true(services.platform().notification_events() is Some(_))
  let notification = @app_services.NotificationRequest::new(
    id="build-finished",
    title="Build finished",
    body="Open the report",
    actions=[
      @app_services.NotificationAction::new(id="open", label="Open report"),
      @app_services.NotificationAction::new(id="dismiss", label="Dismiss"),
    ],
  )
  ignore(
    services.platform().notifications().notify(notification).start(_ => ()),
  )
  assert_eq(requests.length(), 1)
  assert_eq(requests[0].operation, "notification.send")
  assert_true(requests[0].payload.contains("\"actions\""))
  assert_true(requests[0].payload.contains("\"open\""))
  assert_true(requests[0].payload.contains("\"Open report\""))
}

///|
test "app service adapter fails closed on notification platform errors" {
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) =>
            PlatformChannel(
              match value.operation {
                "notification.send" =>
                  Error("notification.send payload is not valid JSON")
                _ => Unavailable("notification service is unavailable")
              },
            )
          _ => Unavailable("unexpected")
        }
      },
    ),
  )
  let results : Array[@app_services.ServiceTaskResult[Unit]] = []
  ignore(
    services
    .platform()
    .notifications()
    .notify(
      @app_services.NotificationRequest::new(id="ready", title="Ready", body=""),
    )
    .start(result => results.push(result)),
  )
  ignore(
    services
    .platform()
    .notifications()
    .cancel("ready")
    .start(result => results.push(result)),
  )
  match results {
    [Failure(parse_error), Failure(unavailable_error)] => {
      assert_eq(parse_error.code, "platform-error")
      assert_eq(unavailable_error.code, "unavailable")
    }
    _ => fail("expected two typed notification failures")
  }
}
