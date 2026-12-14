///|
/// One tool call recorded by the interaction runtime, in execution order.
pub(all) struct OpenUiToolCall {
  tool : String
  args : OpenUiValue
}

///|
/// A host event produced by an action plan. `form_state` is the combined
/// state-store and form-field snapshot at the moment the event is emitted.
pub(all) struct OpenUiInteractionEvent {
  event_type : String
  human_friendly_message : String
  params : Map[String, OpenUiValue]
  form_name : String?
  form_state : Map[String, OpenUiValue]
}

///|
pub fn OpenUiInteractionEvent::to_value(
  self : OpenUiInteractionEvent,
) -> OpenUiValue {
  let fields : Map[String, OpenUiValue] = Map([])
  fields.set("type", OpenUiValue::String(self.event_type))
  fields.set(
    "humanFriendlyMessage",
    OpenUiValue::String(self.human_friendly_message),
  )
  if self.params.length() > 0 {
    fields.set("params", OpenUiValue::Object(self.params))
  }
  match self.form_name {
    Some(name) => fields.set("formName", OpenUiValue::String(name))
    None => ()
  }
  if self.form_state.length() > 0 {
    fields.set("formState", OpenUiValue::Object(self.form_state))
  }
  OpenUiValue::Object(fields)
}

///|
/// A mounted component, addressed by the statement name that produced it.
pub(all) struct OpenUiInteractionComponent {
  id : String
  component_type : String
  form_name : String?
  value : OpenUiComponentValue
}

///|
/// Host-supplied tool results for queries and mutations. Entries can be set
/// before mounting or through the runtime afterwards; no network is involved.
pub struct OpenUiToolRegistry {
  results : Map[String, OpenUiValue]
  handlers : Map[String, (OpenUiValue) -> OpenUiValue?]
}

///|
pub fn OpenUiToolRegistry::new() -> OpenUiToolRegistry {
  { results: Map([]), handlers: Map([]), }
}

///|
pub fn OpenUiToolRegistry::set_tool_result(
  self : OpenUiToolRegistry,
  name : String,
  value : OpenUiValue,
) -> Unit {
  self.results.set(name, value)
}

///|
pub fn OpenUiToolRegistry::set_result(
  self : OpenUiToolRegistry,
  name : String,
  value : OpenUiValue,
) -> Unit {
  self.set_tool_result(name, value)
}

///|
/// Register a deterministic in-process tool handler. The handler receives the
/// evaluated query or mutation arguments each time the tool runs. A static
/// result registered with `set_tool_result` takes precedence.
pub fn OpenUiToolRegistry::set_tool_handler(
  self : OpenUiToolRegistry,
  name : String,
  handler : (OpenUiValue) -> OpenUiValue?,
) -> Unit {
  self.handlers.set(name, handler)
}

///|
pub fn OpenUiToolRegistry::result(
  self : OpenUiToolRegistry,
  name : String,
) -> OpenUiValue? {
  self.results.get(name)
}

///|
fn OpenUiToolRegistry::resolve(
  self : OpenUiToolRegistry,
  name : String,
  args : OpenUiValue,
) -> OpenUiValue? {
  match self.results.get(name) {
    Some(value) => Some(value)
    None =>
      match self.handlers.get(name) {
        Some(handler) => handler(args)
        None => None
      }
  }
}

///|
/// In-process OpenUI interaction runtime. The host drives it with `click`,
/// `type_text`, `dispatch`, tool results, and tool handlers; the runtime owns
/// action execution, query dependency tracking, mutation status, and
/// form-state snapshots.
pub struct OpenUiInteractionRuntime {
  program : OpenUiProgram
  library : OpenUiLibrary
  state : OpenUiStateStore
  tools : OpenUiToolRegistry
  query_results : Map[String, OpenUiValue]
  mutation_results : Map[String, OpenUiValue]
  query_dependencies : Map[String, Array[String]]
  query_refresh_at : Map[String, Double]
  query_refresh_counts : Map[String, Int32]
  mut components : Map[String, OpenUiInteractionComponent]
  mut controls : Map[String, OpenUiInteractionComponent]
  events : Array[OpenUiInteractionEvent]
  tool_calls : Array[OpenUiToolCall]
  page_fields : Map[String, OpenUiValue]
  form_fields : Map[String, Map[String, OpenUiValue]]
  mut validations : Array[OpenUiFieldValidation]
  mut validation_index : Map[String, Int32]
  mut blocked_submits : Array[OpenUiBlockedSubmit]
  mut evaluation : OpenUiEvaluation
}

