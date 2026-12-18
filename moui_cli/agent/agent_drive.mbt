// `moui agent drive` replays a small JSON script against the committed runtime
// semantics API. Every action goes through `perform_semantics_action`; the
// script is embedded into the generated offscreen probe, so the probe and the
// host share one action protocol and no project IR is written.

///|
pub(all) struct AgentDriveOptions {
  project_root : String
  app_package : String
  script : String
  out : String
  width : Int32
  height : Int32
  scale : Double
  scheme : String
  renderer : String
  keep_temp : Bool
}

///|
pub(all) struct ParsedAgentDrive {
  help : Bool
  json : Bool
  options : AgentDriveOptions
}

///|
pub fn agent_drive_usage() -> String {
  (
    #|Usage: moui agent drive [project] --script PATH [options]
    #|
    #|Replay semantic actions against one offscreen runtime and assert on the
    #|resulting committed semantics. Screenshot steps are written as PNG files.
    #|This is not a second action protocol: actions go through the same committed
    #|semantics dispatch a host uses.
    #|
    #|Script shape:
    #|  {"steps": [
    #|    {"action": {"target": {"semanticId": "counter.increment"},
    #|                "kind": "Activate"}},
    #|    {"assert": {"contains": "Count: 1"}},
    #|    {"screenshot": "after-increment"}
    #|  ]}
    #|
    #|Targets: semanticId, nodeId, or label (exactly one).
    #|Actions: Activate, Focus, SetText, Submit, Scroll, Select, Expand,
    #|         Collapse, Dismiss, Increment, Decrement, SetNumericValue, ShowMenu.
    #|Waits:   {"wait": {"ms": 120, "frames": 2}}.
    #|Asserts: contains, notContains, present, absent, focused.
    #|
    #|Options:
    #|  --project PATH      Project or package directory. Defaults to the cwd.
    #|  --app PACKAGE       App package under the project root. Defaults to `app`.
    #|  --script PATH       Drive script JSON. Required.
    #|  --out DIR           Directory for screenshot PNGs. Defaults to `moui-drive`.
    #|  --width N           Logical width in DIPs. Defaults to 1080.
    #|  --height N          Logical height in DIPs. Defaults to 720.
    #|  --scale FACTOR      Device scale factor. Defaults to 2.0.
    #|  --scheme SCHEME     light, dark, or system. Defaults to light.
    #|  --renderer NAME     skia (default) or sun (opt-in external provider).
    #|                      Resolution: --renderer > MOUI_RENDERER >
    #|                      moui.project.json.renderer > skia.
    #|  --keep-temp         Keep the generated drive package and probe output.
    #|  --json              Emit the stable agent JSON envelope.
    #|  -h, --help          Show this help.
  )
}

