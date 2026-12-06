///|
test "autostart status keys are stable" {
  assert_eq(@services.AutostartStatus::Enabled.key(), "enabled")
  assert_eq(@services.AutostartStatus::Disabled.key(), "disabled")
  assert_eq(
    @services.AutostartStatus::RequiresApproval.key(),
    "requires-approval",
  )
}

///|
test "default autostart service reports unavailable instead of disabled" {
  let services = @services.AutostartServices::new()
  let results : Array[@services.ServiceTaskResult[@services.AutostartStatus]] = []
  ignore(services.status().start(result => results.push(result)))
  ignore(services.set(false).start(result => results.push(result)))
  assert_eq(results.length(), 2)
  for result in results {
    match result {
      Failure(error) => {
        assert_eq(error.code, "unavailable")
        assert_true(error.message.contains("login autostart"))
      }
      _ => fail("expected unavailable autostart result")
    }
  }
}

///|
test "custom autostart service maps status and idempotent disable" {
  let enabled = Ref(false)
  let calls : Array[String] = []
  let services = @services.AutostartServices::new(
    status=() => {
      calls.push("status")
      @services.ServiceTask::succeed(
        key="test:autostart:status",
        value=if enabled.val { Enabled } else { Disabled },
      )
    },
    set=value => {
      calls.push("set:" + (if value { "true" } else { "false" }))
      enabled.val = value
      @services.ServiceTask::succeed(
        key="test:autostart:set",
        value=if value { Enabled } else { Disabled },
      )
    },
  )
  let results : Array[@services.ServiceTaskResult[@services.AutostartStatus]] = []
  ignore(services.set(true).start(result => results.push(result)))
  ignore(services.status().start(result => results.push(result)))
  ignore(services.set(false).start(result => results.push(result)))
  ignore(services.set(false).start(result => results.push(result)))
  assert_eq(results, [
    Success(Enabled),
    Success(Enabled),
    Success(Disabled),
    Success(Disabled),
  ])
  assert_eq(calls, ["set:true", "status", "set:false", "set:false"])
}

///|
test "fake autostart service exposes enabled state and call history" {
  let fake = @services.FakeAppServices::new()
  let results : Array[@services.ServiceTaskResult[@services.AutostartStatus]] = []
  ignore(
    fake
    .services()
    .platform()
    .autostart()
    .status()
    .start(result => results.push(result)),
  )
  ignore(
    fake
    .services()
    .platform()
    .autostart()
    .set(true)
    .start(result => results.push(result)),
  )
  assert_eq(results, [Success(Disabled), Success(Enabled)])
  assert_true(fake.autostart_enabled())
  assert_eq(fake.calls(), ["autostart:status", "autostart:set:true"])
}