///|
/// Mount a parsed program. Queries with a registered tool result run once
/// during mount; queries without one keep their declared defaults.
pub fn OpenUiInteractionRuntime::mount(
  program : OpenUiProgram,
  library~ : OpenUiLibrary? = None,
  state~ : OpenUiStateStore? = None,
  tools~ : OpenUiToolRegistry? = None,
) -> OpenUiInteractionRuntime {
  let library = match library {
    Some(value) => value
    None => program.library
  }
  let state = match state {
    Some(value) => value
    None => OpenUiStateStore::new()
  }
  let tools = match tools {
    Some(value) => value
    None => OpenUiToolRegistry::new()
  }
  let evaluation = program.evaluate(library=Some(library), state=Some(state))
  let runtime = {
    program,
    library,
    state,
    tools,
    query_results: Map([]),
    mutation_results: Map([]),
    query_dependencies: openui_interaction_query_dependencies(program),
    query_refresh_at: Map([]),
    query_refresh_counts: Map([]),
    components: Map([]),
    controls: Map([]),
    events: [],
    tool_calls: [],
    page_fields: Map([]),
    form_fields: Map([]),
    validations: [],
    validation_index: Map([]),
    blocked_submits: [],
    evaluation,
  }
  runtime.rebuild_view()
  runtime.run_initial_queries()
  runtime
}

///|
pub fn OpenUiInteractionRuntime::set_tool_result(
  self : OpenUiInteractionRuntime,
  name : String,
  value : OpenUiValue,
) -> Unit {
  self.tools.set_tool_result(name, value)
}

///|
pub fn OpenUiInteractionRuntime::evaluation(
  self : OpenUiInteractionRuntime,
) -> OpenUiEvaluation {
  self.evaluation
}

///|
pub fn OpenUiInteractionRuntime::state(
  self : OpenUiInteractionRuntime,
) -> OpenUiStateStore {
  self.state
}

///|
pub fn OpenUiInteractionRuntime::events(
  self : OpenUiInteractionRuntime,
) -> Array[OpenUiInteractionEvent] {
  self.events
}

///|
pub fn OpenUiInteractionRuntime::tool_calls(
  self : OpenUiInteractionRuntime,
) -> Array[OpenUiToolCall] {
  self.tool_calls
}

///|
pub fn OpenUiInteractionRuntime::component(
  self : OpenUiInteractionRuntime,
  id : String,
) -> OpenUiInteractionComponent? {
  self.components.get(id)
}

///|
pub fn OpenUiInteractionRuntime::query_result(
  self : OpenUiInteractionRuntime,
  name : String,
) -> OpenUiValue? {
  self.query_results.get(openui_query_name(name))
}

///|
/// Last fake-clock timestamp at which `tick` refreshed the named query.
pub fn OpenUiInteractionRuntime::last_refresh_ms(
  self : OpenUiInteractionRuntime,
  name : String,
) -> Double? {
  self.query_refresh_at.get(openui_query_name(name))
}

///|
/// Number of scheduled `refresh_seconds` reruns for the named query.
pub fn OpenUiInteractionRuntime::refresh_count(
  self : OpenUiInteractionRuntime,
  name : String,
) -> Int32 {
  self.query_refresh_counts.get(openui_query_name(name)).unwrap_or(0)
}

///|
pub fn OpenUiInteractionRuntime::mutation_result(
  self : OpenUiInteractionRuntime,
  name : String,
) -> OpenUiValue? {
  self.mutation_results.get(openui_query_name(name))
}

