///|
using @project {
  parse_new_args,
  parse_doctor_args,
  parse_add_platform_args,
  parse_package_args,
  type DoctorReport,
  doctor_report_outcome,
}

///|
using @rt {window_package_root, window_platform_root, window_template_root}

///|
using @run {dev_hot_host_supported}

///|
test "new parser applies host defaults and project defaults" {
  let parsed = parse_new_args(["demo_app"], "/workspace", Linux)
  guard parsed is Ok({ options: Some(options), .. }) else {
    fail("expected new arguments to parse")
  }
  inspect(options.target, content="/workspace/demo_app")
  inspect(options.id, content="demo_app")
  inspect(options.module_name, content="local/demo_app")
  inspect(options.title, content="DemoApp")
  inspect(options.moui_version, content=@plan.default_moui_dependency_version)
  inspect(options.platforms.join(","), content="web,linux")
  inspect(options.renderer, content="skia")
}

///|
test "new parser resolves renderer from flag, environment, then skia" {
  @env.unset_env_var(@plan.moui_renderer_env_var)
  let explicit = parse_new_args(
    ["demo_app", "--renderer", "sun", "--platform", "linux"],
    "/workspace",
    Linux,
  )
  guard explicit is Ok({ options: Some(options), .. }) else {
    fail("expected explicit sun scaffold arguments to parse")
  }
  inspect(options.renderer, content="sun")
  @env.set_env_var(@plan.moui_renderer_env_var, "sun")
  let from_env = parse_new_args(
    ["demo_app", "--platform", "linux"],
    "/workspace",
    Linux,
  )
  guard from_env is Ok({ options: Some(env_options), .. }) else {
    fail("expected MOUI_RENDERER to select sun")
  }
  inspect(env_options.renderer, content="sun")
  let cli_wins = parse_new_args(
    ["demo_app", "--renderer", "skia", "--platform", "linux"],
    "/workspace",
    Linux,
  )
  guard cli_wins is Ok({ options: Some(cli_options), .. }) else {
    fail("expected the CLI renderer to override MOUI_RENDERER")
  }
  inspect(cli_options.renderer, content="skia")
  @env.set_env_var(@plan.moui_renderer_env_var, "metal")
  match
    parse_new_args(["demo_app", "--platform", "linux"], "/workspace", Linux) {
    Err(message) =>
      inspect(
        message,
        content="MOUI_RENDERER must be skia or sun, got: metal (refusing to fall back to skia)",
      )
    Ok(_) => fail("expected an invalid MOUI_RENDERER to fail closed")
  }
  match
    parse_new_args(
      ["demo_app", "--renderer", "metal", "--platform", "linux"],
      "/workspace",
      Linux,
    ) {
    Err(message) =>
      inspect(
        message,
        content="--renderer must be skia or sun, got: metal (refusing to fall back to skia)",
      )
    Ok(_) => fail("expected an invalid --renderer to fail closed")
  }
  @env.unset_env_var(@plan.moui_renderer_env_var)
}

///|
test "new parser treats explicit platforms as additive" {
  let parsed = parse_new_args(
    [
      "demo_app", "--platform=android", "--platform", "ios", "--bundle-id=dev.example.demo",
    ],
    "/workspace",
    Linux,
  )
  guard parsed is Ok({ options: Some(options), .. }) else {
    fail("expected mobile new arguments to parse")
  }
  inspect(options.platforms.join(","), content="web,linux,android,ios")
  inspect(options.bundle_id.unwrap_or(""), content="dev.example.demo")
}

///|
test "new parser requires a mobile bundle id" {
  match
    parse_new_args(["demo_app", "--platform", "android"], "/workspace", Linux) {
    Err(message) =>
      inspect(
        message,
        content="--bundle-id is required when generating a mobile platform",
      )
    Ok(_) => fail("expected mobile generation without a bundle id to fail")
  }
}

///|
test "doctor parser accepts equals options and all" {
  let parsed = parse_doctor_args(
    ["--project-root=demo", "--platform=android", "--all", "--fix", "--json"],
    "/workspace",
  )
  guard parsed is Ok(parsed) else { fail("expected doctor arguments to parse") }
  inspect(parsed.options.project_root, content="/workspace/demo")
  inspect(parsed.options.platforms.join(","), content="android")
  inspect(parsed.options.all, content="true")
  inspect(parsed.fix, content="true")
  inspect(parsed.json, content="true")
}

///|
test "JSON usage failures remain valid JSON" {
  let outcome = run_cli(["unknown", "--json"], "/workspace")
  inspect(outcome.exit_code, content="2")
  inspect(outcome.stdout, content="")
  let parsed = @json.parse(outcome.stderr)
  guard parsed is Object(root) else { fail("expected a JSON object") }
  inspect(root.get("ok") == Some(Json(false)), content="true")
}

