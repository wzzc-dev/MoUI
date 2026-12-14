///|
/// A JSON-Schema type as used by an OpenUI LibrarySpec.
///
/// Object properties keep their JSON insertion order because that order is the
/// positional argument order of a component, function, or action.
pub(all) enum OpenUiSchema {
  Any
  Unknown
  Null
  Bool
  Number
  Integer
  String
  Enum(Array[String])
  Const(OpenUiValue)
  Ref(String)
  Binding(OpenUiSchema)
  Object(Array[(String, OpenUiSchema)], Array[String])
  Array(OpenUiSchema)
  Union(Array[OpenUiSchema])
}

///|
pub(all) enum OpenUiSlotKind {
  NoSlot
  ComponentSlot
  ActionSlot
}

///|
pub(all) struct OpenUiPropDefinition {
  name : String
  required : Bool
  schema : OpenUiSchema
  type_name : String
  default : OpenUiValue?
  binding : Bool
  slot : OpenUiSlotKind
  slot_components : Array[String]
}

///|
pub fn OpenUiPropDefinition::new(
  name : String,
  schema : OpenUiSchema,
  required~ : Bool = false,
  default~ : OpenUiValue? = None,
  binding~ : Bool = false,
  slot~ : OpenUiSlotKind = OpenUiSlotKind::NoSlot,
  slot_components~ : Array[String] = [],
) -> OpenUiPropDefinition {
  {
    name,
    required,
    schema,
    type_name: openui_spec_schema_display(schema),
    default,
    binding,
    slot,
    slot_components,
  }
}

///|
pub(all) struct OpenUiComponentDefinition {
  name : String
  description : String?
  signature : String?
  props : Array[OpenUiPropDefinition]
  root : Bool
}

///|
pub fn OpenUiComponentDefinition::new(
  name : String,
  props : Array[OpenUiPropDefinition],
  description~ : String? = None,
  signature~ : String? = None,
  root~ : Bool = false,
) -> OpenUiComponentDefinition {
  { name, description, signature, props, root, }
}

///|
pub(all) struct OpenUiFunctionDefinition {
  name : String
  description : String?
  signature : String?
  params : Array[OpenUiPropDefinition]
  returns : OpenUiSchema
  return_type : String
}

///|
pub fn OpenUiFunctionDefinition::new(
  name : String,
  params : Array[OpenUiPropDefinition],
  returns~ : OpenUiSchema = OpenUiSchema::Any,
  description~ : String? = None,
  signature~ : String? = None,
) -> OpenUiFunctionDefinition {
  {
    name,
    description,
    signature,
    params,
    returns,
    return_type: openui_spec_schema_display(returns),
  }
}

///|
pub(all) struct OpenUiActionDefinition {
  name : String
  description : String?
  signature : String?
  params : Array[OpenUiPropDefinition]
}

///|
pub fn OpenUiActionDefinition::new(
  name : String,
  params : Array[OpenUiPropDefinition],
  description~ : String? = None,
  signature~ : String? = None,
) -> OpenUiActionDefinition {
  { name, description, signature, params, }
}

///|
pub(all) struct OpenUiComponentGroup {
  name : String
  components : Array[String]
  notes : Array[String]
}

///|
pub fn OpenUiComponentGroup::new(
  name : String,
  components : Array[String],
  notes~ : Array[String] = [],
) -> OpenUiComponentGroup {
  { name, components, notes, }
}

///|
pub(all) struct OpenUiSpecDiagnostic {
  code : String
  path : String
  message : String
}

///|
pub fn OpenUiSpecDiagnostic::new(
  code : String,
  path : String,
  message : String,
) -> OpenUiSpecDiagnostic {
  { code, path, message, }
}

///|
pub fn OpenUiSpecDiagnostic::summary(self : OpenUiSpecDiagnostic) -> String {
  self.path + ": " + self.code + ": " + self.message
}

