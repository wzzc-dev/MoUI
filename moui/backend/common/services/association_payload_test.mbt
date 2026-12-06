///|
test "association payload decoders validate registration shapes" {
  match
    @services.decode_protocol_registration_payload(
      "{\"scheme\":\"moui-p2a\",\"handler\":\"dev.example.demo\"}",
    ) {
    Ok(registration) => assert_eq(registration.scheme, "moui-p2a")
    Err(message) => fail("expected valid protocol payload: " + message)
  }
  match
    @services.decode_file_association_payload(
      "{\"extension\":\"md\",\"mimeType\":\"text/markdown\",\"handler\":\"dev.example.demo\"}",
    ) {
    Ok(association) => {
      assert_eq(association.extension, "md")
      assert_eq(association.mime_type, "text/markdown")
    }
    Err(message) => fail("expected valid file payload: " + message)
  }
  match
    @services.decode_file_association_payload(
      "{\"extension\":\"md\",\"mime_type\":\"text/markdown\",\"handler\":\"dev.example.demo\"}",
    ) {
    Ok(association) => assert_eq(association.mime_type, "text/markdown")
    Err(message) => fail("expected snake_case MIME field support: " + message)
  }
  for
    payload in [
      "{}", "{\"scheme\":\"Demo\",\"handler\":\"demo\"}", "{\"scheme\":\"demo\",\"handler\":\"\"}",
      "{",
    ] {
    match @services.decode_protocol_registration_payload(payload) {
      Err(message) => assert_true(message != "")
      Ok(_) => fail("expected invalid protocol payload rejection: " + payload)
    }
  }
  for
    payload in [
      "{\"extension\":\".md\",\"mimeType\":\"text/markdown\",\"handler\":\"demo\"}",
      "{\"extension\":\"md\",\"mimeType\":\"text\",\"handler\":\"demo\"}", "{\"extension\":\"md\",\"mimeType\":\"text/markdown\",\"handler\":\"\"}",
      "{}",
    ] {
    match @services.decode_file_association_payload(payload) {
      Err(message) => assert_true(message != "")
      Ok(_) => fail("expected invalid file payload rejection: " + payload)
    }
  }
  match @services.decode_association_unregister_payload("\"md\"") {
    Ok(value) => assert_eq(value, "md")
    Err(message) => fail("expected unregister string: " + message)
  }
  assert_true(@services.decode_association_unregister_payload("\"\"") is Err(_))
  assert_true(@services.decode_association_unregister_payload("{}") is Err(_))
}

///|
test "association handler must match the current platform or logical identity" {
  let identity = @app_services.AppIdentity::new(
    logical_id="dev.example.demo",
    macos_bundle_id=Some("dev.example.demo"),
    windows_aumid=Some("Example.Demo_1"),
    linux_desktop_id=Some("dev.example.demo"),
  )
  assert_true(
    @services.association_handler_matches_identity(
      Some(identity),
      @app_services.DesktopHostPlatform::Macos,
      "dev.example.demo",
    ),
  )
  assert_true(
    @services.association_handler_matches_identity(
      Some(identity),
      @app_services.DesktopHostPlatform::Windows,
      "Example.Demo_1",
    ),
  )
  assert_true(
    @services.association_handler_matches_identity(
      Some(identity),
      @app_services.DesktopHostPlatform::Linux,
      "dev.example.demo",
    ),
  )
  assert_false(
    @services.association_handler_matches_identity(
      Some(identity),
      @app_services.DesktopHostPlatform::Windows,
      "Other.App_1",
    ),
  )
  assert_false(
    @services.association_handler_matches_identity(
      None,
      @app_services.DesktopHostPlatform::Macos,
      "dev.example.demo",
    ),
  )
}
