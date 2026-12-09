///|
test "PowerStatus accepts null or 0..100 battery and tracks local inhibition" {
  assert_true(
    @services.PowerStatus::new(
      on_ac=true,
      battery_percent=None,
      sleep_inhibited=false,
    ).is_valid(),
  )
  assert_true(
    @services.PowerStatus::new(
      on_ac=false,
      battery_percent=Some(0),
      sleep_inhibited=true,
    ).is_valid(),
  )
  assert_true(
    @services.PowerStatus::new(
      on_ac=false,
      battery_percent=Some(100),
      sleep_inhibited=false,
    ).is_valid(),
  )
  assert_false(
    @services.PowerStatus::new(
      on_ac=false,
      battery_percent=Some(-1),
      sleep_inhibited=false,
    ).is_valid(),
  )
  assert_false(
    @services.PowerStatus::new(
      on_ac=false,
      battery_percent=Some(101),
      sleep_inhibited=false,
    ).is_valid(),
  )
}

///|
test "unavailable PowerServices keep typed unavailable tasks" {
  let services = @services.PowerServices::new()
  for task in [services.status(), services.set_sleep_inhibited(true)] {
    let result : Ref[@services.ServiceTaskResult[@services.PowerStatus]?] = Ref(
      None,
    )
    ignore(task.start(value => result.val = Some(value)))
    match result.val {
      Some(Failure(error)) => assert_eq(error.code, "unavailable")
      _ => fail("expected power management to be unavailable")
    }
  }
}

///|
test "PowerServices returns the updated local inhibition state" {
  let status = Ref(
    @services.PowerStatus::new(
      on_ac=true,
      battery_percent=Some(80),
      sleep_inhibited=false,
    ),
  )
  let services = @services.PowerServices::new(
    status=() => {
      @services.ServiceTask::succeed(key="test:power:status", value=status.val)
    },
    set_sleep_inhibited=inhibited => {
      let current = status.val
      status.val = @services.PowerStatus::new(
        on_ac=current.on_ac,
        battery_percent=current.battery_percent,
        sleep_inhibited=inhibited,
      )
      @services.ServiceTask::succeed(key="test:power:set", value=status.val)
    },
  )
  let observed : Array[@services.PowerStatus] = []
  ignore(
    services
    .status()
    .start(result => {
      match result {
        Success(value) => observed.push(value)
        _ => ()
      }
    }),
  )
  ignore(
    services
    .set_sleep_inhibited(true)
    .start(result => {
      match result {
        Success(value) => observed.push(value)
        _ => ()
      }
    }),
  )
  assert_eq(observed.length(), 2)
  assert_true(observed[1].sleep_inhibited)
  assert_eq(observed[1].battery_percent, Some(80))
}