///|
pub fn OpenUiInteractionRuntime::mutation_status(
  self : OpenUiInteractionRuntime,
  name : String,
) -> String {
  match self.mutation_result(name) {
    Some(OpenUiValue::Object(fields)) =>
      match fields.get("status") {
        Some(OpenUiValue::String(status)) => status
        _ => "idle"
      }
    _ => "idle"
  }
}

///|
/// Resolve a Button's action list and execute it in order. A Button without
/// an action sends its label to the assistant, matching the renderer.
pub fn OpenUiInteractionRuntime::click(
  self : OpenUiInteractionRuntime,
  id : String,
) -> Unit {
  let component = match self.components.get(id) {
    Some(value) => value
    None => return
  }
  if component.component_type != "Button" {
    return
  }
  let actions = openui_prop_actions(component.value.prop_or_null("action"))
  if actions.length() == 0 {
    let label = component.value.prop_or_null("label").to_text()
    if label != "" {
      self.execute_action_plan(
        [OpenUiAction::ToAssistant(label, None)],
        component.form_name,
      )
    }
    return
  }
  self.execute_action_plan(actions, component.form_name)
}

///|
/// Dispatch a host-rendered `OpenUiEvent` through the runtime semantics.
/// Actions share the Button click action plan. `InputSet` writes the mounted
/// field and its binding, while `SelectSet` and `TabSelect` update state.
/// `form_name` supplies the scope when the host knows it independently of the
/// mounted component index.
pub fn OpenUiInteractionRuntime::dispatch(
  self : OpenUiInteractionRuntime,
  event : OpenUiEvent,
  form_name~ : String? = None,
) -> Unit {
  match event {
    OpenUiEvent::Action(action) => self.execute_action_plan([action], form_name)
    OpenUiEvent::Actions(actions) =>
      self.execute_action_plan(actions, form_name)
    OpenUiEvent::FormAction(scope, action) =>
      self.execute_action_plan([action], Some(scope))
    OpenUiEvent::FormActions(scope, actions) =>
      self.execute_action_plan(actions, Some(scope))
    OpenUiEvent::InputSet(name, value) =>
      self.dispatch_input(name, value, form_name)
    OpenUiEvent::SelectSet(name, value) => self.dispatch_state(name, value)
    OpenUiEvent::TabSelect(name, value) => self.dispatch_state(name, value)
  }
}

///|
fn OpenUiInteractionRuntime::execute_action_plan(
  self : OpenUiInteractionRuntime,
  actions : Array[OpenUiAction],
  form_name : String?,
) -> Unit {
  let changed : Array[String] = []
  let mut stop = false
  for action in actions {
    if stop {
      break
    }
    match action {
      OpenUiAction::Set(name, value) => self.write_state(name, value, changed)
      OpenUiAction::Reset(names) =>
        for name in names {
          self.reset_state(name, changed)
        }
      OpenUiAction::Run(name) =>
        if !self.run_action_target(name, form_name) {
          stop = true
        }
      OpenUiAction::ToAssistant(message, context) => {
        self.evaluate_validations()
        let blocked = match form_name {
          Some(scope) => !self.form_valid(scope)
          None => false
        }
        if blocked {
          self.record_blocked_submit(message, form_name.unwrap())
        } else {
          match form_name {
            Some(scope) => self.clear_blocked_submits_for(scope)
            None => ()
          }
          let params : Map[String, OpenUiValue] = Map([])
          match context {
            Some(value) => params.set("context", value)
            None => ()
          }
          self.push_event("continue_conversation", message, params, form_name)
        }
      }
      OpenUiAction::OpenUrl(url) => {
        let params : Map[String, OpenUiValue] = Map([])
        params.set("url", OpenUiValue::String(url))
        self.push_event("open_url", "", params, form_name)
      }
      OpenUiAction::CopyToClipboard(text) => {
        let params : Map[String, OpenUiValue] = Map([])
        params.set("text", OpenUiValue::String(text))
        self.push_event("CopyToClipboard", "", params, form_name)
      }
      OpenUiAction::Custom(name, values) =>
        self.push_custom_event(name, values, form_name)
    }
  }
  self.rerun_queries(changed)
  self.rebuild_view()
}

