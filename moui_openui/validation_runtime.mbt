///|
/// Per-input validation state. `error` holds the first failing rule key in
/// rule object order, or `None` when the field passes.
pub(all) struct OpenUiFieldValidation {
  input_id : String
  form_name : String?
  field_name : String
  rules : OpenUiValue
  error : String?
}

///|
/// A form submit that the runtime refused because at least one field failed
/// validation. The action is not emitted as a host event.
pub(all) struct OpenUiBlockedSubmit {
  form_name : String
  message : String
  fields : Array[OpenUiFieldValidation]
}

///|
/// First failing validation rule for a mounted Input statement, in rule
/// object order. Unknown inputs and passing inputs both return `None`.
pub fn OpenUiInteractionRuntime::field_error(
  self : OpenUiInteractionRuntime,
  id : String,
) -> String? {
  match self.validation_index.get(id) {
    Some(index) => self.validations[index].error
    None => None
  }
}

///|
pub fn OpenUiInteractionRuntime::field_valid(
  self : OpenUiInteractionRuntime,
  id : String,
) -> Bool {
  self.field_error(id) is None
}

///|
/// All invalid fields, in mounted tree order. Each entry carries the first
/// failing rule key and its form scope.
pub fn OpenUiInteractionRuntime::validation_errors(
  self : OpenUiInteractionRuntime,
) -> Array[OpenUiFieldValidation] {
  let output : Array[OpenUiFieldValidation] = []
  for validation in self.validations {
    if validation.error is Some(_) {
      output.push(validation)
    }
  }
  output
}

///|
/// True when every field mounted under `form_name` passes its rules. Unknown
/// forms and forms without ruled inputs are valid.
pub fn OpenUiInteractionRuntime::form_valid(
  self : OpenUiInteractionRuntime,
  form_name : String,
) -> Bool {
  for validation in self.validations {
    match validation.form_name {
      Some(scope) =>
        if scope == form_name && validation.error is Some(_) {
          return false
        }
      None => ()
    }
  }
  true
}

///|
/// True when every page-level field (an Input outside any Form) passes.
pub fn OpenUiInteractionRuntime::page_valid(
  self : OpenUiInteractionRuntime,
) -> Bool {
  for validation in self.validations {
    if validation.form_name is None && validation.error is Some(_) {
      return false
    }
  }
  true
}

///|
/// Submit attempts the runtime refused, in order. The corresponding
/// `continue_conversation` event was not emitted.
pub fn OpenUiInteractionRuntime::blocked_submits(
  self : OpenUiInteractionRuntime,
) -> Array[OpenUiBlockedSubmit] {
  self.blocked_submits
}

///|
pub fn OpenUiInteractionRuntime::last_blocked_submit(
  self : OpenUiInteractionRuntime,
) -> OpenUiBlockedSubmit? {
  if self.blocked_submits.length() == 0 {
    None
  } else {
    Some(self.blocked_submits[self.blocked_submits.length() - 1])
  }
}

///|
pub fn OpenUiInteractionRuntime::clear_blocked_submits(
  self : OpenUiInteractionRuntime,
) -> Unit {
  self.blocked_submits = []
}

///|
fn OpenUiInteractionRuntime::evaluate_validations(
  self : OpenUiInteractionRuntime,
) -> Unit {
  let output : Array[OpenUiFieldValidation] = []
  let index : Map[String, Int32] = Map([])
  match self.evaluation.root() {
    Some(OpenUiValue::Component(root)) =>
      self.collect_validations(root, None, output, index)
    _ => ()
  }
  self.validations = output
  self.validation_index = index
}

///|
fn OpenUiInteractionRuntime::collect_validations(
  self : OpenUiInteractionRuntime,
  component : OpenUiComponentValue,
  form_name : String?,
  output : Array[OpenUiFieldValidation],
  index : Map[String, Int32],
) -> Unit {
  let child_form = openui_interaction_child_form(component, form_name)
  if component.name == "Input" {
    let rules = component.prop_or_null("rules")
    if rules is OpenUiValue::Object(_) {
      let field_name = component.prop_or_null("name").to_text()
      if field_name != "" {
        let duplicate = match component.statement_id {
          Some(id) => index.contains(id)
          None => false
        }
        if !duplicate {
          let value = self.input_value(component, child_form, field_name)
          let error = openui_validation_error(rules, value)
          output.push({
            input_id: component.statement_id.unwrap_or(""),
            form_name: child_form,
            field_name,
            rules,
            error,
          })
          match component.statement_id {
            Some(id) => index.set(id, output.length() - 1)
            None => ()
          }
        }
      }
    }
  }
  for pair in component.props {
    self.collect_validations_value(pair.1, child_form, output, index)
  }
}

///|
fn OpenUiInteractionRuntime::collect_validations_value(
  self : OpenUiInteractionRuntime,
  value : OpenUiValue,
  form_name : String?,
  output : Array[OpenUiFieldValidation],
  index : Map[String, Int32],
) -> Unit {
  match value {
    OpenUiValue::Component(component) =>
      self.collect_validations(component, form_name, output, index)
    OpenUiValue::Array(items) =>
      for item in items {
        self.collect_validations_value(item, form_name, output, index)
      }
    OpenUiValue::Object(fields) =>
      for _, item in fields {
        self.collect_validations_value(item, form_name, output, index)
      }
    _ => ()
  }
}

///|
fn OpenUiInteractionRuntime::input_value(
  self : OpenUiInteractionRuntime,
  component : OpenUiComponentValue,
  form_name : String?,
  field_name : String,
) -> OpenUiValue {
  match form_name {
    Some(scope) =>
      match self.form_fields.get(scope) {
        Some(fields) =>
          match fields.get(field_name) {
            Some(OpenUiValue::Object(field)) =>
              match field.get("value") {
                Some(value) => return value
                None => ()
              }
            _ => ()
          }
        None => ()
      }
    None =>
      match self.page_fields.get(field_name) {
        Some(OpenUiValue::Object(field)) =>
          match field.get("value") {
            Some(value) => return value
            None => ()
          }
        _ => ()
      }
  }
  match component.prop("value") {
    Some(OpenUiValue::Object(marker)) =>
      match marker.get("$binding") {
        Some(OpenUiValue::String(binding)) =>
          self.state.get(openui_state_key(binding))
        _ => OpenUiValue::Object(marker)
      }
    Some(value) => value
    None => OpenUiValue::Null
  }
}

///|
fn OpenUiInteractionRuntime::record_blocked_submit(
  self : OpenUiInteractionRuntime,
  message : String,
  form_name : String,
) -> Unit {
  let fields : Array[OpenUiFieldValidation] = []
  for validation in self.validations {
    match validation.form_name {
      Some(scope) =>
        if scope == form_name && validation.error is Some(_) {
          fields.push(validation)
        }
      None => ()
    }
  }
  if fields.length() > 0 {
    self.blocked_submits.push({ form_name, message, fields, })
  }
}

///|
fn OpenUiInteractionRuntime::clear_blocked_submits_for(
  self : OpenUiInteractionRuntime,
  form_name : String,
) -> Unit {
  let kept : Array[OpenUiBlockedSubmit] = []
  for blocked in self.blocked_submits {
    if blocked.form_name != form_name {
      kept.push(blocked)
    }
  }
  self.blocked_submits = kept
}
