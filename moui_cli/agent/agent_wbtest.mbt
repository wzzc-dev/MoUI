///|
using @capture {
  screenshot_package_main,
  screenshot_drive_helper_source,
  screenshot_drive_script_source,
}

///|
test "agent usage exposes the core agent commands" {
  let usage = agent_usage()
  assert_true(usage.contains("inspect"))
  assert_true(usage.contains("describe"))
  assert_true(usage.contains("validate"))
  assert_true(usage.contains("drive"))
  assert_true(usage.contains("screenshot"))
  assert_true(usage.contains("init"))
  let outcome = run_agent_command(["--help"], "/workspace")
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
    Err(message) =>
      inspect(
        message,
        content="--renderer must be skia or sun, got: metal (refusing to fall back to skia)",
      )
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

///|
test "agent capabilities exposes commands, features, and error codes" {
  let outcome = agent_capabilities_outcome()
  inspect(outcome.exit_code, content="0")
  let parsed = @json.parse(outcome.stdout) catch {
    _ => fail("expected a capabilities JSON document")
  }
  inspect(
    agent_json_string_field(parsed, "tool").unwrap_or(""),
    content="agent.capabilities",
  )
  let commands = match agent_json_field(parsed, "commands") {
    Some(Array(items)) => items
    _ => fail("expected a commands array")
  }
  inspect(commands.length(), content="8")
  let features = agent_json_field(parsed, "features").unwrap_or(Json::null())
  let drive = agent_json_field(features, "drive").unwrap_or(Json::null())
  inspect(drive.stringify(), content="true")
  let describe = agent_json_field(features, "describe").unwrap_or(Json::null())
  inspect(describe.stringify(), content="true")
  let baseline = agent_json_field(features, "screenshotBaseline").unwrap_or(
    Json::null(),
  )
  inspect(baseline.stringify(), content="true")
  let codes = match agent_json_field(parsed, "errorCodes") {
    Some(Array(items)) => items
    _ => fail("expected an errorCodes array")
  }
  inspect(codes.length(), content="16")
}

///|
test "agent errors carry documentation links" {
  let outcome = agent_failure(
    "agent.inspect",
    ProjectNotFound,
    "missing",
    true,
    "",
  )
  let parsed = @json.parse(outcome.stderr) catch {
    _ => fail("expected an agent error envelope")
  }
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  let docs = match agent_json_field(error, "docs") {
    Some(Array(items)) => items
    _ => fail("expected a docs array")
  }
  inspect(docs.length(), content="1")
  match docs[0] {
    String(value) => inspect(value, content="moui_cli/README.md")
    _ => fail("expected a docs path")
  }
}

///|
test "agent validate does not pass a skipped required verify step" {
  let parsed = match
    parse_agent_validate_args(
      ["--project", ".", "--checks", "verify", "--json"],
      "/workspace",
    ) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(parsed.json, content="true")
  let outcome = agent_validate_outcome(
    parsed,
    "/workspace",
    "moreader",
    Some("app"),
    [
      {
        id: "verify",
        status: "skipped",
        required: true,
        summary: "no runtime evidence manifests under artifacts/",
        detail: "",
        remediation: "run the platform verifier on a matching device or host",
      },
    ],
  )
  inspect(outcome.exit_code, content="1")
  let envelope = @json.parse(outcome.stderr) catch {
    _ => fail("expected a failed validate JSON envelope")
  }
  inspect(
    agent_json_field(envelope, "ok") == Some(Json::boolean(false)),
    content="true",
  )
  let error = agent_json_field(envelope, "error").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(error, "code").unwrap_or(""),
    content="runtime_evidence_missing",
  )
}

///|
test "agent validate explains the desktop and web verify boundary" {
  inspect(
    agent_verify_missing_summary(["web", "linux"]),
    content="desktop/web acceptance stops at inspect/drive/validate; no runtime evidence manifests under artifacts/",
  )
  inspect(
    agent_verify_missing_remediation(["web", "linux"]),
    content="desktop/web acceptance stops at `moui agent inspect`, `moui agent drive`, `moui agent validate`, and packaged artifacts; no desktop/web runtime verifier is implied",
  )
  inspect(
    agent_verify_missing_summary(["android"]),
    content="no runtime evidence manifests under artifacts/",
  )
  inspect(
    agent_verify_missing_remediation(["android"]),
    content="run `moui verify <platform> <app>` on a matching device, emulator, or simulator; validate only reads existing evidence",
  )
}

