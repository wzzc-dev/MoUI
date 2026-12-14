///|
fn openui_eval_component_call(
  context : OpenUiEvalContext,
  call : OpenUiCall,
) -> OpenUiValue {
  let spec = match context.library.component(call.name) {
    Some(value) => value
    None => {
      openui_add_diagnostic(
        context,
        "unknown-component",
        "Unknown component " + call.name + ".",
        component=Some(call.name),
      )
      return OpenUiValue::Null
    }
  }
  let props : Array[(String, OpenUiValue)] = []
  let mut invalid = false
  for index, spec_prop in spec.props {
    if index >= call.args.length() {
      match spec_prop.default {
        Some(value) => props.push((spec_prop.name, value))
        None =>
          if spec_prop.required {
            openui_add_diagnostic(
              context,
              "missing-required",
              "Missing required prop " +
              spec_prop.name +
              " for " +
              call.name +
              ".",
              component=Some(call.name),
              path=Some("/" + spec_prop.name),
            )
            invalid = true
          }
      }
      continue
    }
    let value = if spec_prop.type_name.has_prefix("$binding") {
      match call.args[index] {
        OpenUiExpr::StateRef(name) => openui_binding_marker(name)
        _ =>
          openui_eval_expr(context, call.args[index], OpenUiEvalPosition::Value)
      }
    } else {
      openui_eval_expr(context, call.args[index], OpenUiEvalPosition::Value)
    }
    let value = openui_validate_slot_prop(
      context,
      call.name,
      spec_prop.name,
      spec_prop.type_name,
      value,
    )
    if value is OpenUiValue::Null {
      if spec_prop.required {
        match spec_prop.default {
          Some(default) => props.push((spec_prop.name, default))
          None => {
            openui_add_diagnostic(
              context,
              "null-required",
              "Required prop " +
              spec_prop.name +
              " for " +
              call.name +
              " is null.",
              component=Some(call.name),
              path=Some("/" + spec_prop.name),
            )
            invalid = true
          }
        }
      }
    } else if !openui_value_matches_type(value, spec_prop.type_name) {
      match spec_prop.default {
        Some(default) => props.push((spec_prop.name, default))
        None =>
          if spec_prop.required {
            openui_add_diagnostic(
              context,
              "type-mismatch",
              "Prop " +
              spec_prop.name +
              " for " +
              call.name +
              " has the wrong type.",
              component=Some(call.name),
              path=Some("/" + spec_prop.name),
            )
            invalid = true
          } else {
            openui_add_diagnostic(
              context,
              "type-mismatch",
              "Optional prop " +
              spec_prop.name +
              " for " +
              call.name +
              " was dropped.",
              component=Some(call.name),
              path=Some("/" + spec_prop.name),
            )
          }
      }
    } else {
      props.push((spec_prop.name, value))
    }
  }
  if call.args.length() > spec.props.length() {
    openui_add_diagnostic(
      context,
      "excess-args",
      "Too many arguments for " + call.name + ".",
      component=Some(call.name),
    )
  }
  if invalid {
    OpenUiValue::Null
  } else {
    OpenUiValue::Component({
      name: call.name,
      props,
      statement_id: context.current_statement,
    })
  }
}

///|
/// Validate a component-slot array. Null elements are preserved, components of
/// the wrong type are dropped with one `type-mismatch` per element, and plain
/// data arrays (`any[]`) pass through untouched.
fn openui_validate_slot_prop(
  context : OpenUiEvalContext,
  component_name : String,
  prop_name : String,
  type_name : String,
  value : OpenUiValue,
) -> OpenUiValue {
  if !type_name.ends_with("[]") {
    return value
  }
  let base = type_name.substring(start=0, end=type_name.length() - 2)
  if base == "any" {
    return value
  }
  let items = match value {
    OpenUiValue::Array(items) => items
    _ => return value
  }
  let output : Array[OpenUiValue] = []
  for item in items {
    if item is OpenUiValue::Null {
      output.push(item)
      continue
    }
    let accepted = match item {
      OpenUiValue::Component(component) =>
        if base == "component" {
          true
        } else {
          component.name == base
        }
      _ => false
    }
    if accepted {
      output.push(item)
    } else {
      openui_add_diagnostic(
        context,
        "type-mismatch",
        "Prop " +
        prop_name +
        " for " +
        component_name +
        " contains an invalid " +
        base +
        " element.",
        component=Some(component_name),
        path=Some("/" + prop_name),
      )
    }
  }
  OpenUiValue::Array(output)
}
