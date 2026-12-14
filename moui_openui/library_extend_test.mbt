///|
fn extend_test_component(
  name : String,
  props : Array[OpenUiPropDefinition],
) -> OpenUiComponentDefinition {
  OpenUiComponentDefinition::new(name, props)
}

///|
fn extend_test_label_prop() -> OpenUiPropDefinition {
  OpenUiPropDefinition::new("label", OpenUiSchema::String, required=true)
}

///|
fn extend_test_ref_names(schema : OpenUiSchema) -> Array[String] {
  let names : Array[String] = []
  extend_test_collect_refs(schema, names)
  names
}

///|
fn extend_test_collect_refs(
  schema : OpenUiSchema,
  names : Array[String],
) -> Unit {
  match schema {
    OpenUiSchema::Ref(name) => if !names.contains(name) { names.push(name) }
    OpenUiSchema::Binding(inner) => extend_test_collect_refs(inner, names)
    OpenUiSchema::Array(inner) => extend_test_collect_refs(inner, names)
    OpenUiSchema::Union(options) =>
      for option in options {
        extend_test_collect_refs(option, names)
      }
    OpenUiSchema::Object(properties, _) =>
      for property in properties {
        extend_test_collect_refs(property.1, names)
      }
    _ => ()
  }
}

///|
fn extend_test_prop(
  props : Array[OpenUiPropDefinition],
  name : String,
) -> OpenUiPropDefinition {
  for prop in props {
    if prop.name == name {
      return prop
    }
  }
  abort("missing prop " + name)
}

///|
test "extend adds components, appends slot members, and preserves order" {
  let spec = spec_test_parse()
  let before = spec.components.length()
  let badge = extend_test_component("Badge", [extend_test_label_prop()])
  let extension = OpenUiLibraryExtension::new(components_add=[
    OpenUiComponentAddition::new(badge, slots=Some(["Card.children"])),
  ])
  let derived = spec.extend_with(extension).unwrap()
  inspect(spec.components.length(), content=before.to_string())
  inspect(derived.components.length(), content=(before + 1).to_string())
  inspect(
    derived.components[derived.components.length() - 1].name,
    content="Badge",
  )
  inspect(derived.id, content="None")
  inspect(derived.version, content="Some(1.2.0)")
  let card = derived.component("Card").unwrap()
  let refs = extend_test_ref_names(
    extend_test_prop(card.props, "children").schema,
  )
  inspect(refs, content="[Card, Button, Text, Input, Badge]")
  inspect(spec.component("Badge") is None, content="true")
}

///|
test "extend overrides in place and rejects missing or double overrides" {
  let spec = spec_test_parse()
  let replacement = OpenUiComponentDefinition::new(
    "Text",
    [
      extend_test_label_prop(),
      OpenUiPropDefinition::new("emphasis", OpenUiSchema::Bool),
    ],
    description=Some("Updated text"),
  )
  let derived = spec
    .extend_with(OpenUiLibraryExtension::new(components_override=[replacement]))
    .unwrap()
  inspect(derived.components[2].name, content="Text")
  inspect(derived.components[2].description, content="Some(Updated text)")
  let names : Array[String] = []
  for component in derived.components {
    names.push(component.name)
  }
  inspect(names, content="[Card, Button, Text, Input]")
  let missing = extend_test_component("Nope", [])
  let error = match
    spec.extend_with(OpenUiLibraryExtension::new(components_override=[missing])) {
    Ok(_) => abort("expected missing override to fail")
    Err(message) => message
  }
  inspect(error.contains("Cannot override"), content="true")
  let text = spec.component("Text").unwrap()
  let twice = match
    spec.extend_with(
      OpenUiLibraryExtension::new(components_override=[text, text]),
    ) {
    Ok(_) => abort("expected double override to fail")
    Err(message) => message
  }
  inspect(twice.contains("overridden twice"), content="true")
}

///|
test "extend removes components, slot members, groups, and rejects the root" {
  let spec = spec_test_parse()
  let derived = spec
    .extend_with(
      OpenUiLibraryExtension::new(components_remove=["Button", "Text", "Input"]),
    )
    .unwrap()
  inspect(derived.components.length(), content="1")
  inspect(derived.component_groups.length(), content="1")
  inspect(derived.component_groups[0].name, content="Layout")
  let card = derived.component("Card").unwrap()
  let refs = extend_test_ref_names(
    extend_test_prop(card.props, "children").schema,
  )
  inspect(refs, content="[Card]")
  let root_error = match
    spec.extend_with(OpenUiLibraryExtension::new(components_remove=["Card"])) {
    Ok(_) => abort("expected root removal to fail")
    Err(message) => message
  }
  inspect(root_error.contains("library root"), content="true")
  let touched = match
    spec.extend_with(
      OpenUiLibraryExtension::new(
        components_add=[OpenUiComponentAddition::new(text_component("Temp"))],
        components_remove=["Temp"],
      ),
    ) {
    Ok(_) => abort("expected add+remove of the same name to fail")
    Err(message) => message
  }
  inspect(touched.contains("same call"), content="true")
}

///|
fn text_component(name : String) -> OpenUiComponentDefinition {
  extend_test_component(name, [extend_test_label_prop()])
}

