///|
fn test_repo_root() -> String {
  let cwd = @env.current_dir().unwrap_or(".")
  if @tools.file_exists(@tools.resolve_path(cwd, "resource/icons/lucide.json")) {
    cwd
  } else {
    @tools.resolve_path(cwd, "..")
  }
}

///|
test "real Lucide source generates the committed table byte-for-byte" {
  let repo = test_repo_root()
  let source_path = @tools.resolve_path(repo, "resource/icons/lucide.json")
  let output_path = @tools.resolve_path(
    repo, "moui/views/icon/lucide.generated.mbt",
  )
  let source_text = @fs.read_file_to_string(source_path)
  let committed = @fs.read_file_to_string(output_path)
  let source = parse_icon_source(source_text) catch {
    SupportError::Invalid(message) => abort(message)
  }
  assert_eq(source.names.length(), 103)
  assert_eq(source.names[0], "activity")
  assert_eq(source.names[102], "zap")
  let generated = build_generated(source).unwrap()
  assert_eq(generated, committed)
}

///|
test "normalize_lucide_path handles shape starts and relative line pairs" {
  let cases : Array[(String, String, String)] = [
    (
      "upload", "M12 3v12 M17 8l-5 -5 -5 5 M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4",
      "M12 3v12 M17 8l-5 -5 -5 5 M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4",
    ),
    (
      "download", "M12 15V3 M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4 M7 10l5 5 5 -5",
      "M12 15V3 M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4 M7 10l5 5 5 -5",
    ),
    ("arrow-right", "M5 12h14 m12 5 7 7-7 7", "M5 12h14 M12 5l7 7 -7 7"),
    ("x", "M18 6 6 18 m6 6 12 12", "M18 6 6 18 M6 6l12 12"),
    (
      "move", "M12 2v20 m15 19-3 3-3-3 m19 9 3 3-3 3 M2 12h20 m5 9-3 3 3 3 m9 5 3-3 3 3",
      "M12 2v20 M15 19l-3 3 -3 -3 M19 9l3 3 -3 3 M2 12h20 M5 9l-3 3 3 3 M9 5l3 -3 3 3",
    ),
  ]
  for entry in cases {
    let (name, source, expected) = entry
    assert_eq(normalize_lucide_path(name, source).unwrap(), expected)
  }
}

///|
test "normalize_lucide_path rejects malformed relative movetos" {
  for source in ["m1", "m1 2 3", "m1 2 foo", "m1 2-3", "m1 2.3.4"] {
    match normalize_lucide_path("broken", source) {
      Ok(value) => fail("malformed moveto must fail: " + value)
      Err(message) =>
        assert_true(message.has_prefix("invalid relative moveto for broken: "))
    }
  }
  assert_eq(normalize_lucide_path("ok", "m,1,2").unwrap(), "M1 2")
  assert_eq(normalize_lucide_path("ok", "m1 2 3 4").unwrap(), "M1 2l3 4")
}