///|
test "agent validate passes only when required checks pass" {
  let parsed = match
    parse_agent_validate_args(
      ["--project", ".", "--checks", "build", "--json"],
      "/workspace",
    ) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(parsed.json, content="true")
  let outcome = agent_validate_outcome(
    parsed,
    "/workspace",
    "moreader",
    Some("app"),
    [
      {
        id: "build",
        status: "pass",
        required: true,
        summary: "moon check --target native",
        detail: "",
        remediation: "",
      },
    ],
  )
  inspect(outcome.exit_code, content="0")
  let envelope = @json.parse(outcome.stdout) catch {
    _ => fail("expected a successful validate JSON envelope")
  }
  inspect(
    agent_json_field(envelope, "ok") == Some(Json::boolean(true)),
    content="true",
  )
}

///|
test "agent validate keeps required doctor warnings non-fatal" {
  let parsed = match
    parse_agent_validate_args(
      ["--project", ".", "--checks", "doctor", "--json"],
      "/workspace",
    ) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let outcome = agent_validate_outcome(
    parsed,
    "/workspace",
    "moreader",
    Some("app"),
    [
      {
        id: "doctor/wayland",
        status: "warn",
        required: true,
        summary: "Wayland build tools are available, but no active Wayland display is set",
        detail: "",
        remediation: "Set WAYLAND_DISPLAY when running native window smoke tests.",
      },
    ],
  )
  inspect(outcome.exit_code, content="0")
  let envelope = @json.parse(outcome.stdout) catch {
    _ => fail("expected a successful validate JSON envelope")
  }
  inspect(
    agent_json_field(envelope, "ok") == Some(Json::boolean(true)),
    content="true",
  )
}

///|
test "agent inspect parser takes filtering options" {
  let parsed = parse_agent_inspect_args(
    [
      "--project", "examples/counter", "--only", "semantics,render", "--compact",
      "--node", "2", "--json",
    ],
    "/workspace",
  )
  guard parsed is Ok({ options, .. }) else {
    fail("expected inspect filtering options to parse")
  }
  inspect(options.only.length(), content="2")
  inspect(options.compact, content="true")
  inspect(options.node.unwrap_or(""), content="2")
  match parse_agent_inspect_args(["--only", "nope"], "/workspace") {
    Err(message) =>
      inspect(
        message,
        content="--only accepts runtime, view_tree, layout, render, or semantics",
      )
    Ok(_) => fail("expected an unknown section to be rejected")
  }
}

///|
test "agent inspect filters sections and extracts a semantics subtree" {
  let report : Json = {
    "runtime": { "size": { "width": 1, "height": 2 }, "draw_command_count": 3 },
    "view_tree": { "node_count": 2, "nodes": [Json::null()] },
    "semantics": {
      "node_count": 3,
      "root_role": "Group",
      "nodes": [
        { "node_id": "1", "depth": 0, "role": "Group", "label": "" },
        { "node_id": "2", "depth": 1, "role": "Button", "label": "Save" },
        { "node_id": "3", "depth": 2, "role": "Text", "label": "Child" },
      ],
    },
  }
  let options : AgentInspectOptions = {
    project_root: ".",
    app_package: "app",
    width: 1,
    height: 1,
    scale: 1.0,
    scheme: "light",
    renderer: "skia",
    keep_temp: false,
    only: ["semantics"],
    compact: true,
    node: Some("2"),
  }
  let filtered = match agent_inspect_filter_report(report, options) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  inspect(agent_json_field(filtered, "runtime") is None, content="true")
  inspect(agent_json_field(filtered, "view_tree") is None, content="true")
  let semantics = agent_json_field(filtered, "semantics").unwrap_or(
    Json::null(),
  )
  let nodes = match agent_json_field(semantics, "nodes") {
    Some(Array(items)) => items
    _ => fail("expected a subtree node array")
  }
  inspect(nodes.length(), content="2")
  inspect(
    agent_json_string_field(semantics, "root_node_id").unwrap_or(""),
    content="2",
  )
  let compacted = match
    agent_inspect_filter_report(report, {
      ..options,
      only: [],
      compact: true,
      node: None,
    }) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let view_tree = agent_json_field(compacted, "view_tree").unwrap_or(
    Json::null(),
  )
  inspect(agent_json_field(view_tree, "nodes") is None, content="true")
}

