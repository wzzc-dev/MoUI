///|
fn conformance_interaction_is_tool(item : Json) -> Bool {
  match item {
    Json::Object(fields) =>
      match fields.get("tool") {
        Some(Json::String(_)) => true
        _ => false
      }
    _ => false
  }
}

///|
fn conformance_interaction_apply_tool(
  item : Json,
  registry : @openui.OpenUiToolRegistry,
) -> String? {
  match item {
    Json::Object(fields) =>
      match fields.get("tool") {
        Some(Json::String(tool)) =>
          match fields.get("result") {
            Some(value) => {
              registry.set_tool_result(tool, openui_value_from_json(value))
              None
            }
            None => Some("a tool interaction has no result")
          }
        _ => Some("a tool interaction has no tool name")
      }
    _ => Some("a tool interaction is not an object")
  }
}

///|
fn conformance_interaction_apply_runtime_tool(
  item : Json,
  runtime : @openui.OpenUiInteractionRuntime,
) -> String? {
  match item {
    Json::Object(fields) =>
      match fields.get("tool") {
        Some(Json::String(tool)) =>
          match fields.get("result") {
            Some(value) => {
              runtime.set_tool_result(tool, openui_value_from_json(value))
              None
            }
            None => Some("a tool interaction has no result")
          }
        _ => Some("a tool interaction has no tool name")
      }
    _ => Some("a tool interaction is not an object")
  }
}

///|
fn conformance_interaction_events_json(
  events : Array[@openui.OpenUiInteractionEvent],
) -> Array[Json] {
  let output : Array[Json] = []
  for event in events {
    output.push(openui_value_json(event.to_value()))
  }
  output
}

///|
fn conformance_interaction_tool_calls_json(
  calls : Array[@openui.OpenUiToolCall],
) -> Array[Json] {
  let output : Array[Json] = []
  for call in calls {
    output.push(
      Json::object(
        Map([
          ("tool", Json::string(call.tool)),
          ("args", openui_value_json(call.args)),
        ]),
      ),
    )
  }
  output
}

///|
fn conformance_interaction_claim_value(want : Json, got : Json) -> Bool {
  match (want, got) {
    (Json::Null, Json::Null) => true
    (Json::True, Json::True) => true
    (Json::False, Json::False) => true
    (Json::Number(a, repr=_), Json::Number(b, repr=_)) => a == b
    (Json::String(a), Json::String(b)) => a == b
    (Json::Array(a), Json::Array(b)) => {
      if a.length() != b.length() {
        return false
      }
      let mut index = 0
      while index < a.length() {
        if !conformance_interaction_claim_value(a[index], b[index]) {
          return false
        }
        index += 1
      }
      true
    }
    (Json::Object(a), Json::Object(b)) => {
      for key, value in a {
        let actual = b.get(key).unwrap_or(Json::null())
        if !conformance_interaction_claim_value(value, actual) {
          return false
        }
      }
      true
    }
    _ => false
  }
}

///|
fn conformance_interaction_compare_events(
  expected : Json,
  actual : Array[Json],
  failures : Array[String],
) -> Unit {
  let wanted = match expected {
    Json::Array(items) => items
    _ => {
      failures.push("expected.events must be an array")
      return
    }
  }
  if wanted.length() != actual.length() {
    failures.push(
      "events: expected " +
      wanted.length().to_string() +
      " events, got " +
      actual.length().to_string(),
    )
  }
  let mut index = 0
  while index < wanted.length() && index < actual.length() {
    if !conformance_interaction_claim_value(wanted[index], actual[index]) {
      failures.push(
        "events[" +
        index.to_string() +
        "]: expected " +
        wanted[index].stringify() +
        ", got " +
        actual[index].stringify(),
      )
    }
    index += 1
  }
}