///|
/// A parsed OpenUI LibrarySpec. The rich definition is retained so prompt
/// generation and `extend` can use the original schema order and metadata.
pub(all) struct OpenUiLibrarySpec {
  id : String?
  version : String?
  root : String?
  components : Array[OpenUiComponentDefinition]
  component_groups : Array[OpenUiComponentGroup]
  functions : Array[OpenUiFunctionDefinition]
  actions : Array[OpenUiActionDefinition]
}

///|
pub fn OpenUiLibrarySpec::new(
  root~ : String? = None,
  components~ : Array[OpenUiComponentDefinition] = [],
  component_groups~ : Array[OpenUiComponentGroup] = [],
  functions~ : Array[OpenUiFunctionDefinition] = [],
  actions~ : Array[OpenUiActionDefinition] = [],
  id~ : String? = None,
  version~ : String? = None,
) -> OpenUiLibrarySpec {
  { id, version, root, components, component_groups, functions, actions, }
}

///|
pub fn OpenUiLibrarySpec::component(
  self : OpenUiLibrarySpec,
  name : String,
) -> OpenUiComponentDefinition? {
  for component in self.components {
    if component.name == name {
      return Some(component)
    }
  }
  None
}

///|
pub fn OpenUiLibrarySpec::function(
  self : OpenUiLibrarySpec,
  name : String,
) -> OpenUiFunctionDefinition? {
  for function in self.functions {
    if function.name == name {
      return Some(function)
    }
  }
  None
}

///|
pub fn OpenUiLibrarySpec::action(
  self : OpenUiLibrarySpec,
  name : String,
) -> OpenUiActionDefinition? {
  for action in self.actions {
    if action.name == name {
      return Some(action)
    }
  }
  None
}

///|
pub fn OpenUiLibrarySpec::parse(
  text : String,
) -> Result[OpenUiLibrarySpec, Array[OpenUiSpecDiagnostic]] {
  let json = @json.parse(text) catch {
    _ =>
      return Err([
        OpenUiSpecDiagnostic::new(
          "invalid-json", "$", "LibrarySpec is not valid JSON.",
        ),
      ])
  }
  openui_spec_from_json(json)
}

///|
/// Build the evaluator library from a parsed LibrarySpec.
pub fn OpenUiLibrary::from_spec(
  spec : OpenUiLibrarySpec,
) -> Result[OpenUiLibrary, Array[OpenUiSpecDiagnostic]] {
  let errors = openui_spec_validate(spec)
  if errors.length() > 0 {
    return Err(errors)
  }
  let components : Array[OpenUiComponentSpec] = []
  for definition in spec.components {
    let props : Array[OpenUiPropSpec] = []
    for prop in definition.props {
      let runtime_type = match prop.slot {
        OpenUiSlotKind::ActionSlot => "ActionExpression"
        OpenUiSlotKind::ComponentSlot =>
          match prop.schema {
            OpenUiSchema::Array(_) =>
              if prop.slot_components.length() == 1 {
                prop.slot_components[0] + "[]"
              } else {
                "component[]"
              }
            _ =>
              if prop.slot_components.length() == 1 {
                prop.slot_components[0]
              } else {
                "component"
              }
          }
        OpenUiSlotKind::NoSlot =>
          match prop.schema {
            OpenUiSchema::Enum(values) => "enum(" + values.join("|") + ")"
            OpenUiSchema::Array(_) => openui_spec_data_runtime_type(prop.schema)
            OpenUiSchema::Object(_, _) => "object"
            OpenUiSchema::String => "string"
            OpenUiSchema::Number | OpenUiSchema::Integer => "number"
            OpenUiSchema::Bool => "boolean"
            OpenUiSchema::Any | OpenUiSchema::Unknown => "any"
            _ => openui_spec_schema_display(prop.schema)
          }
      }
      let runtime_type = if prop.binding {
        openui_spec_binding_runtime_type(prop.schema)
      } else {
        runtime_type
      }
      props.push(
        OpenUiPropSpec::new(
          prop.name,
          runtime_type,
          required=prop.required,
          default=prop.default,
          slot_components=prop.slot_components,
        ),
      )
    }
    components.push(
      OpenUiComponentSpec::new(definition.name, props, root=definition.root),
    )
  }
  let functions : Array[OpenUiFunctionSpec] = []
  for definition in spec.functions {
    let params : Array[OpenUiPropSpec] = []
    for prop in definition.params {
      params.push(
        OpenUiPropSpec::new(
          prop.name,
          openui_spec_param_runtime_type(prop),
          required=prop.required,
          default=prop.default,
          slot_components=prop.slot_components,
        ),
      )
    }
    functions.push(
      OpenUiFunctionSpec::new(
        definition.name,
        params,
        return_type=definition.return_type,
      ),
    )
  }
  let actions : Array[OpenUiActionSpec] = []
  for definition in spec.actions {
    let params : Array[OpenUiPropSpec] = []
    for prop in definition.params {
      params.push(
        OpenUiPropSpec::new(
          prop.name,
          openui_spec_param_runtime_type(prop),
          required=prop.required,
          default=prop.default,
          slot_components=prop.slot_components,
        ),
      )
    }
    actions.push(OpenUiActionSpec::new(definition.name, params))
  }
  Ok(
    OpenUiLibrary::new(
      root=spec.root,
      components~,
      functions~,
      actions~,
      spec=Some(spec),
      id=spec.id,
      version=spec.version,
    ),
  )
}

