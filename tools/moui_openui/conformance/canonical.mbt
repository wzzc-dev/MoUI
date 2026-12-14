///|
struct OpenUiCanonicalResult {
  json : Json
  tree : @openui.OpenUiValue?
}

///|
fn openui_json_object(fields : Array[(String, Json)]) -> Json {
  Json::object(Map(fields))
}

///|
fn openui_canonical_result(
  program : @openui.OpenUiProgram,
  library : @openui.OpenUiLibrary,
  state : @openui.OpenUiStateStore,
  statements~ : Array[String]? = None,
) -> OpenUiCanonicalResult {
  let evaluation = program.evaluate(library=Some(library), state=Some(state))
  let root = match evaluation.root() {
    Some(@openui.OpenUiValue::Component(component)) =>
      openui_component_json(component)
    _ => Json::null()
  }
  let diagnostics : Array[@openui.OpenUiDiagnostic] = []
  for diagnostic in program.diagnostics() {
    diagnostics.push(diagnostic)
  }
  for diagnostic in evaluation.diagnostics() {
    diagnostics.push(diagnostic)
  }
  let errors : Array[Json] = []
  let error_objects : Array[Json] = []
  for diagnostic in diagnostics {
    let error_fields : Array[(String, Json)] = [
      ("code", Json::string(diagnostic.code)),
    ]
    match diagnostic.statement_id {
      Some(id) => error_fields.push(("statementId", Json::string(id)))
      None => ()
    }
    errors.push(openui_json_object(error_fields))
    let object_fields : Array[(String, Json)] = [
      ("source", Json::string("parser")),
      ("code", Json::string(diagnostic.code)),
    ]
    match diagnostic.statement_id {
      Some(id) => object_fields.push(("statementId", Json::string(id)))
      None => ()
    }
    match diagnostic.component {
      Some(component) =>
        object_fields.push(("component", Json::string(component)))
      None => ()
    }
    match diagnostic.path {
      Some(path) => object_fields.push(("path", Json::string(path)))
      None => ()
    }
    error_objects.push(openui_json_object(object_fields))
  }
  let unresolved : Array[Json] = []
  for name in evaluation.unresolved {
    unresolved.push(Json::string(name))
  }
  let orphans : Array[Json] = []
  for name in program.orphans() {
    orphans.push(Json::string(name))
  }
  let state_fields : Array[(String, Json)] = []
  for key in evaluation.state().keys() {
    state_fields.push((key, openui_value_json(evaluation.state().get(key))))
  }
  let fields : Array[(String, Json)] = [
    ("root", root),
    ("errors", Json::array(errors)),
    ("errorObjects", Json::array(error_objects)),
    ("unresolved", Json::array(unresolved)),
    ("orphans", Json::array(orphans)),
    ("incomplete", Json::boolean(program.incomplete())),
    ("state", openui_json_object(state_fields)),
  ]
  match statements {
    Some(names) => {
      let items : Array[Json] = []
      for name in names {
        items.push(Json::string(name))
      }
      fields.push(("statements", Json::array(items)))
    }
    None => ()
  }
  let tree = match evaluation.root() {
    Some(value) => Some(value)
    None => None
  }
  { json: openui_json_object(fields), tree, }
}

///|
fn openui_component_json(component : @openui.OpenUiComponentValue) -> Json {
  let props : Array[(String, Json)] = []
  for pair in component.props {
    let value = openui_value_json(pair.1)
    if value is Json::Null {
      continue
    }
    props.push((pair.0, value))
  }
  openui_json_object([
    ("type", Json::string(component.name)),
    ("props", openui_json_object(props)),
  ])
}

///|
fn openui_value_json(value : @openui.OpenUiValue) -> Json {
  match value {
    @openui.OpenUiValue::Null => Json::null()
    @openui.OpenUiValue::Bool(flag) => Json::boolean(flag)
    @openui.OpenUiValue::Number(number) =>
      Json::number(number, repr=number.to_string())
    @openui.OpenUiValue::String(text) => Json::string(text)
    @openui.OpenUiValue::Array(items) => {
      let output : Array[Json] = []
      for item in items {
        output.push(openui_value_json(item))
      }
      Json::array(output)
    }
    @openui.OpenUiValue::Object(fields) => {
      let output : Array[(String, Json)] = []
      for key, item in fields {
        output.push((key, openui_value_json(item)))
      }
      Json::object(Map(output))
    }
    @openui.OpenUiValue::Component(component) =>
      openui_component_json(component)
    @openui.OpenUiValue::Action(actions) => {
      let steps : Array[Json] = []
      for action in actions {
        steps.push(openui_action_json(action))
      }
      openui_json_object([("actions", Json::array(steps))])
    }
  }
}

///|
fn openui_action_json(action : @openui.OpenUiAction) -> Json {
  match action {
    @openui.OpenUiAction::Set(target, value) =>
      openui_action_step_json("Set", [
        Json::string(target),
        openui_value_json(value),
      ])
    @openui.OpenUiAction::Reset(targets) => {
      let args : Array[Json] = []
      for target in targets {
        args.push(Json::string(target))
      }
      openui_action_step_json("Reset", args)
    }
    @openui.OpenUiAction::Run(name) =>
      openui_action_step_json("Run", [Json::string(name)])
    @openui.OpenUiAction::ToAssistant(message, context) => {
      let args : Array[Json] = [Json::string(message)]
      match context {
        Some(value) => args.push(openui_value_json(value))
        None => ()
      }
      openui_action_step_json("ToAssistant", args)
    }
    @openui.OpenUiAction::OpenUrl(url) =>
      openui_action_step_json("OpenUrl", [Json::string(url)])
    @openui.OpenUiAction::CopyToClipboard(text) =>
      openui_action_step_json("CopyToClipboard", [Json::string(text)])
    @openui.OpenUiAction::Custom(name, values) => {
      let args : Array[Json] = []
      for value in values {
        args.push(openui_value_json(value))
      }
      openui_action_step_json(name, args)
    }
  }
}

///|
fn openui_action_step_json(name : String, args : Array[Json]) -> Json {
  openui_json_object([
    ("action", Json::string(name)),
    ("args", Json::array(args)),
  ])
}

///|
fn openui_value_from_json(json : Json) -> @openui.OpenUiValue {
  match json {
    Json::Null => @openui.OpenUiValue::Null
    Json::True => @openui.OpenUiValue::Bool(true)
    Json::False => @openui.OpenUiValue::Bool(false)
    Json::Number(number, repr=_) => @openui.OpenUiValue::Number(number)
    Json::String(text) => @openui.OpenUiValue::String(text)
    Json::Array(items) => {
      let output : Array[@openui.OpenUiValue] = []
      for item in items {
        output.push(openui_value_from_json(item))
      }
      @openui.OpenUiValue::Array(output)
    }
    Json::Object(fields) => {
      let output : Map[String, @openui.OpenUiValue] = Map([])
      for key, item in fields {
        output.set(key, openui_value_from_json(item))
      }
      @openui.OpenUiValue::Object(output)
    }
  }
}