///|
test "agent test parser takes project, target, and filter options" {
  let parsed = parse_agent_test_args(
    [
      "--project", "examples/counter", "--app", "app", "--target", "wasm-gc", "--filter",
      "view", "--json",
    ],
    "/workspace",
  )
  guard parsed is Ok({ options, json, .. }) else {
    fail("expected agent test arguments to parse")
  }
  inspect(options.project_root, content="/workspace/examples/counter")
  inspect(options.app_package.unwrap_or(""), content="app")
  inspect(options.target, content="wasm-gc")
  inspect(options.filter.unwrap_or(""), content="view")
  inspect(json, content="true")
  match parse_agent_test_args(["--target", "js"], "/workspace") {
    Err(message) =>
      inspect(message, content="--target must be native or wasm-gc")
    Ok(_) => fail("expected an unsupported target to be rejected")
  }
}

///|
test "agent test parses failures and the summary line" {
  let text =
    #|[fixture] test app/view_wbtest.mbt:49 ("save button") failed: app/view_wbtest.mbt:57:3-57:54@fixture FAILED: `1 != 2`
    #|diff:
    #|-1 +2
    #|Total tests: 3, passed: 2, failed: 1.
  let (summary, failures) = agent_test_collect_failures(text)
  inspect(summary.total, content="3")
  inspect(summary.passed, content="2")
  inspect(summary.failed, content="1")
  inspect(failures.length(), content="1")
  let failure = failures[0]
  inspect(failure.package_name, content="fixture")
  inspect(failure.file, content="app/view_wbtest.mbt")
  inspect(failure.line, content="49")
  inspect(failure.name, content="save button")
  assert_true(failure.detail.contains("FAILED: `1 != 2`"))
  assert_true(failure.detail.contains("diff:"))
}

///|
test "agent validate parser takes selected checks" {
  let parsed = parse_agent_validate_args(
    ["--project", ".", "--checks", "build,test", "--json"],
    "/workspace",
  )
  guard parsed is Ok({ options, .. }) else {
    fail("expected selected checks to parse")
  }
  inspect(options.checks.length(), content="2")
  inspect(
    agent_validate_check_selected("build", options.checks),
    content="true",
  )
  inspect(
    agent_validate_check_selected("verify", options.checks),
    content="false",
  )
  inspect(agent_validate_check_selected("build", []), content="true")
  match parse_agent_validate_args(["--checks", "nope"], "/workspace") {
    Err(message) =>
      inspect(
        message,
        content="--checks accepts doctor, build, test, or verify",
      )
    Ok(_) => fail("expected an unknown check to be rejected")
  }
}

///|
test "agent drive parser takes script, output, and rendering options" {
  let parsed = parse_agent_drive_args(
    [
      "--project", "examples/counter", "--script", "drive.json", "--out", "shots",
      "--width", "800", "--height=600", "--scale", "1.5", "--scheme", "dark", "--renderer",
      "sun", "--json",
    ],
    "/workspace",
  )
  guard parsed is Ok({ options, json, .. }) else {
    fail("expected agent drive arguments to parse")
  }
  inspect(options.project_root, content="/workspace/examples/counter")
  inspect(options.script, content="/workspace/drive.json")
  inspect(options.out, content="/workspace/shots")
  inspect(options.width, content="800")
  inspect(options.height, content="600")
  inspect(options.scale.to_string(), content="1.5")
  inspect(options.scheme, content="dark")
  inspect(options.renderer, content="sun")
  inspect(json, content="true")
  match parse_agent_drive_args(["--project", "."], "/workspace") {
    Err(message) =>
      inspect(message, content="moui agent drive requires --script PATH")
    Ok(_) => fail("expected a missing script to be rejected")
  }
}

///|
test "agent drive validates scripts before running them" {
  let good =
    #|{"steps":[
    #|  {"action":{"target":{"semanticId":"counter.increment"},"kind":"Activate"}},
    #|  {"wait":{"ms":100,"frames":2}},
    #|  {"assert":{"contains":"Count: 1"}},
    #|  {"screenshot":"after"}
    #|]}
  let parsed = @json.parse(good) catch { _ => fail("fixture must parse") }
  match agent_drive_validate_script(parsed) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let bad_target =
    #|{"steps":[{"action":{"target":{"semanticId":"a","nodeId":"1"},"kind":"Activate"}}]}
  let parsed = @json.parse(bad_target) catch { _ => fail("fixture must parse") }
  match agent_drive_validate_script(parsed) {
    Err(message) =>
      inspect(
        message,
        content="steps[0].action.target needs exactly one of semanticId, nodeId, or label",
      )
    Ok(_) => fail("expected two target keys to be rejected")
  }
  let bad_action =
    #|{"steps":[{"action":{"target":{"label":"Save"},"kind":"SetText"}}]}
  let parsed = @json.parse(bad_action) catch { _ => fail("fixture must parse") }
  match agent_drive_validate_script(parsed) {
    Err(message) =>
      inspect(message, content="steps[0].action.text must be a string")
    Ok(_) => fail("expected a missing SetText payload to be rejected")
  }
  let empty = @json.parse("{\"steps\":[]}") catch {
    _ => fail("fixture must parse")
  }
  match agent_drive_validate_script(empty) {
    Err(message) =>
      inspect(message, content="drive script needs at least one step")
    Ok(_) => fail("expected an empty script to be rejected")
  }
}