///|
fn OpenUiInteractionRuntime::dispatch_input(
  self : OpenUiInteractionRuntime,
  name : String,
  value : String,
  form_name : String?,
) -> Unit {
  let state_key = openui_state_key(name)
  let control = match self.controls.get(state_key) {
    Some(component) => Some(component)
    None => self.controls.get(name)
  }
  match control {
    Some(component) =>
      if component.component_type == "Input" {
        let field_name = component.value.prop_or_null("name").to_text()
        let scope = match form_name {
          Some(scope) => Some(scope)
          None => component.form_name
        }
        if field_name != "" {
          self.write_input_field(scope, field_name, value)
        }
      }
    None =>
      match form_name {
        Some(scope) => {
          let field_name = openui_field_name_from_state_key(state_key)
          if field_name != "" {
            self.write_input_field(Some(scope), field_name, value)
          }
        }
        None => {
          let field_name = openui_field_name_from_state_key(state_key)
          if field_name != "" {
            self.write_input_field(None, field_name, value)
          }
        }
      }
  }
  let changed : Array[String] = []
  self.write_state(state_key, OpenUiValue::String(value), changed)
  self.rerun_queries(changed)
  self.rebuild_view()
}

///|
fn OpenUiInteractionRuntime::dispatch_state(
  self : OpenUiInteractionRuntime,
  name : String,
  value : String,
) -> Unit {
  let changed : Array[String] = []
  self.write_state(openui_state_key(name), OpenUiValue::String(value), changed)
  self.rerun_queries(changed)
  self.rebuild_view()
}

///|
/// Type into an Input. The field is written under its enclosing Form (or at
/// page level), a `$binding` is written to the state store, and queries whose
/// arguments depend on the changed state rerun.
///
/// Named `type_text` because `type` is a MoonBit keyword.
pub fn OpenUiInteractionRuntime::type_text(
  self : OpenUiInteractionRuntime,
  id : String,
  text : String,
) -> Unit {
  let component = match self.components.get(id) {
    Some(value) => value
    None => return
  }
  if component.component_type != "Input" {
    return
  }
  let field_name = component.value.prop_or_null("name").to_text()
  if field_name == "" {
    return
  }
  self.write_input_field(component.form_name, field_name, text)
  let changed : Array[String] = []
  match component.value.prop("value") {
    Some(OpenUiValue::Object(marker)) =>
      match marker.get("$binding") {
        Some(OpenUiValue::String(binding)) =>
          self.write_state(binding, OpenUiValue::String(text), changed)
        _ => ()
      }
    _ => ()
  }
  self.rerun_queries(changed)
  self.rebuild_view()
}

///|
fn OpenUiInteractionRuntime::write_input_field(
  self : OpenUiInteractionRuntime,
  form_name : String?,
  field_name : String,
  text : String,
) -> Unit {
  let field : Map[String, OpenUiValue] = Map([])
  field.set("value", OpenUiValue::String(text))
  field.set("componentType", OpenUiValue::String("input"))
  let field_value = OpenUiValue::Object(field)
  match form_name {
    Some(form_name) => {
      let fields = match self.form_fields.get(form_name) {
        Some(value) => value
        None => {
          let value : Map[String, OpenUiValue] = Map([])
          self.form_fields.set(form_name, value)
          value
        }
      }
      fields.set(field_name, field_value)
    }
    None => self.page_fields.set(field_name, field_value)
  }
}

///|
fn OpenUiInteractionRuntime::run_initial_queries(
  self : OpenUiInteractionRuntime,
) -> Unit {
  for descriptor in self.evaluation.queries() {
    match self.tools.resolve(descriptor.tool, descriptor.args) {
      Some(result) => {
        self.record_tool_call(descriptor.tool, descriptor.args)
        self.query_results.set(descriptor.name, result)
        self.query_refresh_at.set(descriptor.name, 0.0)
      }
      None => ()
    }
  }
  if self.query_results.length() > 0 {
    self.rebuild_view()
  }
}