///|
pub fn OpenUiLibrary::from_json(
  text : String,
) -> Result[OpenUiLibrary, Array[OpenUiSpecDiagnostic]] {
  let spec = match OpenUiLibrarySpec::parse(text) {
    Ok(value) => value
    Err(errors) => return Err(errors)
  }
  OpenUiLibrary::from_spec(spec)
}

///|
fn openui_spec_param_runtime_type(prop : OpenUiPropDefinition) -> String {
  if prop.binding {
    openui_spec_binding_runtime_type(prop.schema)
  } else {
    match prop.schema {
      OpenUiSchema::Enum(values) => "enum(" + values.join("|") + ")"
      OpenUiSchema::Object(_, _) => "object"
      OpenUiSchema::Array(_) => openui_spec_data_runtime_type(prop.schema)
      OpenUiSchema::String => "string"
      OpenUiSchema::Number | OpenUiSchema::Integer => "number"
      OpenUiSchema::Bool => "boolean"
      OpenUiSchema::Any | OpenUiSchema::Unknown => "any"
      OpenUiSchema::Ref(name) => name
      _ => openui_spec_schema_display(prop.schema)
    }
  }
}

///|
fn openui_spec_binding_runtime_type(schema : OpenUiSchema) -> String {
  let inner = match schema {
    OpenUiSchema::Binding(value) => value
    _ => schema
  }
  let display = openui_spec_schema_display(inner)
  if display == "" || display == "any" {
    "$binding"
  } else {
    "$binding<" + display + ">"
  }
}

///|
fn openui_spec_data_runtime_type(schema : OpenUiSchema) -> String {
  match schema {
    OpenUiSchema::Array(inner) =>
      match inner {
        OpenUiSchema::Any | OpenUiSchema::Unknown => "any[]"
        OpenUiSchema::String => "string[]"
        OpenUiSchema::Number | OpenUiSchema::Integer => "number[]"
        OpenUiSchema::Bool => "boolean[]"
        OpenUiSchema::Object(_, _) => "object[]"
        _ => "any[]"
      }
    _ => "any"
  }
}

///|
fn openui_spec_schema_display(schema : OpenUiSchema) -> String {
  match schema {
    OpenUiSchema::Any | OpenUiSchema::Unknown => "any"
    OpenUiSchema::Null => "null"
    OpenUiSchema::Bool => "boolean"
    OpenUiSchema::Number | OpenUiSchema::Integer => "number"
    OpenUiSchema::String => "string"
    OpenUiSchema::Enum(values) => {
      let parts : Array[String] = []
      for value in values {
        parts.push("\"" + value + "\"")
      }
      parts.join(" | ")
    }
    OpenUiSchema::Const(value) => value.to_debug_text()
    OpenUiSchema::Ref(name) => name
    OpenUiSchema::Binding(inner) =>
      "$binding<" + openui_spec_schema_display(inner) + ">"
    OpenUiSchema::Object(properties, required) => {
      let parts : Array[String] = []
      for property in properties {
        let optional = !required.contains(property.0)
        parts.push(
          property.0 +
          (if optional { "?" } else { "" }) +
          ": " +
          openui_spec_schema_display(property.1),
        )
      }
      "{" + parts.join(", ") + "}"
    }
    OpenUiSchema::Array(inner) => {
      let inner_text = openui_spec_schema_display(inner)
      match inner {
        OpenUiSchema::Union(_) => "(" + inner_text + ")[]"
        _ => inner_text + "[]"
      }
    }
    OpenUiSchema::Union(options) => {
      let parts : Array[String] = []
      for option in options {
        parts.push(openui_spec_schema_display(option))
      }
      parts.join(" | ")
    }
  }
}

