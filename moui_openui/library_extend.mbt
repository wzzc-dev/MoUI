///|
/// One component addition. `slots` is `None` when the component is only
/// appended to the component list. `Some([])` is invalid, matching upstream.
pub(all) struct OpenUiComponentAddition {
  component : OpenUiComponentDefinition
  slots : Array[String]?
}

///|
pub fn OpenUiComponentAddition::new(
  component : OpenUiComponentDefinition,
  slots~ : Array[String]? = None,
) -> OpenUiComponentAddition {
  { component, slots, }
}

///|
/// The add/override/remove verbs accepted by `library.extend`.
pub(all) struct OpenUiLibraryExtension {
  components_add : Array[OpenUiComponentAddition]
  components_override : Array[OpenUiComponentDefinition]
  components_remove : Array[String]
  functions_add : Array[OpenUiFunctionDefinition]
  actions_add : Array[OpenUiActionDefinition]
}

///|
pub fn OpenUiLibraryExtension::new(
  components_add~ : Array[OpenUiComponentAddition] = [],
  components_override~ : Array[OpenUiComponentDefinition] = [],
  components_remove~ : Array[String] = [],
  functions_add~ : Array[OpenUiFunctionDefinition] = [],
  actions_add~ : Array[OpenUiActionDefinition] = [],
) -> OpenUiLibraryExtension {
  {
    components_add,
    components_override,
    components_remove,
    functions_add,
    actions_add,
  }
}

///|
/// Derive a new LibrarySpec. The base spec is left untouched, the derived spec
/// drops the base public id, additions append, and removals also leave
/// component groups (empty groups are dropped).
pub fn OpenUiLibrarySpec::extend_with(
  self : OpenUiLibrarySpec,
  extension : OpenUiLibraryExtension,
) -> Result[OpenUiLibrarySpec, String] {
  let components : Array[OpenUiComponentDefinition] = []
  for component in self.components {
    components.push(component)
  }
  let by_name : Map[String, OpenUiComponentDefinition] = Map([])
  for component in components {
    by_name.set(component.name, component)
  }
  let touched : Map[String, Bool] = Map([])
  let placements : Map[String, Array[String]] = Map([])
  for addition in extension.components_add {
    let name = addition.component.name
    if by_name.get(name) is Some(_) {
      return Err("Component \"" + name + "\" already exists. Use override.")
    }
    match addition.slots {
      Some(values) =>
        if values.length() == 0 {
          return Err(
            "\"slots\" for \"" + name + "\" is empty. Omit it to only list it.",
          )
        }
      None => ()
    }
    components.push(addition.component)
    by_name.set(name, addition.component)
    touched.set(name, true)
    match addition.slots {
      Some(values) => placements.set(name, values)
      None => ()
    }
  }
  let overridden : Map[String, Bool] = Map([])
  for replacement in extension.components_override {
    let name = replacement.name
    if by_name.get(name) is None {
      return Err(
        "Cannot override \"" + name + "\": not in the library. Use add.",
      )
    }
    if overridden.get(name).unwrap_or(false) {
      return Err("Component \"" + name + "\" is overridden twice.")
    }
    overridden.set(name, true)
    touched.set(name, true)
    let index = openui_spec_component_index(components, name)
    match index {
      Some(position) => components[position] = replacement
      None =>
        return Err("Cannot override \"" + name + "\": not in the library.")
    }
    by_name.set(name, replacement)
  }
  let removed : Map[String, Bool] = Map([])
  for name in extension.components_remove {
    if removed.get(name).unwrap_or(false) {
      continue
    }
    if touched.get(name).unwrap_or(false) {
      return Err(
        "Cannot remove \"" +
        name +
        "\": it is added or overridden in the same call.",
      )
    }
    if by_name.get(name) is None {
      return Err("Cannot remove \"" + name + "\": not in the library.")
    }
    if self.root is Some(root) && root == name {
      return Err("Cannot remove \"" + name + "\": it is the library root.")
    }
    by_name.remove(name)
    removed.set(name, true)
  }
  let final_components : Array[OpenUiComponentDefinition] = []
  for component in components {
    if !removed.get(component.name).unwrap_or(false) {
      final_components.push(component)
    }
  }
  let component_names : Map[String, Bool] = Map([])
  for component in final_components {
    component_names.set(component.name, true)
  }
  let action_names : Map[String, Bool] = Map([])
  for name in openui_builtin_action_names() {
    action_names.set(name, true)
  }
  for action in self.actions {
    if !removed.get(action.name).unwrap_or(false) {
      action_names.set(action.name, true)
    }
  }
  for action in extension.actions_add {
    action_names.set(action.name, true)
  }
  // Resolve slot paths against the final component set. A path is
  // "Parent.prop", or "Parent" when the parent has one content slot.
  let slot_paths : Array[(String, OpenUiSchema)] = []
  for component in final_components {
    for prop in component.props {
      match openui_spec_content_slot(prop.schema, component_names) {
        Some(union) =>
          slot_paths.push((component.name + "." + prop.name, union))
        None => ()
      }
    }
  }
  let resolved_placements : Map[String, Array[String]] = Map([])
  for name, requested in placements {
    for slot in requested {
      let path = match
        openui_spec_resolve_slot(slot, name, slot_paths, component_names) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      let placed = match resolved_placements.get(path) {
        Some(values) => values
        None => []
      }
      if !placed.contains(name) {
        placed.push(name)
      }
      resolved_placements.set(path, placed)
    }
  }
  let rebuilt : Array[OpenUiComponentDefinition] = []
  for component in final_components {
    let props : Array[OpenUiPropDefinition] = []
    for prop in component.props {
      let schema = match
        openui_spec_remove_components(
          prop.schema,
          removed,
          component.name + "." + prop.name,
        ) {
        Ok(value) => value
        Err(message) => return Err(message)
      }
      let schema = match
        resolved_placements.get(component.name + "." + prop.name) {
        Some(names) => openui_spec_add_components_to_slot(schema, names)
        None => schema
      }
      let slot = openui_spec_slot_kind(schema, component_names, action_names)
      let slot_components = openui_spec_slot_component_names(
        schema, component_names,
      )
      props.push(
        OpenUiPropDefinition::new(
          prop.name,
          schema,
          required=prop.required,
          default=prop.default,
          binding=prop.binding,
          slot~,
          slot_components~,
        ),
      )
    }
    rebuilt.push({ ..component, props, })
  }
  let groups : Array[OpenUiComponentGroup] = []
  for group in self.component_groups {
    let kept : Array[String] = []
    for name in group.components {
      if !removed.get(name).unwrap_or(false) {
        kept.push(name)
      }
    }
    if kept.length() > 0 {
      groups.push({ ..group, components: kept, })
    }
  }
  let functions : Array[OpenUiFunctionDefinition] = []
  for function in self.functions {
    functions.push(function)
  }
  for function in extension.functions_add {
    functions.push(function)
  }
  let actions : Array[OpenUiActionDefinition] = []
  for action in self.actions {
    actions.push(action)
  }
  for action in extension.actions_add {
    actions.push(action)
  }
  let derived = OpenUiLibrarySpec::new(
    root=self.root,
    components=rebuilt,
    component_groups=groups,
    functions~,
    actions~,
    id=None,
    version=self.version,
  )
  let errors = openui_spec_validate(derived)
  if errors.length() > 0 {
    let messages : Array[String] = []
    for error in errors {
      messages.push(error.summary())
    }
    Err(messages.join("\n"))
  } else {
    Ok(derived)
  }
}