///|
/// Advance the fake clock. Queries with a positive `refresh_seconds` rerun
/// once their interval has elapsed. Identical consecutive calls are still
/// recorded once by `record_tool_call`; the refresh timestamp and count prove
/// the query itself ran again.
pub fn OpenUiInteractionRuntime::tick(
  self : OpenUiInteractionRuntime,
  now_ms : Double,
) -> Unit {
  let mut reran = false
  for descriptor in self.evaluation.queries() {
    let seconds = match descriptor.refresh_seconds {
      Some(value) => value
      None => continue
    }
    if seconds <= 0.0 {
      continue
    }
    let last = self.query_refresh_at.get(descriptor.name).unwrap_or(0.0)
    if now_ms - last < seconds * 1000.0 {
      continue
    }
    let result = match self.tools.resolve(descriptor.tool, descriptor.args) {
      Some(value) => value
      None => continue
    }
    self.record_tool_call(descriptor.tool, descriptor.args)
    self.query_results.set(descriptor.name, result)
    self.query_refresh_at.set(descriptor.name, now_ms)
    self.query_refresh_counts.set(
      descriptor.name,
      self.refresh_count(descriptor.name) + 1,
    )
    reran = true
  }
  if reran {
    self.rebuild_view()
  }
}

///|
fn OpenUiInteractionRuntime::rebuild_view(
  self : OpenUiInteractionRuntime,
) -> Unit {
  self.evaluation = self.program.evaluate(
    library=Some(self.library),
    state=Some(self.state),
    query_results=self.query_results,
    mutation_results=self.mutation_results,
  )
  let components : Map[String, OpenUiInteractionComponent] = Map([])
  match self.evaluation.root() {
    Some(OpenUiValue::Component(root)) =>
      openui_interaction_index_component(components, root, None)
    _ => ()
  }
  self.components = components
  let controls : Map[String, OpenUiInteractionComponent] = Map([])
  for _, component in components {
    match openui_interaction_control_key(component) {
      Some(key) => if controls.get(key) is None { controls.set(key, component) }
      None => ()
    }
  }
  self.controls = controls
  self.evaluate_validations()
}

///|
fn OpenUiInteractionRuntime::record_tool_call(
  self : OpenUiInteractionRuntime,
  tool : String,
  args : OpenUiValue,
) -> Unit {
  if self.tool_calls.length() > 0 {
    let last = self.tool_calls[self.tool_calls.length() - 1]
    if last.tool == tool && openui_interaction_value_equal(last.args, args) {
      return
    }
  }
  self.tool_calls.push({ tool, args, })
}

///|
fn OpenUiInteractionRuntime::write_state(
  self : OpenUiInteractionRuntime,
  name : String,
  value : OpenUiValue,
  changed : Array[String],
) -> Unit {
  let before = self.state.get(name)
  if !openui_interaction_value_equal(before, value) && !changed.contains(name) {
    changed.push(name)
  }
  self.state.set(name, value)
}

///|
fn OpenUiInteractionRuntime::reset_state(
  self : OpenUiInteractionRuntime,
  name : String,
  changed : Array[String],
) -> Unit {
  let before = self.state.get(name)
  self.state.reset(name)
  let after = self.state.get(name)
  if !openui_interaction_value_equal(before, after) && !changed.contains(name) {
    changed.push(name)
  }
}

///|
fn OpenUiInteractionRuntime::rerun_queries(
  self : OpenUiInteractionRuntime,
  changed : Array[String],
) -> Unit {
  if changed.length() == 0 {
    return
  }
  self.rebuild_view()
  let mut reran = false
  for descriptor in self.evaluation.queries() {
    if !self.query_depends_on(descriptor.name, changed) {
      continue
    }
    match self.tools.resolve(descriptor.tool, descriptor.args) {
      Some(result) => {
        self.record_tool_call(descriptor.tool, descriptor.args)
        self.query_results.set(descriptor.name, result)
        reran = true
      }
      None => ()
    }
  }
  if reran {
    self.rebuild_view()
  }
}

