///|
fn openui_spec_validate(
  spec : OpenUiLibrarySpec,
) -> Array[OpenUiSpecDiagnostic] {
  let diagnostics : Array[OpenUiSpecDiagnostic] = []
  let component_names : Map[String, Bool] = Map([])
  for component in spec.components {
    if !openui_is_custom_call_name(component.name) {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "component-name",
          "$.components." + component.name,
          "Component names must start with an uppercase letter.",
        ),
      )
    }
    if openui_spec_is_reserved_or_builtin(component.name) {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "component-conflict",
          "$.components." + component.name,
          "Component " +
          component.name +
          " collides with a reserved or built-in call name.",
        ),
      )
    }
    if component_names.get(component.name).unwrap_or(false) {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "duplicate-component",
          "$.components." + component.name,
          "Component " + component.name + " is declared more than once.",
        ),
      )
    }
    component_names.set(component.name, true)
  }
  for group in spec.component_groups {
    for name in group.components {
      if !component_names.get(name).unwrap_or(false) {
        diagnostics.push(
          OpenUiSpecDiagnostic::new(
            "group-component-missing",
            "$.componentGroups." + group.name,
            "Group " +
            group.name +
            " names component " +
            name +
            ", which is not in the library.",
          ),
        )
      }
    }
  }
  match spec.root {
    Some(root) =>
      if !component_names.get(root).unwrap_or(false) {
        diagnostics.push(
          OpenUiSpecDiagnostic::new(
            "missing-root",
            "$.root",
            "Root component " + root + " is not declared.",
          ),
        )
      }
    None => ()
  }
  let claimed : Map[String, Bool] = Map([])
  for name, _ in component_names {
    claimed.set(name, true)
  }
  for function in spec.functions {
    if !openui_is_custom_call_name(function.name) {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "function-name",
          "$.functions." + function.name,
          "Function names must start with an uppercase letter.",
        ),
      )
    }
    if openui_spec_is_reserved_or_builtin(function.name) ||
      claimed.get(function.name).unwrap_or(false) {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "function-conflict",
          "$.functions." + function.name,
          "Function " +
          function.name +
          " collides with a built-in, component, function, or action.",
        ),
      )
    }
    claimed.set(function.name, true)
  }
  for action in spec.actions {
    if !openui_is_custom_call_name(action.name) {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "action-name",
          "$.actions." + action.name,
          "Action names must start with an uppercase letter.",
        ),
      )
    }
    if openui_spec_is_reserved_or_builtin(action.name) ||
      claimed.get(action.name).unwrap_or(false) {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "action-conflict",
          "$.actions." + action.name,
          "Action " +
          action.name +
          " collides with a built-in, component, function, or action.",
        ),
      )
    }
    claimed.set(action.name, true)
  }
  diagnostics
}

///|
fn openui_is_custom_call_name(name : String) -> Bool {
  if name.length() == 0 {
    return false
  }
  let first = name.get_char(0).unwrap_or('\u{0}')
  first >= 'A' && first <= 'Z'
}

///|
fn openui_builtin_function_names() -> Array[String] {
  [
    "Count", "First", "Last", "Sum", "Avg", "Min", "Max", "Filter", "Sort", "Round",
    "Abs", "Floor", "Ceil", "Each",
  ]
}

///|
fn openui_builtin_action_names() -> Array[String] {
  ["ActionExpression", "OpenUrl", "ToAssistant", "Set", "Reset", "Run"]
}

///|
fn openui_reserved_call_names() -> Array[String] {
  ["Query", "Mutation", "Action"]
}

///|
fn openui_spec_is_reserved_or_builtin(name : String) -> Bool {
  openui_builtin_function_names().contains(name) ||
  openui_builtin_action_names().contains(name) ||
  openui_reserved_call_names().contains(name)
}

///|
fn openui_spec_optional_string(
  diagnostics : Array[OpenUiSpecDiagnostic],
  fields : Map[String, @json.Json],
  key : String,
  path : String,
) -> String? {
  match fields.get(key) {
    Some(@json.Json::String(value)) => Some(value)
    Some(_) => {
      diagnostics.push(
        OpenUiSpecDiagnostic::new("type", path, key + " must be a string."),
      )
      None
    }
    None => None
  }
}

