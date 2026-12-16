///|
fn test_json(text : String) -> Json {
  @json.parse(text) catch {
    _ => Json::null()
  }
}

///|
fn valid_passed_record() -> Json {
  test_json(
    "{\"sourceBuild\":{\"status\":\"passed\",\"verifiedOn\":\"2026-12-01\",\"evidence\":\"build evidence\"},\"rendererL2\":{\"status\":\"passed\",\"presenterRoute\":\"skia-hybrid\",\"surfaceRoute\":\"metal-gpu\"},\"runtimeL3\":{\"status\":\"passed\",\"evidence\":\"runtime evidence\"},\"evidenceProvenance\":{\"kind\":\"matching-host-artifact\",\"status\":\"passed\",\"host\":\"runner host\",\"artifact\":\"artifacts/run\",\"verifiedOn\":\"2026-12-01\"}}",
  )
}

///|
fn valid_physical_device() -> Json {
  test_json(
    "{\"physicalDevice\":{\"status\":\"passed\",\"deviceKind\":\"physical\",\"deviceIdentity\":{\"id\":\"00008150-001E43AE2688401C\",\"name\":\"test phone\",\"model\":\"iPhone Air\",\"serial\":\"DN7XGTDWMH\",\"state\":\"connected\"},\"os\":\"26.3.1\",\"transport\":\"coredevice\",\"observedAt\":\"2026-12-05T05:18:38Z\",\"firstFrameMarkers\":[\"stability:first_frame=ok\"],\"presenterRoute\":\"cpu-blit-calayer\",\"surfaceRoute\":\"calayer\",\"artifact\":\"artifacts/ios/physical-device-evidence/\",\"runProvenance\":\"local devicectl run recorded by the harness\",\"command\":\"xcrun devicectl device process launch --device test --console\",\"reason\":\"A physical iPhone run produced a passed first-frame marker and verified routes.\"}}",
  )
}

///|
fn policy_for(evidence_required : String) -> EvidenceAgePolicy {
  match evidence_age_policy(evidence_required) {
    Ok(policy) => policy
    Err(message) => abort(message)
  }
}

///|
test "passed provenance accepts a matching artifact" {
  let errors : Array[String] = []
  validate_provenance(
    valid_passed_record(),
    "checks/platforms/macos.json",
    errors,
  )
  assert_eq(errors.length(), 0)
}

///|
test "passed facts require provenance" {
  let record = test_json(
    "{\"sourceBuild\":{\"status\":\"passed\"},\"rendererL2\":{\"status\":\"partial\"},\"runtimeL3\":{\"status\":\"failed\"}}",
  )
  let errors : Array[String] = []
  validate_provenance(record, "checks/platforms/macos.json", errors)
  assert_true(
    errors[0].contains(
      "a passed platform fact requires evidenceProvenance with a date and artifact",
    ),
  )
}

///|
test "staleness rejects old and future evidence" {
  let stale = test_json(
    "{\"sourceBuild\":{\"status\":\"passed\"},\"rendererL2\":{\"status\":\"partial\"},\"runtimeL3\":{\"status\":\"failed\"},\"evidenceProvenance\":{\"kind\":\"matching-host-artifact\",\"status\":\"passed\",\"host\":\"host\",\"artifact\":\"a\",\"verifiedOn\":\"2020-01-01\"}}",
  )
  let stale_errors : Array[String] = []
  validate_staleness(
    stale,
    "checks/platforms/macos.json",
    policy_for("L3"),
    stale_errors,
  )
  assert_true(stale_errors[0].contains("evidence is stale"))
  let future = test_json(
    "{\"sourceBuild\":{\"status\":\"passed\"},\"rendererL2\":{\"status\":\"partial\"},\"runtimeL3\":{\"status\":\"failed\"},\"evidenceProvenance\":{\"kind\":\"matching-host-artifact\",\"status\":\"passed\",\"host\":\"host\",\"artifact\":\"a\",\"verifiedOn\":\"2999-01-01\"}}",
  )
  let future_errors : Array[String] = []
  validate_staleness(
    future,
    "checks/platforms/macos.json",
    policy_for("L3"),
    future_errors,
  )
  assert_true(future_errors[0].contains("is in the future"))
}

///|
test "matrix evidence levels select explicit bounded age windows" {
  assert_eq(policy_for("matching-device L3").max_age_days, 180L)
  assert_eq(policy_for("matching-client L3").max_age_days, 180L)
  assert_eq(policy_for("L3").max_age_days, 45L)
  assert_eq(policy_for("L2+first-frame").max_age_days, 45L)
  assert_eq(policy_for("L0-L2").max_age_days, 45L)
  match evidence_age_policy("matching-device L2") {
    Err(message) =>
      assert_true(message.contains("unsupported evidenceRequired"))
    Ok(_) => fail("unknown evidence levels must not receive an age window")
  }
}

///|
test "device-bound evidence passes at 46 days and fails at 181 days" {
  let base = match parse_iso_date_days("2026-12-01") {
    Some(day) => day
    None => fail("test date must be valid")
  }
  let policy = policy_for("matching-device L3")
  let fresh_errors : Array[String] = []
  validate_evidence_age(
    Some("2026-12-01"),
    base + 46L,
    "checks/platforms/harmonyos.json",
    policy,
    fresh_errors,
  )
  assert_eq(fresh_errors.length(), 0)
  let stale_errors : Array[String] = []
  validate_evidence_age(
    Some("2026-12-01"),
    base + 181L,
    "checks/platforms/harmonyos.json",
    policy,
    stale_errors,
  )
  assert_true(stale_errors[0].contains("max 180 days for matching-device L3"))
}

