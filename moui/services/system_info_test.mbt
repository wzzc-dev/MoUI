///|
fn system_info_macos() -> @services.SystemInfo {
  @services.SystemInfo::new(
    platform=@services.DesktopHostPlatform::Macos,
    os_name="macOS",
    os_version="26.3",
    architecture="arm64",
    locale="zh_CN",
  )
}

///|
test "SystemInfo validates every required field and platform product pair" {
  assert_true(system_info_macos().is_valid())
  assert_true(
    @services.SystemInfo::new(
      platform=@services.DesktopHostPlatform::Windows,
      os_name="Windows",
      os_version="10.0.22631",
      architecture="x86_64",
      locale="zh-CN",
    ).is_valid(),
  )
  assert_true(
    @services.SystemInfo::new(
      platform=@services.DesktopHostPlatform::Linux,
      os_name="Linux",
      os_version="6.8.0-45-generic",
      architecture="aarch64",
      locale="C.UTF-8",
    ).is_valid(),
  )
  let invalid = [
    @services.SystemInfo::new(
      platform=@services.DesktopHostPlatform::Macos,
      os_name="Windows",
      os_version="26.3",
      architecture="arm64",
      locale="zh_CN",
    ),
    @services.SystemInfo::new(
      platform=@services.DesktopHostPlatform::Macos,
      os_name="macOS",
      os_version="",
      architecture="arm64",
      locale="zh_CN",
    ),
    @services.SystemInfo::new(
      platform=@services.DesktopHostPlatform::Macos,
      os_name="macOS",
      os_version="26.3",
      architecture="   ",
      locale="zh_CN",
    ),
    @services.SystemInfo::new(
      platform=@services.DesktopHostPlatform::Macos,
      os_name="macOS",
      os_version="26.3",
      architecture="arm64",
      locale="",
    ),
  ]
  for info in invalid {
    assert_false(info.is_valid())
  }
}

///|
test "SystemInfo serializes exactly the five stable fields" {
  let json = (system_info_macos().to_json() : Json).stringify()
  assert_eq(
    json, "{\"platform\":\"macos\",\"os_name\":\"macOS\",\"os_version\":\"26.3\",\"architecture\":\"arm64\",\"locale\":\"zh_CN\"}",
  )
}

///|
test "SystemInfoServices defaults to an explicit unavailable task" {
  let result : Ref[@services.ServiceTaskResult[@services.SystemInfo]?] = Ref(
    None,
  )
  ignore(
    @services.SystemInfoServices::new()
    .read()
    .start(value => result.val = Some(value)),
  )
  match result.val {
    Some(Failure(error)) => {
      assert_eq(error.code, "unavailable")
      assert_eq(error.message, "system information is unavailable")
    }
    _ => fail("expected the default system-info service to be unavailable")
  }
}

///|
test "FakeAppServices exposes system info only after explicit setup" {
  let fake = @services.FakeAppServices::new()
  let unavailable : Ref[@services.ServiceTaskResult[@services.SystemInfo]?] = Ref(
    None,
  )
  ignore(
    fake
    .services()
    .platform()
    .system_info()
    .read()
    .start(value => unavailable.val = Some(value)),
  )
  match unavailable.val {
    Some(Failure(error)) => assert_eq(error.code, "unavailable")
    _ => fail("expected fake system info to be unavailable by default")
  }
  fake.set_system_info(system_info_macos())
  assert_eq(fake.system_info(), Some(system_info_macos()))
  let success : Ref[@services.ServiceTaskResult[@services.SystemInfo]?] = Ref(
    None,
  )
  ignore(
    fake
    .services()
    .platform()
    .system_info()
    .read()
    .start(value => success.val = Some(value)),
  )
  assert_eq(success.val, Some(Success(system_info_macos())))
}
