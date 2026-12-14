///|
/// A host tool advertised to the model by the prompt generator.
///
/// The upstream descriptor shape is a bare name string or an object with
/// `name`, optional `description`, `inputSchema`, `outputSchema`, and
/// `annotations`. Schemas and annotations stay as `OpenUiValue` so a host can
/// pass through the JSON it already has.
pub(all) struct OpenUiToolDescriptor {
  name : String
  description : String?
  input_schema : OpenUiValue
  output_schema : OpenUiValue
  annotations : OpenUiValue
}

///|
pub fn OpenUiToolDescriptor::new(
  name~ : String,
  description~ : String? = None,
  input_schema~ : OpenUiValue = OpenUiValue::Object(Map([])),
  output_schema~ : OpenUiValue = OpenUiValue::Object(Map([])),
  annotations~ : OpenUiValue = OpenUiValue::Object(Map([])),
) -> OpenUiToolDescriptor {
  { name, description, input_schema, output_schema, annotations, }
}

///|
/// Parse one upstream tool descriptor from JSON text.
pub fn OpenUiToolDescriptor::parse(
  text : String,
) -> Result[OpenUiToolDescriptor, String] {
  let json = @json.parse(text) catch {
    _ => return Err("tool descriptor is not valid JSON")
  }
  OpenUiToolDescriptor::from_json(json)
}

///|
/// Parse one upstream tool descriptor from JSON. A bare string is accepted as
/// the tool name.
pub fn OpenUiToolDescriptor::from_json(
  value : @json.Json,
) -> Result[OpenUiToolDescriptor, String] {
  match value {
    @json.Json::String(name) => {
      if name == "" {
        return Err("tool descriptor name must not be empty")
      }
      Ok(OpenUiToolDescriptor::new(name~))
    }
    @json.Json::Object(fields) => {
      let name = match fields.get("name") {
        Some(@json.Json::String(value)) => value
        Some(_) => return Err("tool descriptor name must be a string")
        None => return Err("tool descriptor is missing name")
      }
      if name == "" {
        return Err("tool descriptor name must not be empty")
      }
      let description = match fields.get("description") {
        Some(@json.Json::String(value)) => Some(value)
        Some(_) => return Err("tool descriptor description must be a string")
        None => None
      }
      let input_schema = match fields.get("inputSchema") {
        Some(value) => openui_prompt_json_to_value(value)
        None => OpenUiValue::Object(Map([]))
      }
      let output_schema = match fields.get("outputSchema") {
        Some(value) => openui_prompt_json_to_value(value)
        None => OpenUiValue::Object(Map([]))
      }
      let annotations = match fields.get("annotations") {
        Some(value) => openui_prompt_json_to_value(value)
        None => OpenUiValue::Object(Map([]))
      }
      Ok(
        OpenUiToolDescriptor::new(
          name~,
          description~,
          input_schema~,
          output_schema~,
          annotations~,
        ),
      )
    }
    _ =>
      Err(
        "tool descriptor must be a name string or an object with a string name",
      )
  }
}

///|
/// Parse an array of upstream tool descriptors from JSON text.
pub fn OpenUiToolDescriptor::parse_many(
  text : String,
) -> Result[Array[OpenUiToolDescriptor], String] {
  let json = @json.parse(text) catch {
    _ => return Err("tool descriptors are not valid JSON")
  }
  OpenUiToolDescriptor::from_json_array(json)
}

///|
/// Parse an array of upstream tool descriptors from JSON.
pub fn OpenUiToolDescriptor::from_json_array(
  value : @json.Json,
) -> Result[Array[OpenUiToolDescriptor], String] {
  let items = match value {
    @json.Json::Array(items) => items
    _ => return Err("tool descriptors must be a JSON array")
  }
  let tools : Array[OpenUiToolDescriptor] = []
  let mut index = 0
  for item in items {
    let tool = match OpenUiToolDescriptor::from_json(item) {
      Ok(value) => value
      Err(message) => return Err("tools[" + index.to_string() + "]: " + message)
    }
    tools.push(tool)
    index += 1
  }
  Ok(tools)
}

///|
fn openui_prompt_json_to_value(json : @json.Json) -> OpenUiValue {
  match json {
    @json.Json::Null => OpenUiValue::Null
    @json.Json::True => OpenUiValue::Bool(true)
    @json.Json::False => OpenUiValue::Bool(false)
    @json.Json::Number(value, ..) => OpenUiValue::Number(value)
    @json.Json::String(value) => OpenUiValue::String(value)
    @json.Json::Array(items) => {
      let values : Array[OpenUiValue] = []
      for item in items {
        values.push(openui_prompt_json_to_value(item))
      }
      OpenUiValue::Array(values)
    }
    @json.Json::Object(fields) => {
      let values : Map[String, OpenUiValue] = Map([])
      for key, value in fields {
        values.set(key, openui_prompt_json_to_value(value))
      }
      OpenUiValue::Object(values)
    }
  }
}

///|
fn openui_prompt_tools_section(
  tools : Array[OpenUiToolDescriptor],
  tool_examples : Array[String],
) -> String {
  let lines : Array[String] = [
    "## Tools", "", "Host tools available to the model. Use the exact tool names and argument shapes.",
  ]
  for tool in tools {
    lines.push("")
    lines.push("### " + tool.name)
    match tool.description {
      Some(value) => {
        lines.push("")
        lines.push(value)
      }
      None => ()
    }
    lines.push("")
    lines.push(
      "- input: " + openui_prompt_tool_schema_summary(tool.input_schema),
    )
    lines.push(
      "- output: " + openui_prompt_tool_schema_summary(tool.output_schema),
    )
    if !openui_prompt_tool_annotations_empty(tool.annotations) {
      lines.push(
        "- annotations: " + openui_prompt_tool_value_text(tool.annotations),
      )
    }
  }
  if tool_examples.length() > 0 {
    lines.push("")
    lines.push("### Tool Examples")
    for example in tool_examples {
      lines.push("")
      lines.push(example)
    }
  }
  lines.join("\n")
}

