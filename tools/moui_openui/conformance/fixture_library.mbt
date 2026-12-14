///|
/// Load `library.json` and build the evaluator library from the advertised
/// signatures. Signature order is the reference positional order; bindable
/// props are the `$binding<` entries; component slots follow the fixture
/// README (children any component, Table columns `Col`, Select items
/// `SelectItem`).
fn openui_load_fixture_library(
  text : String,
) -> Result[@openui.OpenUiLibrary, String] {
  let json = @json.parse(text) catch {
    _ => return Err("library.json is not valid JSON")
  }
  let root = match json {
    Json::Object(fields) =>
      match fields.get("root") {
        Some(Json::String(value)) => value
        _ => return Err("library.json root must be a string")
      }
    _ => return Err("library.json must be an object")
  }
  let fields = match json {
    Json::Object(fields) => fields
    _ => return Err("library.json must be an object")
  }
  let components = match fields.get("components") {
    Some(Json::Object(entries)) => entries
    _ => return Err("library.json components must be an object")
  }
  let component_specs : Array[@openui.OpenUiComponentSpec] = []
  for name, value in components {
    let signature = match value {
      Json::Object(entry) =>
        match entry.get("signature") {
          Some(Json::String(text)) => text
          _ => return Err("component " + name + " has no signature")
        }
      _ => return Err("component " + name + " must be an object")
    }
    let props = openui_fixture_params_from_signature(signature, name)
    component_specs.push(
      @openui.OpenUiComponentSpec::new(name, props, root=name == root),
    )
  }
  let functions : Array[@openui.OpenUiFunctionSpec] = []
  match fields.get("functions") {
    Some(Json::Object(entries)) =>
      for name, value in entries {
        let signature = match value {
          Json::Object(entry) =>
            match entry.get("signature") {
              Some(Json::String(text)) => text
              _ => return Err("function " + name + " has no signature")
            }
          _ => return Err("function " + name + " must be an object")
        }
        functions.push(
          @openui.OpenUiFunctionSpec::new(
            name,
            openui_fixture_params_from_signature(signature, name),
          ),
        )
      }
    Some(_) => return Err("library.json functions must be an object")
    None => ()
  }
  let actions : Array[@openui.OpenUiActionSpec] = []
  match fields.get("actions") {
    Some(Json::Object(entries)) =>
      for name, value in entries {
        let signature = match value {
          Json::Object(entry) =>
            match entry.get("signature") {
              Some(Json::String(text)) => text
              _ => return Err("action " + name + " has no signature")
            }
          _ => return Err("action " + name + " must be an object")
        }
        actions.push(
          @openui.OpenUiActionSpec::new(
            name,
            openui_fixture_params_from_signature(signature, name),
          ),
        )
      }
    Some(_) => return Err("library.json actions must be an object")
    None => ()
  }
  Ok(
    @openui.OpenUiLibrary::new(
      root=Some(root),
      components=component_specs,
      functions~,
      actions~,
    ),
  )
}

///|
fn openui_fixture_params_from_signature(
  signature : String,
  owner : String,
) -> Array[@openui.OpenUiPropSpec] {
  let params : Array[@openui.OpenUiPropSpec] = []
  let open_index = signature.find("(")
  let close_index = signature.find(")")
  match (open_index, close_index) {
    (Some(open_pos), Some(close_pos)) =>
      if close_pos > open_pos + 1 {
        let body = signature.substring(start=open_pos + 1, end=close_pos)
        for raw in openui_fixture_split_top_level(body) {
          let param = raw.trim().to_owned()
          if param == "" {
            continue
          }
          let colon = openui_fixture_top_level_colon(param)
          match colon {
            Some(position) => {
              let mut name = param
                .substring(start=0, end=position)
                .trim()
                .to_owned()
              let mut required = true
              if name.has_suffix("?") {
                required = false
                name = name
                  .substring(start=0, end=name.length() - 1)
                  .trim()
                  .to_owned()
              }
              let type_text = param
                .substring(start=position + 1)
                .trim()
                .to_owned()
              params.push(
                @openui.OpenUiPropSpec::new(
                  name,
                  openui_fixture_type(type_text, owner, name),
                  required~,
                ),
              )
            }
            None => ()
          }
        }
      }
    _ => ()
  }
  params
}

///|
fn openui_fixture_split_top_level(body : String) -> Array[String] {
  let parts : Array[String] = []
  let chars = body.to_array()
  let mut start = 0
  let mut depth = 0
  let mut index = 0
  let mut quote = '\u{0}'
  while index < chars.length() {
    let ch = chars[index]
    if quote != '\u{0}' {
      if ch == quote {
        quote = '\u{0}'
      }
      index += 1
      continue
    }
    match ch {
      '"' | '\'' => {
        quote = ch
        index += 1
      }
      '(' | '[' | '{' | '<' => {
        depth += 1
        index += 1
      }
      ')' | ']' | '}' | '>' => {
        if depth > 0 {
          depth -= 1
        }
        index += 1
      }
      ',' =>
        if depth == 0 {
          parts.push(body.substring(start~, end=index))
          start = index + 1
          index += 1
        } else {
          index += 1
        }
      _ => index += 1
    }
  }
  parts.push(body.substring(start~))
  parts
}

///|
fn openui_fixture_top_level_colon(param : String) -> Int32? {
  let chars = param.to_array()
  let mut depth = 0
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    match ch {
      '(' | '[' | '{' | '<' => depth += 1
      ')' | ']' | '}' | '>' => if depth > 0 { depth -= 1 }
      ':' => if depth == 0 { return Some(index) }
      _ => ()
    }
    index += 1
  }
  None
}

///|
fn openui_fixture_type(
  type_text : String,
  owner : String,
  prop : String,
) -> String {
  if type_text.contains("$binding<") {
    return "$binding"
  }
  if type_text == "string" {
    return "string"
  }
  if type_text == "number" {
    return "number"
  }
  if type_text == "boolean" {
    return "boolean"
  }
  if type_text == "{}" || type_text == "object" {
    return "object"
  }
  if type_text.contains("ActionExpression") ||
    type_text.contains("@CopyToClipboard") ||
    type_text.contains("@OpenUrl") {
    return "ActionExpression"
  }
  if type_text.has_prefix("any[]") {
    if prop == "children" {
      return "component[]"
    }
    if owner == "Table" && prop == "columns" {
      return "Col[]"
    }
    if owner == "Select" && prop == "items" {
      return "SelectItem[]"
    }
    if owner == "Tabs" && prop == "items" {
      return "TabItem[]"
    }
    return "any[]"
  }
  let choices = openui_fixture_enum_choices(type_text)
  if choices.length() > 0 {
    return "enum(" + choices.join("|") + ")"
  }
  "any"
}

///|
fn openui_fixture_enum_choices(type_text : String) -> Array[String] {
  let choices : Array[String] = []
  let chars = type_text.to_array()
  let mut index = 0
  while index < chars.length() {
    if chars[index] == '"' || chars[index] == '\'' {
      let quote = chars[index]
      index += 1
      let start = index
      while index < chars.length() && chars[index] != quote {
        index += 1
      }
      choices.push(type_text.substring(start~, end=index))
      if index < chars.length() {
        index += 1
      }
    } else {
      index += 1
    }
  }
  choices
}