///|
/// Extend an evaluator library. The rich spec is retained when available;
/// otherwise it is synthesized from the hand-written library.
pub fn OpenUiLibrary::extend_with(
  self : OpenUiLibrary,
  extension : OpenUiLibraryExtension,
) -> Result[OpenUiLibrary, String] {
  let derived = match self.to_spec().extend_with(extension) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  match OpenUiLibrary::from_spec(derived) {
    Ok(value) =>
      Ok(
        match self.custom_function {
          Some(handler) => value.with_custom_function(handler)
          None => value
        },
      )
    Err(errors) => {
      let messages : Array[String] = []
      for error in errors {
        messages.push(error.summary())
      }
      Err(messages.join("\n"))
    }
  }
}

///|
fn openui_spec_component_index(
  components : Array[OpenUiComponentDefinition],
  name : String,
) -> Int32? {
  let mut index = 0
  while index < components.length() {
    if components[index].name == name {
      return Some(index)
    }
    index += 1
  }
  None
}

///|
fn openui_spec_content_slot(
  schema : OpenUiSchema,
  component_names : Map[String, Bool],
) -> OpenUiSchema? {
  match schema {
    OpenUiSchema::Binding(inner) =>
      openui_spec_content_slot(inner, component_names)
    OpenUiSchema::Array(inner) =>
      match inner {
        OpenUiSchema::Union(options) =>
          if openui_spec_union_has_component(options, component_names) {
            Some(inner)
          } else {
            None
          }
        _ => None
      }
    OpenUiSchema::Union(options) =>
      if openui_spec_union_has_component(options, component_names) {
        Some(schema)
      } else {
        None
      }
    _ => None
  }
}

