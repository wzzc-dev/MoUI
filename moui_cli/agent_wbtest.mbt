///|
test "agent usage exposes the four agent commands" {
  let usage = agent_usage()
  assert_true(usage.contains("inspect"))
  assert_true(usage.contains("validate"))
  assert_true(usage.contains("screenshot"))
  assert_true(usage.contains("init"))
  let outcome = run_cli(["agent", "--help"], "/workspace")
  inspect(outcome.exit_code, content="0")
  assert_true(outcome.stdout.contains("Usage: moui agent"))
}

///|
test "agent inspect parser takes project and rendering options" {
  let parsed = parse_agent_inspect_args(
    [
      "--project", "examples/counter", "--app", "app", "--width", "800", "--height=600",
      "--scale", "1.5", "--scheme", "dark", "--renderer", "sun", "--json",
    ],
    "/workspace",
  )
  guard parsed is Ok({ options, json, .. }) else {
    fail("expected agent inspect arguments to parse")
  }
  inspect(options.project_root, content="/workspace/examples/counter")
  inspect(options.app_package, content="app")
  inspect(options.width, content="800")
  inspect(options.height, content="600")
  inspect(options.scale.to_string(), content="1.5")
  inspect(options.scheme, content="dark")
  inspect(options.renderer, content="sun")
  inspect(json, content="true")
}

///|
test "agent inspect parser rejects bad options" {
  match parse_agent_inspect_args(["--renderer", "metal"], "/workspace") {
    Err(message) => inspect(message, content="--renderer must be skia or sun")
    Ok(_) => fail("expected an unknown renderer to be rejected")
  }
  match parse_agent_inspect_args(["--width", "0"], "/workspace") {
    Err(message) =>
      inspect(message, content="--width must be a positive integer")
    Ok(_) => fail("expected a zero width to be rejected")
  }
}

///|
test "agent validate parser takes repeated platforms" {
  let parsed = parse_agent_validate_args(
    ["--project", ".", "--platform", "macos", "--platform=web", "--json"],
    "/workspace",
  )
  guard parsed is Ok({ options, json, .. }) else {
    fail("expected agent validate arguments to parse")
  }
  inspect(options.project_root, content="/workspace")
  inspect(options.platforms.length(), content="2")
  inspect(json, content="true")
}

///|
test "agent inspect reports a missing project with a stable code" {
  let outcome = run_agent_inspect(
    ["--project", "/definitely-not-a-moui-project", "--json"],
    "/workspace",
  )
  inspect(outcome.exit_code, content="2")
  let parsed = @json.parse(outcome.stderr) catch {
    _ => fail("expected an agent error envelope")
  }
  inspect(
    agent_json_string_field(parsed, "tool").unwrap_or(""),
    content="agent.inspect",
  )
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(error, "code").unwrap_or(""),
    content="project_not_found",
  )
}

///|
test "agent validate reports a missing project with a stable code" {
  let outcome = run_agent_validate(
    ["--project", "/definitely-not-a-moui-project", "--json"],
    "/workspace",
  )
  inspect(outcome.exit_code, content="2")
  let parsed = @json.parse(outcome.stderr) catch {
    _ => fail("expected an agent error envelope")
  }
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(error, "code").unwrap_or(""),
    content="project_not_found",
  )
}

///|
test "agent init refuses a non-empty current directory" {
  let root = join_path(
    process_tmp_dir(),
    "moui-agent-init-nonempty-" + @env.now().to_string(),
  )
  let cleanup = fn() { remove_tree(root) }
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match
    write_file_bytes_result(
      join_path(root, "keep.txt"),
      @utf8.encode("keep"[:], bom=false),
    ) {
    Ok(_) => ()
    Err(message) => {
      cleanup()
      fail(message)
    }
  }
  let outcome = run_agent_init(["--here", "--json"], root)
  cleanup()
  inspect(outcome.exit_code, content="2")
  let parsed = @json.parse(outcome.stderr) catch {
    _ => fail("expected an agent init error envelope")
  }
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(error, "code").unwrap_or(""),
    content="project_exists",
  )
}

///|
test "agent init requires --here" {
  let outcome = run_agent_init(["--json"], "/workspace")
  inspect(outcome.exit_code, content="2")
  let parsed = @json.parse(outcome.stderr) catch {
    _ => fail("expected an agent init error envelope")
  }
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(error, "code").unwrap_or(""),
    content="invalid_arguments",
  )
}

///|
test "agent inspect probe template writes a report and diagnostics" {
  let main = screenshot_package_main("skia")
  assert_true(main.contains("--mode"))
  assert_true(main.contains("inspect.json"))
  assert_true(main.contains("inspector_snapshot"))
  assert_true(main.contains("push_diagnostics"))
}