///|
test "doctor required failures use exit code one" {
  let report : DoctorReport = {
    schema_version: 1,
    ok: false,
    host: "test",
    project_root: "/workspace",
    platforms: ["android"],
    checks: [],
    evidence: Map([]),
    provenance: {
      invoked: "moui",
      path: Some("/workspace/moui"),
      version: Some("0.11.2"),
      expected_version: "0.11.2",
      sha256: None,
      path_executable: Some("/workspace/moui"),
      path_version: Some("0.11.2"),
      path_sha256: None,
      stale: false,
      reason: "PATH moui matches the active executable",
    },
  }
  let outcome = doctor_report_outcome(report, true)
  inspect(outcome.exit_code, content="1")
  let parsed = @json.parse(outcome.stdout)
  guard parsed is Object(root) else { fail("expected doctor JSON") }
  inspect(root.get("ok") == Some(Json(false)), content="true")
}

///|
test "help and version routes succeed" {
  let help = run_cli(["--help"], "/workspace")
  inspect(help.exit_code, content="0")
  inspect(help.stdout.has_prefix("MoUI command-line tools"), content="true")
  inspect(help.stdout.contains("add platform"), content="true")
  inspect(help.stdout.contains("plugin new"), content="false")
  inspect(help.stdout.contains("package"), content="true")
  let version_result = run_cli(["--version", "--json"], "/workspace")
  inspect(version_result.exit_code, content="0")
  let parsed = @json.parse(version_result.stdout)
  guard parsed is Object(root) else { fail("expected version JSON") }
  inspect(root.get("version") == Some(Json(cli_version())), content="true")
  inspect(
    root.get("defaultMouiDependencyVersion") ==
    Some(Json(@plan.default_moui_dependency_version)),
    content="true",
  )
}

///|
test "doctor CLI routes the invoked executable into provenance" {
  let host = @rt.detect_host_platform()
  if host == @plan.HostPlatform::Windows || host == @plan.HostPlatform::Unknown {
    return
  }
  let root = @rt.test_temp_path("cli-doctor-provenance")
  @rt.remove_tree(root)
  let fresh_dir = @rt.join_path(root, "fresh-bin")
  let stale_dir = @rt.join_path(root, "stale-bin")
  let fresh = @rt.join_path(fresh_dir, "moui")
  let stale = @rt.join_path(stale_dir, "moui")
  match @rt.mkdir_p(fresh_dir) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match @rt.mkdir_p(stale_dir) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match @rt.write_file_bytes_result(fresh, b"#!/bin/sh\necho 'moui 0.11.2'\n") {
    Ok(_) => ()
    Err(_) => {
      @rt.remove_tree(root)
      fail("could not write fresh moui fixture")
    }
  }
  match @rt.write_file_bytes_result(stale, b"#!/bin/sh\necho 'moui 0.10.7'\n") {
    Ok(_) => ()
    Err(_) => {
      @rt.remove_tree(root)
      fail("could not write stale moui fixture")
    }
  }
  match @rt.make_executable(fresh) {
    Ok(_) => ()
    Err(message) => {
      @rt.remove_tree(root)
      fail(message)
    }
  }
  match @rt.make_executable(stale) {
    Ok(_) => ()
    Err(message) => {
      @rt.remove_tree(root)
      fail(message)
    }
  }
  let original_path = @env.get_env_var("PATH")
  @env.set_env_var("PATH", stale_dir + ":" + original_path.unwrap_or(""))
  let stale_outcome = run_cli(
    ["doctor", "--project-root", root, "--platform", "web", "--json"],
    ".",
    executable=fresh,
  )
  @env.set_env_var("PATH", fresh_dir + ":" + original_path.unwrap_or(""))
  let fresh_outcome = run_cli(
    ["doctor", "--project-root", root, "--platform", "web", "--json"],
    ".",
    executable="moui",
  )
  match original_path {
    Some(value) => @env.set_env_var("PATH", value)
    None => @env.unset_env_var("PATH")
  }
  @rt.remove_tree(root)
  inspect(stale_outcome.exit_code, content="1")
  guard @json.parse(stale_outcome.stdout) is Object(stale_json) else {
    fail("stale doctor output must be JSON")
  }
  guard stale_json.get("provenance") is Some(Object(stale_provenance)) else {
    fail("stale doctor JSON must contain provenance")
  }
  inspect(stale_provenance.get("stale") == Some(Json(true)), content="true")
  inspect(
    stale_provenance.get("pathVersion") == Some(Json("0.10.7")),
    content="true",
  )
  inspect(fresh_outcome.exit_code, content="0")
  guard @json.parse(fresh_outcome.stdout) is Object(fresh_json) else {
    fail("fresh doctor output must be JSON")
  }
  guard fresh_json.get("provenance") is Some(Object(fresh_provenance)) else {
    fail("fresh doctor JSON must contain provenance")
  }
  inspect(fresh_provenance.get("stale") == Some(Json(false)), content="true")
}

