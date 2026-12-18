// `moui agent screenshot` and `moui agent init` are thin adapters over the
// existing write commands. They are intentionally absent from the skill pack's
// read-only command list: agents call them as ordinary tools under the host's
// existing approval policy.

///|
pub fn agent_screenshot_usage() -> String {
  (
    #|Usage: moui agent screenshot [project] [options]
    #|
    #|Render the app to a PNG. Add --baseline to compare against an earlier PNG
    #|and write a red-on-white diff image for changed pixels.
    #|
    #|Options:
    #|  --app PACKAGE          App package under the project root. Defaults to `app`.
    #|  --out PATH             Output PNG path (or directory).
    #|  --width N              Logical width in DIPs. Defaults to 1080.
    #|  --height N             Logical height in DIPs. Defaults to 720.
    #|  --scale FACTOR         Device scale factor. Defaults to 2.0.
    #|  --scheme SCHEME        light, dark, or system. Defaults to light.
    #|  --renderer NAME        skia (default) or sun (opt-in external provider).
    #|  --baseline PATH        Compare the rendered PNG with this RGBA PNG.
    #|                         Requires --json; mismatch exits 1.
    #|  --max-diff-pixels N    Allow up to N changed pixels (default 0).
    #|  --keep-temp            Keep the generated render package.
    #|  --json                 Emit the stable agent JSON envelope.
    #|  -h, --help             Show this help.
  )
}

///|
pub fn run_agent_screenshot(args : Array[String], cwd : String) -> CliOutcome {
  if args.contains("-h") || args.contains("--help") {
    return stdout_outcome(agent_screenshot_usage())
  }
  let json = json_requested(args)
  let project : Ref[String?] = Ref(None)
  let baseline : Ref[String?] = Ref(None)
  let max_diff_pixels = Ref(0)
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
    } else if name == "--baseline" {
      if baseline.val is Some(_) {
        return agent_failure(
          "agent.screenshot",
          InvalidArguments,
          "--baseline may only be supplied once",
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
      baseline.val = Some(value)
      index = next
    } else if name == "--max-diff-pixels" {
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
      let parsed = match screenshot_parse_int(value) {
        Some(number) => number
        None =>
          return agent_failure(
            "agent.screenshot",
            InvalidArguments,
            "invalid --max-diff-pixels: " + value,
            json,
            "",
          )
      }
      if parsed < 0 {
        return agent_failure(
          "agent.screenshot",
          InvalidArguments,
          "--max-diff-pixels must be zero or positive",
          json,
          "",
        )
      }
      max_diff_pixels.val = parsed
      index = next
    } else {
      forwarded.push(argument)
      index += 1
    }
  }
  if baseline.val is Some(_) && !json {
    return agent_failure(
      "agent.screenshot",
      InvalidArguments,
      "--baseline requires --json so the diff result stays machine-readable",
      false,
      "",
      hint="add --json to the screenshot command",
    )
  }
  if baseline.val is None && max_diff_pixels.val > 0 {
    return agent_failure(
      "agent.screenshot",
      InvalidArguments,
      "--max-diff-pixels requires --baseline",
      json,
      "",
    )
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
  let project_json = agent_project_json(project_root, module_name, app)
  let artifact : Map[String, Json] = Map([])
  artifact["path"] = Json::string(out)
  artifact["width"] = Json::number(width.to_double())
  artifact["height"] = Json::number(height.to_double())
  artifact["renderer"] = Json::string(renderer)
  artifact["scheme"] = Json::string(scheme)
  let body : Map[String, Json] = Map([])
  body["artifact"] = Json::object(artifact)
  body["diagnostics"] = Json::array([])
  let baseline_path = match baseline.val {
    Some(value) => resolve_path(cwd, value)
    None => return agent_success("agent.screenshot", project_json, body)
  }
  let current_bytes = match read_file_bytes_optional(out) {
    Some(value) => value
    None =>
      return agent_failure(
        "agent.screenshot",
        InternalError,
        "could not read the rendered screenshot: " + out,
        true,
        "",
      )
  }
  let baseline_bytes = match read_file_bytes_optional(baseline_path) {
    Some(value) => value
    None =>
      return agent_failure(
        "agent.screenshot",
        InvalidArguments,
        "baseline not found: " + baseline_path,
        true,
        "",
        hint="capture a baseline with `moui agent screenshot --out PATH --json` first",
      )
  }
  let current_image = match png_decode_rgba(current_bytes) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.screenshot",
        InternalError,
        "could not decode the rendered PNG: " + message,
        true,
        "",
      )
  }
  let baseline_image = match png_decode_rgba(baseline_bytes) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.screenshot",
        InvalidArguments,
        "baseline is not an 8-bit RGBA PNG: " + message,
        true,
        "",
        hint="use a PNG written by `moui agent screenshot` as the baseline",
      )
  }
  let comparison = screenshot_diff_from_images(
    current_image,
    baseline_image,
    max_diff_pixels.val,
  )
  let diff_path : String? = match comparison.diff_png {
    Some(bytes) => {
      let path = screenshot_diff_path(out)
      let parent = parent_dir(path)
      if parent != "" && parent != "." {
        match mkdir_p(parent) {
          Ok(_) => ()
          Err(message) =>
            return agent_failure(
              "agent.screenshot",
              InternalError,
              message,
              true,
              "",
            )
        }
      }
      match write_file_bytes_result(path, bytes) {
        Ok(_) => Some(path)
        Err(message) =>
          return agent_failure(
            "agent.screenshot",
            InternalError,
            message,
            true,
            "",
          )
      }
    }
    None => None
  }
  body["diff"] = screenshot_diff_json(
    comparison.diff,
    baseline_path,
    out,
    diff_path,
  )
  if !comparison.diff.matched {
    let failure_body : Map[String, Json] = Map([])
    failure_body["project"] = project_json
    failure_body["artifact"] = Json::object(artifact)
    failure_body["diff"] = screenshot_diff_json(
      comparison.diff,
      baseline_path,
      out,
      diff_path,
    )
    failure_body["diagnostics"] = Json::array([])
    return agent_failure_with_body(
      "agent.screenshot",
      BaselineMismatch,
      screenshot_diff_message(comparison.diff),
      "review diffPath or pass --max-diff-pixels N to allow a threshold",
      failure_body,
    )
  }
  agent_success("agent.screenshot", project_json, body)
}

///|
pub fn agent_init_dir_entries(cwd : String) -> Result[Array[String], String] {
  let entries = @fs.read_dir(cwd) catch {
    _ => return Err("could not read the current directory: " + cwd)
  }
  Ok(entries.to_owned())
}

///|
pub fn agent_copy_generated_files(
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
pub fn run_agent_init(args : Array[String], cwd : String) -> CliOutcome {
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
    renderer: base_options.renderer,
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