///|
fn openui_spec_json_object(
  entries : Map[String, @json.Json]?,
  key : String,
) -> Map[String, @json.Json]? {
  match entries {
    Some(values) =>
      match values.get(key) {
        Some(@json.Json::Object(result)) => Some(result)
        _ => None
      }
    None => None
  }
}

///|
fn openui_spec_json_description(json : @json.Json) -> String? {
  match json {
    @json.Json::Object(entries) =>
      match entries.get("description") {
        Some(@json.Json::String(value)) => Some(value)
        _ => None
      }
    _ => None
  }
}

///|
fn openui_spec_resolve_ref(
  json : @json.Json,
  defs : Map[String, @json.Json],
) -> @json.Json? {
  match json {
    @json.Json::Object(entries) =>
      match entries.get("$ref") {
        Some(@json.Json::String(reference)) => {
          let name = openui_spec_ref_name(reference)
          defs.get(name)
        }
        _ => Some(json)
      }
    _ => Some(json)
  }
}

///|
fn openui_spec_ref_name(reference : String) -> String {
  let prefix = "#/$defs/"
  if reference.has_prefix(prefix) {
    reference.substring(start=prefix.length())
  } else {
    reference
  }
}

///|
fn openui_spec_parse_schema(json : @json.Json) -> OpenUiSchema {
  match json {
    @json.Json::Object(fields) => {
      match fields.get("$ref") {
        Some(@json.Json::String(reference)) =>
          return OpenUiSchema::Ref(openui_spec_ref_name(reference))
        _ => ()
      }
      match fields.get("anyOf") {
        Some(@json.Json::Array(options)) => {
          let parsed : Array[OpenUiSchema] = []
          for option in options {
            parsed.push(openui_spec_parse_schema(option))
          }
          return OpenUiSchema::Union(parsed)
        }
        _ => ()
      }
      match fields.get("enum") {
        Some(@json.Json::Array(values)) => {
          let parsed : Array[String] = []
          for value in values {
            match value {
              @json.Json::String(text) => parsed.push(text)
              _ => ()
            }
          }
          return OpenUiSchema::Enum(parsed)
        }
        _ => ()
      }
      match fields.get("const") {
        Some(value) => return OpenUiSchema::Const(openui_json_to_value(value))
        _ => ()
      }
      let type_name = match fields.get("type") {
        Some(@json.Json::String(value)) => value
        _ => ""
      }
      match type_name {
        "string" => OpenUiSchema::String
        "number" => OpenUiSchema::Number
        "integer" => OpenUiSchema::Integer
        "boolean" => OpenUiSchema::Bool
        "null" => OpenUiSchema::Null
        "array" =>
          match fields.get("items") {
            Some(value) => OpenUiSchema::Array(openui_spec_parse_schema(value))
            None => OpenUiSchema::Array(OpenUiSchema::Any)
          }
        "object" => {
          let properties : Array[(String, OpenUiSchema)] = []
          match fields.get("properties") {
            Some(@json.Json::Object(entries)) =>
              for name, value in entries {
                properties.push((name, openui_spec_parse_schema(value)))
              }
            _ => ()
          }
          let required : Array[String] = []
          match fields.get("required") {
            Some(@json.Json::Array(items)) =>
              for item in items {
                match item {
                  @json.Json::String(value) => required.push(value)
                  _ => ()
                }
              }
            _ => ()
          }
          OpenUiSchema::Object(properties, required)
        }
        _ =>
          if fields.length() > 0 {
            OpenUiSchema::Any
          } else {
            OpenUiSchema::Any
          }
      }
    }
    @json.Json::Array(items) => {
      let options : Array[OpenUiSchema] = []
      for item in items {
        options.push(openui_spec_parse_schema(item))
      }
      OpenUiSchema::Union(options)
    }
    @json.Json::String(_) => OpenUiSchema::String
    @json.Json::Number(_, ..) => OpenUiSchema::Number
    @json.Json::True | @json.Json::False => OpenUiSchema::Bool
    @json.Json::Null => OpenUiSchema::Null
  }
}