///|
test "dev parser forwards watch options to the runner" {
  let parsed = parse_dev_args(
    [
      "web_wasm", "--target=wasm-gc", "--interval-ms", "250", "--port=4173", "--state",
      ".moui/state.json", "--web", "--once", "--json",
    ],
    "/workspace/demo",
  )
  guard parsed is Ok(parsed) else { fail("expected dev arguments to parse") }
  inspect(parsed.project_root, content="/workspace/demo")
  inspect(
    parsed.runner_args.join("|"),
    content="--target=wasm-gc|--interval-ms=250|--port=4173|--state=.moui/state.json|--web|--once|--package=web_wasm|--json",
  )
}

///|
test "dev parser accepts native hot mode and rejects Web combinations" {
  let parsed = parse_dev_args(["--hot"], "/workspace/demo")
  guard parsed is Ok(parsed) else { fail("expected --hot to parse") }
  inspect(parsed.hot, content="true")
  inspect(parsed.runner_args.join("|"), content="--hot")
  match parse_dev_args(["--hot", "--web"], "/workspace/demo") {
    Err(message) =>
      inspect(
        message,
        content="--hot is native-only; Web keeps the reload page path",
      )
    Ok(_) => fail("expected --hot with --web to fail")
  }
  match parse_dev_args(["--hot", "--target=wasm-gc"], "/workspace/demo") {
    Err(_) => ()
    Ok(_) => fail("expected --hot with a wasm target to fail")
  }
  match parse_dev_args(["--hot", "--package=web_wasm"], "/workspace/demo") {
    Err(_) => ()
    Ok(_) => fail("expected --hot with a Web package to fail")
  }
}

///|
test "dev hot host gate accepts macOS, Linux, and Windows" {
  inspect(dev_hot_host_supported(@plan.HostPlatform::Macos), content="true")
  inspect(dev_hot_host_supported(@plan.HostPlatform::Linux), content="true")
  inspect(dev_hot_host_supported(@plan.HostPlatform::Windows), content="true")
  inspect(dev_hot_host_supported(@plan.HostPlatform::Unknown), content="false")
  inspect(
    dev_usage().contains("Native (Linux, macOS, or Windows)"),
    content="true",
  )
}

///|
test "dev parser rejects duplicate package paths and invalid intervals" {
  match parse_dev_args(["app", "--package", "other"], "/workspace") {
    Err(message) =>
      inspect(message, content="moui dev accepts at most one package path")
    Ok(_) => fail("expected duplicate package paths to fail")
  }
  match parse_dev_args(["--interval-ms", "0"], "/workspace") {
    Err(message) =>
      inspect(message, content="--interval-ms must be a positive integer")
    Ok(_) => fail("expected invalid interval to fail")
  }
}

///|
test "add platform parser accepts positional platforms" {
  let parsed = parse_add_platform_args(
    ["android", "--platform=ios", "--bundle-id=dev.example.demo"],
    "/workspace",
  )
  guard parsed is Ok({ options: Some(options), .. }) else {
    fail("expected add platform arguments to parse")
  }
  inspect(options.platforms.join(","), content="android,ios")
  inspect(options.bundle_id.unwrap_or(""), content="dev.example.demo")
}

///|
test "package parser accepts manifest planning options" {
  let parsed = parse_package_args(
    [
      "--project-root", "demo", "--platform=web", "--version", "2.0.0", "--output",
      "dist", "--manifest", "release/moui-package.json", "--build", "--dry-run",
      "--json",
    ],
    "/workspace",
  )
  guard parsed is Ok({ options, .. }) else {
    fail("expected package options to parse")
  }
  inspect(options.project_root, content="/workspace/demo")
  inspect(options.platforms.join(","), content="web")
  inspect(options.version.unwrap_or(""), content="2.0.0")
  inspect(options.output_dir.unwrap_or(""), content="/workspace/dist")
  inspect(
    options.manifest_path.unwrap_or(""),
    content="/workspace/release/moui-package.json",
  )
  inspect(options.build, content="true")
  inspect(options.dry_run, content="true")
}

///|
test "window-hosted paths use the nested upstream module layout" {
  let workspace = "/workspace"
  inspect(
    window_package_root(workspace),
    content="/workspace/window/modules/window",
  )
  inspect(
    window_platform_root(workspace, "android"),
    content="/workspace/window/modules/window/android",
  )
  inspect(
    window_template_root(workspace, "android"),
    content="/workspace/window/modules/window/android/template",
  )
  inspect(
    window_template_root(workspace, "ios"),
    content="/workspace/window/modules/window/ios/template",
  )
  inspect(
    window_template_root(workspace, "harmonyos"),
    content="/workspace/window/modules/window/harmonyos/template",
  )
}

///|
