// `moui agent describe` is a compact, read-only view over the same committed
// semantics snapshot as `moui agent inspect`. It never invents a second tree:
// it re-runs inspect with `--only semantics` and projects the nodes into a
// small catalog plus drive-ready address suggestions.

///|
pub fn agent_describe_usage() -> String {
  (
    #|Usage: moui agent describe [project] [options]
    #|
    #|Render one offscreen frame and return a compact semantics catalog with
    #|suggested drive targets. Accepts the same project and render options as
    #|`moui agent inspect`; the report is derived per invocation.
    #|
    #|Options:
    #|  --project PATH      Project or package directory. Defaults to the cwd.
    #|  --app PACKAGE       App package under the project root. Defaults to `app`.
    #|  --width N           Logical width in DIPs. Defaults to 1080.
    #|  --height N          Logical height in DIPs. Defaults to 720.
    #|  --scale FACTOR      Device scale factor. Defaults to 2.0.
    #|  --scheme SCHEME     light, dark, or system. Defaults to light.
    #|  --renderer NAME     skia (default) or sun (opt-in external provider).
    #|  --limit N           Maximum nodes and targets to return. Defaults to 200.
    #|  --json              Emit the stable agent JSON envelope.
    #|  -h, --help          Show this help.
  )
}

///|
pub fn agent_describe_node_json(value : Json) -> Json {
  let fields = match
    agent_inspect_pick_fields(value, [
      "node_id", "semantic_id", "role", "label", "value", "description", "frame",
      "action_count", "focusable", "disabled", "selected", "checked", "expanded",
      "depth",
    ]) {
    Object(fields) => fields
    _ => Map([])
  }
  let action_count = agent_json_int_or(value, "action_count", 0)
  let focusable = match agent_json_field(value, "focusable") {
    Some(True) => true
    _ => false
  }
  fields["targetable"] = Json::boolean(action_count > 0 || focusable)
  Json::object(fields)
}

///|
pub fn agent_describe_label_counts(nodes : Array[Json]) -> Map[String, Int32] {
  let counts : Map[String, Int32] = Map([])
  for node in nodes {
    let label = agent_json_string_field(node, "label").unwrap_or("")
    if label != "" {
      counts[label] = counts.get(label).unwrap_or(0) + 1
    }
  }
  counts
}

///|
pub fn agent_describe_target_json(
  node : Json,
  label_counts : Map[String, Int32],
) -> Json? {
  let action_count = agent_json_int_or(node, "action_count", 0)
  let focusable = match agent_json_field(node, "focusable") {
    Some(True) => true
    _ => false
  }
  if action_count <= 0 && !focusable {
    return None
  }
  let node_id = agent_json_string_field(node, "node_id").unwrap_or("")
  let semantic_id = agent_json_string_field(node, "semantic_id").unwrap_or("")
  let label = agent_json_string_field(node, "label").unwrap_or("")
  let address : Map[String, Json] = Map([])
  if semantic_id != "" {
    address["semanticId"] = Json::string(semantic_id)
  } else if label != "" && label_counts.get(label).unwrap_or(0) == 1 {
    address["label"] = Json::string(label)
  } else {
    address["nodeId"] = Json::string(node_id)
  }
  let fields : Map[String, Json] = Map([])
  fields["address"] = Json::object(address)
  fields["nodeId"] = Json::string(node_id)
  fields["semanticId"] = if semantic_id == "" {
    Json::null()
  } else {
    Json::string(semantic_id)
  }
  fields["role"] = Json::string(
    agent_json_string_field(node, "role").unwrap_or(""),
  )
  fields["label"] = Json::string(label)
  fields["actionCount"] = Json::number(action_count.to_double())
  fields["focusable"] = Json::boolean(focusable)
  Some(Json::object(fields))
}

///|
pub fn agent_describe_summary_json(
  semantics : Json,
  returned_nodes : Int32,
  targets : Int32,
) -> Json {
  let fields : Map[String, Json] = Map([])
  for
    key in [
      "root_role", "node_count", "focusable_count", "action_count", "max_depth",
      "selected_count", "checked_count", "expanded_count", "invalid_count", "required_count",
      "described_count",
    ] {
    match agent_json_field(semantics, key) {
      Some(value) => fields[key] = value
      None => ()
    }
  }
  let total = agent_json_int_or(semantics, "node_count", 0)
  fields["returnedNodes"] = Json::number(returned_nodes.to_double())
  fields["targets"] = Json::number(targets.to_double())
  fields["truncated"] = Json::boolean(returned_nodes < total)
  Json::object(fields)
}

