///|
fn system_info_read_service_result(
  response : @backend_host.PlatformChannelResponse,
) -> @app_services.ServiceTaskResult[@app_services.SystemInfo] {
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(_) => PlatformChannel(response)
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let result : Ref[@app_services.ServiceTaskResult[@app_services.SystemInfo]?] = Ref(
    None,
  )
  ignore(
    services
    .platform()
    .system_info()
    .read()
    .start(value => result.val = Some(value)),
  )
  match result.val {
    Some(value) => value
    None => abort("system-info read did not complete")
  }
}

///|
test "system-info adapter routes one typed operation and decodes success" {
  let requests : Array[@backend_host.PlatformChannelRequest] = []
  let services = @services.app_services(
    bridge=@backend_host.HostServiceBridge::new(
      capabilities=@backend_host.HostServiceCapabilities::none(),
      handle=request => {
        match request {
          PlatformChannel(value) => {
            requests.push(value)
            PlatformChannel(
              Ok(
                "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
              ),
            )
          }
          _ => Unavailable("unexpected request")
        }
      },
    ),
  )
  let result : Ref[@app_services.ServiceTaskResult[@app_services.SystemInfo]?] = Ref(
    None,
  )
  ignore(
    services
    .platform()
    .system_info()
    .read()
    .start(value => result.val = Some(value)),
  )
  assert_eq(requests.length(), 1)
  assert_eq(requests[0].channel, "moui.platform")
  assert_eq(requests[0].operation, "system-info.read")
  assert_eq(requests[0].payload, "{}")
  match result.val {
    Some(Success(info)) => {
      assert_eq(info.platform, @app_services.DesktopHostPlatform::Macos)
      assert_eq(info.os_name, "macOS")
      assert_eq(info.os_version, "26.3")
      assert_eq(info.architecture, "arm64")
      assert_eq(info.locale, "zh_CN")
    }
    _ => fail("expected a successful system-info read")
  }
}

///|
test "system-info adapter rejects malformed and partial responses" {
  let cases = [
    "", "not-json", "{}", "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\"}",
    "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":42,\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
    "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\",\"extra\":\"x\"}",
    "{\"platform\":\"linux\",\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
  ]
  for response in cases {
    match system_info_read_service_result(Ok(response)) {
      Failure(error) => assert_eq(error.code, "invalid-platform-response")
      _ => fail("expected an invalid system-info response to fail: " + response)
    }
  }
}

///|
test "system-info adapter preserves unavailable and platform errors" {
  match system_info_read_service_result(Unavailable("native query offline")) {
    Failure(error) => {
      assert_eq(error.code, "unavailable")
      assert_eq(error.message, "native query offline")
    }
    _ => fail("expected an unavailable system-info read to fail")
  }
  match system_info_read_service_result(Error("native query failed")) {
    Failure(error) => {
      assert_eq(error.code, "platform-error")
      assert_eq(error.message, "native query failed")
    }
    _ => fail("expected an error system-info read to fail")
  }
}