///|
test "extend rejects removing the only accepted component type" {
  let b = OpenUiComponentDefinition::new("B", [])
  let a = OpenUiComponentDefinition::new(
    "A",
    [
      OpenUiPropDefinition::new(
        "children",
        OpenUiSchema::Array(OpenUiSchema::Union([OpenUiSchema::Ref("B")])),
        required=true,
        slot=OpenUiSlotKind::ComponentSlot,
        slot_components=["B"],
      ),
    ],
    root=true,
  )
  let spec = OpenUiLibrarySpec::new(
    root=Some("A"),
    components=[a, b],
    id=Some("only"),
  )
  let error = match
    spec.extend_with(OpenUiLibraryExtension::new(components_remove=["B"])) {
    Ok(_) => abort("expected only-type removal to fail")
    Err(message) => message
  }
  inspect(error.contains("only type"), content="true")
}

///|
test "extend accepts duplicate removal names as one removal" {
  let spec = spec_test_parse()
  let derived = spec
    .extend_with(
      OpenUiLibraryExtension::new(components_remove=["Text", "Text"]),
    )
    .unwrap()
  inspect(derived.component("Text") is None, content="true")
  inspect(derived.components.length(), content="3")
}

///|
test "extend rejects duplicate additions and empty slot lists" {
  let spec = spec_test_parse()
  let duplicate = match
    spec.extend_with(
      OpenUiLibraryExtension::new(components_add=[
        OpenUiComponentAddition::new(text_component("Text")),
      ]),
    ) {
    Ok(_) => abort("expected duplicate addition to fail")
    Err(message) => message
  }
  inspect(duplicate.contains("already exists"), content="true")
  let empty = match
    spec.extend_with(
      OpenUiLibraryExtension::new(components_add=[
        OpenUiComponentAddition::new(text_component("Badge"), slots=Some([])),
      ]),
    ) {
    Ok(_) => abort("expected empty slots to fail")
    Err(message) => message
  }
  inspect(empty.contains("empty"), content="true")
}

///|
test "extend adds functions and actions and rejects duplicate call names" {
  let spec = spec_test_parse()
  let percent = OpenUiFunctionDefinition::new(
    "Percent",
    [
      OpenUiPropDefinition::new("part", OpenUiSchema::Number, required=true),
      OpenUiPropDefinition::new("total", OpenUiSchema::Number, required=true),
    ],
    returns=OpenUiSchema::String,
  )
  let open_url = OpenUiActionDefinition::new("OpenDocs", [
    OpenUiPropDefinition::new("url", OpenUiSchema::String, required=true),
  ])
  let derived = spec
    .extend_with(
      OpenUiLibraryExtension::new(functions_add=[percent], actions_add=[
        open_url,
      ]),
    )
    .unwrap()
  inspect(derived.functions.length(), content="2")
  inspect(derived.functions[1].name, content="Percent")
  inspect(derived.functions[1].return_type, content="string")
  inspect(derived.actions.length(), content="2")
  inspect(derived.actions[1].name, content="OpenDocs")
  let duplicate = match
    spec.extend_with(
      OpenUiLibraryExtension::new(actions_add=[
        OpenUiActionDefinition::new("CopyToClipboard", []),
      ]),
    ) {
    Ok(_) => abort("expected duplicate action to fail")
    Err(message) => message
  }
  inspect(duplicate.contains("collides"), content="true")
}

///|
test "extend a hand-written library and evaluate a program with it" {
  let base = OpenUiLibrary::default()
  let badge = extend_test_component("Badge", [extend_test_label_prop()])
  let extended = base
    .extend_with(
      OpenUiLibraryExtension::new(components_add=[
        OpenUiComponentAddition::new(badge, slots=Some(["Stack.children"])),
      ]),
    )
    .unwrap()
  inspect(base.component("Badge") is None, content="true")
  inspect(extended.component("Badge") is Some(_), content="true")
  inspect(extended.root, content="Some(Stack)")
  inspect(extended.components.length(), content="20")
  let program = parse_with_library(
    "root = Stack([badge])\nbadge = Badge(\"new\")\n", extended,
  )
  inspect(program.diagnostics().length(), content="0")
  let evaluation = program.evaluate()
  match evaluation.root() {
    Some(OpenUiValue::Component(component)) =>
      inspect(component.name, content="Stack")
    _ => abort("expected Stack root")
  }
}

///|
test "extend after parse keeps the loaded library on evaluate" {
  let library = match OpenUiLibrary::from_json(spec_test_json()) {
    Ok(value) => value
    Err(_) => abort("fixture library should parse")
  }
  let derived = library
    .extend_with(
      OpenUiLibraryExtension::new(components_add=[
        OpenUiComponentAddition::new(
          extend_test_component("Badge", [extend_test_label_prop()]),
          slots=Some(["Card.children"]),
        ),
      ]),
    )
    .unwrap()
  let program = parse_with_library(
    "root = Card(\"Title\", [badge])\nbadge = Badge(\"new\")\n", derived,
  )
  inspect(program.diagnostics().length(), content="0")
  let evaluation = program.evaluate()
  match evaluation.root() {
    Some(OpenUiValue::Component(component)) =>
      inspect(component.name, content="Card")
    _ => abort("expected Card root")
  }
  if evaluation.diagnostics().length() > 0 {
    abort(
      "unexpected diagnostic: " +
      evaluation.diagnostics()[0].code +
      " " +
      evaluation.diagnostics()[0].message,
    )
  }
  inspect(evaluation.diagnostics().length(), content="0")
}
