///|
fn test_display(id : String, primary : Bool) -> @services.DisplayInfo {
  @services.DisplayInfo::new(
    id~,
    name="Display " + id,
    is_primary=primary,
    width=2560,
    height=1440,
    scale_percent=150,
    refresh_millihz=165000,
    work_area=@services.DisplayRect::new(x=-1920, y=0, width=2560, height=1400),
  )
}

///|
test "DisplayInfo validates positive extents and unique non-empty ids" {
  let primary = test_display("DP-1", true)
  let secondary = test_display("DP-2", false)
  assert_true(primary.is_valid())
  assert_true(@services.DisplayInfo::list_is_valid([primary, secondary]))
  assert_false(@services.DisplayInfo::list_is_valid([]))
  assert_false(
    @services.DisplayInfo::list_is_valid([primary, test_display("DP-1", false)]),
  )
  assert_false(
    @services.DisplayInfo::new(
      id="",
      name="",
      is_primary=false,
      width=1920,
      height=1080,
      scale_percent=100,
      refresh_millihz=60000,
      work_area=@services.DisplayRect::new(x=0, y=0, width=1920, height=1080),
    ).is_valid(),
  )
  assert_false(
    @services.DisplayInfo::new(
      id="DP-3",
      name="Bad",
      is_primary=false,
      width=1920,
      height=1080,
      scale_percent=0,
      refresh_millihz=60000,
      work_area=@services.DisplayRect::new(x=0, y=0, width=1920, height=1080),
    ).is_valid(),
  )
  assert_false(
    @services.DisplayInfo::new(
      id="DP-4",
      name="Bad",
      is_primary=false,
      width=1920,
      height=1080,
      scale_percent=100,
      refresh_millihz=60000,
      work_area=@services.DisplayRect::new(x=0, y=0, width=0, height=1080),
    ).is_valid(),
  )
}

///|
test "unavailable DisplayInfoServices reports an unavailable list" {
  let result : Ref[@services.ServiceTaskResult[Array[@services.DisplayInfo]]?] = Ref(
    None,
  )
  ignore(
    @services.DisplayInfoServices::new()
    .list()
    .start(value => result.val = Some(value)),
  )
  match result.val {
    Some(Failure(error)) => assert_eq(error.code, "unavailable")
    _ => fail("expected display information to be unavailable")
  }
}

///|
test "DisplayInfoServices returns the injected list" {
  let services = @services.DisplayInfoServices::new(list=() => {
    @services.ServiceTask::succeed(key="test:display:list", value=[
      test_display("DP-1", true),
    ])
  })
  let observed : Array[@services.DisplayInfo] = []
  ignore(
    services
    .list()
    .start(result => {
      match result {
        Success(value) =>
          for display in value {
            observed.push(display)
          }
        _ => ()
      }
    }),
  )
  assert_eq(observed.length(), 1)
  assert_eq(observed[0].id, "DP-1")
  assert_true(observed[0].is_primary)
}