///|
fn openui_spec_union_has_component(
  options : Array[OpenUiSchema],
  component_names : Map[String, Bool],
) -> Bool {
  for option in options {
    match option {
      OpenUiSchema::Ref(name) =>
        if component_names.get(name).unwrap_or(false) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn openui_spec_resolve_slot(
  slot : String,
  name : String,
  slots : Array[(String, OpenUiSchema)],
  component_names : Map[String, Bool],
) -> Result[String, String] {
  for entry in slots {
    if entry.0 == slot {
      return Ok(slot)
    }
  }
  let parent = match slot.split(".").next() {
    Some(value) => value.to_owned()
    None => slot
  }
  let candidates : Array[String] = []
  for entry in slots {
    if entry.0.has_prefix(parent + ".") {
      candidates.push(entry.0)
    }
  }
  if !slot.contains(".") && candidates.length() == 1 {
    return Ok(candidates[0])
  }
  let what = "Slot \"" + slot + "\" for \"" + name + "\""
  if !component_names.get(parent).unwrap_or(false) {
    return Err(what + ": \"" + parent + "\" is not in the library.")
  }
  if candidates.length() == 0 {
    return Err(
      what +
      ": \"" +
      parent +
      "\" has no content slot. A content slot is a prop whose type is a union of components, or an array of such a union; a single component type is not one.",
    )
  }
  return Err(
    what +
    " must be one content slot. Candidates: " +
    candidates.join(", ") +
    ".",
  )
}

///|
fn openui_spec_add_components_to_slot(
  schema : OpenUiSchema,
  names : Array[String],
) -> OpenUiSchema {
  match schema {
    OpenUiSchema::Array(inner) =>
      match inner {
        OpenUiSchema::Union(options) =>
          OpenUiSchema::Array(
            OpenUiSchema::Union(openui_spec_union_with_added(options, names)),
          )
        _ => schema
      }
    OpenUiSchema::Union(options) =>
      OpenUiSchema::Union(openui_spec_union_with_added(options, names))
    _ => schema
  }
}

///|
fn openui_spec_union_with_added(
  options : Array[OpenUiSchema],
  names : Array[String],
) -> Array[OpenUiSchema] {
  let result : Array[OpenUiSchema] = []
  for option in options {
    result.push(option)
  }
  for name in names {
    let mut present = false
    for option in result {
      match option {
        OpenUiSchema::Ref(value) => if value == name { present = true }
        _ => ()
      }
    }
    if !present {
      result.push(OpenUiSchema::Ref(name))
    }
  }
  result
}

///|
fn openui_spec_remove_components(
  schema : OpenUiSchema,
  removed : Map[String, Bool],
  path : String,
) -> Result[OpenUiSchema, String] {
  match schema {
    OpenUiSchema::Ref(name) =>
      if removed.get(name).unwrap_or(false) {
        return Err(
          "Cannot remove \"" +
          name +
          "\": it is the only type allowed in " +
          path +
          ".",
        )
      } else {
        Ok(schema)
      }
    OpenUiSchema::Binding(inner) =>
      match openui_spec_remove_components(inner, removed, path) {
        Ok(value) => Ok(OpenUiSchema::Binding(value))
        Err(message) => Err(message)
      }
    OpenUiSchema::Array(inner) =>
      match openui_spec_remove_components(inner, removed, path) {
        Ok(value) => Ok(OpenUiSchema::Array(value))
        Err(message) => Err(message)
      }
    OpenUiSchema::Union(options) => {
      let kept : Array[OpenUiSchema] = []
      let mut removed_any = false
      for option in options {
        match option {
          OpenUiSchema::Ref(name) =>
            if removed.get(name).unwrap_or(false) {
              removed_any = true
            } else {
              kept.push(option)
            }
          _ =>
            match openui_spec_remove_components(option, removed, path) {
              Ok(value) => kept.push(value)
              Err(message) => return Err(message)
            }
        }
      }
      if kept.length() == 0 && removed_any {
        return Err(
          "Cannot remove a component: it is the only type allowed in " +
          path +
          ".",
        )
      }
      Ok(OpenUiSchema::Union(kept))
    }
    OpenUiSchema::Object(properties, required) => {
      let kept : Array[(String, OpenUiSchema)] = []
      for property in properties {
        match
          openui_spec_remove_components(
            property.1,
            removed,
            path + "." + property.0,
          ) {
          Ok(value) => kept.push((property.0, value))
          Err(message) => return Err(message)
        }
      }
      Ok(OpenUiSchema::Object(kept, required))
    }
    _ => Ok(schema)
  }
}
