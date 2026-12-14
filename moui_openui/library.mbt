///|
pub(all) struct OpenUiPropSpec {
  name : String
  required : Bool
  type_name : String
  default : OpenUiValue?
  slot_components : Array[String]
}

///|
pub(all) struct OpenUiComponentSpec {
  name : String
  props : Array[OpenUiPropSpec]
  root : Bool
}

///|
pub(all) struct OpenUiFunctionSpec {
  name : String
  params : Array[OpenUiPropSpec]
  return_type : String
}

///|
/// A custom action declared by the LibrarySpec. Arguments reach the action in
/// parameter order and are summarized under `params` key order.
pub(all) struct OpenUiActionSpec {
  name : String
  params : Array[OpenUiPropSpec]
}

///|
pub(all) struct OpenUiLibrary {
  root : String?
  components : Array[OpenUiComponentSpec]
  functions : Array[OpenUiFunctionSpec]
  actions : Array[OpenUiActionSpec]
  custom_function : ((String, Array[OpenUiValue]) -> OpenUiValue?)?
  id : String?
  version : String?
  spec : OpenUiLibrarySpec?
}

///|
pub fn OpenUiPropSpec::new(
  name : String,
  type_name : String,
  required~ : Bool = false,
  default~ : OpenUiValue? = None,
  slot_components~ : Array[String] = [],
) -> OpenUiPropSpec {
  { name, required, type_name, default, slot_components, }
}

///|
pub fn OpenUiComponentSpec::new(
  name : String,
  props : Array[OpenUiPropSpec],
  root~ : Bool = false,
) -> OpenUiComponentSpec {
  { name, props, root, }
}

///|
pub fn OpenUiFunctionSpec::new(
  name : String,
  params : Array[OpenUiPropSpec],
  return_type~ : String = "any",
) -> OpenUiFunctionSpec {
  { name, params, return_type, }
}

///|
pub fn OpenUiActionSpec::new(
  name : String,
  params : Array[OpenUiPropSpec],
) -> OpenUiActionSpec {
  { name, params, }
}

///|
pub fn OpenUiLibrary::new(
  root~ : String? = None,
  components~ : Array[OpenUiComponentSpec] = [],
  functions~ : Array[OpenUiFunctionSpec] = [],
  actions~ : Array[OpenUiActionSpec] = [],
  custom_function~ : ((String, Array[OpenUiValue]) -> OpenUiValue?)? = None,
  id~ : String? = None,
  version~ : String? = None,
  spec~ : OpenUiLibrarySpec? = None,
) -> OpenUiLibrary {
  { root, components, functions, actions, custom_function, id, version, spec, }
}

///|
pub fn OpenUiLibrary::component(
  self : OpenUiLibrary,
  name : String,
) -> OpenUiComponentSpec? {
  for component in self.components {
    if component.name == name {
      return Some(component)
    }
  }
  None
}

///|
pub fn OpenUiLibrary::function(
  self : OpenUiLibrary,
  name : String,
) -> OpenUiFunctionSpec? {
  for function in self.functions {
    if function.name == name {
      return Some(function)
    }
  }
  None
}

///|
pub fn OpenUiLibrary::action(
  self : OpenUiLibrary,
  name : String,
) -> OpenUiActionSpec? {
  for action in self.actions {
    if action.name == name {
      return Some(action)
    }
  }
  None
}

///|
pub fn OpenUiLibrary::component_names(self : OpenUiLibrary) -> Array[String] {
  let names : Array[String] = []
  for component in self.components {
    names.push(component.name)
  }
  names
}