///|
fn openui_spec_schema_from_type_text(text : String) -> OpenUiSchema {
  let trimmed = text.trim().to_owned()
  if trimmed == "" {
    return OpenUiSchema::Any
  }
  if trimmed.has_prefix("$binding<") && trimmed.has_suffix(">") {
    return OpenUiSchema::Binding(
      openui_spec_schema_from_type_text(
        trimmed.substring(start=9, end=trimmed.length() - 1),
      ),
    )
  }
  if trimmed == "$binding" {
    return OpenUiSchema::Binding(OpenUiSchema::Any)
  }
  if trimmed.has_suffix("[]") {
    return OpenUiSchema::Array(
      openui_spec_schema_from_type_text(
        trimmed.substring(start=0, end=trimmed.length() - 2),
      ),
    )
  }
  if trimmed == "any" {
    return OpenUiSchema::Any
  }
  if trimmed == "string" {
    return OpenUiSchema::String
  }
  if trimmed == "number" {
    return OpenUiSchema::Number
  }
  if trimmed == "boolean" {
    return OpenUiSchema::Bool
  }
  if trimmed == "object" || trimmed.has_prefix("{") {
    return OpenUiSchema::Object([], [])
  }
  if trimmed.has_prefix("enum(") && trimmed.has_suffix(")") {
    let values : Array[String] = []
    for value in trimmed.substring(start=5, end=trimmed.length() - 1).split("|") {
      values.push(value.to_owned())
    }
    return OpenUiSchema::Enum(values)
  }
  if trimmed.contains("|") {
    let options : Array[OpenUiSchema] = []
    for value in openui_spec_split_top_level(trimmed, '|') {
      options.push(openui_spec_schema_from_type_text(value))
    }
    return OpenUiSchema::Union(options)
  }
  OpenUiSchema::Ref(trimmed)
}

///|
fn openui_spec_binding_inner_text(text : String) -> String {
  let trimmed = text.trim().to_owned()
  if trimmed.has_prefix("$binding<") && trimmed.has_suffix(">") {
    trimmed.substring(start=9, end=trimmed.length() - 1)
  } else {
    trimmed
  }
}

///|
fn openui_spec_slot_kind(
  schema : OpenUiSchema,
  component_names : Map[String, Bool],
  action_names : Map[String, Bool],
) -> OpenUiSlotKind {
  let refs = openui_spec_schema_ref_names(schema)
  let mut action = false
  let mut component = false
  for name in refs {
    if action_names.get(name).unwrap_or(false) {
      action = true
    }
    if component_names.get(name).unwrap_or(false) {
      component = true
    }
  }
  if action {
    OpenUiSlotKind::ActionSlot
  } else if component {
    OpenUiSlotKind::ComponentSlot
  } else {
    OpenUiSlotKind::NoSlot
  }
}

///|
fn openui_spec_slot_component_names(
  schema : OpenUiSchema,
  component_names : Map[String, Bool],
) -> Array[String] {
  let names : Array[String] = []
  for name in openui_spec_schema_ref_names(schema) {
    if component_names.get(name).unwrap_or(false) && !names.contains(name) {
      names.push(name)
    }
  }
  names
}

///|
fn openui_spec_schema_ref_names(schema : OpenUiSchema) -> Array[String] {
  let names : Array[String] = []
  openui_spec_collect_refs(schema, names)
  names
}

///|
fn openui_spec_collect_refs(
  schema : OpenUiSchema,
  names : Array[String],
) -> Unit {
  match schema {
    OpenUiSchema::Ref(name) => if !names.contains(name) { names.push(name) }
    OpenUiSchema::Binding(inner) => openui_spec_collect_refs(inner, names)
    OpenUiSchema::Array(inner) => openui_spec_collect_refs(inner, names)
    OpenUiSchema::Union(options) =>
      for option in options {
        openui_spec_collect_refs(option, names)
      }
    OpenUiSchema::Object(properties, _) =>
      for property in properties {
        openui_spec_collect_refs(property.1, names)
      }
    _ => ()
  }
}