///|
fn OpenUiInteractionRuntime::query_depends_on(
  self : OpenUiInteractionRuntime,
  name : String,
  changed : Array[String],
) -> Bool {
  match self.query_dependencies.get(name) {
    Some(dependencies) =>
      dependencies.any(dependency => changed.contains(dependency))
    None => false
  }
}

///|
fn OpenUiInteractionRuntime::run_action_target(
  self : OpenUiInteractionRuntime,
  name : String,
  form_name : String?,
) -> Bool {
  self.rebuild_view()
  let key = openui_query_name(name)
  match openui_interaction_find_query(self.evaluation.queries(), key) {
    Some(descriptor) => {
      match self.tools.resolve(descriptor.tool, descriptor.args) {
        Some(result) => {
          self.record_tool_call(descriptor.tool, descriptor.args)
          self.query_results.set(descriptor.name, result)
          self.rebuild_view()
        }
        None => ()
      }
      return true
    }
    None => ()
  }
  let descriptor = match
    openui_interaction_find_mutation(self.evaluation.mutations(), key) {
    Some(value) => value
    None => {
      self.set_mutation_failure(key, key, "mutation-not-found")
      return false
    }
  }
  let result = match self.tools.resolve(descriptor.tool, descriptor.args) {
    Some(value) => value
    None => {
      self.set_mutation_failure(key, descriptor.tool, "tool-not-found")
      return false
    }
  }
  self.record_tool_call(descriptor.tool, descriptor.args)
  let fields : Map[String, OpenUiValue] = Map([])
  fields.set("status", OpenUiValue::String("success"))
  fields.set("data", result)
  fields.set("error", OpenUiValue::Null)
  self.mutation_results.set(key, OpenUiValue::Object(fields))
  match openui_mutation_message(result) {
    Some(message) => {
      let params : Map[String, OpenUiValue] = Map([])
      self.push_event("continue_conversation", message, params, form_name)
    }
    None => ()
  }
  true
}

///|
fn OpenUiInteractionRuntime::set_mutation_failure(
  self : OpenUiInteractionRuntime,
  name : String,
  tool : String,
  code : String,
) -> Unit {
  let error : Map[String, OpenUiValue] = Map([])
  error.set("code", OpenUiValue::String(code))
  error.set("tool", OpenUiValue::String(tool))
  let fields : Map[String, OpenUiValue] = Map([])
  fields.set("status", OpenUiValue::String("error"))
  fields.set("data", OpenUiValue::Null)
  fields.set("error", OpenUiValue::Object(error))
  self.mutation_results.set(name, OpenUiValue::Object(fields))
  self.rebuild_view()
}

///|
fn OpenUiInteractionRuntime::push_event(
  self : OpenUiInteractionRuntime,
  event_type : String,
  message : String,
  params : Map[String, OpenUiValue],
  form_name : String?,
) -> Unit {
  self.events.push({
    event_type,
    human_friendly_message: message,
    params,
    form_name,
    form_state: self.form_state(),
  })
}

///|
fn OpenUiInteractionRuntime::push_custom_event(
  self : OpenUiInteractionRuntime,
  name : String,
  values : Array[OpenUiValue],
  form_name : String?,
) -> Unit {
  let params : Map[String, OpenUiValue] = Map([])
  match self.library.action(name) {
    Some(spec) =>
      for index, param in spec.params {
        if index < values.length() {
          params.set(param.name, values[index])
        }
      }
    None =>
      for index, value in values {
        params.set(index.to_string(), value)
      }
  }
  self.push_event(name, "", params, form_name)
}

///|
fn OpenUiInteractionRuntime::form_state(
  self : OpenUiInteractionRuntime,
) -> Map[String, OpenUiValue] {
  let fields : Map[String, OpenUiValue] = Map([])
  for key in self.state.keys() {
    fields.set(key, self.state.get(key))
  }
  for key, value in self.page_fields {
    fields.set(key, value)
  }
  for form_name, form in self.form_fields {
    let nested = match fields.get(form_name) {
      Some(OpenUiValue::Object(existing)) => existing
      _ => {
        let value : Map[String, OpenUiValue] = Map([])
        fields.set(form_name, OpenUiValue::Object(value))
        value
      }
    }
    for key, value in form {
      nested.set(key, value)
    }
  }
  fields
}