///|
pub fn parse_agent_drive_args(
  args : Array[String],
  cwd : String,
) -> Result[ParsedAgentDrive, String] {
  let project : Ref[String?] = Ref(None)
  let app_package = Ref("app")
  let script : Ref[String?] = Ref(None)
  let out = Ref("moui-drive")
  let width = Ref(1080)
  let height = Ref(720)
  let scale = Ref(2.0)
  let scheme = Ref("light")
  let renderer : Ref[String?] = Ref(None)
  let keep_temp = Ref(false)
  let help = Ref(false)
  let json = Ref(false)
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    let (name, inline) = option_parts(argument)
    match name {
      "--project"
      | "--app"
      | "--script"
      | "--out"
      | "--width"
      | "--height"
      | "--scale"
      | "--scheme"
      | "--renderer" => {
        let (value, next) = match option_value(args, index, inline, name) {
          Ok(result) => result
          Err(message) => return Err(message)
        }
        match name {
          "--project" => project.val = Some(value)
          "--app" => app_package.val = value
          "--script" => {
            if value == "" {
              return Err("--script requires a path")
            }
            script.val = Some(value)
          }
          "--out" => out.val = value
          "--width" =>
            match screenshot_parse_int(value) {
              Some(parsed) =>
                if parsed <= 0 {
                  return Err("--width must be a positive integer")
                } else {
                  width.val = parsed
                }
              None => return Err("invalid --width: " + value)
            }
          "--height" =>
            match screenshot_parse_int(value) {
              Some(parsed) =>
                if parsed <= 0 {
                  return Err("--height must be a positive integer")
                } else {
                  height.val = parsed
                }
              None => return Err("invalid --height: " + value)
            }
          "--scale" =>
            match screenshot_parse_double(value) {
              Some(parsed) =>
                if parsed <= 0.0 || parsed > 8.0 {
                  return Err("--scale must be in (0, 8]")
                } else {
                  scale.val = parsed
                }
              None => return Err("invalid --scale: " + value)
            }
          "--scheme" => {
            let normalized = value.to_lower()
            if normalized != "light" &&
              normalized != "dark" &&
              normalized != "system" {
              return Err("--scheme must be light, dark, or system")
            }
            scheme.val = normalized
          }
          "--renderer" => {
            let normalized = value.to_lower()
            if normalized != "skia" && normalized != "sun" {
              return Err(
                "--renderer must be skia or sun, got: " +
                value +
                " (refusing to fall back to skia)",
              )
            }
            renderer.val = Some(normalized)
          }
          _ => ()
        }
        index = next
      }
      "--keep-temp" | "--json" | "-h" | "--help" => {
        match flag_without_value(inline, name) {
          Ok(_) => ()
          Err(message) => return Err(message)
        }
        match name {
          "--keep-temp" => keep_temp.val = true
          "--json" => json.val = true
          "-h" | "--help" => help.val = true
          _ => ()
        }
        index += 1
      }
      _ if argument.has_prefix("-") =>
        return Err("unknown option for moui agent drive: " + name)
      _ => {
        match project.val {
          None => project.val = Some(argument)
          Some(_) =>
            return Err("moui agent drive accepts at most one project path")
        }
        index += 1
      }
    }
  }
  let script_path = match script.val {
    Some(value) => resolve_path(cwd, value)
    None => return Err("moui agent drive requires --script PATH")
  }
  let project_root = match project.val {
    Some(value) => resolve_path(cwd, value)
    None => cwd
  }
  let renderer = if help.val {
    "skia"
  } else {
    match @rt.resolve_project_renderer(project_root, renderer.val) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
  }
  Ok({
    help: help.val,
    json: json.val,
    options: {
      project_root,
      app_package: app_package.val,
      script: script_path,
      out: resolve_path(cwd, out.val),
      width: width.val,
      height: height.val,
      scale: scale.val,
      scheme: scheme.val,
      renderer,
      keep_temp: keep_temp.val,
    },
  })
}

///|
pub fn agent_drive_number(value : Json, key : String) -> Double? {
  match agent_json_field(value, key) {
    Some(Number(number, repr=_)) => Some(number)
    _ => None
  }
}

///|
pub fn agent_drive_is_object(value : Json) -> Bool {
  match value {
    Object(_) => true
    _ => false
  }
}

///|
pub fn agent_drive_semantic_id_valid(text : String) -> Bool {
  if text == "" {
    return false
  }
  if @utf8.encode(text[:], bom=false).length() > 255 {
    return false
  }
  for ch in text {
    let code = ch.to_int()
    if code <= 0x1F ||
      (code >= 0x7F && code <= 0x9F) ||
      code == 0x20 ||
      code == 0xA0 ||
      code == 0x1680 ||
      (code >= 0x2000 && code <= 0x200A) ||
      code == 0x2028 ||
      code == 0x2029 ||
      code == 0x202F ||
      code == 0x205F ||
      code == 0x3000 {
      return false
    }
  }
  true
}

///|
pub fn agent_drive_node_id_valid(text : String) -> Bool {
  if text == "" {
    return false
  }
  for ch in text {
    if ch < '0' || ch > '9' {
      return false
    }
  }
  true
}