///|
/// The default component library. Reference components keep the upstream
/// positional prop order; MoUI convenience aliases come after the reference
/// set so upstream programs continue to parse unchanged.
pub fn OpenUiLibrary::default() -> OpenUiLibrary {
  let components : Array[OpenUiComponentSpec] = [
    OpenUiComponentSpec::new(
      "Stack",
      [
        OpenUiPropSpec::new("children", "component[]", required=true),
        OpenUiPropSpec::new(
          "direction",
          "enum(row|column)",
          required=false,
          default=Some(OpenUiValue::String("column")),
        ),
        OpenUiPropSpec::new("gap", "number", required=false),
        OpenUiPropSpec::new("align", "string", required=false),
        OpenUiPropSpec::new("justify", "string", required=false),
        OpenUiPropSpec::new("wrap", "boolean", required=false),
      ],
      root=true,
    ),
    OpenUiComponentSpec::new(
      "Card",
      [
        OpenUiPropSpec::new("title", "string", required=true),
        OpenUiPropSpec::new("children", "component[]", required=false),
        OpenUiPropSpec::new("padding", "number", required=false),
      ],
      root=true,
    ),
    OpenUiComponentSpec::new("Text", [
      OpenUiPropSpec::new("text", "string", required=true),
      OpenUiPropSpec::new("variant", "enum(body|heading)", required=false),
    ]),
    OpenUiComponentSpec::new("Tag", [
      OpenUiPropSpec::new("text", "string", required=true),
      OpenUiPropSpec::new("color", "enum(gray|green|red)", required=false),
    ]),
    OpenUiComponentSpec::new("Metric", [
      OpenUiPropSpec::new("label", "string", required=true),
      OpenUiPropSpec::new("value", "number", required=true),
    ]),
    OpenUiComponentSpec::new("Button", [
      OpenUiPropSpec::new("label", "string", required=true),
      OpenUiPropSpec::new("action", "ActionExpression", required=false),
      OpenUiPropSpec::new("variant", "enum(primary|secondary)", required=false),
      OpenUiPropSpec::new("share", "ActionExpression", required=false),
    ]),
    OpenUiComponentSpec::new("Form", [
      OpenUiPropSpec::new("name", "string", required=true),
      OpenUiPropSpec::new("children", "component[]", required=true),
    ]),
    OpenUiComponentSpec::new("Input", [
      OpenUiPropSpec::new("name", "string", required=true),
      OpenUiPropSpec::new("placeholder", "string", required=false),
      OpenUiPropSpec::new("type", "string", required=false),
      OpenUiPropSpec::new("rules", "object", required=false),
      OpenUiPropSpec::new("value", "$binding", required=false),
    ]),
    OpenUiComponentSpec::new("Select", [
      OpenUiPropSpec::new("name", "string", required=true),
      OpenUiPropSpec::new("items", "SelectItem[]", required=true),
      OpenUiPropSpec::new("value", "$binding", required=false),
    ]),
    OpenUiComponentSpec::new("SelectItem", [
      OpenUiPropSpec::new("value", "string", required=true),
      OpenUiPropSpec::new("label", "string", required=true),
    ]),
    OpenUiComponentSpec::new("Table", [
      OpenUiPropSpec::new("columns", "Col[]", required=true),
      OpenUiPropSpec::new("rows", "any[]", required=false),
    ]),
    OpenUiComponentSpec::new("Col", [
      OpenUiPropSpec::new("label", "string", required=true),
      OpenUiPropSpec::new("data", "any[]", required=false),
      OpenUiPropSpec::new("width", "number", required=false),
    ]),
    OpenUiComponentSpec::new("TextContent", [
      OpenUiPropSpec::new("text", "string", required=true),
      OpenUiPropSpec::new("variant", "enum(body|heading)", required=false),
    ]),
    OpenUiComponentSpec::new("FormControl", [
      OpenUiPropSpec::new("label", "string", required=true),
      OpenUiPropSpec::new("children", "component[]", required=false),
    ]),
    OpenUiComponentSpec::new("Buttons", [
      OpenUiPropSpec::new("children", "component[]", required=true),
    ]),
    OpenUiComponentSpec::new("Row", [
      OpenUiPropSpec::new("children", "component[]", required=true),
    ]),
    OpenUiComponentSpec::new("Tabs", [
      OpenUiPropSpec::new("items", "TabItem[]", required=true),
      OpenUiPropSpec::new("selected", "$binding", required=false),
    ]),
    OpenUiComponentSpec::new("TabItem", [
      OpenUiPropSpec::new("value", "string", required=true),
      OpenUiPropSpec::new("label", "string", required=true),
      OpenUiPropSpec::new("children", "component[]", required=false),
    ]),
    OpenUiComponentSpec::new("BarChart", [
      OpenUiPropSpec::new("series", "any[]", required=true),
      OpenUiPropSpec::new("rows", "any[]", required=false),
    ]),
  ]
  let functions : Array[OpenUiFunctionSpec] = [
    OpenUiFunctionSpec::new(
      "Upper",
      [OpenUiPropSpec::new("text", "string", required=true)],
      return_type="string",
    ),
  ]
  let actions : Array[OpenUiActionSpec] = [
    OpenUiActionSpec::new("CopyToClipboard", [
      OpenUiPropSpec::new("text", "string", required=true),
    ]),
  ]
  {
    root: Some("Stack"),
    components,
    functions,
    actions,
    custom_function: None,
    id: None,
    version: None,
    spec: None,
  }
}

///|
pub fn OpenUiLibrary::with_custom_function(
  self : OpenUiLibrary,
  handler : (String, Array[OpenUiValue]) -> OpenUiValue?,
) -> OpenUiLibrary {
  { ..self, custom_function: Some(handler), }
}