///|
pub fn agent_describe_error_from_inspect(
  outcome : CliOutcome,
  json : Bool,
) -> CliOutcome {
  let parsed = @json.parse(outcome.stderr) catch {
    _ =>
      return agent_failure(
        "agent.describe",
        InspectFailed,
        "the inspect probe failed without an error envelope",
        json,
        "",
      )
  }
  let error = agent_json_field(parsed, "error").unwrap_or(Json::null())
  let code = match agent_json_string_field(error, "code") {
    Some(name) => agent_error_code_from_name(name)
    None => InspectFailed
  }
  let message = agent_json_string_field(error, "message").unwrap_or(
    "the inspect probe failed",
  )
  let hint = agent_json_string_field(error, "hint").unwrap_or("")
  agent_failure("agent.describe", code, message, json, "", hint~)
}

///|
pub fn run_agent_describe(args : Array[String], cwd : String) -> CliOutcome {
  let json = json_requested(args)
  let limit = Ref(200)
  let forwarded : Array[String] = []
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    let (name, inline) = option_parts(argument)
    match name {
      "--limit" => {
        let (value, next) = match option_value(args, index, inline, name) {
          Ok(result) => result
          Err(message) =>
            return agent_failure(
              "agent.describe",
              InvalidArguments,
              message,
              json,
              agent_describe_usage(),
            )
        }
        let parsed = match screenshot_parse_int(value) {
          Some(number) => number
          None =>
            return agent_failure(
              "agent.describe",
              InvalidArguments,
              "invalid --limit: " + value,
              json,
              agent_describe_usage(),
            )
        }
        if parsed < 1 || parsed > 1000 {
          return agent_failure(
            "agent.describe",
            InvalidArguments,
            "--limit must be in [1, 1000]",
            json,
            agent_describe_usage(),
          )
        }
        limit.val = parsed
        index = next
      }
      "--only" =>
        return agent_failure(
          "agent.describe",
          InvalidArguments,
          "--only is fixed to semantics for moui agent describe",
          json,
          agent_describe_usage(),
        )
      "-h" | "--help" => return stdout_outcome(agent_describe_usage())
      _ => {
        forwarded.push(argument)
        index += 1
      }
    }
  }
  let inspect_args = forwarded
  inspect_args.push("--only")
  inspect_args.push("semantics")
  inspect_args.push("--json")
  let inspected = run_agent_inspect(inspect_args, cwd)
  if inspected.exit_code != 0 {
    return agent_describe_error_from_inspect(inspected, json)
  }
  let document = @json.parse(inspected.stdout) catch {
    _ =>
      return agent_failure(
        "agent.describe",
        InspectFailed,
        "could not parse the inspect report",
        json,
        "",
      )
  }
  let project = match agent_json_field(document, "project") {
    Some(value) => value
    None => agent_project_json(cwd, None, None)
  }
  let report = agent_json_field(document, "report").unwrap_or(Json::null())
  let semantics = agent_json_field(report, "semantics").unwrap_or(Json::null())
  let all_nodes = match agent_json_field(semantics, "nodes") {
    Some(Array(items)) => items
    _ => []
  }
  let label_counts = agent_describe_label_counts(all_nodes)
  let nodes : Array[Json] = []
  let targets : Array[Json] = []
  let mut node_cursor = 0
  let mut target_cursor = 0
  while node_cursor < all_nodes.length() && node_cursor < limit.val {
    let node = all_nodes[node_cursor]
    nodes.push(agent_describe_node_json(node))
    node_cursor += 1
  }
  let mut target_source = 0
  while target_source < all_nodes.length() && target_cursor < limit.val {
    match agent_describe_target_json(all_nodes[target_source], label_counts) {
      Some(target) => {
        targets.push(target)
        target_cursor += 1
      }
      None => ()
    }
    target_source += 1
  }
  let diagnostics = match agent_json_field(document, "diagnostics") {
    Some(value) => value
    None => Json::array([])
  }
  if !json {
    let builder = StringBuilder()
    builder.write_string(
      "[moui agent describe] nodes=" +
      all_nodes.length().to_string() +
      " returned=" +
      nodes.length().to_string() +
      " targets=" +
      targets.length().to_string() +
      "\n",
    )
    for target in targets {
      let address = agent_json_field(target, "address").unwrap_or(Json::null())
      let address_text = match address {
        Object(fields) => {
          let parts = StringBuilder()
          for key, value in fields {
            if parts.to_string() != "" {
              parts.write_string(" ")
            }
            parts.write_string(key + "=")
            match value {
              String(text) => parts.write_string(text)
              _ => parts.write_string(value.stringify())
            }
          }
          parts.to_string()
        }
        _ => ""
      }
      builder.write_string(
        "  " +
        address_text +
        " role=" +
        agent_json_string_field(target, "role").unwrap_or("") +
        " label=" +
        agent_json_string_field(target, "label").unwrap_or("") +
        "\n",
      )
    }
    return stdout_outcome(builder.to_string())
  }
  let body : Map[String, Json] = Map([])
  body["nodes"] = Json::array(nodes)
  body["targets"] = Json::array(targets)
  body["summary"] = agent_describe_summary_json(
    semantics, node_cursor, target_cursor,
  )
  body["diagnostics"] = diagnostics
  agent_success("agent.describe", project, body)
}