///|
priv struct OpenUiSignatureParam {
  name : String
  type_text : String
  optional : Bool
  binding : Bool
}

///|
fn openui_spec_from_json(
  json : @json.Json,
) -> Result[OpenUiLibrarySpec, Array[OpenUiSpecDiagnostic]] {
  let diagnostics : Array[OpenUiSpecDiagnostic] = []
  let fields = match json {
    @json.Json::Object(fields) => fields
    _ => {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "library-shape", "$", "LibrarySpec must be a JSON object.",
        ),
      )
      return Err(diagnostics)
    }
  }
  let id = openui_spec_optional_string(diagnostics, fields, "id", "$.id")
  let version = openui_spec_optional_string(
    diagnostics, fields, "version", "$.version",
  )
  let root = openui_spec_optional_string(diagnostics, fields, "root", "$.root")
  let component_meta = match fields.get("components") {
    Some(@json.Json::Object(entries)) => Some(entries)
    Some(_) => {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "components-shape", "$.components", "components must be an object.",
        ),
      )
      None
    }
    None => None
  }
  let function_meta = match fields.get("functions") {
    Some(@json.Json::Object(entries)) => Some(entries)
    Some(_) => {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "functions-shape", "$.functions", "functions must be an object.",
        ),
      )
      None
    }
    None => None
  }
  let action_meta = match fields.get("actions") {
    Some(@json.Json::Object(entries)) => Some(entries)
    Some(_) => {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "actions-shape", "$.actions", "actions must be an object.",
        ),
      )
      None
    }
    None => None
  }
  let schema = match fields.get("schema") {
    Some(@json.Json::Object(entries)) => Some(entries)
    Some(_) => {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "schema-shape", "$.schema", "schema must be an object.",
        ),
      )
      None
    }
    None => None
  }
  let schema_fields = match schema {
    Some(value) => value
    None => Map([])
  }
  let defs = match schema_fields.get("$defs") {
    Some(@json.Json::Object(entries)) => entries
    _ => Map([])
  }
  let component_properties = match schema_fields.get("properties") {
    Some(@json.Json::Object(entries)) => entries
    _ => Map([])
  }
  let schema_functions = match schema_fields.get("functions") {
    Some(@json.Json::Object(entries)) => entries
    _ => Map([])
  }
  let schema_actions = match schema_fields.get("actions") {
    Some(@json.Json::Object(entries)) => entries
    _ => Map([])
  }
  let component_names : Map[String, Bool] = Map([])
  for name, _ in component_properties {
    component_names.set(name, true)
  }
  for name, _ in component_meta.unwrap_or(Map([])) {
    component_names.set(name, true)
  }
  let action_names : Map[String, Bool] = Map([])
  for name in openui_builtin_action_names() {
    action_names.set(name, true)
  }
  for name, _ in schema_actions {
    action_names.set(name, true)
  }
  for name, _ in action_meta.unwrap_or(Map([])) {
    action_names.set(name, true)
  }
  let components : Array[OpenUiComponentDefinition] = []
  let component_order : Array[String] = []
  // `components` is the public order of the component list. The schema's
  // top-level properties are the fallback when metadata is absent.
  match component_meta {
    Some(entries) =>
      for name, _ in entries {
        component_order.push(name)
      }
    None => ()
  }
  for name, _ in component_properties {
    if !component_order.contains(name) {
      component_order.push(name)
    }
  }
  let root_name = root
  for name in component_order {
    let meta = openui_spec_json_object(component_meta, name)
    let definition_json = match component_properties.get(name) {
      Some(@json.Json::Object(_) as value) =>
        match openui_spec_resolve_ref(value, defs) {
          Some(resolved) => resolved
          None => {
            diagnostics.push(
              OpenUiSpecDiagnostic::new(
                "missing-ref",
                "$.schema.properties." + name,
                "Component schema reference for " +
                name +
                " could not be resolved.",
              ),
            )
            value
          }
        }
      Some(value) => value
      None => @json.null
    }
    let description = match meta {
      Some(entries) =>
        match entries.get("description") {
          Some(@json.Json::String(value)) => Some(value)
          _ => openui_spec_json_description(definition_json)
        }
      None => openui_spec_json_description(definition_json)
    }
    let signature = match meta {
      Some(entries) =>
        match entries.get("signature") {
          Some(@json.Json::String(value)) => Some(value)
          _ => None
        }
      None => None
    }
    let signature_params = match signature {
      Some(value) => openui_spec_signature_params(value)
      None => []
    }
    let signature_map : Map[String, OpenUiSignatureParam] = Map([])
    for param in signature_params {
      signature_map.set(param.name, param)
    }
    let props = openui_spec_component_props(
      name, definition_json, signature_map, component_names, action_names, diagnostics,
    )
    components.push(
      OpenUiComponentDefinition::new(
        name,
        props,
        description~,
        signature~,
        root=root_name is Some(value) && value == name,
      ),
    )
  }
  let groups : Array[OpenUiComponentGroup] = []
  match fields.get("componentGroups") {
    Some(@json.Json::Array(entries)) =>
      for entry in entries {
        match entry {
          @json.Json::Object(group) => {
            let group_name = match group.get("name") {
              Some(@json.Json::String(value)) => value
              _ => {
                diagnostics.push(
                  OpenUiSpecDiagnostic::new(
                    "group-name", "$.componentGroups", "Each component group needs a string name.",
                  ),
                )
                continue
              }
            }
            let names : Array[String] = []
            match group.get("components") {
              Some(@json.Json::Array(items)) =>
                for item in items {
                  match item {
                    @json.Json::String(value) => names.push(value)
                    _ =>
                      diagnostics.push(
                        OpenUiSpecDiagnostic::new(
                          "group-component",
                          "$.componentGroups." + group_name,
                          "Group component names must be strings.",
                        ),
                      )
                  }
                }
              Some(_) =>
                diagnostics.push(
                  OpenUiSpecDiagnostic::new(
                    "group-components",
                    "$.componentGroups." + group_name,
                    "Group components must be an array.",
                  ),
                )
              None => ()
            }
            let notes : Array[String] = []
            match group.get("notes") {
              Some(@json.Json::Array(items)) =>
                for item in items {
                  match item {
                    @json.Json::String(value) => notes.push(value)
                    _ =>
                      diagnostics.push(
                        OpenUiSpecDiagnostic::new(
                          "group-note",
                          "$.componentGroups." + group_name,
                          "Group notes must be strings.",
                        ),
                      )
                  }
                }
              _ => ()
            }
            groups.push(OpenUiComponentGroup::new(group_name, names, notes~))
          }
          _ =>
            diagnostics.push(
              OpenUiSpecDiagnostic::new(
                "group-shape", "$.componentGroups", "Each component group must be an object.",
              ),
            )
        }
      }
    Some(_) =>
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "groups-shape", "$.componentGroups", "componentGroups must be an array.",
        ),
      )
    None => ()
  }
  let functions : Array[OpenUiFunctionDefinition] = []
  for name, meta_json in function_meta.unwrap_or(Map([])) {
    let meta = openui_spec_json_object(
      Some(function_meta.unwrap_or(Map([]))),
      name,
    )
    let signature = match meta_json {
      @json.Json::Object(entries) =>
        match entries.get("signature") {
          Some(@json.Json::String(value)) => Some(value)
          _ => None
        }
      _ => None
    }
    let description = match meta_json {
      @json.Json::Object(entries) =>
        match entries.get("description") {
          Some(@json.Json::String(value)) => Some(value)
          _ => None
        }
      _ => None
    }
    let signature_params = match signature {
      Some(value) => openui_spec_signature_params(value)
      None => []
    }
    let signature_map : Map[String, OpenUiSignatureParam] = Map([])
    for param in signature_params {
      signature_map.set(param.name, param)
    }
    let definition = schema_functions.get(name)
    let params = openui_spec_call_props(
      "functions." + name,
      definition,
      signature_map,
      component_names,
      action_names,
      diagnostics,
    )
    let returns = match definition {
      Some(@json.Json::Object(entries)) =>
        match entries.get("returns") {
          Some(value) => openui_spec_parse_schema(value)
          None => OpenUiSchema::Any
        }
      _ =>
        match signature {
          Some(value) => openui_spec_signature_return(value)
          None => OpenUiSchema::Any
        }
    }
    ignore(meta)
    functions.push(
      OpenUiFunctionDefinition::new(
        name,
        params,
        returns~,
        description~,
        signature~,
      ),
    )
  }
  let actions : Array[OpenUiActionDefinition] = []
  for name, meta_json in action_meta.unwrap_or(Map([])) {
    let signature = match meta_json {
      @json.Json::Object(entries) =>
        match entries.get("signature") {
          Some(@json.Json::String(value)) => Some(value)
          _ => None
        }
      _ => None
    }
    let description = match meta_json {
      @json.Json::Object(entries) =>
        match entries.get("description") {
          Some(@json.Json::String(value)) => Some(value)
          _ => None
        }
      _ => None
    }
    let signature_params = match signature {
      Some(value) => openui_spec_signature_params(value)
      None => []
    }
    let signature_map : Map[String, OpenUiSignatureParam] = Map([])
    for param in signature_params {
      signature_map.set(param.name, param)
    }
    let definition = schema_actions.get(name)
    let params = openui_spec_call_props(
      "actions." + name,
      definition,
      signature_map,
      component_names,
      action_names,
      diagnostics,
    )
    actions.push(
      OpenUiActionDefinition::new(name, params, description~, signature~),
    )
  }
  let spec = OpenUiLibrarySpec::new(
    root~,
    components~,
    component_groups=groups,
    functions~,
    actions~,
    id~,
    version~,
  )
  let validation = openui_spec_validate(spec)
  for diagnostic in validation {
    diagnostics.push(diagnostic)
  }
  if diagnostics.length() > 0 {
    Err(diagnostics)
  } else {
    Ok(spec)
  }
}