///|
pub fn agent_drive_validate_target(
  value : Json,
  scope : String,
) -> Result[Unit, String] {
  if !agent_drive_is_object(value) {
    return Err(scope + " must be an object")
  }
  let semantic = agent_json_field(value, "semanticId")
  let node = agent_json_field(value, "nodeId")
  let label = agent_json_field(value, "label")
  let mut count = 0
  match semantic {
    Some(_) => count += 1
    None => ()
  }
  match node {
    Some(_) => count += 1
    None => ()
  }
  match label {
    Some(_) => count += 1
    None => ()
  }
  if count != 1 {
    return Err(scope + " needs exactly one of semanticId, nodeId, or label")
  }
  match semantic {
    Some(_) =>
      match agent_json_string_field(value, "semanticId") {
        Some(text) =>
          if !agent_drive_semantic_id_valid(text) {
            return Err(scope + ": invalid semanticId: " + text)
          }
        None => return Err(scope + ".semanticId must be a string")
      }
    None => ()
  }
  match node {
    Some(_) =>
      match agent_json_string_field(value, "nodeId") {
        Some(text) =>
          if !agent_drive_node_id_valid(text) {
            return Err(scope + ": invalid nodeId: " + text)
          }
        None => return Err(scope + ".nodeId must be a string")
      }
    None => ()
  }
  match label {
    Some(_) =>
      match agent_json_string_field(value, "label") {
        Some(text) =>
          if text == "" {
            return Err(scope + ".label must not be empty")
          }
        None => return Err(scope + ".label must be a string")
      }
    None => ()
  }
  Ok(())
}

