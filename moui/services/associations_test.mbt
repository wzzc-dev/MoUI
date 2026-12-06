///|
fn association_result(
  task : @services.ServiceTask[Unit],
) -> @services.ServiceTaskResult[Unit]? {
  let result : Ref[@services.ServiceTaskResult[Unit]?] = Ref(None)
  ignore(task.start(value => result.val = Some(value)))
  result.val
}

///|
test "protocol registration validation matches the platform contract" {
  for scheme in ["demo", "a", "demo+1.-x", "moui-p2a", "x1.y-z+2"] {
    assert_true(
      @services.ProtocolRegistration::new(scheme~, handler="dev.example.demo").is_valid(),
    )
  }
  for
    scheme in [
      "",
      "Demo",
      "1demo",
      "demo_scheme",
      "demo/scheme",
      "demo scheme",
      "a" + "a".repeat(64),
    ] {
    assert_false(
      @services.ProtocolRegistration::new(scheme~, handler="dev.example.demo").is_valid(),
    )
  }
  assert_false(
    @services.ProtocolRegistration::new(scheme="demo", handler="").is_valid(),
  )
  assert_false(
    @services.ProtocolRegistration::new(scheme="demo", handler="   ").is_valid(),
  )
}

///|
test "file association validation matches the platform contract" {
  for extension in ["md", "tar", "x_y+1-2", "MOUI", "a" + "b".repeat(31)] {
    assert_true(
      @services.FileAssociation::new(
        extension~,
        mime_type="text/markdown",
        handler="dev.example.demo",
      ).is_valid(),
    )
  }
  for extension in ["", ".md", "tar.gz", "md ", "m$d", "a" + "b".repeat(32)] {
    assert_false(
      @services.FileAssociation::new(
        extension~,
        mime_type="text/markdown",
        handler="dev.example.demo",
      ).is_valid(),
    )
  }
  for
    mime_type in [
      "text/markdown", "application/x-moui", "application/vnd.demo+json",
    ] {
    assert_true(
      @services.FileAssociation::new(
        extension="md",
        mime_type~,
        handler="dev.example.demo",
      ).is_valid(),
    )
  }
  for
    mime_type in [
      "", "text", "text/", "/markdown", "text/markdown/extra", "text/ markdown",
      "text/markdown ",
    ] {
    assert_false(
      @services.FileAssociation::new(
        extension="md",
        mime_type~,
        handler="dev.example.demo",
      ).is_valid(),
    )
  }
  assert_false(
    @services.FileAssociation::new(
      extension="md",
      mime_type="text/markdown",
      handler=" ",
    ).is_valid(),
  )
}

///|
test "association services reject invalid registrations before callbacks" {
  let calls : Array[String] = []
  let services = @services.AssociationServices::new(
    register_protocol=_ => {
      calls.push("protocol")
      @services.ServiceTask::succeed(key="test", value=())
    },
    register_file=_ => {
      calls.push("file")
      @services.ServiceTask::succeed(key="test", value=())
    },
  )
  let protocol = association_result(
    services.register_protocol(
      @services.ProtocolRegistration::new(scheme="Demo", handler="demo"),
    ),
  )
  let file = association_result(
    services.register_file(
      @services.FileAssociation::new(
        extension=".md",
        mime_type="text/markdown",
        handler="demo",
      ),
    ),
  )
  match protocol {
    Some(Failure(error)) =>
      assert_eq(error.code, "association-request-rejected")
    _ => fail("expected invalid protocol registration rejection")
  }
  match file {
    Some(Failure(error)) =>
      assert_eq(error.code, "association-request-rejected")
    _ => fail("expected invalid file association rejection")
  }
  assert_true(calls.is_empty())
}

///|
test "association services dispatch explicit unregister callbacks" {
  let calls : Array[String] = []
  let services = @services.AssociationServices::new(
    unregister_protocol=scheme => {
      calls.push("scheme:" + scheme)
      @services.ServiceTask::succeed(key="test", value=())
    },
    unregister_file=extension => {
      calls.push("file:" + extension)
      @services.ServiceTask::succeed(key="test", value=())
    },
  )
  assert_true(
    association_result(services.unregister_protocol("demo")) is Some(Success(_)),
  )
  assert_true(
    association_result(services.unregister_file("md")) is Some(Success(_)),
  )
  assert_eq(calls, ["scheme:demo", "file:md"])
  let invalid_protocol = association_result(
    services.unregister_protocol("Demo"),
  )
  let invalid_file = association_result(services.unregister_file(".md"))
  match (invalid_protocol, invalid_file) {
    (Some(Failure(protocol_error)), Some(Failure(file_error))) => {
      assert_eq(protocol_error.code, "association-request-rejected")
      assert_eq(file_error.code, "association-request-rejected")
    }
    _ => fail("expected invalid explicit unregistrations to be rejected")
  }
}

///|
test "association services preserve prefixed compatibility unregister" {
  let calls : Array[String] = []
  let services = @services.AssociationServices::new(unregister=value => {
    calls.push(value)
    @services.ServiceTask::succeed(key="test", value=())
  })
  assert_true(
    association_result(services.unregister("file:md")) is Some(Success(_)),
  )
  assert_true(
    association_result(services.unregister("scheme:demo")) is Some(Success(_)),
  )
  assert_eq(calls, ["file:md", "scheme:demo"])
  let unguarded = association_result(services.unregister("md"))
  match unguarded {
    Some(Failure(error)) => {
      assert_eq(error.code, "association-request-rejected")
      assert_true(error.message.contains("prefix"))
    }
    _ => fail("expected unprefixed compatibility removal to fail")
  }
}