///|
fn openui_spec_component_props(
  name : String,
  definition_json : @json.Json,
  signature_map : Map[String, OpenUiSignatureParam],
  component_names : Map[String, Bool],
  action_names : Map[String, Bool],
  diagnostics : Array[OpenUiSpecDiagnostic],
) -> Array[OpenUiPropDefinition] {
  let props : Array[OpenUiPropDefinition] = []
  let fields = match definition_json {
    @json.Json::Object(entries) => entries
    _ => Map([])
  }
  let properties = match fields.get("properties") {
    Some(@json.Json::Object(entries)) => entries
    _ => Map([])
  }
  let required : Array[String] = []
  match fields.get("required") {
    Some(@json.Json::Array(items)) =>
      for item in items {
        match item {
          @json.Json::String(value) => required.push(value)
          _ =>
            diagnostics.push(
              OpenUiSpecDiagnostic::new(
                "required-shape",
                "$.schema.$defs." + name + ".required",
                "required entries must be strings.",
              ),
            )
        }
      }
    Some(_) =>
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "required-shape",
          "$.schema.$defs." + name + ".required",
          "required must be an array.",
        ),
      )
    None => ()
  }
  if properties.length() == 0 {
    for param in signature_map {
      let schema = openui_spec_schema_from_type_text(param.1.type_text)
      let slot = openui_spec_slot_kind(schema, component_names, action_names)
      props.push(
        OpenUiPropDefinition::new(
          param.0,
          schema,
          required=!param.1.optional,
          binding=param.1.binding,
          slot~,
          slot_components=openui_spec_slot_component_names(
            schema, component_names,
          ),
        ),
      )
    }
    return props
  }
  let mut optional_seen = false
  for prop_name, prop_json in properties {
    let schema = openui_spec_parse_schema(prop_json)
    let signature = signature_map.get(prop_name)
    let (binding, binding_inner) = match signature {
      Some(param) =>
        if param.binding {
          (
            true,
            openui_spec_schema_from_type_text(
              openui_spec_binding_inner_text(param.type_text),
            ),
          )
        } else {
          (false, schema)
        }
      None => (false, schema)
    }
    let schema = match schema {
      OpenUiSchema::Binding(inner) => OpenUiSchema::Binding(inner)
      _ => if binding { OpenUiSchema::Binding(binding_inner) } else { schema }
    }
    let default = match prop_json {
      @json.Json::Object(entries) =>
        match entries.get("default") {
          Some(value) => Some(openui_json_to_value(value))
          None => None
        }
      _ => None
    }
    let required = required.contains(prop_name) && default is None
    if required && optional_seen {
      diagnostics.push(
        OpenUiSpecDiagnostic::new(
          "required-order",
          "$.schema.$defs." + name + ".properties." + prop_name,
          "Required prop " +
          prop_name +
          " follows an optional prop in " +
          name +
          "; required props must come first.",
        ),
      )
    }
    if !required {
      optional_seen = true
    }
    let slot = openui_spec_slot_kind(schema, component_names, action_names)
    props.push(
      OpenUiPropDefinition::new(
        prop_name,
        schema,
        required~,
        default~,
        binding~,
        slot~,
        slot_components=openui_spec_slot_component_names(
          schema, component_names,
        ),
      ),
    )
  }
  props
}