///|
pub fn agent_drive_validate_action(
  value : Json,
  scope : String,
) -> Result[Unit, String] {
  if !agent_drive_is_object(value) {
    return Err(scope + ".action must be an object")
  }
  let kind = match agent_json_string_field(value, "kind") {
    Some(value) => value
    None => return Err(scope + ".action.kind must be a string")
  }
  match agent_json_field(value, "target") {
    Some(target) =>
      match agent_drive_validate_target(target, scope + ".action.target") {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
    None => return Err(scope + ".action.target is required")
  }
  match kind {
    "Activate"
    | "Focus"
    | "Submit"
    | "Select"
    | "Expand"
    | "Collapse"
    | "Dismiss"
    | "Increment"
    | "Decrement"
    | "ShowMenu" => Ok(())
    "SetText" =>
      match agent_json_field(value, "text") {
        Some(String(_)) => Ok(())
        _ => Err(scope + ".action.text must be a string")
      }
    "Scroll" =>
      match agent_json_string_field(value, "direction") {
        Some(direction) => {
          let normalized = direction.to_lower()
          if normalized == "up" ||
            normalized == "down" ||
            normalized == "left" ||
            normalized == "right" ||
            normalized == "forward" ||
            normalized == "backward" {
            Ok(())
          } else {
            Err(
              scope +
              ".action.direction must be up, down, left, right, forward, or backward",
            )
          }
        }
        None => Err(scope + ".action.direction must be a string")
      }
    "SetNumericValue" =>
      match agent_drive_number(value, "value") {
        Some(_) => Ok(())
        None => Err(scope + ".action.value must be a number")
      }
    _ => Err(scope + ".action.kind is not supported: " + kind)
  }
}

///|
pub fn agent_drive_validate_wait(
  value : Json,
  scope : String,
) -> Result[Unit, String] {
  if !agent_drive_is_object(value) {
    return Err(scope + ".wait must be an object")
  }
  match agent_drive_number(value, "ms") {
    Some(ms) =>
      if ms < 0.0 || ms > 600000.0 {
        return Err(scope + ".wait.ms must be in [0, 600000]")
      }
    None => ()
  }
  match agent_drive_number(value, "frames") {
    Some(frames) => {
      let integer = frames.to_int()
      if frames != integer.to_double() || integer < 1 || integer > 1000 {
        return Err(scope + ".wait.frames must be an integer in [1, 1000]")
      }
    }
    None => ()
  }
  Ok(())
}

///|
pub fn agent_drive_validate_assert(
  value : Json,
  scope : String,
) -> Result[Unit, String] {
  if !agent_drive_is_object(value) {
    return Err(scope + ".assert must be an object")
  }
  let contains = agent_json_field(value, "contains")
  let not_contains = agent_json_field(value, "notContains")
  let present = agent_json_field(value, "present")
  let absent = agent_json_field(value, "absent")
  let focused = agent_json_field(value, "focused")
  let mut count = 0
  match contains {
    Some(_) => count += 1
    None => ()
  }
  match not_contains {
    Some(_) => count += 1
    None => ()
  }
  match present {
    Some(_) => count += 1
    None => ()
  }
  match absent {
    Some(_) => count += 1
    None => ()
  }
  match focused {
    Some(_) => count += 1
    None => ()
  }
  if count != 1 {
    return Err(
      scope +
      ".assert needs exactly one of contains, notContains, present, absent, or focused",
    )
  }
  match contains {
    Some(_) =>
      match agent_json_string_field(value, "contains") {
        Some(text) =>
          if text == "" {
            return Err(scope + ".assert.contains must not be empty")
          }
        None => return Err(scope + ".assert.contains must be a string")
      }
    None => ()
  }
  match not_contains {
    Some(_) =>
      match agent_json_string_field(value, "notContains") {
        Some(text) =>
          if text == "" {
            return Err(scope + ".assert.notContains must not be empty")
          }
        None => return Err(scope + ".assert.notContains must be a string")
      }
    None => ()
  }
  for key in ["present", "absent", "focused"] {
    match agent_json_field(value, key) {
      Some(target) =>
        match agent_drive_validate_target(target, scope + ".assert." + key) {
          Ok(_) => ()
          Err(message) => return Err(message)
        }
      None => ()
    }
  }
  Ok(())
}

///|
pub fn agent_drive_screenshot_name_valid(name : String) -> Bool {
  if name == "" || name == "." || name == ".." || name.length() > 128 {
    return false
  }
  for ch in name {
    let code = ch.to_int()
    let allowed = (code >= 48 && code <= 57) ||
      (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) ||
      code == 45 ||
      code == 46 ||
      code == 95
    if !allowed {
      return false
    }
  }
  true
}

///|
pub fn agent_drive_validate_screenshot(
  value : Json,
  scope : String,
) -> Result[Unit, String] {
  match value {
    True => Ok(())
    String(name) =>
      if agent_drive_screenshot_name_valid(name) {
        Ok(())
      } else {
        Err(
          scope +
          ".screenshot name must use letters, digits, '.', '-', or '_' (max 128)",
        )
      }
    _ => Err(scope + ".screenshot must be a name string or true")
  }
}

///|
pub fn agent_drive_validate_step(
  value : Json,
  index : Int32,
) -> Result[Unit, String] {
  let scope = "steps[" + index.to_string() + "]"
  if !agent_drive_is_object(value) {
    return Err(scope + " must be an object")
  }
  let mut count = 0
  for key in ["action", "wait", "assert", "screenshot"] {
    match agent_json_field(value, key) {
      Some(_) => count += 1
      None => ()
    }
  }
  if count != 1 {
    return Err(
      scope + " needs exactly one of action, wait, assert, or screenshot",
    )
  }
  match agent_json_field(value, "action") {
    Some(action) =>
      match agent_drive_validate_action(action, scope) {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
    None => ()
  }
  match agent_json_field(value, "wait") {
    Some(wait) =>
      match agent_drive_validate_wait(wait, scope) {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
    None => ()
  }
  match agent_json_field(value, "assert") {
    Some(assertion) =>
      match agent_drive_validate_assert(assertion, scope) {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
    None => ()
  }
  match agent_json_field(value, "screenshot") {
    Some(screenshot) =>
      match agent_drive_validate_screenshot(screenshot, scope) {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
    None => ()
  }
  Ok(())
}

///|
pub fn agent_drive_validate_script(value : Json) -> Result[Unit, String] {
  if !agent_drive_is_object(value) {
    return Err("drive script must be a JSON object")
  }
  let steps = match agent_json_field(value, "steps") {
    Some(Array(items)) => items
    _ => return Err("drive script needs a steps array")
  }
  if steps.is_empty() {
    return Err("drive script needs at least one step")
  }
  if steps.length() > 200 {
    return Err("drive script has too many steps (max 200)")
  }
  for index in 0..<steps.length() {
    match agent_drive_validate_step(steps[index], index) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
  }
  Ok(())
}

///|
pub fn agent_drive_error_for(message : String) -> AgentErrorCode {
  if message.contains("no moon.mod") ||
    message.contains("could not read moon.mod") {
    MoonModMissing
  } else if message.contains("app package not found") {
    AppPackageMissing
  } else {
    ProjectNotFound
  }
}

///|
pub fn agent_drive_failure_with_report(
  project : Json,
  message : String,
  report : Json?,
  json : Bool,
) -> CliOutcome {
  if !json {
    return {
      exit_code: 1,
      stdout: "",
      stderr: "[moui agent drive] " + message + "\n",
    }
  }
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["ok"] = Json::boolean(false)
  fields["tool"] = Json::string("agent.drive")
  fields["toolVersion"] = Json::string(cli_version())
  fields["project"] = project
  match report {
    Some(value) => {
      match agent_json_field(value, "steps") {
        Some(steps) => fields["steps"] = steps
        None => ()
      }
      match agent_json_field(value, "diagnostics") {
        Some(diagnostics) => fields["diagnostics"] = diagnostics
        None => ()
      }
    }
    None => ()
  }
  let error : Map[String, Json] = Map([])
  error["code"] = Json::string(DriveFailed.name())
  error["message"] = Json::string(message)
  error["hint"] = Json::string(
    "fix the failing step or assertion and re-run `moui agent drive`",
  )
  let docs : Array[Json] = DriveFailed.docs().map(doc => Json::string(doc))
  error["docs"] = Json::array(docs)
  fields["error"] = Json::object(error)
  let text = Json::object(fields).stringify(indent=2) + "\n"
  { exit_code: 1, stdout: "", stderr: text, }
}

///|
pub fn agent_drive_error_message(report : Json) -> String {
  match agent_json_field(report, "error") {
    Some(error) =>
      match agent_json_string_field(error, "message") {
        Some(message) =>
          match agent_json_int_field(error, "step") {
            Some(step) => "step " + step.to_string() + " failed: " + message
            None => message
          }
        None => "drive step failed"
      }
    None => "drive step failed"
  }
}

///|
pub fn run_agent_drive(args : Array[String], cwd : String) -> CliOutcome {
  let json = json_requested(args)
  let parsed = match parse_agent_drive_args(args, cwd) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.drive",
        InvalidArguments,
        message,
        json,
        agent_drive_usage(),
      )
  }
  if parsed.help {
    return stdout_outcome(agent_drive_usage())
  }
  let options = parsed.options
  let project_is_dir = @fs.is_dir(options.project_root) catch { _ => false }
  if !project_is_dir {
    return agent_failure(
      "agent.drive",
      ProjectNotFound,
      "project directory not found: " + options.project_root,
      parsed.json,
      agent_drive_usage(),
      hint="pass --project PATH or run from a MoUI project directory",
    )
  }
  let target = match
    screenshot_resolve_target(options.project_root, options.app_package) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.drive",
        agent_drive_error_for(message),
        message,
        parsed.json,
        agent_drive_usage(),
      )
  }
  match screenshot_app_exposes_program(target.app_dir) {
    Ok(true) => ()
    Ok(false) =>
      return agent_failure(
        "agent.drive",
        ProgramMissing,
        "app package " +
        target.app_import +
        " must expose `pub fn program() -> @moui.Program[Model, Msg]`",
        parsed.json,
        agent_drive_usage(),
      )
    Err(message) =>
      return agent_failure(
        "agent.drive",
        InternalError,
        message,
        parsed.json,
        agent_drive_usage(),
      )
  }
  let moon_mod_text = read_file_string_optional(
    join_path(target.module_root, "moon.mod"),
  ).unwrap_or("")
  let renderer_module = if options.renderer == "sun" {
    "wzzc-dev/moui_sun_renderer"
  } else {
    "wzzc-dev/moui_skia_renderer"
  }
  if !screenshot_has_dependency(moon_mod_text, renderer_module) {
    return agent_failure(
      "agent.drive",
      RendererDependencyMissing,
      @rt.project_missing_renderer_message(target.module_name, options.renderer),
      parsed.json,
      agent_drive_usage(),
    )
  }
  let script_text = match read_file_string_optional(options.script) {
    Some(value) => value
    None =>
      return agent_failure(
        "agent.drive",
        InvalidArguments,
        "could not read drive script: " + options.script,
        parsed.json,
        agent_drive_usage(),
      )
  }
  let script_json = @json.parse(script_text) catch {
    _ =>
      return agent_failure(
        "agent.drive",
        InvalidArguments,
        "drive script is not valid JSON: " + options.script,
        parsed.json,
        agent_drive_usage(),
      )
  }
  match agent_drive_validate_script(script_json) {
    Ok(_) => ()
    Err(message) =>
      return agent_failure(
        "agent.drive",
        InvalidArguments,
        message,
        parsed.json,
        agent_drive_usage(),
      )
  }
  let package_dir = match
    screenshot_write_package(
      target,
      options.renderer,
      drive_script=Some(script_text),
    ) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.drive",
        InternalError,
        message,
        parsed.json,
        agent_drive_usage(),
      )
  }
  let temp_out = join_path(
    process_tmp_dir(),
    "moui-agent-drive-" + @env.now().to_string(),
  )
  let cleanup = fn() {
    if !options.keep_temp {
      screenshot_cleanup(package_dir, false)
      remove_tree(temp_out)
    }
  }
  match create_dir_if_missing(temp_out) {
    Ok(_) => ()
    Err(message) => {
      cleanup()
      return agent_failure(
        "agent.drive",
        InternalError,
        message,
        parsed.json,
        agent_drive_usage(),
      )
    }
  }
  let run_result = process_exec_argv(
    [
      "moon",
      "run",
      "moui_screenshot_tmp",
      "--target",
      "native",
      "--",
      "--mode",
      "drive",
      "--out",
      temp_out,
      "--width",
      options.width.to_string(),
      "--height",
      options.height.to_string(),
      "--scale",
      options.scale.to_string(),
      "--scheme",
      options.scheme,
    ],
    cwd=target.module_root,
    capture=true,
    timeout_ms=600000,
  )
  let report_text = read_file_string_optional(join_path(temp_out, "drive.json"))
  let report = match report_text {
    Some(text) => {
      let parsed = try @json.parse(text) catch {
        _ => Json::null()
      } noraise {
        value => value
      }
      match parsed {
        Null => None
        _ => Some(parsed)
      }
    }
    None => None
  }
  let project = agent_project_json(
    target.module_root,
    Some(target.module_name),
    Some(target.app_relative),
  )
  let run_error = match run_result {
    Ok(result) =>
      if result.exit_code != 0 {
        Some(
          "offscreen drive failed (moon exit " +
          result.exit_code.to_string() +
          "):\n" +
          result.stderr,
        )
      } else {
        None
      }
    Err(message) => Some(message)
  }
  let report_error = match report {
    Some(value) =>
      match agent_json_field(value, "ok") {
        Some(True) => None
        Some(False) => Some(agent_drive_error_message(value))
        _ => Some("drive.json has no ok flag")
      }
    None => None
  }
  let failure = match run_error {
    Some(message) => Some(message)
    None => report_error
  }
  if failure is Some(message) {
    cleanup()
    return agent_drive_failure_with_report(
      project,
      message,
      report,
      parsed.json,
    )
  }
  let report = match report {
    Some(value) => value
    None => {
      cleanup()
      return agent_drive_failure_with_report(
        project,
        "the drive probe wrote no drive.json",
        None,
        parsed.json,
      )
    }
  }
  let steps = match agent_json_field(report, "steps") {
    Some(Array(items)) => items
    Some(_) =>
      return agent_drive_failure_with_report(
        project,
        "drive.json steps must be an array",
        Some(report),
        parsed.json,
      )
    None => []
  }
  let artifacts : Array[Json] = []
  let mut screenshot_count = 0
  let mut png_error : String? = None
  for step in steps {
    match agent_json_string_field(step, "file") {
      Some(file) => {
        let base = if file.has_suffix(".rgba") {
          file[:file.length() - 5].to_owned()
        } else {
          file
        }
        let meta_path = join_path(temp_out, base + ".meta")
        let rgba_path = join_path(temp_out, file)
        let meta = match screenshot_read_meta(meta_path) {
          Ok(value) => value
          Err(message) => {
            png_error = Some(message)
            continue
          }
        }
        let (width, height, row_bytes) = meta
        let pixels = match read_file_bytes_optional(rgba_path) {
          Some(value) => value
          None => {
            png_error = Some("could not read drive screenshot: " + rgba_path)
            continue
          }
        }
        let encoded = try
          png_encode_rgba(width, height, row_bytes, pixels)
        catch {
          _ => None
        } noraise {
          value => Some(value)
        }
        let bytes = match encoded {
          Some(value) => value
          None => {
            png_error = Some("could not encode " + base + " as PNG")
            continue
          }
        }
        match mkdir_p(options.out) {
          Ok(_) => ()
          Err(message) => {
            png_error = Some(message)
            continue
          }
        }
        let png_path = join_path(options.out, base + ".png")
        match write_file_bytes_result(png_path, bytes) {
          Ok(_) => {
            screenshot_count += 1
            let artifact : Map[String, Json] = Map([])
            artifact["name"] = Json::string(base)
            artifact["path"] = Json::string(png_path)
            artifact["width"] = Json::number(width.to_double())
            artifact["height"] = Json::number(height.to_double())
            artifacts.push(Json::object(artifact))
          }
          Err(message) => png_error = Some(message)
        }
      }
      None => ()
    }
  }
  match png_error {
    Some(message) => {
      cleanup()
      return agent_drive_failure_with_report(
        project,
        message,
        Some(report),
        parsed.json,
      )
    }
    None => ()
  }
  cleanup()
  let diagnostics = match agent_json_field(report, "diagnostics") {
    Some(value) => value
    None => Json::array([])
  }
  if !parsed.json {
    let builder = StringBuilder()
    builder.write_string(
      "[moui agent drive] " + steps.length().to_string() + " step(s) passed\n",
    )
    for artifact in artifacts {
      builder.write_string(
        "[drive] screenshot " +
        agent_json_string_field(artifact, "path").unwrap_or("") +
        "\n",
      )
    }
    return stdout_outcome(builder.to_string())
  }
  let summary : Map[String, Json] = Map([])
  summary["steps"] = Json::number(steps.length().to_double())
  summary["screenshots"] = Json::number(screenshot_count.to_double())
  let body : Map[String, Json] = Map([])
  body["steps"] = Json::array(steps)
  body["artifacts"] = Json::array(artifacts)
  body["diagnostics"] = diagnostics
  body["summary"] = Json::object(summary)
  body["renderer"] = Json::string(options.renderer)
  body["scheme"] = Json::string(options.scheme)
  if options.keep_temp {
    body["tempDir"] = Json::string(temp_out)
  }
  agent_success("agent.drive", project, body)
}
