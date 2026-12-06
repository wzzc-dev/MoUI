///|
test "app association adapter routes five platform operations" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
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
  )
  let associations = services.platform().associations()
  let results : Array[@app_services.ServiceTaskResult[Unit]] = []
  ignore(
    associations
    .register_protocol(
      @app_services.ProtocolRegistration::new(
        scheme="moui-p2a",
        handler="dev.example.demo",
      ),
    )
    .start(result => results.push(result)),
  )
  ignore(
    associations
    .register_file(
      @app_services.FileAssociation::new(
        extension="md",
        mime_type="text/markdown",
        handler="dev.example.demo",
      ),
    )
    .start(result => results.push(result)),
  )
  ignore(
    associations
    .unregister_protocol("moui-p2a")
    .start(result => results.push(result)),
  )
  ignore(
    associations.unregister_file("md").start(result => results.push(result)),
  )
  ignore(
    associations.unregister("file:md").start(result => results.push(result)),
  )
  assert_eq(results, [
    Success(()),
    Success(()),
    Success(()),
    Success(()),
    Success(()),
  ])
  assert_eq(requests.length(), 5)
  assert_eq(requests[0].operation, "association.protocol.register")
  assert_true(requests[0].payload.contains("moui-p2a"))
  assert_true(requests[0].payload.contains("dev.example.demo"))
  assert_eq(requests[1].operation, "association.file.register")
  assert_true(requests[1].payload.contains("text/markdown"))
  assert_true(
    requests[1].payload.contains("\"mime_type\"") ||
    requests[1].payload.contains("\"mimeType\""),
  )
  assert_eq(requests[2].operation, "association.protocol.unregister")
  assert_eq(requests[2].payload, "\"moui-p2a\"")
  assert_eq(requests[3].operation, "association.file.unregister")
  assert_eq(requests[3].payload, "\"md\"")
  assert_eq(requests[4].operation, "association.remove")
  assert_eq(requests[4].payload, "\"file:md\"")
}

///|
test "app association adapter maps platform Error and Unavailable responses" {
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) =>
            if value.operation == "association.file.register" {
              PlatformChannel(
                Error("association request rejected: handler mismatch"),
              )
            } else {
              PlatformChannel(Unavailable("association backend is unavailable"))
            }
          _ => Unavailable("unexpected")
        }
      },
    ),
  )
  let results : Array[@app_services.ServiceTaskResult[Unit]] = []
  ignore(
    services
    .platform()
    .associations()
    .register_file(
      @app_services.FileAssociation::new(
        extension="md",
        mime_type="text/markdown",
        handler="dev.example.demo",
      ),
    )
    .start(result => results.push(result)),
  )
  ignore(
    services
    .platform()
    .associations()
    .unregister_protocol("moui-p2a")
    .start(result => results.push(result)),
  )
  match results {
    [Failure(error), Failure(error2)] => {
      assert_eq(error.code, "platform-error")
      assert_true(error.message.contains("handler mismatch"))
      assert_eq(error2.code, "unavailable")
      assert_true(error2.message.contains("unavailable"))
    }
    _ => fail("expected association Error and Unavailable mappings")
  }
}
