// `moui agent inspect` runs the existing offscreen probe package in inspect
// mode: one frame, then the committed runtime inspector snapshot. It never
// writes project source or persists a project IR.

///|
pub(all) struct AgentInspectOptions {
  project_root : String
  app_package : String
  width : Int32
  height : Int32
  scale : Double
  scheme : String
  renderer : String
  keep_temp : Bool
  only : Array[String]
  compact : Bool
  node : String?
}

///|
pub(all) struct ParsedAgentInspect {
  help : Bool
  json : Bool
  options : AgentInspectOptions
}

///|
pub fn agent_inspect_usage() -> String {
  (
    #|Usage: moui agent inspect [project] [options]
    #|
    #|Render one offscreen frame through the project's renderer and emit the
    #|committed InspectorSnapshot (runtime, view_tree, layout, render, semantics)
    #|plus diagnostics. The report is derived per invocation and is never stored.
    #|
    #|Options:
    #|  --project PATH      Project or package directory. Defaults to the cwd.
    #|  --app PACKAGE       App package under the project root. Defaults to `app`.
    #|  --width N           Logical width in DIPs. Defaults to 1080.
    #|  --height N          Logical height in DIPs. Defaults to 720.
    #|  --scale FACTOR      Device scale factor. Defaults to 2.0.
    #|  --scheme SCHEME     light, dark, or system. Defaults to light.
    #|  --renderer NAME     skia (default) or sun (opt-in external provider).
    #|                      Resolution: --renderer > MOUI_RENDERER >
    #|                      moui.project.json.renderer > skia.
    #|  --only SECTIONS     Comma-separated report sections: runtime, view_tree,
    #|                      layout, render, semantics. Defaults to all.
    #|  --compact           Keep section summaries; drop node arrays except
    #|                      semantics, and trim the runtime counters.
    #|  --node ID           Keep only the semantics subtree rooted at node ID.
    #|  --keep-temp         Keep the generated inspect package for debugging.
    #|  --json              Emit the stable agent JSON envelope.
    #|  -h, --help          Show this help.
  )
}

///|
pub fn parse_agent_inspect_args(
  args : Array[String],
  cwd : String,
) -> Result[ParsedAgentInspect, String] {
  let project : Ref[String?] = Ref(None)
  let app_package = Ref("app")
  let width = Ref(1080)
  let height = Ref(720)
  let scale = Ref(2.0)
  let scheme = Ref("light")
  let renderer : Ref[String?] = Ref(None)
  let keep_temp = Ref(false)
  let only : Array[String] = []
  let compact = Ref(false)
  let node : Ref[String?] = Ref(None)
  let help = Ref(false)
  let json = Ref(false)
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    let (name, inline) = option_parts(argument)
    match name {
      "--project"
      | "--app"
      | "--width"
      | "--height"
      | "--scale"
      | "--scheme"
      | "--renderer"
      | "--only"
      | "--node" => {
        let (value, next) = match option_value(args, index, inline, name) {
          Ok(result) => result
          Err(message) => return Err(message)
        }
        match name {
          "--project" => project.val = Some(value)
          "--app" => app_package.val = value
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
          "--only" =>
            for part in value.split(",") {
              let section = part.to_owned()
              if section != "runtime" &&
                section != "view_tree" &&
                section != "layout" &&
                section != "render" &&
                section != "semantics" {
                return Err(
                  "--only accepts runtime, view_tree, layout, render, or semantics",
                )
              }
              if !only.contains(section) {
                only.push(section)
              }
            }
          "--node" => {
            if value == "" {
              return Err("--node requires a semantics node id")
            }
            node.val = Some(value)
          }
          _ => ()
        }
        index = next
      }
      "--keep-temp" | "--compact" | "--json" | "-h" | "--help" => {
        match flag_without_value(inline, name) {
          Ok(_) => ()
          Err(message) => return Err(message)
        }
        match name {
          "--keep-temp" => keep_temp.val = true
          "--compact" => compact.val = true
          "--json" => json.val = true
          "-h" | "--help" => help.val = true
          _ => ()
        }
        index += 1
      }
      _ if argument.has_prefix("-") =>
        return Err("unknown option for moui agent inspect: " + name)
      _ => {
        match project.val {
          None => project.val = Some(argument)
          Some(_) =>
            return Err("moui agent inspect accepts at most one project path")
        }
        index += 1
      }
    }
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
      width: width.val,
      height: height.val,
      scale: scale.val,
      scheme: scheme.val,
      renderer,
      keep_temp: keep_temp.val,
      only,
      compact: compact.val,
      node: node.val,
    },
  })
}

