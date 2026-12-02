// `moui agent validate` is a read-only project gate for external agents. It
// folds doctor checks, a native typecheck, the project tests, and any existing
// runtime evidence manifests into one checks list. No device probe runs and no
// display is required.

///|
priv struct AgentValidateOptions {
  project_root : String
  app_package : String
  platforms : Array[String]
}

///|
priv struct ParsedAgentValidate {
  help : Bool
  json : Bool
  options : AgentValidateOptions
}

///|
priv struct AgentCheck {
  id : String
  status : String
  required : Bool
  summary : String
  detail : String
  remediation : String
}

///|
fn agent_validate_usage() -> String {
  (
    #|Usage: moui agent validate [project] [options]
    #|
    #|Aggregate read-only validation:
    #|  doctor checks, `moon check --target native`, project tests, and existing
    #|  runtime evidence manifests under artifacts/<platform>/<app>/.
    #|
    #|Options:
    #|  --project PATH      Project or package directory. Defaults to the cwd.
    #|  --app PACKAGE       App package under the project root. Defaults to `app`.
    #|  --platform NAME     Platform to check; may be repeated.
    #|  --json              Emit the stable agent JSON envelope.
    #|  -h, --help          Show this help.
  )
}

///|
fn parse_agent_validate_args(
  args : Array[String],
  cwd : String,
) -> Result[ParsedAgentValidate, String] {
  let project : Ref[String?] = Ref(None)
  let app_package = Ref("app")
  let platforms : Array[String] = []
  let help = Ref(false)
  let json = Ref(false)
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    let (name, inline) = option_parts(argument)
    match name {
      "--project" | "--app" | "--platform" => {
        let (value, next) = match option_value(args, index, inline, name) {
          Ok(result) => result
          Err(message) => return Err(message)
        }
        match name {
          "--project" => project.val = Some(value)
          "--app" => app_package.val = value
          "--platform" => platforms.push(value)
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
        return Err("unknown option for moui agent validate: " + name)
      _ => {
        match project.val {
          None => project.val = Some(argument)
          Some(_) =>
            return Err("moui agent validate accepts at most one project path")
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
    options: { project_root, app_package: app_package.val, platforms, },
  })
}

///|
fn agent_validate_error_for(message : String) -> AgentErrorCode {
  if message.contains("moon.mod") {
    MoonModMissing
  } else if message.contains("moui.project.json") {
    InvalidArguments
  } else {
    InternalError
  }
}

///|
fn agent_check_json(check : AgentCheck) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["id"] = Json::string(check.id)
  fields["status"] = Json::string(check.status)
  fields["required"] = Json::boolean(check.required)
  fields["summary"] = Json::string(check.summary)
  fields["detail"] = Json::string(check.detail)
  fields["remediation"] = Json::string(check.remediation)
  Json::object(fields)
}

///|
fn agent_check_status_from_doctor(status : DoctorStatus) -> String {
  match status {
    Pass => "pass"
    Warn => "warn"
    Fail => "fail"
    Skip => "skipped"
  }
}

///|
fn agent_check_from_doctor(check : DoctorCheck) -> AgentCheck {
  {
    id: "doctor/" + check.id,
    status: agent_check_status_from_doctor(check.status),
    required: check.required,
    summary: check.summary,
    detail: agent_truncate_detail(check.detail, 8000),
    remediation: check.remediation,
  }
}

///|
fn agent_process_check(
  id : String,
  summary : String,
  argv : Array[String],
  cwd : String,
  timeout_ms : Int32,
) -> Result[AgentCheck, String] {
  let result = match process_exec_argv(argv, cwd~, capture=true, timeout_ms~) {
    Ok(value) => value
    Err(message) =>
      if message.has_prefix("process timeout") {
        // A timeout is a failed check rather than a missing toolchain: the
        // command was found and started, it just did not finish in budget.
        return Ok({
          id,
          status: "fail",
          required: true,
          summary,
          detail: message,
          remediation: "retry after the first build finishes, or raise the check budget",
        })
      } else {
        return Err(message)
      }
  }
  let detail = if result.exit_code == 0 {
    agent_truncate_detail(result.stdout, 8000)
  } else {
    agent_truncate_detail(result.stderr, 8000)
  }
  Ok({
    id,
    status: if result.exit_code == 0 {
      "pass"
    } else {
      "fail"
    },
    required: true,
    summary,
    detail,
    remediation: if result.exit_code == 0 {
      ""
    } else {
      "fix the reported errors and re-run `moui agent validate`"
    },
  })
}

///|
fn agent_check_failure_code(check : AgentCheck) -> AgentErrorCode {
  match check.id {
    "build" => BuildFailed
    "test" => TestFailed
    _ => ToolchainMissing
  }
}

///|
fn agent_validate_outcome(
  parsed : ParsedAgentValidate,
  module_root : String,
  module_name : String,
  app : String?,
  checks : Array[AgentCheck],
) -> CliOutcome {
  let ok = !checks.any(check => check.required && check.status == "fail")
  let project = agent_project_json(module_root, Some(module_name), app)
  if !parsed.json {
    let builder = StringBuilder()
    builder.write_string(
      "[moui agent validate] " +
      module_name +
      (if ok { "  OK" } else { "  FAILED" }) +
      "\n",
    )
    for check in checks {
      builder.write_string(
        "[" +
        check.status.to_upper() +
        "] " +
        check.id +
        ": " +
        check.summary +
        "\n",
      )
      if check.status == "fail" && check.detail != "" {
        for line in check.detail.split("\n") {
          builder.write_string("  " + line.to_owned() + "\n")
        }
      }
    }
    return stdout_outcome(builder.to_string())
  }
  let body : Map[String, Json] = Map([])
  body["checks"] = Json::array(checks.map(agent_check_json))
  body["diagnostics"] = Json::array([])
  if !ok {
    // Keep the envelope shape identical to a successful run; `ok` carries the
    // result and each failed check carries the stable detail.
    let fields : Map[String, Json] = Map([])
    fields["schemaVersion"] = Json::number(1.0)
    fields["ok"] = Json::boolean(false)
    fields["tool"] = Json::string("agent.validate")
    fields["toolVersion"] = Json::string(cli_version())
    fields["project"] = project
    for key, value in body {
      fields[key] = value
    }
    let mut first_failed : AgentCheck? = None
    for check in checks {
      if first_failed is None && check.required && check.status == "fail" {
        first_failed = Some(check)
      }
    }
    match first_failed {
      Some(check) => {
        let error : Map[String, Json] = Map([])
        error["code"] = Json::string(agent_check_failure_code(check).name())
        error["message"] = Json::string(check.summary)
        error["hint"] = Json::string(check.remediation)
        fields["error"] = Json::object(error)
      }
      None => ()
    }
    let text = Json::object(fields).stringify(indent=2) + "\n"
    return { exit_code: 1, stdout: "", stderr: text, }
  }
  agent_success("agent.validate", project, body)
}

///|
fn run_agent_validate(args : Array[String], cwd : String) -> CliOutcome {
  let json = json_requested(args)
  let parsed = match parse_agent_validate_args(args, cwd) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.validate",
        InvalidArguments,
        message,
        json,
        agent_validate_usage(),
      )
  }
  if parsed.help {
    return stdout_outcome(agent_validate_usage())
  }
  let options = parsed.options
  let project_is_dir = @fs.is_dir(options.project_root) catch { _ => false }
  if !project_is_dir {
    return agent_failure(
      "agent.validate",
      ProjectNotFound,
      "project directory not found: " + options.project_root,
      parsed.json,
      agent_validate_usage(),
      hint="pass --project PATH or run from a MoUI project directory",
    )
  }
  let module_root = match screenshot_find_module_root(options.project_root) {
    Some(value) => value
    None =>
      return agent_failure(
        "agent.validate",
        MoonModMissing,
        "no moon.mod found at or above " + options.project_root,
        parsed.json,
        agent_validate_usage(),
      )
  }
  let module_name = match
    read_file_string_optional(join_path(module_root, "moon.mod")) {
    Some(text) =>
      match screenshot_module_name(text) {
        Some(value) => value
        None =>
          return agent_failure(
            "agent.validate",
            MoonModMissing,
            "moon.mod under " + module_root + " has no module name",
            parsed.json,
            agent_validate_usage(),
          )
      }
    None =>
      return agent_failure(
        "agent.validate",
        MoonModMissing,
        "could not read moon.mod under " + module_root,
        parsed.json,
        agent_validate_usage(),
      )
  }
  let app_dir = join_path(module_root, options.app_package)
  let app_exists = path_is_file(join_path(app_dir, "moon.pkg"))
  let app : String? = if app_exists { Some(options.app_package) } else { None }
  let doctor = match
    run_doctor({
      project_root: module_root,
      platforms: options.platforms,
      all: false,
    }) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.validate",
        agent_validate_error_for(message),
        message,
        parsed.json,
        agent_validate_usage(),
      )
  }
  let checks : Array[AgentCheck] = []
  for check in doctor.checks {
    checks.push(agent_check_from_doctor(check))
  }
  let build_argv = ["moon", "check", "--target", "native"]
  match
    agent_process_check(
      "build", "moon check --target native", build_argv, module_root, 300000,
    ) {
    Ok(check) => checks.push(check)
    Err(message) =>
      return agent_failure(
        "agent.validate",
        ToolchainMissing,
        message,
        parsed.json,
        agent_validate_usage(),
      )
  }
  let test_argv = ["moon", "test"]
  match app {
    Some(value) => test_argv.push(value)
    None => ()
  }
  test_argv.push("--target")
  test_argv.push("native")
  match
    agent_process_check(
      "test",
      if app is Some(value) {
        "moon test " + value + " --target native"
      } else {
        "moon test --target native"
      },
      test_argv,
      module_root,
      600000,
    ) {
    Ok(check) => checks.push(check)
    Err(message) =>
      return agent_failure(
        "agent.validate",
        ToolchainMissing,
        message,
        parsed.json,
        agent_validate_usage(),
      )
  }
  if doctor.evidence.is_empty() {
    checks.push({
      id: "verify",
      status: "skipped",
      required: false,
      summary: "no runtime evidence manifests under artifacts/",
      detail: "",
      remediation: "run the platform verifier on a matching device or host; validate only reads existing evidence",
    })
  } else {
    for key, evidence in doctor.evidence {
      checks.push({
        id: "verify/" + key,
        status: if evidence.passed {
          "pass"
        } else {
          "fail"
        },
        required: false,
        summary: "runtime evidence for " +
        evidence.platform +
        "/" +
        evidence.app_id,
        detail: evidence.manifest_path + "\n" + evidence.observations_summary,
        remediation: if evidence.passed {
          ""
        } else {
          "re-run the platform verifier and record matching evidence"
        },
      })
    }
  }
  agent_validate_outcome(parsed, module_root, module_name, app, checks)
}
