// `moui agent test` runs `moon test` and turns its line-oriented output into
// stable, per-test JSON. MoonBit's `--output-json` covers compiler diagnostics
// only, so the failure lines and the final summary are parsed here.

///|
pub(all) struct AgentTestOptions {
  project_root : String
  app_package : String?
  app_explicit : Bool
  target : String
  filter : String?
}

///|
pub(all) struct ParsedAgentTest {
  help : Bool
  json : Bool
  options : AgentTestOptions
}

///|
pub(all) struct AgentTestFailure {
  package_name : String
  file : String
  line : Int32
  name : String
  detail : String
}

///|
pub(all) struct AgentTestSummary {
  total : Int32
  passed : Int32
  failed : Int32
}

///|
pub fn agent_test_usage() -> String {
  (
    #|Usage: moui agent test [project] [options]
    #|
    #|Run project tests and return structured failures. This runs the full
    #|selected test set; `--filter` only narrows the reported failures.
    #|
    #|Options:
    #|  --project PATH      Project or package directory. Defaults to the cwd.
    #|  --app PACKAGE       App package under the project root. Defaults to the
    #|                      existing `app` package, otherwise the whole module.
    #|  --target TARGET     MoonBit target: native or wasm-gc. Defaults to native.
    #|  --filter TEXT       Keep only failures whose test name contains TEXT.
    #|  --json              Emit the stable agent JSON envelope.
    #|  -h, --help          Show this help.
  )
}

///|
pub fn parse_agent_test_args(
  args : Array[String],
  cwd : String,
) -> Result[ParsedAgentTest, String] {
  let project : Ref[String?] = Ref(None)
  let app_package : Ref[String?] = Ref(None)
  let app_explicit = Ref(false)
  let target = Ref("native")
  let filter : Ref[String?] = Ref(None)
  let help = Ref(false)
  let json = Ref(false)
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    let (name, inline) = option_parts(argument)
    match name {
      "--project" | "--app" | "--target" | "--filter" => {
        let (value, next) = match option_value(args, index, inline, name) {
          Ok(result) => result
          Err(message) => return Err(message)
        }
        match name {
          "--project" => project.val = Some(value)
          "--app" => {
            app_package.val = Some(value)
            app_explicit.val = true
          }
          "--target" => {
            if value != "native" && value != "wasm-gc" {
              return Err("--target must be native or wasm-gc")
            }
            target.val = value
          }
          "--filter" => filter.val = Some(value)
          _ => ()
        }
        index = next
      }
      "--json" | "-h" | "--help" => {
        match flag_without_value(inline, name) {
          Ok(_) => ()
          Err(message) => return Err(message)
        }
        match name {
          "--json" => json.val = true
          "-h" | "--help" => help.val = true
          _ => ()
        }
        index += 1
      }
      _ if argument.has_prefix("-") =>
        return Err("unknown option for moui agent test: " + name)
      _ => {
        match project.val {
          None => project.val = Some(argument)
          Some(_) =>
            return Err("moui agent test accepts at most one project path")
        }
        index += 1
      }
    }
  }
  let project_root = match project.val {
    Some(value) => resolve_path(cwd, value)
    None => cwd
  }
  Ok({
    help: help.val,
    json: json.val,
    options: {
      project_root,
      app_package: app_package.val,
      app_explicit: app_explicit.val,
      target: target.val,
      filter: filter.val,
    },
  })
}

///|
pub fn agent_test_summary_line(line : String) -> AgentTestSummary? {
  if !line.contains("Total tests:") || !line.contains("passed:") {
    return None
  }
  let total = Ref(0)
  let passed = Ref(0)
  let failed = Ref(0)
  let tokens : Array[String] = []
  for token in line.split(" ") {
    tokens.push(token.to_owned())
  }
  let mut index = 0
  while index + 1 < tokens.length() {
    let key = tokens[index]
    let value = tokens[index + 1]
    let parsed = agent_test_parse_digits(value)
    match key {
      "tests:" => total.val = parsed
      "passed:" => passed.val = parsed
      "failed:" => failed.val = parsed
      _ => ()
    }
    index += 1
  }
  Some({ total: total.val, passed: passed.val, failed: failed.val, })
}