///|
fn conformance_interaction_compare_state(
  expected : Json,
  runtime : @openui.OpenUiInteractionRuntime,
  failures : Array[String],
) -> Unit {
  let wanted = match expected {
    Json::Object(fields) => fields
    _ => {
      failures.push("expected.state must be an object")
      return
    }
  }
  for key, value in wanted {
    let actual = openui_value_json(runtime.state().get(key))
    if !openui_json_equal(value, actual) {
      failures.push(
        "state[" +
        key +
        "]: expected " +
        value.stringify() +
        ", got " +
        actual.stringify(),
      )
    }
  }
}

///|
fn conformance_interaction_compare_tool_calls(
  expected : Json,
  runtime : @openui.OpenUiInteractionRuntime,
  failures : Array[String],
) -> Unit {
  let wanted = match expected {
    Json::Array(items) => items
    _ => {
      failures.push("expected.toolCalls must be an array")
      return
    }
  }
  let actual = conformance_interaction_tool_calls_json(runtime.tool_calls())
  let wanted_json = Json::array(wanted)
  let actual_json = Json::array(actual)
  if !openui_json_equal(wanted_json, actual_json) {
    failures.push(
      "toolCalls: expected " +
      wanted_json.stringify() +
      ", got " +
      actual_json.stringify(),
    )
  }
}

///|
fn conformance_run_interaction_case(
  area : String,
  name : String,
  case_dir : String,
  library : @openui.OpenUiLibrary,
) -> CaseResult {
  let input = match
    conformance_read_text(@tools.join_path(case_dir, "input.oui")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let json = match
    conformance_read_json(@tools.join_path(case_dir, "interactions.json")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let interactions = match conformance_json_field(json, "interactions") {
    Some(Json::Array(items)) => items
    _ =>
      return conformance_error(
        area, name, "interactions.json must contain an interactions array",
      )
  }
  let expected = match conformance_json_field(json, "expected") {
    Some(Json::Object(fields)) => fields
    _ =>
      return conformance_error(
        area, name, "interactions.json must contain an expected object",
      )
  }
  let program = @openui.parse_with_library(input, library)
  let registry = @openui.OpenUiToolRegistry::new()
  let failures : Array[String] = []
  let mut index = 0
  while index < interactions.length() &&
        conformance_interaction_is_tool(interactions[index]) {
    match conformance_interaction_apply_tool(interactions[index], registry) {
      Some(message) => failures.push(message)
      None => ()
    }
    index += 1
  }
  let runtime = @openui.OpenUiInteractionRuntime::mount(
    program,
    library=Some(library),
    tools=Some(registry),
  )
  while index < interactions.length() {
    match interactions[index] {
      Json::Object(fields) =>
        match fields.get("click") {
          Some(Json::String(id)) => runtime.click(id)
          _ =>
            match fields.get("type") {
              Some(Json::Array(pair)) =>
                if pair.length() == 2 {
                  match (pair[0], pair[1]) {
                    (Json::String(id), Json::String(text)) =>
                      runtime.type_text(id, text)
                    _ =>
                      failures.push(
                        "type interaction " +
                        index.to_string() +
                        " must be [id, text]",
                      )
                  }
                } else {
                  failures.push(
                    "type interaction " +
                    index.to_string() +
                    " must be [id, text]",
                  )
                }
              _ =>
                match
                  conformance_interaction_apply_runtime_tool(
                    interactions[index],
                    runtime,
                  ) {
                  Some(message) =>
                    failures.push(
                      "interaction[" + index.to_string() + "]: " + message,
                    )
                  None => ()
                }
            }
        }
      _ =>
        failures.push("interaction[" + index.to_string() + "] is not an object")
    }
    index += 1
  }
  match expected.get("events") {
    Some(value) =>
      conformance_interaction_compare_events(
        value,
        conformance_interaction_events_json(runtime.events()),
        failures,
      )
    None => ()
  }
  match expected.get("state") {
    Some(value) =>
      conformance_interaction_compare_state(value, runtime, failures)
    None => ()
  }
  match expected.get("toolCalls") {
    Some(value) =>
      conformance_interaction_compare_tool_calls(value, runtime, failures)
    None => ()
  }
  if failures.is_empty() {
    { area, name, status: Passed, }
  } else {
    { area, name, status: Failed(failures), }
  }
}
