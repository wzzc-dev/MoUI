///|
test "numeric semver and release line" {
  assert_true(is_numeric_semver("0.11.1"))
  for invalid in ["0.11", "0.11.1-beta", "v0.11.1", "0..1", ""] {
    assert_false(is_numeric_semver(invalid))
  }
  assert_eq(release_line("0.11.3"), "0.11.x")
}

///|
test "quoted assignments, pins, scaffold constants, and workspace members" {
  let source = "name = \"demo\"\n  version\t=\t\"0.1.0\"\nversion = \"keep\"\n"
  assert_eq(declared_assignment_value(source, "version"), Some("0.1.0"))
  assert_eq(
    replace_quoted_assignment(source, "version", "0.2.0"),
    Some("name = \"demo\"\n  version\t=\t\"0.2.0\"\nversion = \"keep\"\n"),
  )
  let manifest = "\"wzzc-dev/moui@0.1.0\", \"wzzc-dev/moui_theme@0.1.0\""
  assert_eq(
    replace_dependency_pin(manifest, "wzzc-dev/moui", "0.2.0"),
    "\"wzzc-dev/moui@0.2.0\", \"wzzc-dev/moui_theme@0.1.0\"",
  )
  assert_eq(
    replace_scaffold_constant(
      "let default_moui_dependency_version : String = \"0.1.0\"\n", "default_moui_dependency_version",
      "0.2.0",
    ),
    Some("let default_moui_dependency_version : String = \"0.2.0\"\n"),
  )
  assert_eq(
    workspace_member_paths(
      "members = [\n  \"./moui\",\n  \"./moui_theme\"\n  \"./app\", # comment\n]\n",
    ),
    ["moui", "moui_theme"],
  )
}

///|
test "repo-root CLI parsing" {
  let options = parse_repo_root_result(["--repo-root", "/tmp/repo"]).unwrap()
  assert_eq(options.0, "/tmp/repo")
  assert_true(parse_repo_root_result(["--help"]).unwrap().1)
  match parse_repo_root_result(["--bad"]) {
    Ok(_) => fail("unknown arguments must be rejected")
    Err(_) => ()
  }
}