///|
pub fn agent_test_parse_digits(text : String) -> Int32 {
  let mut value = 0
  for index in 0..<text.length() {
    let ch = text[index]
    if ch >= '0' && ch <= '9' {
      value = value * 10 + (ch.to_int() - 48)
    }
  }
  value
}

///|
pub fn agent_test_failure_line(line : String) -> AgentTestFailure? {
  let text = line.trim()
  let marker = "] test "
  let close = match text.find(marker) {
    Some(value) => value
    None => return None
  }
  let open = match text.find("[") {
    Some(value) => value
    None => return None
  }
  if open >= close {
    return None
  }
  let package_name = text[open + 1:close].to_owned()
  let tail = text[close + marker.length():].to_owned()
  let name_open = match tail.find(" (\"") {
    Some(value) => value
    None => return None
  }
  let file_line = tail[:name_open].to_owned()
  let name_open_quote = name_open + 3
  let name_close = match tail[name_open_quote:].find("\"") {
    Some(value) => name_open_quote + value
    None => return None
  }
  let name = tail[name_open_quote:name_close].to_owned()
  let after_name = tail[name_close + 1:].to_owned()
  if !after_name.contains("failed") {
    return None
  }
  let initial_detail = match after_name.find("failed:") {
    Some(value) => after_name[value + 7:].trim().to_owned()
    None => ""
  }
  let mut colon = -1
  for index in 0..<file_line.length() {
    if file_line[index] == ':' {
      colon = index
    }
  }
  if colon <= 0 {
    return None
  }
  let file = file_line[:colon].to_owned()
  let line_number = match screenshot_parse_int(file_line[colon + 1:]) {
    Some(value) => value
    None => 0
  }
  Some({ package_name, file, line: line_number, name, detail: initial_detail, })
}

///|
pub fn agent_test_collect_failures(
  text : String,
) -> (AgentTestSummary, Array[AgentTestFailure]) {
  let summary : Ref[AgentTestSummary] = Ref({ total: 0, passed: 0, failed: 0, })
  let failures : Array[AgentTestFailure] = []
  let active : Ref[AgentTestFailure?] = Ref(None)
  let detail : Array[String] = []
  let flush = fn() {
    match active.val {
      Some(failure) => {
        let extra = detail.join("\n")
        let message = if failure.detail == "" {
          extra
        } else if extra == "" {
          failure.detail
        } else {
          failure.detail + "\n" + extra
        }
        failures.push({ ..failure, detail: message, })
        active.val = None
        detail.clear()
      }
      None => ()
    }
  }
  for raw in text.split("\n") {
    let line = raw.to_owned()
    let trimmed = line.trim().to_owned()
    if agent_test_summary_line(trimmed) is Some(value) {
      flush()
      summary.val = value
    } else if agent_test_failure_line(trimmed) is Some(failure) {
      flush()
      active.val = Some(failure)
    } else if active.val is Some(_) {
      detail.push(line)
    }
  }
  flush()
  (summary.val, failures)
}

///|
pub fn agent_test_failure_json(failure : AgentTestFailure) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["package"] = Json::string(failure.package_name)
  fields["file"] = Json::string(failure.file)
  fields["line"] = Json::number(failure.line.to_double())
  fields["name"] = Json::string(failure.name)
  fields["detail"] = Json::string(agent_truncate_detail(failure.detail, 4000))
  Json::object(fields)
}

///|
pub fn agent_test_summary_json(summary : AgentTestSummary) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["total"] = Json::number(summary.total.to_double())
  fields["passed"] = Json::number(summary.passed.to_double())
  fields["failed"] = Json::number(summary.failed.to_double())
  Json::object(fields)
}