///|
fn openui_interaction_find_mutation(
  mutations : Array[OpenUiMutationDescriptor],
  name : String,
) -> OpenUiMutationDescriptor? {
  for descriptor in mutations {
    if descriptor.name == name {
      return Some(descriptor)
    }
  }
  None
}

///|
fn openui_interaction_find_query(
  queries : Array[OpenUiQueryDescriptor],
  name : String,
) -> OpenUiQueryDescriptor? {
  for descriptor in queries {
    if openui_query_name(descriptor.name) == name {
      return Some(descriptor)
    }
  }
  None
}

///|
fn openui_mutation_message(value : OpenUiValue) -> String? {
  match value {
    OpenUiValue::Object(fields) =>
      match fields.get("message") {
        Some(OpenUiValue::String(message)) => Some(message)
        _ => None
      }
    _ => None
  }
}

///|
fn openui_interaction_control_key(
  component : OpenUiInteractionComponent,
) -> String? {
  match component.component_type {
    "Input" =>
      match openui_binding_name(component.value.prop_or_null("value")) {
        Some(binding) => Some(binding)
        None => {
          let name = component.value.prop_or_null("name").to_text()
          if name == "" {
            None
          } else {
            Some(openui_state_key(name))
          }
        }
      }
    "Select" =>
      match openui_binding_name(component.value.prop_or_null("value")) {
        Some(binding) => Some(binding)
        None => {
          let name = component.value.prop_or_null("name").to_text()
          if name == "" {
            None
          } else {
            Some(openui_state_key(name))
          }
        }
      }
    "Tabs" =>
      match openui_binding_name(component.value.prop_or_null("selected")) {
        Some(binding) => Some(binding)
        None => Some("$openui.tab." + component.id)
      }
    _ => None
  }
}

///|
fn openui_field_name_from_state_key(key : String) -> String {
  if key.has_prefix("$") {
    key[1:].to_owned()
  } else {
    key
  }
}

///|
fn openui_interaction_index_component(
  index : Map[String, OpenUiInteractionComponent],
  component : OpenUiComponentValue,
  form_name : String?,
) -> Unit {
  let child_form = openui_interaction_child_form(component, form_name)
  match component.statement_id {
    Some(id) =>
      if index.get(id) is None {
        index.set(id, {
          id,
          component_type: component.name,
          form_name,
          value: component,
        })
      }
    None => ()
  }
  for pair in component.props {
    openui_interaction_index_value(index, pair.1, child_form)
  }
}

///|
fn openui_interaction_child_form(
  component : OpenUiComponentValue,
  form_name : String?,
) -> String? {
  if component.name == "Form" {
    match component.prop("name") {
      Some(OpenUiValue::String(name)) => Some(name)
      _ => form_name
    }
  } else {
    form_name
  }
}

///|
fn openui_interaction_index_value(
  index : Map[String, OpenUiInteractionComponent],
  value : OpenUiValue,
  form_name : String?,
) -> Unit {
  match value {
    OpenUiValue::Component(component) =>
      openui_interaction_index_component(index, component, form_name)
    OpenUiValue::Array(items) =>
      for item in items {
        openui_interaction_index_value(index, item, form_name)
      }
    OpenUiValue::Object(fields) =>
      for _, item in fields {
        openui_interaction_index_value(index, item, form_name)
      }
    _ => ()
  }
}

///|
fn openui_interaction_query_dependencies(
  program : OpenUiProgram,
) -> Map[String, Array[String]] {
  let dependencies : Map[String, Array[String]] = Map([])
  for statement in program.statements {
    if statement.kind is OpenUiStatementKind::Query {
      let names : Array[String] = []
      let visited : Map[String, Bool] = Map([])
      match statement.expr {
        OpenUiExpr::Call(call) =>
          if call.args.length() >= 2 {
            openui_interaction_collect_deps(
              program,
              call.args[1],
              names,
              visited,
            )
          }
        _ => ()
      }
      dependencies.set(openui_query_name(statement.name), names)
    }
  }
  dependencies
}