///|
test "agent drive probe template embeds the script and drive mode" {
  let main = screenshot_package_main("skia", drive=true)
  assert_true(main.contains("mode == \"drive\""))
  assert_true(main.contains("drive_run("))
  let helper = screenshot_drive_helper_source()
  assert_true(helper.contains("perform_semantics_action"))
  assert_true(helper.contains("drive_script"))
  assert_true(helper.contains("/drive.json"))
  let script = screenshot_drive_script_source(
    "{\"steps\":[{\"screenshot\":true}]}",
  )
  assert_true(script.contains("let drive_script : String = "))
  assert_true(script.contains("\\\"steps\\\""))
}

///|
test "agent describe projects nodes and chooses stable drive targets" {
  let node : Json = {
    "node_id": "7",
    "semantic_id": "counter.increment",
    "role": "Button",
    "label": "Increment",
    "value": "",
    "action_count": 2,
    "focusable": true,
    "disabled": false,
  }
  let projected = agent_describe_node_json(node)
  inspect(
    agent_json_field(projected, "targetable")
    .unwrap_or(Json::null())
    .stringify(),
    content="true",
  )
  inspect(
    agent_json_string_field(projected, "semantic_id").unwrap_or(""),
    content="counter.increment",
  )
  let counts = agent_describe_label_counts([node])
  let target = match agent_describe_target_json(node, counts) {
    Some(value) => value
    None => fail("expected an actionable target")
  }
  let address = agent_json_field(target, "address").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(address, "semanticId").unwrap_or(""),
    content="counter.increment",
  )
  let plain : Json = {
    "node_id": "7",
    "role": "Button",
    "label": "Increment",
    "action_count": 1,
    "focusable": false,
  }
  let duplicate : Json = {
    "node_id": "8",
    "role": "Button",
    "label": "Increment",
    "action_count": 1,
    "focusable": false,
  }
  let counts = agent_describe_label_counts([plain, duplicate])
  let ambiguous = match agent_describe_target_json(plain, counts) {
    Some(value) => value
    None => fail("expected an actionable target")
  }
  let address = agent_json_field(ambiguous, "address").unwrap_or(Json::null())
  inspect(agent_json_string_field(address, "nodeId").unwrap_or(""), content="7")
}

///|
test "agent describe reports stable errors and validates its limit" {
  let outcome = run_agent_describe(
    ["--project", "/definitely-not-a-moui-project", "--json"],
    "/workspace",
  )
  inspect(outcome.exit_code, content="2")
  let parsed = @json.parse(outcome.stderr) catch {
    _ => fail("expected an agent error envelope")
  }
  inspect(
    agent_json_string_field(parsed, "tool").unwrap_or(""),
    content="agent.describe",
  )
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(error, "code").unwrap_or(""),
    content="project_not_found",
  )
  let bad_limit = run_agent_describe(["--limit", "0", "--json"], "/workspace")
  inspect(bad_limit.exit_code, content="2")
  let parsed = @json.parse(bad_limit.stderr) catch {
    _ => fail("expected a limit error envelope")
  }
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(error, "code").unwrap_or(""),
    content="invalid_arguments",
  )
  let help = run_agent_describe(["--help"], "/workspace")
  inspect(help.exit_code, content="0")
  assert_true(help.stdout.contains("--limit"))
}

///|
test "agent screenshot baseline options fail before rendering" {
  let no_json = run_agent_screenshot(["--baseline", "base.png"], "/workspace")
  inspect(no_json.exit_code, content="2")
  assert_true(no_json.stderr.contains("--baseline requires --json"))
  let no_baseline = run_agent_screenshot(
    ["--max-diff-pixels", "10", "--json"],
    "/workspace",
  )
  inspect(no_baseline.exit_code, content="2")
  let parsed = @json.parse(no_baseline.stderr) catch {
    _ => fail("expected an agent error envelope")
  }
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  inspect(
    agent_json_string_field(error, "message").unwrap_or(""),
    content="--max-diff-pixels requires --baseline",
  )
}