///|
pub fn agent_inspect_error_for(message : String) -> AgentErrorCode {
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
pub fn agent_inspect_report_summary(report : Json) -> String {
  let view_nodes = agent_json_nested_int_or(
    report, "view_tree", "node_count", 0,
  )
  let layout_nodes = agent_json_nested_int_or(report, "layout", "node_count", 0)
  let commands = agent_json_nested_int_or(report, "render", "command_count", 0)
  let semantics_nodes = agent_json_nested_int_or(
    report, "semantics", "node_count", 0,
  )
  "view_nodes=" +
  view_nodes.to_string() +
  " layout_nodes=" +
  layout_nodes.to_string() +
  " draw_commands=" +
  commands.to_string() +
  " semantics_nodes=" +
  semantics_nodes.to_string()
}

///|
pub fn agent_inspect_section_selected(
  section : String,
  only : Array[String],
) -> Bool {
  only.is_empty() || only.contains(section)
}

///|
pub fn agent_inspect_pick_fields(value : Json, names : Array[String]) -> Json {
  match value {
    Object(fields) => {
      let out : Map[String, Json] = Map([])
      for name in names {
        match fields.get(name) {
          Some(field) => out[name] = field
          None => ()
        }
      }
      Json::object(out)
    }
    _ => value
  }
}

///|
pub fn agent_inspect_drop_nodes(value : Json) -> Json {
  match value {
    Object(fields) => {
      let out : Map[String, Json] = Map([])
      for key, field in fields {
        if key != "nodes" {
          out[key] = field
        }
      }
      Json::object(out)
    }
    _ => value
  }
}

///|
pub fn agent_inspect_semantics_subtree(
  value : Json,
  node_id : String,
) -> Result[Json, String] {
  let fields = match value {
    Object(value) => value
    _ => return Ok(value)
  }
  let nodes = match fields.get("nodes") {
    Some(Array(items)) => items
    _ => return Err("the report has no semantics nodes")
  }
  let mut index = -1
  for position in 0..<nodes.length() {
    if agent_json_string_field(nodes[position], "node_id").unwrap_or("") ==
      node_id {
      index = position
      break
    }
  }
  if index < 0 {
    return Err("semantics node not found: " + node_id)
  }
  let root_depth = agent_json_int_or(nodes[index], "depth", 0)
  let included : Array[Json] = []
  let mut cursor = index
  while cursor < nodes.length() {
    let depth = agent_json_int_or(nodes[cursor], "depth", 0)
    if cursor > index && depth <= root_depth {
      break
    }
    included.push(nodes[cursor])
    cursor += 1
  }
  let out : Map[String, Json] = Map([])
  for key, field in fields {
    if key != "nodes" && key != "node_count" && key != "root_role" {
      out[key] = field
    }
  }
  out["nodes"] = Json::array(included)
  out["node_count"] = Json::number(included.length().to_double())
  out["root_role"] = Json::string(
    agent_json_string_field(nodes[index], "role").unwrap_or(""),
  )
  out["root_node_id"] = Json::string(node_id)
  Ok(Json::object(out))
}

///|
pub fn agent_inspect_filter_report(
  report : Json,
  options : AgentInspectOptions,
) -> Result[Json, String] {
  match report {
    Object(fields) => {
      let out : Map[String, Json] = Map([])
      for key, value in fields {
        if !agent_inspect_section_selected(key, options.only) {
          continue
        }
        let filtered = if key == "semantics" {
          match options.node {
            Some(node_id) =>
              match agent_inspect_semantics_subtree(value, node_id) {
                Ok(subtree) => subtree
                Err(message) => return Err(message)
              }
            None => value
          }
        } else if options.compact && key == "runtime" {
          agent_inspect_pick_fields(value, [
            "size", "dirty_count", "needs_rebuild", "needs_layout", "needs_paint",
            "needs_redraw", "draw_command_count", "last_frame_timing", "last_event_hit_path",
            "program_dispatched_count", "program_update_count", "program_pending_message_count",
            "active_effect_task_count",
          ])
        } else if options.compact &&
          (key == "view_tree" || key == "layout" || key == "render") {
          agent_inspect_drop_nodes(value)
        } else {
          value
        }
        out[key] = filtered
      }
      Ok(Json::object(out))
    }
    _ => Ok(report)
  }
}

///|
pub fn run_agent_inspect(args : Array[String], cwd : String) -> CliOutcome {
  let json = json_requested(args)
  let parsed = match parse_agent_inspect_args(args, cwd) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.inspect",
        InvalidArguments,
        message,
        json,
        agent_inspect_usage(),
      )
  }
  if parsed.help {
    return stdout_outcome(agent_inspect_usage())
  }
  let options = parsed.options
  if options.node is Some(_) &&
    !options.only.is_empty() &&
    !options.only.contains("semantics") {
    return agent_failure(
      "agent.inspect",
      InvalidArguments,
      "--node requires the semantics section in --only",
      parsed.json,
      agent_inspect_usage(),
    )
  }
  let project_is_dir = @fs.is_dir(options.project_root) catch { _ => false }
  if !project_is_dir {
    return agent_failure(
      "agent.inspect",
      ProjectNotFound,
      "project directory not found: " + options.project_root,
      parsed.json,
      agent_inspect_usage(),
      hint="pass --project PATH or run from a MoUI project directory",
    )
  }
  let target = match
    screenshot_resolve_target(options.project_root, options.app_package) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.inspect",
        agent_inspect_error_for(message),
        message,
        parsed.json,
        agent_inspect_usage(),
      )
  }
  match screenshot_app_exposes_program(target.app_dir) {
    Ok(true) => ()
    Ok(false) =>
      return agent_failure(
        "agent.inspect",
        ProgramMissing,
        "app package " +
        target.app_import +
        " must expose `pub fn program() -> @moui.Program[Model, Msg]`",
        parsed.json,
        agent_inspect_usage(),
      )
    Err(message) =>
      return agent_failure(
        "agent.inspect",
        InternalError,
        message,
        parsed.json,
        agent_inspect_usage(),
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
      "agent.inspect",
      RendererDependencyMissing,
      @rt.project_missing_renderer_message(target.module_name, options.renderer),
      parsed.json,
      agent_inspect_usage(),
    )
  }
  let package_dir = match screenshot_write_package(target, options.renderer) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.inspect",
        InternalError,
        message,
        parsed.json,
        agent_inspect_usage(),
      )
  }
  let temp_out = join_path(
    process_tmp_dir(),
    "moui-agent-inspect-" + @env.now().to_string(),
  )
  let cleanup = fn() {
    screenshot_cleanup(package_dir, options.keep_temp)
    remove_tree(temp_out)
  }
  match create_dir_if_missing(temp_out) {
    Ok(_) => ()
    Err(message) => {
      cleanup()
      return agent_failure(
        "agent.inspect",
        InternalError,
        message,
        parsed.json,
        agent_inspect_usage(),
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
      "inspect",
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
  let result = match run_result {
    Ok(value) => value
    Err(message) => {
      cleanup()
      return agent_failure(
        "agent.inspect",
        ToolchainMissing,
        message,
        parsed.json,
        agent_inspect_usage(),
      )
    }
  }
  if result.exit_code != 0 {
    cleanup()
    return agent_failure(
      "agent.inspect",
      InspectFailed,
      "offscreen inspect failed (moon exit " +
      result.exit_code.to_string() +
      "):\n" +
      agent_truncate_detail(result.stderr, 8000),
      parsed.json,
      "",
    )
  }
  let inspect_path = join_path(temp_out, "inspect.json")
  let inspect_text = match read_file_string_optional(inspect_path) {
    Some(value) => value
    None => {
      cleanup()
      return agent_failure(
        "agent.inspect",
        InspectFailed,
        "the probe did not write " + inspect_path,
        parsed.json,
        "",
      )
    }
  }
  let document = @json.parse(inspect_text) catch {
    _ => {
      cleanup()
      return agent_failure(
        "agent.inspect",
        InspectFailed,
        "could not parse the inspect report at " + inspect_path,
        parsed.json,
        "",
      )
    }
  }
  cleanup()
  let report = match agent_json_field(document, "report") {
    Some(value) => value
    None => Json::null()
  }
  let report = match agent_inspect_filter_report(report, options) {
    Ok(value) => value
    Err(message) =>
      return agent_failure(
        "agent.inspect",
        InspectFailed,
        message,
        parsed.json,
        "",
      )
  }
  let diagnostics = match agent_json_field(document, "diagnostics") {
    Some(value) => value
    None => Json::array([])
  }
  if !parsed.json {
    let diagnostic_count = match diagnostics {
      Array(items) => items.length()
      _ => 0
    }
    return stdout_outcome(
      "[moui agent inspect] " +
      target.module_name +
      "/" +
      target.app_relative +
      "\n  " +
      agent_inspect_report_summary(report) +
      "\n  diagnostics: " +
      diagnostic_count.to_string() +
      "\n",
    )
  }
  let project = agent_project_json(
    target.module_root,
    Some(target.module_name),
    Some(target.app_relative),
  )
  let body : Map[String, Json] = Map([])
  body["report"] = report
  body["diagnostics"] = diagnostics
  agent_success("agent.inspect", project, body)
}
