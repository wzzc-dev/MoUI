///|
test "SystemVolumeState accepts only a 0..100 level and preserves mute" {
  assert_true(
    @services.SystemVolumeState::new(level_percent=0, muted=true).is_valid(),
  )
  assert_true(
    @services.SystemVolumeState::new(level_percent=100, muted=false).is_valid(),
  )
  assert_false(
    @services.SystemVolumeState::new(level_percent=-1, muted=false).is_valid(),
  )
  assert_false(
    @services.SystemVolumeState::new(level_percent=101, muted=true).is_valid(),
  )
}

///|
test "unavailable SystemVolumeServices keep typed unavailable tasks" {
  let services = @services.SystemVolumeServices::new()
  for task in [services.get(), services.set_level(50), services.set_muted(true)] {
    let result : Ref[@services.ServiceTaskResult[@services.SystemVolumeState]?] = Ref(
      None,
    )
    ignore(task.start(value => result.val = Some(value)))
    match result.val {
      Some(Failure(error)) => assert_eq(error.code, "unavailable")
      _ => fail("expected system volume to be unavailable")
    }
  }
}

///|
test "SystemVolumeServices dispatch the injected get and setters" {
  let level = Ref(25)
  let muted = Ref(false)
  let services = @services.SystemVolumeServices::new(
    get=() => {
      @services.ServiceTask::succeed(
        key="test:get",
        value=@services.SystemVolumeState::new(
          level_percent=level.val,
          muted=muted.val,
        ),
      )
    },
    set_level=value => {
      level.val = value
      @services.ServiceTask::succeed(
        key="test:set-level",
        value=@services.SystemVolumeState::new(
          level_percent=level.val,
          muted=muted.val,
        ),
      )
    },
    set_muted=value => {
      muted.val = value
      @services.ServiceTask::succeed(
        key="test:set-muted",
        value=@services.SystemVolumeState::new(
          level_percent=level.val,
          muted=muted.val,
        ),
      )
    },
  )
  let observed : Array[@services.SystemVolumeState] = []
  ignore(
    services
    .get()
    .start(result => {
      match result {
        Success(value) => observed.push(value)
        _ => ()
      }
    }),
  )
  ignore(
    services
    .set_level(70)
    .start(result => {
      match result {
        Success(value) => observed.push(value)
        _ => ()
      }
    }),
  )
  ignore(
    services
    .set_muted(true)
    .start(result => {
      match result {
        Success(value) => observed.push(value)
        _ => ()
      }
    }),
  )
  assert_eq(observed.length(), 3)
  assert_eq(observed[1].level_percent, 70)
  assert_true(observed[2].muted)
}
