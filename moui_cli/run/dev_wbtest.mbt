///|
fn dev_test_temp_path(label : String) -> String {
  let root = match @env.get_env_var("TMPDIR") {
    Some(value) => value
    None =>
      match @env.get_env_var("TEMP") {
        Some(value) => value
        None => @env.get_env_var("TMP").unwrap_or(".")
      }
  }
  make_absolute(
    join_path(root, "moui-cli-" + label + "-" + @env.now().to_string()),
    @env.current_dir().unwrap_or("."),
  )
}

///|
fn dev_write_fixture(path : String, text : String) -> Unit raise {
  match mkdir_p(parent_dir(path)) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(path, text) catch {
    _ => fail("could not write dev fixture: " + path)
  }
}

///|
fn dev_runner_fixture(
  root : String,
  name : String,
  script : String,
) -> String raise {
  let path = join_path(root, name)
  dev_write_fixture(path, script)
  path
}

///|
test "dev one-shot flag detection covers once and build-only" {
  inspect(dev_runner_once(["--once"]), content="true")
  inspect(dev_runner_once(["--build-only"]), content="true")
  inspect(dev_runner_once(["--package=web_wasm"]), content="false")
}

///|
test "dev --once --json passes through one envelope and keeps diagnostics on stderr" {
  let root = dev_test_temp_path("dev-json-envelope")
  remove_tree(root)
  let runner = dev_runner_fixture(
    root,
    "runner.mjs",
    (
      #|console.error("runner diagnostic");
      #|console.log(JSON.stringify({ schemaVersion: 1, ok: true, command: "dev", mode: "once", package: "web_wasm", target: "wasm-gc", exitCode: 0, generation: 1, phase: "ready", error: "" }, null, 2));
    ),
  )
  let outcome = run_dev({
    help: false,
    json: true,
    hot: false,
    project_root: root,
    runner: Some(runner),
    runner_args: ["--once", "--json"],
  })
  remove_tree(root)
  inspect(outcome.exit_code, content="0")
  inspect(outcome.stderr.contains("runner diagnostic"), content="true")
  inspect(outcome.stdout.contains("runner diagnostic"), content="false")
  let parsed = @json.parse(outcome.stdout) catch {
    _ => fail("dev stdout must be one JSON envelope")
  }
  guard parsed is Object(fields) else {
    fail("dev stdout must be a JSON object")
  }
  inspect(
    fields.get("schemaVersion") == Some(Json::number(1.0)),
    content="true",
  )
  inspect(fields.get("ok") == Some(Json::boolean(true)), content="true")
  inspect(fields.get("command") == Some(Json::string("dev")), content="true")
  inspect(fields.get("exitCode") == Some(Json::number(0.0)), content="true")
}

///|
test "dev --once --json keeps exit 0 when moving legacy output to stderr" {
  let root = dev_test_temp_path("dev-json-legacy")
  remove_tree(root)
  let runner = dev_runner_fixture(
    root,
    "runner.mjs",
    (
      #|console.error("legacy stderr");
      #|console.log("moon build stdout");
      #|console.log(JSON.stringify({ schemaVersion: 1, ok: true, command: "dev" }));
    ),
  )
  let outcome = run_dev({
    help: false,
    json: true,
    hot: false,
    project_root: root,
    runner: Some(runner),
    runner_args: ["--once", "--json"],
  })
  remove_tree(root)
  inspect(outcome.exit_code, content="0")
  inspect(outcome.stderr.contains("moon build stdout"), content="true")
  inspect(outcome.stderr.contains("legacy stderr"), content="true")
  let parsed = @json.parse(outcome.stdout) catch {
    _ => fail("fallback stdout must be one JSON envelope")
  }
  guard parsed is Object(fields) else {
    fail("fallback stdout must be an object")
  }
  inspect(fields.get("ok") == Some(Json::boolean(true)), content="true")
  inspect(fields.get("command") == Some(Json::string("dev")), content="true")
  inspect(fields.get("error") == Some(Json::string("")), content="true")
}

///|
test "dev --once --json maps legacy failure output to a non-zero envelope" {
  let root = dev_test_temp_path("dev-json-failure")
  remove_tree(root)
  let runner = dev_runner_fixture(
    root,
    "runner.mjs",
    (
      #|console.error("compile failed");
      #|console.log("moon build stdout before failure");
      #|process.exit(9);
    ),
  )
  let outcome = run_dev({
    help: false,
    json: true,
    hot: false,
    project_root: root,
    runner: Some(runner),
    runner_args: ["--once", "--json"],
  })
  remove_tree(root)
  inspect(outcome.exit_code, content="9")
  inspect(outcome.stderr.contains("compile failed"), content="true")
  let parsed = @json.parse(outcome.stdout) catch {
    _ => fail("failure stdout must still be one JSON envelope")
  }
  guard parsed is Object(fields) else {
    fail("failure stdout must be an object")
  }
  inspect(fields.get("ok") == Some(Json::boolean(false)), content="true")
  inspect(fields.get("exitCode") == Some(Json::number(9.0)), content="true")
  inspect(
    match fields.get("error") {
      Some(String(text)) => text.contains("moon build stdout before failure")
      _ => false
    },
    content="true",
  )
}
