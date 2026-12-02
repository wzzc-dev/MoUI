// Agent-facing CLI surface. Every `moui agent` command emits one stable JSON
// envelope so external agent hosts can consume fixed argv commands without
// scraping human text. Reports are derived per invocation; no project IR is
// written or persisted.

///|
priv enum AgentErrorCode {
  InvalidArguments
  ProjectNotFound
  ProjectExists
  MoonModMissing
  AppPackageMissing
  ProgramMissing
  RendererDependencyMissing
  ToolchainMissing
  BuildFailed
  TestFailed
  InspectFailed
  ScreenshotFailed
  InternalError
}

///|
fn AgentErrorCode::name(self : AgentErrorCode) -> String {
  match self {
    InvalidArguments => "invalid_arguments"
    ProjectNotFound => "project_not_found"
    ProjectExists => "project_exists"
    MoonModMissing => "moon_mod_missing"
    AppPackageMissing => "app_package_missing"
    ProgramMissing => "program_missing"
    RendererDependencyMissing => "renderer_dependency_missing"
    ToolchainMissing => "toolchain_missing"
    BuildFailed => "build_failed"
    TestFailed => "test_failed"
    InspectFailed => "inspect_failed"
    ScreenshotFailed => "screenshot_failed"
    InternalError => "internal_error"
  }
}

///|
fn AgentErrorCode::exit_code(self : AgentErrorCode) -> Int32 {
  match self {
    InvalidArguments
    | ProjectNotFound
    | ProjectExists
    | MoonModMissing
    | AppPackageMissing
    | ProgramMissing
    | RendererDependencyMissing => 2
    _ => 1
  }
}

///|
fn agent_usage() -> String {
  (
    #|Usage: moui agent <command> [options]
    #|
    #|Commands:
    #|  inspect    Read one committed runtime report (view/layout/render/semantics)
    #|             through an offscreen one-frame probe. Read-only.
    #|  validate   Aggregate doctor, build, test, and existing runtime evidence.
    #|             Read-only apart from compiler output directories.
    #|  screenshot Render the app to a PNG. Write operation.
    #|  init       Create a project in the current directory. Write operation.
    #|
    #|All commands accept --json for the stable agent envelope.
    #|
    #|Use `moui agent <command> --help` for command options.
  )
}

///|
fn agent_project_json(
  root : String,
  module_name : String?,
  app : String?,
) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["root"] = Json::string(root)
  fields["module"] = match module_name {
    Some(value) => Json::string(value)
    None => Json::null()
  }
  fields["app"] = match app {
    Some(value) => Json::string(value)
    None => Json::null()
  }
  Json::object(fields)
}

///|
fn agent_success(
  tool : String,
  project : Json,
  body : Map[String, Json],
) -> CliOutcome {
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["ok"] = Json::boolean(true)
  fields["tool"] = Json::string(tool)
  fields["toolVersion"] = Json::string(cli_version())
  fields["project"] = project
  for key, value in body {
    fields[key] = value
  }
  let text = Json::object(fields).stringify(indent=2) + "\n"
  { exit_code: 0, stdout: text, stderr: "", }
}

///|
fn agent_failure(
  tool : String,
  code : AgentErrorCode,
  message : String,
  json : Bool,
  usage : String,
  hint~ : String = "",
) -> CliOutcome {
  let exit_code = code.exit_code()
  if json {
    let error : Map[String, Json] = Map([])
    error["code"] = Json::string(code.name())
    error["message"] = Json::string(message)
    error["hint"] = Json::string(hint)
    let fields : Map[String, Json] = Map([])
    fields["schemaVersion"] = Json::number(1.0)
    fields["ok"] = Json::boolean(false)
    fields["tool"] = Json::string(tool)
    fields["toolVersion"] = Json::string(cli_version())
    fields["error"] = Json::object(error)
    let text = Json::object(fields).stringify(indent=2) + "\n"
    { exit_code, stdout: "", stderr: text, }
  } else {
    let text = if usage == "" {
      "[moui agent error] " + code.name() + ": " + message + "\n"
    } else {
      "[moui agent error] " + code.name() + ": " + message + "\n\n" + usage
    }
    { exit_code, stdout: "", stderr: text, }
  }
}

///|
fn agent_json_field(value : Json, key : String) -> Json? {
  match value {
    Object(fields) => fields.get(key)
    _ => None
  }
}

///|
fn agent_json_string_field(value : Json, key : String) -> String? {
  match agent_json_field(value, key) {
    Some(String(text)) => Some(text)
    _ => None
  }
}

///|
fn agent_json_int_field(value : Json, key : String) -> Int32? {
  match agent_json_field(value, key) {
    Some(Number(number, repr=_)) => Some(number.to_int())
    _ => None
  }
}

///|
fn agent_json_nested_int(
  value : Json,
  first : String,
  second : String,
) -> Int32? {
  match agent_json_field(value, first) {
    Some(inner) => agent_json_int_field(inner, second)
    None => None
  }
}

///|
fn agent_json_int_or(value : Json, key : String, fallback : Int32) -> Int32 {
  agent_json_int_field(value, key).unwrap_or(fallback)
}

///|
fn agent_json_nested_int_or(
  value : Json,
  first : String,
  second : String,
  fallback : Int32,
) -> Int32 {
  agent_json_nested_int(value, first, second).unwrap_or(fallback)
}

///|
fn agent_json_error_message(text : String) -> String? {
  let parsed = @json.parse(text) catch { _ => return None }
  match agent_json_field(parsed, "error") {
    Some(error) => agent_json_string_field(error, "message")
    None => None
  }
}

///|
fn agent_wrap_failure(
  tool : String,
  code : AgentErrorCode,
  outcome : CliOutcome,
  json : Bool,
) -> CliOutcome {
  if !json || outcome.exit_code == 0 {
    return outcome
  }
  let message = agent_json_error_message(outcome.stderr).unwrap_or(
    outcome.stderr,
  )
  agent_failure(tool, code, message, true, "")
}

///|
fn agent_truncate_detail(text : String, limit : Int32) -> String {
  if text.length() <= limit {
    text
  } else {
    text[:limit].to_owned() + "\n... (truncated)"
  }
}

///|
fn run_agent_command(args : Array[String], cwd : String) -> CliOutcome {
  if args.is_empty() {
    return stdout_outcome(agent_usage())
  }
  match args[0] {
    "-h" | "--help" => stdout_outcome(agent_usage())
    "inspect" => run_agent_inspect(args[1:].to_owned(), cwd)
    "validate" => run_agent_validate(args[1:].to_owned(), cwd)
    "screenshot" => run_agent_screenshot(args[1:].to_owned(), cwd)
    "init" => run_agent_init(args[1:].to_owned(), cwd)
    command =>
      agent_failure(
        "agent",
        InvalidArguments,
        "unknown moui agent command: " + command,
        json_requested(args),
        agent_usage(),
      )
  }
}