///|
fn openui_interaction_collect_deps(
  program : OpenUiProgram,
  expr : OpenUiExpr,
  out : Array[String],
  visited : Map[String, Bool],
) -> Unit {
  match expr {
    OpenUiExpr::StateRef(name) => if !out.contains(name) { out.push(name) }
    OpenUiExpr::Ref(name) => {
      if visited.get(name).unwrap_or(false) {
        return
      }
      visited.set(name, true)
      match openui_find_statement(program.statements, name) {
        Some(statement) =>
          match statement.kind {
            OpenUiStatementKind::Value =>
              openui_interaction_collect_deps(
                program,
                statement.expr,
                out,
                visited,
              )
            OpenUiStatementKind::State =>
              if !out.contains(name) {
                out.push(name)
              }
            _ => ()
          }
        None => ()
      }
    }
    OpenUiExpr::Array(items) =>
      for item in items {
        openui_interaction_collect_deps(program, item, out, visited)
      }
    OpenUiExpr::Object(fields) =>
      for pair in fields {
        openui_interaction_collect_deps(program, pair.1, out, visited)
      }
    OpenUiExpr::Unary(_, value) =>
      openui_interaction_collect_deps(program, value, out, visited)
    OpenUiExpr::Binary(_, left, right) => {
      openui_interaction_collect_deps(program, left, out, visited)
      openui_interaction_collect_deps(program, right, out, visited)
    }
    OpenUiExpr::Ternary(condition, then_value, else_value) => {
      openui_interaction_collect_deps(program, condition, out, visited)
      openui_interaction_collect_deps(program, then_value, out, visited)
      openui_interaction_collect_deps(program, else_value, out, visited)
    }
    OpenUiExpr::Member(base, _) =>
      openui_interaction_collect_deps(program, base, out, visited)
    OpenUiExpr::Index(base, index) => {
      openui_interaction_collect_deps(program, base, out, visited)
      openui_interaction_collect_deps(program, index, out, visited)
    }
    OpenUiExpr::Call(call) =>
      for arg in call.args {
        openui_interaction_collect_deps(program, arg, out, visited)
      }
    OpenUiExpr::Binding(_, value) =>
      openui_interaction_collect_deps(program, value, out, visited)
    _ => ()
  }
}

///|
fn openui_interaction_value_equal(
  left : OpenUiValue,
  right : OpenUiValue,
) -> Bool {
  match (left, right) {
    (OpenUiValue::Null, OpenUiValue::Null) => true
    (OpenUiValue::Bool(a), OpenUiValue::Bool(b)) => a == b
    (OpenUiValue::Number(a), OpenUiValue::Number(b)) => a == b
    (OpenUiValue::String(a), OpenUiValue::String(b)) => a == b
    (OpenUiValue::Array(a), OpenUiValue::Array(b)) => {
      if a.length() != b.length() {
        return false
      }
      let mut index = 0
      while index < a.length() {
        if !openui_interaction_value_equal(a[index], b[index]) {
          return false
        }
        index += 1
      }
      true
    }
    (OpenUiValue::Object(a), OpenUiValue::Object(b)) => {
      if a.length() != b.length() {
        return false
      }
      for key, value in a {
        match b.get(key) {
          Some(other) =>
            if !openui_interaction_value_equal(value, other) {
              return false
            }
          None => return false
        }
      }
      true
    }
    (OpenUiValue::Component(a), OpenUiValue::Component(b)) =>
      a.name == b.name && a.statement_id == b.statement_id
    (OpenUiValue::Action(a), OpenUiValue::Action(b)) =>
      OpenUiValue::Action(a).to_debug_text() ==
      OpenUiValue::Action(b).to_debug_text()
    _ => false
  }
}
