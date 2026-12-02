// `moui agent screenshot` and `moui agent init` are thin adapters over the
// existing write commands. They are intentionally absent from the skill pack's
// read-only command list: agents call them as ordinary tools under the host's
// existing approval policy.

///|
fn run_agent_screenshot(args : Array[String], cwd : String) -> CliOutcome {
  let json = json_requested(args)
  let project : Ref[String?] = Ref(None)
  let forwarded : Array[String] = []
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    let (name, inline) = option_parts(argument)
    if name == "--project" {
      if project.val is Some(_) {
        return agent_failure(
          "agent.screenshot",
          InvalidArguments,
          "--project may only be supplied once",
          json,
          "",
        )
      }
      let (value, next) = match option_value(args, index, inline, name) {
        Ok(result) => result
        Err(message) =>
          return agent_failure(
            "agent.screenshot",
            InvalidArguments,
            message,
            json,
            "",
          )
      }
      project.val = Some(value)
      index = next
    } else {
      forwarded.push(argument)
      index += 1
    }
  }
  let screenshot_args = match project.val {
    Some(value) => {
      let result : Array[String] = [value]
      for argument in forwarded {
        result.push(argument)
      }
      result
    }
    None => forwarded
  }
  let outcome = run_screenshot(screenshot_args, cwd)
  if !json {
    return outcome
  }
  if outcome.exit_code != 0 {
    return agent_wrap_failure(
      "agent.screenshot",
      ScreenshotFailed,
      outcome,
      true,
    )
  }
  let parsed = @json.parse(outcome.stdout) catch {
    _ =>
      return agent_failure(
        "agent.screenshot",
        InternalError,
        "could not parse the screenshot result",
        true,
        "",
      )
  }
  let out = match agent_json_string_field(parsed, "out") {
    Some(value) => value
    None =>
      return agent_failure(
        "agent.screenshot",
        InternalError,
        "the screenshot result has no output path",
        true,
        "",
      )
  }
  let width = agent_json_int_or(parsed, "width", 0)
  let height = agent_json_int_or(parsed, "height", 0)
  let renderer = agent_json_string_field(parsed, "renderer").unwrap_or("skia")
  let scheme = agent_json_string_field(parsed, "scheme").unwrap_or("light")
  let module_name = agent_json_string_field(parsed, "module")
  let app = agent_json_string_field(parsed, "package")
  let project_root = match project.val {
    Some(value) => resolve_path(cwd, value)
    None => cwd
  }
  let artifact : Map[String, Json] = Map([])
  artifact["path"] = Json::string(out)
  artifact["width"] = Json::number(width.to_double())
  artifact["height"] = Json::number(height.to_double())
  artifact["renderer"] = Json::string(renderer)
  artifact["scheme"] = Json::string(scheme)
  let body : Map[String, Json] = Map([])
  body["artifact"] = Json::object(artifact)
  body["diagnostics"] = Json::array([])
  agent_success(
    "agent.screenshot",
    agent_project_json(project_root, module_name, app),
    body,
  )
}

///|
fn agent_init_dir_entries(cwd : String) -> Result[Array[String], String] {
  let entries = @fs.read_dir(cwd) catch {
    _ => return Err("could not read the current directory: " + cwd)
  }
  Ok(entries.to_owned())
}

///|
fn agent_copy_generated_files(
  source_root : String,
  files : Array[String],
  target_root : String,
) -> Result[Unit, String] {
  let copied : Array[String] = []
  for file in files {
    let source = join_path(source_root, file)
    let target = join_path(target_root, file)
    match mkdir_p(parent_dir(target)) {
      Ok(_) => ()
      Err(message) => {
        for path in copied {
          @fs.remove_file(path) catch {
            _ => ()
          }
        }
        return Err(message)
      }
    }
    match copy_file(source, target) {
      Ok(_) => copied.push(target)
      Err(message) => {
        for path in copied {
          @fs.remove_file(path) catch {
            _ => ()
          }
        }
        return Err(message)
      }
    }
  }
  Ok(())
}

///|
fn run_agent_init(args : Array[String], cwd : String) -> CliOutcome {
  let json = json_requested(args)
  let here = Ref(false)
  let forwarded : Array[String] = []
  for argument in args {
    if argument == "--here" {
      here.val = true
    } else {
      forwarded.push(argument)
    }
  }
  if !here.val {
    return agent_failure(
      "agent.init",
      InvalidArguments,
      "moui agent init requires --here",
      json,
      "Usage: moui agent init --here [new options]",
    )
  }
  let entries = match agent_init_dir_entries(cwd) {
    Ok(value) => value
    Err(message) =>
      return agent_failure("agent.init", InternalError, message, json, "")
  }
  for entry in entries {
    if entry != ".git" && entry != ".DS_Store" {
      return agent_failure(
        "agent.init",
        ProjectExists,
        "the current directory is not empty: " + entry,
        json,
        "",
        hint="run `moui agent init --here` from an empty directory",
      )
    }
  }
  let new_args : Array[String] = [cwd]
  for argument in forwarded {
    new_args.push(argument)
  }
  let parsed = match parse_new_args(new_args, cwd, detect_host_platform()) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.init",
        InvalidArguments,
        message,
        json,
        new_usage(),
      )
  }
  if parsed.help {
    return stdout_outcome(new_usage())
  }
  guard parsed.options is Some(base_options) else {
    return agent_failure(
      "agent.init",
      InternalError,
      "new command options are unavailable",
      json,
      "",
    )
  }
  let staging = cwd + ".moui-init-" + @env.now().to_string()
  let options : @plan.ProjectOptions = {
    target: staging,
    id: base_options.id,
    module_name: base_options.module_name,
    title: base_options.title,
    moui_version: base_options.moui_version,
    moui_skia_renderer_version: base_options.moui_skia_renderer_version,
    template: base_options.template,
    platforms: base_options.platforms,
    bundle_id: base_options.bundle_id,
  }
  let files = match generate_project(options) {
    Ok(value) => value
    Err(message) => {
      remove_tree(staging)
      return agent_failure("agent.init", InvalidArguments, message, json, "")
    }
  }
  match agent_copy_generated_files(staging, files, cwd) {
    Ok(_) => ()
    Err(message) => {
      remove_tree(staging)
      return agent_failure("agent.init", InternalError, message, json, "")
    }
  }
  remove_tree(staging)
  if !json {
    return stdout_outcome(
      "Created MoUI project at " +
      cwd +
      "\nGenerated " +
      files.length().to_string() +
      " files.\n",
    )
  }
  let file_json : Array[Json] = files.map(file => Json::string(file))
  let body : Map[String, Json] = Map([])
  body["files"] = Json::array(file_json)
  body["diagnostics"] = Json::array([])
  agent_success(
    "agent.init",
    agent_project_json(cwd, Some(base_options.module_name), None),
    body,
  )
}
