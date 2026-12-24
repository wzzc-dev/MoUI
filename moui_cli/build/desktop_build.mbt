// Desktop and web build/launch flows shared by `moui build` and `moui run`.
// On Windows the MSVC environment is captured in-process (see
// `windows_env.mbt`) so building no longer requires sourcing
// `msvc_env.ps1` first.

///|
/// Run `moon build` for a resolved desktop/web target. Returns the predicted
/// artifact path. The child streams build output directly to the terminal
/// (`capture=false`), matching the mobile build flow.
pub fn desktop_build_once(
  flow : DesktopFlow,
  host : @plan.HostPlatform,
  release~ : Bool = false,
  quiet~ : Bool = false,
) -> Result[String, String] {
  let argv = [
    "moon",
    "build",
    flow.package_path,
    "--target",
    flow.target.target,
  ]
  if release {
    argv.push("--release")
    argv.push("--strip")
  }
  let env = if flow.target.platform == "windows" {
    match windows_moon_env(flow.app_root, host) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
  } else {
    []
  }
  let result = match
    process_exec_argv(argv, cwd=flow.build_base, env~, capture=quiet) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if quiet {
    if result.stdout != "" {
      write_stderr(result.stdout.trim().to_owned() + "\n")
    }
    if result.stderr != "" {
      write_stderr(result.stderr.trim().to_owned() + "\n")
    }
  }
  if result.exit_code != 0 {
    return Err(
      "moon build failed with exit code " + result.exit_code.to_string(),
    )
  }
  let artifact = desktop_artifact_path(
    flow.build_base,
    flow.package_path,
    flow.target.target,
    release~,
  )
  if release &&
    flow.target.platform != "windows" &&
    flow.target.target == "native" {
    match strip_native_artifact(artifact) {
      Ok(_) => ()
      Err(message) =>
        write_stderr("[build] warning: native strip skipped: " + message + "\n")
    }
  }
  Ok(artifact)
}

///|
/// Strip the native artifact after a release build. `moon build --strip` is a
/// no-op for native targets, so the packaged binary otherwise keeps its full
/// symbol table (roughly 40 MB for a Skia-linked showcase).
pub fn strip_native_artifact(artifact : String) -> Result[Unit, String] {
  if !path_is_file(artifact) {
    return Err("strip target is missing: " + artifact)
  }
  match process_exec_argv(["strip", artifact], capture=true) {
    Ok(result) =>
      if result.exit_code == 0 {
        Ok(())
      } else {
        Err("strip failed with exit code " + result.exit_code.to_string())
      }
    Err(message) => Err(message)
  }
}

///|
pub fn desktop_build_result_text(
  platform : String,
  app : String,
  artifact : String,
) -> String {
  let mut text = "[build] " + platform + " app=" + app + "\n"
  text += "  artifact: " + artifact + "\n"
  text + "  status: built\n"
}

///|
pub fn desktop_build_result_json(
  platform : String,
  app : String,
  artifact : String,
) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["ok"] = Json::boolean(true)
  fields["command"] = Json::string("build")
  fields["platform"] = Json::string(platform)
  fields["app"] = Json::string(app)
  fields["artifact"] = Json::string(artifact)
  Json::object(fields)
}

///|
pub fn run_build_desktop(
  parsed : ParsedBuild,
  host : @plan.HostPlatform,
) -> CliOutcome {
  guard parsed.options is Some(options) else {
    return failed_outcome(
      "build command options are unavailable",
      parsed.json,
      build_usage(),
    )
  }
  let renderer = match
    @rt.resolve_desktop_command_renderer(
      resolve_path(options.workspace_root, parsed.app),
      options.renderer,
    ) {
    Ok(value) => value
    Err(message) => return failed_outcome(message, parsed.json, build_usage())
  }
  let flow = match
    resolve_desktop_flow(
      options.workspace_root,
      parsed.app,
      parsed.platform,
      renderer~,
    ) {
    Ok(value) => value
    Err(message) => return failed_outcome(message, parsed.json, build_usage())
  }
  let artifact = match
    desktop_build_once(flow, host, release=options.release, quiet=parsed.json) {
    Ok(value) => value
    Err(message) => return failed_outcome(message, parsed.json, build_usage())
  }
  if parsed.json {
    stdout_outcome(
      desktop_build_result_json(parsed.platform, parsed.app, artifact).stringify(
        indent=2,
      ) +
      "\n",
    )
  } else {
    stdout_outcome(
      desktop_build_result_text(parsed.platform, parsed.app, artifact),
    )
  }
}
