///|
test "FakeAppServices exposes deterministic volume display and power services" {
  let fake = @services.FakeAppServices::new()
  fake.set_system_volume(
    @services.SystemVolumeState::new(level_percent=35, muted=true),
  )
  fake.set_displays([
    @services.DisplayInfo::new(
      id="DP-1",
      name="Primary",
      is_primary=true,
      width=2560,
      height=1440,
      scale_percent=100,
      refresh_millihz=60000,
      work_area=@services.DisplayRect::new(x=0, y=0, width=2560, height=1440),
    ),
  ])
  fake.set_power_status(
    @services.PowerStatus::new(
      on_ac=false,
      battery_percent=Some(64),
      sleep_inhibited=false,
    ),
  )
  let services = fake.services().platform()
  let volumes : Array[@services.SystemVolumeState] = []
  let displays : Array[@services.DisplayInfo] = []
  let power : Array[@services.PowerStatus] = []
  ignore(
    services
    .system_volume()
    .get()
    .start(result => {
      match result {
        Success(value) => volumes.push(value)
        _ => ()
      }
    }),
  )
  ignore(
    services
    .system_volume()
    .set_level(80)
    .start(result => {
      match result {
        Success(value) => volumes.push(value)
        _ => ()
      }
    }),
  )
  ignore(
    services
    .display_info()
    .list()
    .start(result => {
      match result {
        Success(value) =>
          for display in value {
            displays.push(display)
          }
        _ => ()
      }
    }),
  )
  ignore(
    services
    .power()
    .status()
    .start(result => {
      match result {
        Success(value) => power.push(value)
        _ => ()
      }
    }),
  )
  ignore(
    services
    .power()
    .set_sleep_inhibited(true)
    .start(result => {
      match result {
        Success(value) => power.push(value)
        _ => ()
      }
    }),
  )
  assert_eq(volumes.length(), 2)
  assert_eq(volumes[0].level_percent, 35)
  assert_true(volumes[0].muted)
  assert_eq(volumes[1].level_percent, 80)
  assert_true(volumes[1].muted)
  assert_eq(displays.length(), 1)
  assert_eq(displays[0].id, "DP-1")
  assert_eq(power.length(), 2)
  assert_eq(power[0].battery_percent, Some(64))
  assert_true(power[1].sleep_inhibited)
  assert_false(power[1].on_ac)
}

///|
test "FakeAppServices rejects out-of-range volume levels" {
  let fake = @services.FakeAppServices::new()
  let result : Ref[@services.ServiceTaskResult[@services.SystemVolumeState]?] = Ref(
    None,
  )
  ignore(
    fake
    .services()
    .platform()
    .system_volume()
    .set_level(101)
    .start(value => result.val = Some(value)),
  )
  match result.val {
    Some(Failure(error)) => assert_eq(error.code, "invalid-request")
    _ => fail("expected an invalid system volume level to fail")
  }
}
