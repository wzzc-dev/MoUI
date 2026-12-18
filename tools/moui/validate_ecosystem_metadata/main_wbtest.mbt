///|
let metadata_policy = "{\"schemaVersion\":1,\"currentReleaseLine\":\"0.11.x\",\"versioning\":{\"scheme\":\"semver\"},\"deprecation\":{\"minimumNoticeReleases\":2},\"consumerGate\":{\"command\":\"node scripts/external-consumer-ci.mjs --source package\"}}"

///|
let metadata_quality = "{\"schemaVersion\":1,\"components\":[{\"id\":\"button\",\"package\":\"moui/views\",\"level\":\"stable\",\"status\":\"ready\",\"evidence\":[\"moui/views/button/button_test.mbt\"]}]}"

///|
struct MetadataFixture {
  policy : String
  quality : String
  governance : String
  evidence_ok : Bool
}

///|
let base_metadata : MetadataFixture = {
  policy: metadata_policy,
  quality: metadata_quality,
  governance: "{\"schemaVersion\":1,\"releaseCoupling\":{\"line\":\"0.11.x\"}}",
  evidence_ok: true,
}

///|
fn replace_once(source : String, old : String, new : String) -> String {
  match source.find(old) {
    Some(index) =>
      source[:index].to_owned() + new + source[index + old.length():].to_owned()
    None => source
  }
}

///|
fn parse_fixture(text : String) -> Json {
  @json.parse(text) catch {
    _ => abort("invalid test fixture")
  }
}

///|
fn validate_fixture(fixture : MetadataFixture) -> Result[String, String] {
  let summary = validate_ecosystem_metadata_raising(
    parse_fixture(fixture.policy),
    parse_fixture(fixture.quality),
    parse_fixture(fixture.governance),
    "0.11.3",
    _ => fixture.evidence_ok,
  ) catch {
    @support.SupportError::Invalid(message) => return Err(message)
  }
  Ok(summary)
}

///|
test "ecosystem metadata accepts a consistent fixture" {
  assert_eq(
    validate_fixture(base_metadata),
    Ok("ecosystem metadata: ok (1 quality records; release line 0.11.x)"),
  )
}

///|
test "ecosystem metadata rejects representative failure classes" {
  let cases : Array[(MetadataFixture, String)] = [
    (
      {
        ..base_metadata,
        policy: replace_once(
          metadata_policy, "\"schemaVersion\":1", "\"schemaVersion\":2",
        ),
      },
      "schemaVersion 1",
    ),
    (
      {
        ..base_metadata,
        policy: replace_once(metadata_policy, "0.11.x", "0.12.x"),
      },
      "currentReleaseLine 0.12.x must equal module manifest line 0.11.x",
    ),
    (
      {
        ..base_metadata,
        quality: replace_once(metadata_quality, "\"status\":\"ready\",", ""),
      },
      "is missing status",
    ),
    (
      {
        ..base_metadata,
        quality: "{\"schemaVersion\":1,\"components\":[{\"id\":\"button\",\"package\":\"moui/views\",\"level\":\"stable\",\"status\":\"ready\",\"evidence\":[\"moui/views/button/button_test.mbt\"]},{\"id\":\"button\",\"package\":\"moui/views\",\"level\":\"stable\",\"status\":\"ready\",\"evidence\":[\"moui/views/button/button_test.mbt\"]}]}",
      },
      "duplicate component id: button",
    ),
    (
      {
        ..base_metadata,
        quality: replace_once(
          metadata_quality, "\"level\":\"stable\"", "\"level\":\"gold\"",
        ),
      },
      "invalid quality classification for button",
    ),
    (
      { ..base_metadata, evidence_ok: false, },
      "missing evidence for button: moui/views/button/button_test.mbt",
    ),
    (
      {
        ..base_metadata,
        policy: replace_once(
          metadata_policy, "node scripts/external-consumer-ci.mjs --source package",
          "node scripts/not-the-consumer-gate.mjs",
        ),
      },
      "external consumer gate",
    ),
  ]
  for metadata_case in cases {
    let (fixture, expected) = metadata_case
    match validate_fixture(fixture) {
      Ok(value) =>
        fail(
          "expected metadata failure containing " + expected + ", got " + value,
        )
      Err(message) => assert_true(message.contains(expected))
    }
  }
}

///|
async test "repository validation reports missing metadata files" {
  let root = @async_fs.tmpdir(prefix="moui-validate-metadata-")
  let message = validate_repository_raising(root) catch {
    @support.SupportError::Invalid(message) => message
  }
  assert_true(message.contains("missing metadata file"))
}