///|
fn openui_spec_signature_params(
  signature : String,
) -> Array[OpenUiSignatureParam] {
  let params : Array[OpenUiSignatureParam] = []
  let open_index = signature.find("(")
  let close_index = signature.rev_find(")")
  match (open_index, close_index) {
    (Some(open_pos), Some(close_pos)) =>
      if close_pos > open_pos + 1 {
        let body = signature.substring(start=open_pos + 1, end=close_pos)
        for raw in openui_spec_split_top_level(body, ',') {
          let param = raw.trim().to_owned()
          if param == "" {
            continue
          }
          let colon = openui_spec_top_level_colon(param)
          match colon {
            Some(position) => {
              let mut name = param
                .substring(start=0, end=position)
                .trim()
                .to_owned()
              let mut optional = false
              if name.has_suffix("?") {
                optional = true
                name = name.substring(start=0, end=name.length() - 1)
              }
              let type_text = param
                .substring(start=position + 1)
                .trim()
                .to_owned()
              params.push({
                name,
                type_text,
                optional,
                binding: type_text.has_prefix("$binding"),
              })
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
fn openui_spec_signature_return(signature : String) -> OpenUiSchema {
  let arrow = signature.find("→")
  let split = match arrow {
    Some(position) => Some(position + 1)
    None =>
      match signature.find("->") {
        Some(position) => Some(position + 2)
        None => None
      }
  }
  match split {
    Some(position) =>
      openui_spec_schema_from_type_text(
        signature.substring(start=position).trim().to_owned(),
      )
    None => OpenUiSchema::Any
  }
}

///|
fn openui_spec_split_top_level(
  text : String,
  separator : Char,
) -> Array[String] {
  let parts : Array[String] = []
  let chars = text.to_array()
  let mut start = 0
  let mut depth = 0
  let mut quote = '\u{0}'
  let mut index = 0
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
      _ => {
        if ch == separator && depth == 0 {
          parts.push(text.substring(start~, end=index))
          start = index + 1
        }
        index += 1
      }
    }
  }
  parts.push(text.substring(start~))
  parts
}

///|
fn openui_spec_top_level_colon(text : String) -> Int32? {
  let chars = text.to_array()
  let mut depth = 0
  let mut quote = '\u{0}'
  let mut index = 0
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
      ':' => {
        if depth == 0 {
          return Some(index)
        }
        index += 1
      }
      _ => index += 1
    }
  }
  None
}

///|
fn openui_json_to_value(json : @json.Json) -> OpenUiValue {
  match json {
    @json.Json::Null => OpenUiValue::Null
    @json.Json::True => OpenUiValue::Bool(true)
    @json.Json::False => OpenUiValue::Bool(false)
    @json.Json::Number(value, ..) => OpenUiValue::Number(value)
    @json.Json::String(value) => OpenUiValue::String(value)
    @json.Json::Array(items) => {
      let values : Array[OpenUiValue] = []
      for item in items {
        values.push(openui_json_to_value(item))
      }
      OpenUiValue::Array(values)
    }
    @json.Json::Object(fields) => {
      let values : Map[String, OpenUiValue] = Map([])
      for key, value in fields {
        values.set(key, openui_json_to_value(value))
      }
      OpenUiValue::Object(values)
    }
  }
}

///|
/// Synthesize a rich spec for a hand-written library. This keeps
/// `prompt()`/`extend()` available without changing the existing public
/// `OpenUiLibrary` constructors.
pub fn OpenUiLibrary::to_spec(self : OpenUiLibrary) -> OpenUiLibrarySpec {
  match self.spec {
    Some(value) => value
    None => openui_spec_from_handwritten_library(self)
  }
}

///|
fn openui_spec_from_handwritten_library(
  library : OpenUiLibrary,
) -> OpenUiLibrarySpec {
  let component_names : Map[String, Bool] = Map([])
  let component_order : Array[String] = []
  for component in library.components {
    component_names.set(component.name, true)
    component_order.push(component.name)
  }
  let action_names : Map[String, Bool] = Map([])
  for name in openui_builtin_action_names() {
    action_names.set(name, true)
  }
  for action in library.actions {
    action_names.set(action.name, true)
  }
  let components : Array[OpenUiComponentDefinition] = []
  for component in library.components {
    let props : Array[OpenUiPropDefinition] = []
    for prop in component.props {
      let schema = openui_spec_handwritten_prop_schema(prop, component_order)
      let slot = openui_spec_slot_kind(schema, component_names, action_names)
      props.push(
        OpenUiPropDefinition::new(
          prop.name,
          schema,
          required=prop.required,
          default=prop.default,
          binding=prop.type_name.has_prefix("$binding"),
          slot~,
          slot_components=if prop.slot_components.length() > 0 {
            prop.slot_components
          } else {
            openui_spec_slot_component_names(schema, component_names)
          },
        ),
      )
    }
    components.push(
      OpenUiComponentDefinition::new(
        component.name,
        props,
        signature=Some(
          openui_spec_render_signature(component.name, props, None),
        ),
        root=component.root,
      ),
    )
  }
  let functions : Array[OpenUiFunctionDefinition] = []
  for function in library.functions {
    let props : Array[OpenUiPropDefinition] = []
    for prop in function.params {
      props.push(
        OpenUiPropDefinition::new(
          prop.name,
          openui_spec_schema_from_type_text(prop.type_name),
          required=prop.required,
          default=prop.default,
          binding=prop.type_name.has_prefix("$binding"),
        ),
      )
    }
    let returns = openui_spec_schema_from_type_text(function.return_type)
    functions.push(
      OpenUiFunctionDefinition::new(
        function.name,
        props,
        returns~,
        signature=Some(
          openui_spec_render_signature(
            function.name,
            props,
            Some(function.return_type),
          ),
        ),
      ),
    )
  }
  let actions : Array[OpenUiActionDefinition] = []
  for action in library.actions {
    let props : Array[OpenUiPropDefinition] = []
    for prop in action.params {
      props.push(
        OpenUiPropDefinition::new(
          prop.name,
          openui_spec_schema_from_type_text(prop.type_name),
          required=prop.required,
          default=prop.default,
          binding=prop.type_name.has_prefix("$binding"),
        ),
      )
    }
    actions.push(
      OpenUiActionDefinition::new(
        action.name,
        props,
        signature=Some(openui_spec_render_signature(action.name, props, None)),
      ),
    )
  }
  OpenUiLibrarySpec::new(
    root=library.root,
    components~,
    functions~,
    actions~,
    id=library.id,
    version=library.version,
  )
}

///|
/// A hand-written prop keeps only its runtime type string. Recover a rich
/// schema from it, including the `component[]` shorthand that means every
/// component in the library.
fn openui_spec_handwritten_prop_schema(
  prop : OpenUiPropSpec,
  component_order : Array[String],
) -> OpenUiSchema {
  let is_array = prop.type_name.has_suffix("[]")
  let names = if prop.slot_components.length() > 0 {
    prop.slot_components
  } else if prop.type_name == "component[]" || prop.type_name == "component" {
    let all : Array[String] = []
    for name in component_order {
      all.push(name)
    }
    all
  } else {
    []
  }
  if names.length() > 0 {
    let options : Array[OpenUiSchema] = []
    for name in names {
      options.push(OpenUiSchema::Ref(name))
    }
    let union = OpenUiSchema::Union(options)
    return if is_array { OpenUiSchema::Array(union) } else { union }
  }
  openui_spec_schema_from_type_text(prop.type_name)
}

///|
fn openui_spec_render_signature(
  name : String,
  props : Array[OpenUiPropDefinition],
  returns : String?,
) -> String {
  let parts : Array[String] = []
  for prop in props {
    let optional = if prop.required { "" } else { "?" }
    let type_text = if prop.binding {
      openui_spec_binding_runtime_type(prop.schema)
    } else if prop.slot is OpenUiSlotKind::ActionSlot {
      openui_spec_action_schema_display(prop.schema)
    } else {
      openui_spec_schema_display(prop.schema)
    }
    parts.push(prop.name + optional + ": " + type_text)
  }
  let base = name + "(" + parts.join(", ") + ")"
  match returns {
    Some(value) => base + " → " + value
    None => base
  }
}

///|
/// Restricted action slots print their refs with `@`, as the signature format
/// requires. `ActionExpression` is a shared schema name and keeps no prefix.
fn openui_spec_action_schema_display(schema : OpenUiSchema) -> String {
  match schema {
    OpenUiSchema::Ref(name) =>
      if name == "ActionExpression" {
        name
      } else {
        "@" + name
      }
    OpenUiSchema::Binding(inner) =>
      "$binding<" + openui_spec_action_schema_display(inner) + ">"
    OpenUiSchema::Array(inner) => {
      let inner_text = openui_spec_action_schema_display(inner)
      match inner {
        OpenUiSchema::Union(_) => "(" + inner_text + ")[]"
        _ => inner_text + "[]"
      }
    }
    OpenUiSchema::Union(options) => {
      let parts : Array[String] = []
      for option in options {
        parts.push(openui_spec_action_schema_display(option))
      }
      parts.join(" | ")
    }
    _ => openui_spec_schema_display(schema)
  }
}