///|
pub fn run_agent_test(args : Array[String], cwd : String) -> CliOutcome {
  let parsed = match parse_agent_test_args(args, cwd) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.test",
        InvalidArguments,
        message,
        json_requested(args),
        agent_test_usage(),
      )
  }
  if parsed.help {
    return stdout_outcome(agent_test_usage())
  }
  let options = parsed.options
  let project_is_dir = @fs.is_dir(options.project_root) catch { _ => false }
  if !project_is_dir {
    return agent_failure(
      "agent.test",
      ProjectNotFound,
      "project directory not found: " + options.project_root,
      parsed.json,
      agent_test_usage(),
      hint="pass --project PATH or run from a MoUI project directory",
    )
  }
  let module_root = match screenshot_find_module_root(options.project_root) {
    Some(value) => value
    None =>
      return agent_failure(
        "agent.test",
        MoonModMissing,
        "no moon.mod found at or above " + options.project_root,
        parsed.json,
        agent_test_usage(),
      )
  }
  let module_name = match
    read_file_string_optional(join_path(module_root, "moon.mod")) {
    Some(text) =>
      match screenshot_module_name(text) {
        Some(value) => value
        None =>
          return agent_failure(
            "agent.test",
            MoonModMissing,
            "moon.mod under " + module_root + " has no module name",
            parsed.json,
            agent_test_usage(),
          )
      }
    None =>
      return agent_failure(
        "agent.test",
        MoonModMissing,
        "could not read moon.mod under " + module_root,
        parsed.json,
        agent_test_usage(),
      )
  }
  let app = match options.app_package {
    Some(value) =>
      if path_is_file(join_path(join_path(module_root, value), "moon.pkg")) {
        Some(value)
      } else if options.app_explicit {
        return agent_failure(
          "agent.test",
          AppPackageMissing,
          "app package not found: " + value,
          parsed.json,
          agent_test_usage(),
        )
      } else {
        None
      }
    None =>
      if path_is_file(join_path(module_root, "app/moon.pkg")) {
        Some("app")
      } else {
        None
      }
  }
  let argv = ["moon", "test"]
  match app {
    Some(value) => argv.push(value)
    None => ()
  }
  argv.push("--target")
  argv.push(options.target)
  let result = match
    process_exec_argv(
      argv,
      cwd=module_root,
      capture=parsed.json,
      timeout_ms=600000,
    ) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.test",
        if message.has_prefix("process timeout") {
          TestFailed
        } else {
          ToolchainMissing
        },
        message,
        parsed.json,
        agent_test_usage(),
      )
  }
  if !parsed.json {
    return { exit_code: result.exit_code, stdout: "", stderr: "", }
  }
  let output = result.stdout + "\n" + result.stderr
  let (summary, failures) = agent_test_collect_failures(output)
  let reported = match options.filter {
    Some(filter) => failures.filter(failure => failure.name.contains(filter))
    None => failures
  }
  let failure_json : Array[Json] = reported.map(agent_test_failure_json)
  let project = agent_project_json(module_root, Some(module_name), app)
  let body : Map[String, Json] = Map([])
  body["summary"] = agent_test_summary_json(summary)
  body["failures"] = Json::array(failure_json)
  body["filter"] = match options.filter {
    Some(value) => Json::string(value)
    None => Json::null()
  }
  body["diagnostics"] = Json::array([])
  if result.exit_code == 0 {
    return agent_success("agent.test", project, body)
  }
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["ok"] = Json::boolean(false)
  fields["tool"] = Json::string("agent.test")
  fields["toolVersion"] = Json::string(cli_version())
  fields["project"] = project
  for key, value in body {
    fields[key] = value
  }
  let error : Map[String, Json] = Map([])
  error["code"] = Json::string(TestFailed.name())
  error["message"] = Json::string(
    summary.failed.to_string() + " test(s) failed",
  )
  error["hint"] = Json::string(
    "fix the reported tests and re-run `moui agent test`",
  )
  let docs : Array[Json] = TestFailed.docs().map(doc => Json::string(doc))
  error["docs"] = Json::array(docs)
  fields["error"] = Json::object(error)
  let text = Json::object(fields).stringify(indent=2) + "\n"
  { exit_code: 1, stdout: "", stderr: text, }
}