///|
fn openui_prompt_tool_annotations_empty(value : OpenUiValue) -> Bool {
  match value {
    OpenUiValue::Null => true
    OpenUiValue::Object(fields) => fields.is_empty()
    _ => false
  }
}

///|
fn openui_prompt_tool_schema_summary(schema : OpenUiValue) -> String {
  match schema {
    OpenUiValue::Null => "none"
    OpenUiValue::Bool(value) => if value { "any" } else { "never" }
    OpenUiValue::Object(fields) => openui_prompt_tool_schema_object(fields)
    OpenUiValue::String(value) => value
    other => openui_prompt_tool_value_text(other)
  }
}

///|
fn openui_prompt_tool_schema_object(
  fields : Map[String, OpenUiValue],
) -> String {
  match fields.get("$ref") {
    Some(OpenUiValue::String(reference)) =>
      return openui_prompt_tool_schema_ref_name(reference)
    _ => ()
  }
  for keyword in ["anyOf", "oneOf"] {
    match fields.get(keyword) {
      Some(OpenUiValue::Array(items)) => {
        let parts : Array[String] = []
        for item in items {
          parts.push(openui_prompt_tool_schema_summary(item))
        }
        return parts.join(" | ")
      }
      _ => ()
    }
  }
  match fields.get("allOf") {
    Some(OpenUiValue::Array(items)) => {
      let parts : Array[String] = []
      for item in items {
        parts.push(openui_prompt_tool_schema_summary(item))
      }
      return parts.join(" & ")
    }
    _ => ()
  }
  match fields.get("const") {
    Some(value) => return openui_prompt_tool_value_text(value)
    None => ()
  }
  match fields.get("enum") {
    Some(OpenUiValue::Array(items)) => {
      let parts : Array[String] = []
      for item in items {
        parts.push(openui_prompt_tool_value_text(item))
      }
      return parts.join(" | ")
    }
    _ => ()
  }
  let type_name = match fields.get("type") {
    Some(OpenUiValue::String(value)) => Some(value)
    _ => None
  }
  match type_name {
    Some("object") => openui_prompt_tool_schema_properties(fields)
    Some("array") => {
      let item = match fields.get("items") {
        Some(value) => openui_prompt_tool_schema_summary(value)
        None => "any"
      }
      item + "[]"
    }
    Some("string") => "string"
    Some("integer") => "integer"
    Some("number") => "number"
    Some("boolean") => "boolean"
    Some("null") => "null"
    Some(value) => value
    None =>
      match fields.get("properties") {
        Some(OpenUiValue::Object(_)) =>
          openui_prompt_tool_schema_properties(fields)
        _ =>
          if fields.is_empty() {
            "{}"
          } else {
            openui_prompt_tool_value_text(OpenUiValue::Object(fields))
          }
      }
  }
}

///|
fn openui_prompt_tool_schema_properties(
  fields : Map[String, OpenUiValue],
) -> String {
  let properties = match fields.get("properties") {
    Some(OpenUiValue::Object(values)) => values
    _ => return "{}"
  }
  let required : Array[String] = []
  match fields.get("required") {
    Some(OpenUiValue::Array(items)) =>
      for item in items {
        match item {
          OpenUiValue::String(name) => required.push(name)
          _ => ()
        }
      }
    _ => ()
  }
  let names : Array[String] = []
  for name, _ in properties {
    names.push(name)
  }
  names.sort()
  let parts : Array[String] = []
  for name in names {
    let summary = openui_prompt_tool_schema_summary(
      properties.get(name).unwrap_or(OpenUiValue::Null),
    )
    let optional = if required.contains(name) { "" } else { "?" }
    parts.push(name + optional + ": " + summary)
  }
  "{" + parts.join(", ") + "}"
}

///|
fn openui_prompt_tool_schema_ref_name(reference : String) -> String {
  let parts = reference.split("/").to_array()
  if parts.length() == 0 {
    return reference
  }
  parts[parts.length() - 1].to_owned()
}

///|
fn openui_prompt_tool_value_text(value : OpenUiValue) -> String {
  match value {
    OpenUiValue::Null => "null"
    OpenUiValue::Bool(true) => "true"
    OpenUiValue::Bool(false) => "false"
    OpenUiValue::Number(number) => number.to_string()
    OpenUiValue::String(text) => openui_prompt_json_string(text)
    OpenUiValue::Array(items) => {
      let parts : Array[String] = []
      for item in items {
        parts.push(openui_prompt_tool_value_text(item))
      }
      "[" + parts.join(", ") + "]"
    }
    OpenUiValue::Object(fields) => {
      let keys : Array[String] = []
      for key, _ in fields {
        keys.push(key)
      }
      keys.sort()
      let parts : Array[String] = []
      for key in keys {
        parts.push(
          openui_prompt_json_string(key) +
          ": " +
          openui_prompt_tool_value_text(
            fields.get(key).unwrap_or(OpenUiValue::Null),
          ),
        )
      }
      "{" + parts.join(", ") + "}"
    }
    OpenUiValue::Component(component) => "@" + component.name
    OpenUiValue::Action(_) => "[action]"
  }
}

///|
fn openui_prompt_json_string(value : String) -> String {
  @json.Json::string(value).stringify()
}