///|
test "desktop evidence at 46 days fails the 45-day window" {
  let base = match parse_iso_date_days("2026-12-01") {
    Some(day) => day
    None => fail("test date must be valid")
  }
  let errors : Array[String] = []
  validate_evidence_age(
    Some("2026-12-01"),
    base + 46L,
    "checks/platforms/windows.json",
    policy_for("L3"),
    errors,
  )
  assert_true(errors[0].contains("max 45 days for L3"))
}

///|
test "a later failed attempt cannot keep runtimeL3 passed" {
  let record = test_json(
    "{\"runtimeL3\":{\"status\":\"passed\"},\"evidenceProvenance\":{\"kind\":\"matching-host-artifact\",\"status\":\"passed\",\"host\":\"host\",\"artifact\":\"a\",\"verifiedOn\":\"2026-12-01\"},\"latestAttempt\":{\"kind\":\"github-actions\",\"status\":\"failed\",\"workflow\":\"MoUI Windows Platform Evidence\",\"runId\":\"46802938367\",\"artifact\":\"moui-windows-platform-evidence\",\"url\":\"https://github.com/wzzc-dev/MoUI/actions/runs/46802938367\",\"headSha\":\"da5fc84ad\",\"verifiedOn\":\"2026-12-02\"}}",
  )
  let errors : Array[String] = []
  validate_latest_attempt(record, "checks/platforms/windows.json", errors)
  assert_true(errors.any(message => message.contains("runtimeL3=passed")))
}

///|
test "a passed physical device accepts real online evidence" {
  let errors : Array[String] = []
  validate_physical_device(
    valid_physical_device(),
    "ios",
    "checks/platforms/ios.json",
    errors,
  )
  assert_eq(errors.length(), 0)
}

///|
test "emulator evidence cannot satisfy the physical boundary" {
  let record = test_json(
    "{\"physicalDevice\":{\"status\":\"passed\",\"deviceKind\":\"emulator\",\"deviceIdentity\":{\"id\":\"x\",\"name\":\"x\",\"model\":\"x\",\"serial\":\"x\",\"state\":\"booted\"},\"os\":\"26.3.1\",\"transport\":\"coredevice\",\"observedAt\":\"2026-12-05T05:18:38Z\",\"firstFrameMarkers\":[\"stability:first_frame=ok\"],\"presenterRoute\":\"cpu-blit-calayer\",\"surfaceRoute\":\"calayer\",\"artifact\":\"a\",\"runProvenance\":\"local run recorded by the harness\",\"command\":\"c\",\"reason\":\"An emulator run produced a passed first-frame marker and verified routes.\"}}",
  )
  let errors : Array[String] = []
  validate_physical_device(record, "ios", "checks/platforms/ios.json", errors)
  assert_true(errors.any(message => message.contains("deviceKind=physical")))
  assert_true(
    errors.any(message => {
      message.contains("cannot satisfy the physical-device boundary")
    }),
  )
}

///|
test "offline physical evidence cannot be passed" {
  let record = test_json(
    "{\"physicalDevice\":{\"status\":\"passed\",\"deviceKind\":\"physical\",\"deviceIdentity\":{\"id\":\"x\",\"name\":\"x\",\"model\":\"x\",\"serial\":\"x\",\"state\":\"unavailable\"},\"os\":\"26.3.1\",\"transport\":\"coredevice\",\"observedAt\":\"2026-12-05T05:18:38Z\",\"firstFrameMarkers\":[\"stability:first_frame=ok\"],\"presenterRoute\":\"cpu-blit-calayer\",\"surfaceRoute\":\"calayer\",\"artifact\":\"a\",\"runProvenance\":\"local run recorded by the harness\",\"command\":\"c\",\"reason\":\"A physical run produced a passed first-frame marker and verified routes here.\"}}",
  )
  let errors : Array[String] = []
  validate_physical_device(record, "ios", "checks/platforms/ios.json", errors)
  assert_true(errors.any(message => message.contains("state must be online")))
}

///|
test "blocked physical evidence requires command and actionable reason" {
  let record = test_json(
    "{\"physicalDevice\":{\"status\":\"blocked\",\"deviceKind\":\"unknown\",\"deviceIdentity\":null,\"os\":\"unknown\",\"transport\":\"adb\",\"observedAt\":\"2026-12-06T13:25:34Z\",\"firstFrameMarkers\":[],\"presenterRoute\":\"unverified\",\"surfaceRoute\":\"unverified\",\"artifact\":\"\",\"runProvenance\":\"blocked\",\"command\":\"\",\"reason\":\"unknown\"}}",
  )
  let errors : Array[String] = []
  validate_physical_device(
    record, "android", "checks/platforms/android.json", errors,
  )
  assert_true(
    errors.any(message => {
      message.contains("physicalDevice.command must not be empty")
    }),
  )
  assert_true(errors.any(message => message.contains("reason must explain")))
}

///|
test "CLI parsing matches the wrapper contract" {
  match parse_cli(["--help"]) {
    CliAction::Help => ()
    _ => fail("--help must exit before running validation")
  }
  match parse_cli(["-h"]) {
    CliAction::Help => ()
    _ => fail("-h must exit before running validation")
  }
  match parse_cli(["--repo-root"]) {
    CliAction::MissingValue => ()
    _ => fail("--repo-root without a value must exit 2")
  }
  match parse_cli(["--wat"]) {
    CliAction::Unknown(argument) => assert_eq(argument, "--wat")
    _ => fail("unknown arguments must exit 2")
  }
  match parse_cli([]) {
    CliAction::Run(root) => assert_true(root.length() > 0)
    _ => fail("no arguments must run against the current directory")
  }
}
