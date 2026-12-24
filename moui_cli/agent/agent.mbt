// Agent-facing CLI surface. Every `moui agent` command emits one stable JSON
// envelope so external agent hosts can consume fixed argv commands without
// scraping human text. Reports are derived per invocation; no project IR is
// written or persisted.

///|
pub(all) enum AgentErrorCode {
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
  BaselineMismatch
  DriveFailed
  RuntimeEvidenceMissing
  InternalError
}

///|
pub fn AgentErrorCode::name(self : AgentErrorCode) -> String {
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
    BaselineMismatch => "baseline_mismatch"
    DriveFailed => "drive_failed"
    RuntimeEvidenceMissing => "runtime_evidence_missing"
    InternalError => "internal_error"
  }
}

///|
pub fn AgentErrorCode::exit_code(self : AgentErrorCode) -> Int32 {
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
pub fn AgentErrorCode::docs(self : AgentErrorCode) -> Array[String] {
  match self {
    InvalidArguments => ["docs/agent-semantics.md"]
    ProjectNotFound | ProjectExists => ["moui_cli/README.md"]
    MoonModMissing | AppPackageMissing =>
      ["docs/moui-app-package-boundary.md", "docs/examples.md"]
    ProgramMissing => ["docs/examples.md"]
    RendererDependencyMissing => ["docs/renderer-capability-report.md"]
    ToolchainMissing => ["docs/development.md", "docs/testing.md"]
    BuildFailed | TestFailed => ["docs/testing.md"]
    RuntimeEvidenceMissing => ["docs/testing.md", "moui_cli/README.md"]
    InspectFailed
    | ScreenshotFailed
    | BaselineMismatch
    | DriveFailed
    | InternalError => ["docs/agent-semantics.md"]
  }
}

///|
pub fn agent_usage() -> String {
  (
    #|Usage: moui agent <command> [options]
    #|
    #|Commands:
    #|  capabilities Print the machine-readable command/feature catalog.
    #|  inspect    Read one committed runtime report (view/layout/render/semantics)
    #|             through an offscreen one-frame probe. Read-only.
    #|  describe   Return a compact semantics catalog with drive targets. Read-only.
    #|  validate   Aggregate doctor, build, test, and existing runtime evidence.
    #|             Read-only apart from compiler output directories.
    #|  test       Run project tests and return structured failures. Read-only.
    #|  drive      Replay a semantics-action script offscreen. Writes screenshots.
    #|  screenshot Render the app to a PNG. Write operation.
    #|  init       Create a project in the current directory. Write operation.
    #|
    #|All commands accept --json for the stable agent envelope.
    #|
    #|Use `moui agent <command> --help` for command options.
  )
}

///|
pub fn agent_project_json(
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
pub fn agent_success(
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
pub fn agent_failure(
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
    let docs : Array[Json] = code.docs().map(doc => Json::string(doc))
    error["docs"] = Json::array(docs)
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
pub fn agent_failure_with_body(
  tool : String,
  code : AgentErrorCode,
  message : String,
  hint : String,
  body : Map[String, Json],
) -> CliOutcome {
  let error : Map[String, Json] = Map([])
  error["code"] = Json::string(code.name())
  error["message"] = Json::string(message)
  error["hint"] = Json::string(hint)
  let docs : Array[Json] = code.docs().map(doc => Json::string(doc))
  error["docs"] = Json::array(docs)
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["ok"] = Json::boolean(false)
  fields["tool"] = Json::string(tool)
  fields["toolVersion"] = Json::string(cli_version())
  for key, value in body {
    fields[key] = value
  }
  fields["error"] = Json::object(error)
  let text = Json::object(fields).stringify(indent=2) + "\n"
  { exit_code: code.exit_code(), stdout: "", stderr: text, }
}

///|
pub fn agent_json_field(value : Json, key : String) -> Json? {
  match value {
    Object(fields) => fields.get(key)
    _ => None
  }
}

///|
pub fn agent_json_string_field(value : Json, key : String) -> String? {
  match agent_json_field(value, key) {
    Some(String(text)) => Some(text)
    _ => None
  }
}

///|
pub fn agent_json_int_field(value : Json, key : String) -> Int32? {
  match agent_json_field(value, key) {
    Some(Number(number, repr=_)) => Some(number.to_int())
    _ => None
  }
}

///|
pub fn agent_json_nested_int(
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
pub fn agent_json_int_or(value : Json, key : String, fallback : Int32) -> Int32 {
  agent_json_int_field(value, key).unwrap_or(fallback)
}

///|
pub fn agent_json_nested_int_or(
  value : Json,
  first : String,
  second : String,
  fallback : Int32,
) -> Int32 {
  agent_json_nested_int(value, first, second).unwrap_or(fallback)
}

///|
pub fn agent_json_error_message(text : String) -> String? {
  let parsed = @json.parse(text) catch { _ => return None }
  match agent_json_field(parsed, "error") {
    Some(error) => agent_json_string_field(error, "message")
    None => None
  }
}

///|
pub fn agent_wrap_failure(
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
pub fn agent_truncate_detail(text : String, limit : Int32) -> String {
  if text.length() <= limit {
    text
  } else {
    text[:limit].to_owned() + "\n... (truncated)"
  }
}

///|
pub fn agent_error_code_from_name(name : String) -> AgentErrorCode {
  match name {
    "invalid_arguments" => InvalidArguments
    "project_not_found" => ProjectNotFound
    "project_exists" => ProjectExists
    "moon_mod_missing" => MoonModMissing
    "app_package_missing" => AppPackageMissing
    "program_missing" => ProgramMissing
    "renderer_dependency_missing" => RendererDependencyMissing
    "toolchain_missing" => ToolchainMissing
    "build_failed" => BuildFailed
    "test_failed" => TestFailed
    "inspect_failed" => InspectFailed
    "screenshot_failed" => ScreenshotFailed
    "baseline_mismatch" => BaselineMismatch
    "drive_failed" => DriveFailed
    "runtime_evidence_missing" => RuntimeEvidenceMissing
    _ => InternalError
  }
}

///|
pub fn agent_error_code_names() -> Array[String] {
  [
    "invalid_arguments", "project_not_found", "project_exists", "moon_mod_missing",
    "app_package_missing", "program_missing", "renderer_dependency_missing", "toolchain_missing",
    "build_failed", "test_failed", "inspect_failed", "screenshot_failed", "baseline_mismatch",
    "drive_failed", "runtime_evidence_missing", "internal_error",
  ]
}

///|
pub fn agent_capabilities_outcome() -> CliOutcome {
  let commands : Array[Json] = []
  let entries : Array[(String, String)] = [
    ("agent.capabilities", "read-only"),
    ("agent.inspect", "read-only"),
    ("agent.describe", "read-only"),
    ("agent.validate", "read-only"),
    ("agent.test", "read-only"),
    ("agent.drive", "write"),
    ("agent.screenshot", "write"),
    ("agent.init", "write"),
  ]
  for entry in entries {
    let (name, mode) = entry
    let fields : Map[String, Json] = Map([])
    fields["name"] = Json::string(name)
    fields["mode"] = Json::string(mode)
    fields["schemaVersion"] = Json::number(1.0)
    commands.push(Json::object(fields))
  }
  let features : Map[String, Json] = Map([])
  features["inspectModes"] = Json::array([
    Json::string("shot"),
    Json::string("inspect"),
  ])
  features["inspectFilters"] = Json::array([
    Json::string("only"),
    Json::string("compact"),
    Json::string("node"),
  ])
  features["validateChecks"] = Json::array([
    Json::string("doctor"),
    Json::string("build"),
    Json::string("test"),
    Json::string("verify"),
  ])
  features["renderers"] = Json::array([
    Json::string("skia"),
    Json::string("sun"),
  ])
  features["schemes"] = Json::array([
    Json::string("light"),
    Json::string("dark"),
    Json::string("system"),
  ])
  features["describe"] = Json::boolean(true)
  features["screenshotBaseline"] = Json::boolean(true)
  features["drive"] = Json::boolean(true)
  features["driveTargets"] = Json::array([
    Json::string("semanticId"),
    Json::string("nodeId"),
    Json::string("label"),
  ])
  features["driveAssertions"] = Json::array([
    Json::string("contains"),
    Json::string("notContains"),
    Json::string("present"),
    Json::string("absent"),
    Json::string("focused"),
  ])
  let error_codes : Array[Json] = agent_error_code_names().map(name => {
    Json::string(name)
  })
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["ok"] = Json::boolean(true)
  fields["tool"] = Json::string("agent.capabilities")
  fields["toolVersion"] = Json::string(cli_version())
  fields["schemaVersions"] = Json::array([Json::number(1.0)])
  fields["commands"] = Json::array(commands)
  fields["features"] = Json::object(features)
  fields["errorCodes"] = Json::array(error_codes)
  stdout_outcome(Json::object(fields).stringify(indent=2) + "\n")
}

///|
pub fn run_agent_command(
  args : Array[String],
  cwd : String,
  executable~ : String = "moui",
) -> CliOutcome {
  if args.is_empty() {
    return stdout_outcome(agent_usage())
  }
  match args[0] {
    "-h" | "--help" => stdout_outcome(agent_usage())
    "capabilities" => agent_capabilities_outcome()
    "inspect" => run_agent_inspect(args[1:].to_owned(), cwd)
    "describe" => run_agent_describe(args[1:].to_owned(), cwd)
    "validate" => run_agent_validate(args[1:].to_owned(), cwd, executable~)
    "test" => run_agent_test(args[1:].to_owned(), cwd)
    "drive" => run_agent_drive(args[1:].to_owned(), cwd)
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