///|
fn openui_spec_call_props(
  owner : String,
  definition : @json.Json?,
  signature_map : Map[String, OpenUiSignatureParam],
  component_names : Map[String, Bool],
  action_names : Map[String, Bool],
  diagnostics : Array[OpenUiSpecDiagnostic],
) -> Array[OpenUiPropDefinition] {
  let props : Array[OpenUiPropDefinition] = []
  let params_json = match definition {
    Some(@json.Json::Object(entries)) => entries.get("params")
    _ => None
  }
  let properties = match params_json {
    Some(@json.Json::Object(entries)) =>
      match entries.get("properties") {
        Some(@json.Json::Object(values)) => values
        _ => Map([])
      }
    _ => Map([])
  }
  let required : Array[String] = []
  match params_json {
    Some(@json.Json::Object(entries)) =>
      match entries.get("required") {
        Some(@json.Json::Array(items)) =>
          for item in items {
            match item {
              @json.Json::String(value) => required.push(value)
              _ =>
                diagnostics.push(
                  OpenUiSpecDiagnostic::new(
                    "required-shape",
                    "$.schema." + owner + ".params.required",
                    "required entries must be strings.",
                  ),
                )
            }
          }
        _ => ()
      }
    _ => ()
  }
  if properties.length() == 0 {
    for param in signature_map {
      let schema = openui_spec_schema_from_type_text(param.1.type_text)
      props.push(
        OpenUiPropDefinition::new(
          param.0,
          schema,
          required=!param.1.optional,
          binding=param.1.binding,
        ),
      )
    }
    return props
  }
  for prop_name, prop_json in properties {
    let schema = openui_spec_parse_schema(prop_json)
    let signature = signature_map.get(prop_name)
    let binding = match signature {
      Some(param) => param.binding
      None => false
    }
    let default = match prop_json {
      @json.Json::Object(entries) =>
        match entries.get("default") {
          Some(value) => Some(openui_json_to_value(value))
          None => None
        }
      _ => None
    }
    let required_value = required.contains(prop_name) && default is None
    props.push(
      OpenUiPropDefinition::new(
        prop_name,
        schema,
        required=required_value,
        default~,
        binding~,
      ),
    )
  }
  props
}
