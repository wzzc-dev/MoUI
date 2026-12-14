///|
/// Host-facing interaction produced by the default renderer.
///
/// `Action` and `Actions` preserve the OpenUI action list. The other cases
/// are convenience state writes for controls whose visual state lives in the
/// OpenUI state store. Apps apply them with `OpenUiRenderer::apply_event`.
pub(all) enum OpenUiEvent {
  Action(OpenUiAction)
  Actions(Array[OpenUiAction])
  FormAction(String, OpenUiAction)
  FormActions(String, Array[OpenUiAction])
  InputSet(String, String)
  SelectSet(String, String)
  TabSelect(String, String)
}

///|
pub fn OpenUiEvent::actions(self : OpenUiEvent) -> Array[OpenUiAction] {
  match self {
    OpenUiEvent::Action(action) => [action]
    OpenUiEvent::Actions(actions) => actions
    OpenUiEvent::FormAction(_, action) => [action]
    OpenUiEvent::FormActions(_, actions) => actions
    _ => []
  }
}

///|
/// Stateful adapter around the default component library. The store is shared
/// with the host: input, select, tab, and action updates write into it.
pub struct OpenUiRenderer {
  library : OpenUiLibrary
  state : OpenUiStateStore
  explicit_library : Bool
}

///|
pub fn OpenUiRenderer::new(
  library~ : OpenUiLibrary? = None,
  state~ : OpenUiStateStore? = None,
) -> OpenUiRenderer {
  let explicit_library = library is Some(_)
  let library = match library {
    Some(value) => value
    None => OpenUiLibrary::default()
  }
  let state = match state {
    Some(value) => value
    None => OpenUiStateStore::new()
  }
  { library, state, explicit_library, }
}

///|
pub fn OpenUiRenderer::state(self : OpenUiRenderer) -> OpenUiStateStore {
  self.state
}

///|
pub fn OpenUiRenderer::apply_event(
  self : OpenUiRenderer,
  event : OpenUiEvent,
) -> Unit {
  match event {
    OpenUiEvent::Action(action) => self.state.apply_action(action)
    OpenUiEvent::Actions(actions) =>
      for action in actions {
        self.state.apply_action(action)
      }
    OpenUiEvent::FormAction(_, action) => self.state.apply_action(action)
    OpenUiEvent::FormActions(_, actions) =>
      for action in actions {
        self.state.apply_action(action)
      }
    OpenUiEvent::InputSet(name, value) =>
      self.state.set(name, OpenUiValue::String(value))
    OpenUiEvent::SelectSet(name, value) =>
      self.state.set(name, OpenUiValue::String(value))
    OpenUiEvent::TabSelect(name, value) =>
      self.state.set(name, OpenUiValue::String(value))
  }
}

///|
pub fn[Msg] OpenUiRenderer::render(
  self : OpenUiRenderer,
  program : OpenUiProgram,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  let library = if self.explicit_library {
    self.library
  } else {
    program.library
  }
  let evaluation = program.evaluate(
    library=Some(library),
    state=Some(self.state),
  )
  let diagnostics : Array[OpenUiDiagnostic] = []
  for diagnostic in program.diagnostics() {
    diagnostics.push(diagnostic)
  }
  for diagnostic in evaluation.diagnostics() {
    diagnostics.push(diagnostic)
  }
  self.render_evaluation_with_diagnostics(evaluation, diagnostics, dispatch)
}

///|
/// Render an evaluation already produced by an interaction runtime. This keeps
/// query and mutation results visible without re-evaluating the program
/// against only the state store.
pub fn[Msg] OpenUiRenderer::render_evaluation(
  self : OpenUiRenderer,
  evaluation : OpenUiEvaluation,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  self.render_evaluation_with_diagnostics(
    evaluation,
    evaluation.diagnostics(),
    dispatch,
  )
}

///|
fn[Msg] OpenUiRenderer::render_evaluation_with_diagnostics(
  self : OpenUiRenderer,
  evaluation : OpenUiEvaluation,
  diagnostics : Array[OpenUiDiagnostic],
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  match evaluation.root() {
    Some(OpenUiValue::Component(component)) =>
      openui_render_component(self, component, None, dispatch)
    Some(value) =>
      openui_render_diagnostic(
        diagnostics,
        "OpenUI: entry is not a component (" + value.to_debug_text() + ")",
      )
    None => openui_render_diagnostic(diagnostics, "OpenUI: no renderable root")
  }
}

///|
pub fn[Msg] render(
  program : OpenUiProgram,
  dispatch : (OpenUiEvent) -> Msg,
  library~ : OpenUiLibrary? = None,
  state~ : OpenUiStateStore? = None,
) -> @moui.View[Msg] {
  let renderer = OpenUiRenderer::new(library~, state~)
  renderer.render(program, dispatch)
}

///|
fn[Msg] openui_render_diagnostic(
  diagnostics : Array[OpenUiDiagnostic],
  fallback : String,
) -> @moui.View[Msg] {
  let message = match openui_preferred_diagnostic(diagnostics) {
    Some(diagnostic) =>
      "OpenUI " + diagnostic.severity.label() + ": " + diagnostic.summary()
    None =>
      match diagnostics.length() {
        0 => fallback
        _ => "OpenUI: " + diagnostics[0].summary()
      }
  }
  @views.card(@views.text(message, role=@views.TextRole::Caption), padding=12.0)
}

///|
/// Prefer the concrete cause (for example an unknown component) over the
/// generic `no-root` diagnostic that follows it, so the fallback card tells
/// the author what actually went wrong.
fn openui_preferred_diagnostic(
  diagnostics : Array[OpenUiDiagnostic],
) -> OpenUiDiagnostic? {
  for diagnostic in diagnostics {
    if diagnostic.code != "no-root" {
      return Some(diagnostic)
    }
  }
  openui_first_fatal(diagnostics)
}

///|
fn openui_first_fatal(
  diagnostics : Array[OpenUiDiagnostic],
) -> OpenUiDiagnostic? {
  for diagnostic in diagnostics {
    if diagnostic.is_fatal() {
      return Some(diagnostic)
    }
  }
  None
}

///|
fn[Msg] openui_render_component(
  renderer : OpenUiRenderer,
  component : OpenUiComponentValue,
  form_name : String?,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  let child_form = openui_render_child_form(component, form_name)
  match component.name {
    "Stack" => openui_render_stack(renderer, component, child_form, dispatch)
    "Row" => {
      let children = openui_render_children(
        renderer,
        component.prop_or_null("children"),
        child_form,
        dispatch,
      )
      @views.row(children, spacing=openui_prop_number(component, "gap", 8.0))
    }
    "Card" => openui_render_card(renderer, component, child_form, dispatch)
    "Text" | "TextContent" => openui_render_text(component)
    "Tag" => @views.tag(openui_prop_string(component, "text"))
    "Metric" => {
      let value = component.prop_or_null("value").to_text()
      @views.column(
        [
          @views.text(
            openui_prop_string(component, "label"),
            role=@views.TextRole::Caption,
          ),
          @views.text(value, role=@views.TextRole::Headline),
        ],
        spacing=2.0,
      )
    }
    "Button" => openui_render_button(component, form_name, dispatch)
    "Buttons" => {
      let children = openui_render_children(
        renderer,
        component.prop_or_null("children"),
        child_form,
        dispatch,
      )
      @views.row(children, spacing=8.0, align=@views.CrossAlign::Center)
    }
    "Form" => {
      let children = openui_render_children(
        renderer,
        component.prop_or_null("children"),
        child_form,
        dispatch,
      )
      @views.form(children, spacing=12.0)
    }
    "FormControl" => {
      let children = openui_render_children(
        renderer,
        component.prop_or_null("children"),
        child_form,
        dispatch,
      )
      let rows : Array[@moui.View[Msg]] = [
        @views.text(
          openui_prop_string(component, "label"),
          role=@views.TextRole::Label,
        ),
      ]
      for child in children {
        rows.push(child)
      }
      @views.column(rows, spacing=6.0)
    }
    "Input" => openui_render_input(renderer, component, dispatch)
    "Select" => openui_render_select(renderer, component, dispatch)
    "SelectItem" =>
      @views.text(
        openui_prop_string(component, "label"),
        role=@views.TextRole::Label,
      )
    "Table" => openui_render_table(component)
    "Col" => openui_render_col(component)
    "Tabs" => openui_render_tabs(renderer, component, child_form, dispatch)
    "TabItem" => {
      let children = openui_render_children(
        renderer,
        component.prop_or_null("children"),
        child_form,
        dispatch,
      )
      @views.column(children, spacing=8.0)
    }
    "BarChart" => openui_render_bar_chart(component)
    _ =>
      openui_render_diagnostic(
        [
          OpenUiDiagnostic::new(
            code="unknown-component",
            message="Unknown component " + component.name + ".",
          ),
        ],
        "OpenUI: unknown component " + component.name,
      )
  }
}

///|
fn[Msg] openui_render_stack(
  renderer : OpenUiRenderer,
  component : OpenUiComponentValue,
  form_name : String?,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  let children = openui_render_children(
    renderer,
    component.prop_or_null("children"),
    form_name,
    dispatch,
  )
  let gap = openui_prop_number(component, "gap", 8.0)
  let justify = openui_main_align(openui_prop_string(component, "justify"))
  let align = openui_cross_align(openui_prop_string(component, "align"))
  if openui_prop_bool(component, "wrap") {
    @views.flow(children, spacing=gap, row_spacing=gap)
  } else if openui_prop_string(component, "direction") == "row" {
    @views.row(children, spacing=gap, justify~, align~)
  } else {
    @views.column(children, spacing=gap, justify~, align~)
  }
}

///|
fn[Msg] openui_render_card(
  renderer : OpenUiRenderer,
  component : OpenUiComponentValue,
  form_name : String?,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  let rows : Array[@moui.View[Msg]] = []
  let title = openui_prop_string(component, "title")
  if title != "" {
    rows.push(@views.text(title, role=@views.TextRole::Headline))
  }
  for
    child in openui_render_children(
      renderer,
      component.prop_or_null("children"),
      form_name,
      dispatch,
    ) {
    rows.push(child)
  }
  let content = @views.column(rows, spacing=10.0)
  @views.card(content, padding=openui_prop_number(component, "padding", 16.0))
}

///|
fn[Msg] openui_render_text(component : OpenUiComponentValue) -> @moui.View[Msg] {
  let role = if openui_prop_string(component, "variant") == "heading" {
    @views.TextRole::Headline
  } else {
    @views.TextRole::Body
  }
  @views.text(openui_prop_string(component, "text"), role~)
}

///|
fn[Msg] openui_render_button(
  component : OpenUiComponentValue,
  form_name : String?,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  let label = openui_prop_string(component, "label")
  let actions = openui_prop_actions(component.prop_or_null("action"))
  let event = if actions.length() == 0 {
    let action = OpenUiAction::ToAssistant(label, None)
    match form_name {
      Some(scope) => OpenUiEvent::FormAction(scope, action)
      None => OpenUiEvent::Action(action)
    }
  } else {
    match form_name {
      Some(scope) =>
        if actions.length() == 1 {
          OpenUiEvent::FormAction(scope, actions[0])
        } else {
          OpenUiEvent::FormActions(scope, actions)
        }
      None =>
        if actions.length() == 1 {
          OpenUiEvent::Action(actions[0])
        } else {
          OpenUiEvent::Actions(actions)
        }
    }
  }
  let variant = if openui_prop_string(component, "variant") == "primary" {
    @views.ButtonVariant::Primary
  } else {
    @views.ButtonVariant::Outline
  }
  @views.button(label, on_click=dispatch(event), variant~)
}

///|
fn[Msg] openui_render_input(
  renderer : OpenUiRenderer,
  component : OpenUiComponentValue,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  let name = openui_prop_string(component, "name")
  let placeholder = openui_prop_string(component, "placeholder")
  let key = match openui_binding_name(component.prop_or_null("value")) {
    Some(binding) => binding
    None => openui_state_key(name)
  }
  let current = match renderer.state.get_optional(key) {
    Some(OpenUiValue::String(value)) => value
    Some(value) => value.to_text()
    None => openui_prop_string(component, "value")
  }
  let label = if placeholder != "" { placeholder } else { name }
  let rows : Array[@moui.View[Msg]] = []
  if label != "" {
    rows.push(@views.text(label, role=@views.TextRole::Label))
  }
  rows.push(
    @views.text_field(
      current,
      on_input=value => dispatch(OpenUiEvent::InputSet(key, value)),
      placeholder~,
    ),
  )
  @views.column(rows, spacing=4.0)
}

///|
fn[Msg] openui_render_select(
  renderer : OpenUiRenderer,
  component : OpenUiComponentValue,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  let name = openui_prop_string(component, "name")
  let label = openui_prop_string(component, "label")
  let shown_label = if label != "" { label } else { name }
  let key = match openui_binding_name(component.prop_or_null("value")) {
    Some(binding) => binding
    None => openui_state_key(name)
  }
  let selected = renderer.state.get(key).to_text()
  let items = openui_component_items(component.prop_or_null("items"))
  let chips : Array[@moui.View[Msg]] = []
  for item in items {
    let value = openui_prop_string(item, "value")
    chips.push(
      @views.choice_chip(
        openui_prop_string(item, "label"),
        selected=value == selected,
        on_select=dispatch(OpenUiEvent::SelectSet(key, value)),
      ),
    )
  }
  let rows : Array[@moui.View[Msg]] = [
    @views.text(shown_label, role=@views.TextRole::Label),
    @views.row(chips, spacing=6.0),
  ]
  @views.column(rows, spacing=6.0)
}

///|
fn[Msg] openui_render_table(
  component : OpenUiComponentValue,
) -> @moui.View[Msg] {
  let columns = openui_component_items(component.prop_or_null("columns"))
  let table_columns : Array[@views.TableColumn] = []
  for col in columns {
    let width = openui_prop_number(col, "width", 0.0)
    if width > 0.0 {
      table_columns.push(
        @views.table_column(
          id=openui_prop_string(col, "label"),
          label=openui_prop_string(col, "label"),
          width~,
        ),
      )
    } else {
      table_columns.push(
        @views.table_column(
          id=openui_prop_string(col, "label"),
          label=openui_prop_string(col, "label"),
        ),
      )
    }
  }
  let columns_data = match component.prop_or_null("columns") {
    OpenUiValue::Array(_) => columns
    _ => []
  }
  let rows = openui_table_rows(component.prop_or_null("rows"), columns_data)
  @views.table(table_columns, rows)
}

///|
fn[Msg] openui_render_col(component : OpenUiComponentValue) -> @moui.View[Msg] {
  let label = openui_prop_string(component, "label")
  let values = match component.prop_or_null("data") {
    OpenUiValue::Array(items) => items
    _ => []
  }
  let rows : Array[@moui.View[Msg]] = [
    @views.text(label, role=@views.TextRole::Label),
  ]
  for value in values {
    rows.push(@views.text(value.to_text()))
  }
  @views.column(rows, spacing=2.0)
}

///|
fn[Msg] openui_render_tabs(
  renderer : OpenUiRenderer,
  component : OpenUiComponentValue,
  form_name : String?,
  dispatch : (OpenUiEvent) -> Msg,
) -> @moui.View[Msg] {
  let items = openui_component_items(component.prop_or_null("items"))
  let tabs : Array[@views.TabItem[Msg]] = []
  let mut first = ""
  for item in items {
    let value = openui_prop_string(item, "value")
    if first == "" {
      first = value
    }
    let children = openui_render_children(
      renderer,
      item.prop_or_null("children"),
      form_name,
      dispatch,
    )
    tabs.push(
      @views.tab_item(
        route=value,
        label=openui_prop_string(item, "label"),
        view=@views.column(children, spacing=8.0),
      ),
    )
  }
  let suffix = match component.statement_id {
    Some(id) => id
    None => component.name
  }
  let binding = openui_binding_name(component.prop_or_null("selected"))
  let key = match binding {
    Some(name) => name
    None => "$openui.tab." + suffix
  }
  let selected = match renderer.state.get_optional(key) {
    Some(OpenUiValue::String(value)) => value
    _ => {
      let explicit = if binding is None {
        openui_prop_string(component, "selected")
      } else {
        ""
      }
      if explicit != "" {
        explicit
      } else {
        first
      }
    }
  }
  @views.tab_view(selected, tabs, on_select=value => {
    dispatch(OpenUiEvent::TabSelect(key, value))
  })
}

///|
fn[Msg] openui_render_bar_chart(
  component : OpenUiComponentValue,
) -> @moui.View[Msg] {
  let pairs = openui_bar_pairs(
    component.prop_or_null("series"),
    component.prop_or_null("rows"),
  )
  let mut max_value = 0.0
  for pair in pairs {
    let value = pair.1.to_number()
    if value > max_value {
      max_value = value
    }
  }
  if max_value <= 0.0 {
    max_value = 1.0
  }
  let rows : Array[@moui.View[Msg]] = []
  for pair in pairs {
    let value = pair.1.to_number()
    let fraction = if value < 0.0 { 0.0 } else { value / max_value }
    rows.push(
      @views.column(
        [
          @views.row(
            [
              @views.text(pair.0, role=@views.TextRole::Label),
              @views.text(pair.1.to_text(), role=@views.TextRole::Caption),
            ],
            justify=@views.MainAlign::Between,
          ),
          @views.progress(fraction, label=pair.0, value_text=pair.1.to_text()),
        ],
        spacing=3.0,
      ),
    )
  }
  @views.column(rows, spacing=6.0)
}

///|
fn[Msg] openui_render_children(
  renderer : OpenUiRenderer,
  value : OpenUiValue,
  form_name : String?,
  dispatch : (OpenUiEvent) -> Msg,
) -> Array[@moui.View[Msg]] {
  let output : Array[@moui.View[Msg]] = []
  match value {
    OpenUiValue::Array(items) =>
      for item in items {
        match item {
          OpenUiValue::Component(component) =>
            output.push(
              openui_render_component(renderer, component, form_name, dispatch),
            )
          OpenUiValue::Null => ()
          _ => ()
        }
      }
    OpenUiValue::Component(component) =>
      output.push(
        openui_render_component(renderer, component, form_name, dispatch),
      )
    _ => ()
  }
  output
}

///|
fn openui_render_child_form(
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
fn openui_prop_string(
  component : OpenUiComponentValue,
  name : String,
) -> String {
  match component.prop(name) {
    Some(OpenUiValue::String(value)) => value
    Some(OpenUiValue::Number(value)) => value.to_string()
    Some(OpenUiValue::Bool(value)) => if value { "true" } else { "false" }
    Some(OpenUiValue::Object(fields)) =>
      match fields.get("$binding") {
        Some(OpenUiValue::String(binding)) => binding
        _ => ""
      }
    _ => ""
  }
}

///|
fn openui_prop_number(
  component : OpenUiComponentValue,
  name : String,
  fallback : Double,
) -> Double {
  match component.prop(name) {
    Some(OpenUiValue::Number(value)) => value
    Some(OpenUiValue::String(value)) => openui_parse_number(value)
    _ => fallback
  }
}

///|
fn openui_prop_bool(component : OpenUiComponentValue, name : String) -> Bool {
  match component.prop(name) {
    Some(OpenUiValue::Bool(value)) => value
    _ => false
  }
}

///|
fn openui_component_items(value : OpenUiValue) -> Array[OpenUiComponentValue] {
  let output : Array[OpenUiComponentValue] = []
  match value {
    OpenUiValue::Array(items) =>
      for item in items {
        match item {
          OpenUiValue::Component(component) => output.push(component)
          _ => ()
        }
      }
    OpenUiValue::Component(component) => output.push(component)
    _ => ()
  }
  output
}

///|
fn openui_binding_name(value : OpenUiValue) -> String? {
  match value {
    OpenUiValue::Object(fields) =>
      match fields.get("$binding") {
        Some(OpenUiValue::String(name)) => Some(openui_state_key(name))
        _ => None
      }
    OpenUiValue::String(name) =>
      if name.has_prefix("$") {
        Some(name)
      } else if name != "" {
        Some(openui_state_key(name))
      } else {
        None
      }
    _ => None
  }
}

///|
fn openui_state_key(name : String) -> String {
  if name.has_prefix("$") {
    name
  } else {
    "$" + name
  }
}

///|
fn openui_prop_actions(value : OpenUiValue) -> Array[OpenUiAction] {
  let output : Array[OpenUiAction] = []
  openui_collect_actions(value, output)
  output
}

///|
fn openui_collect_actions(
  value : OpenUiValue,
  output : Array[OpenUiAction],
) -> Unit {
  match value {
    OpenUiValue::Action(actions) =>
      for action in actions {
        output.push(action)
      }
    OpenUiValue::Array(items) =>
      for item in items {
        openui_collect_actions(item, output)
      }
    _ => ()
  }
}

///|
fn openui_main_align(name : String) -> @views.MainAlign {
  match name {
    "center" => @views.MainAlign::Center
    "end" => @views.MainAlign::End
    "between" => @views.MainAlign::Between
    "around" => @views.MainAlign::Around
    "evenly" => @views.MainAlign::Evenly
    _ => @views.MainAlign::Start
  }
}

///|
fn openui_cross_align(name : String) -> @views.CrossAlign {
  match name {
    "center" => @views.CrossAlign::Center
    "end" => @views.CrossAlign::End
    "stretch" => @views.CrossAlign::Stretch
    _ => @views.CrossAlign::Start
  }
}

///|
fn openui_table_rows(
  explicit_rows : OpenUiValue,
  columns : Array[OpenUiComponentValue],
) -> Array[Array[String]] {
  let rows : Array[Array[String]] = []
  match explicit_rows {
    OpenUiValue::Array(values) =>
      for value in values {
        let row : Array[String] = []
        match value {
          OpenUiValue::Array(items) =>
            for item in items {
              row.push(item.to_text())
            }
          OpenUiValue::Object(fields) =>
            for column in columns {
              let label = openui_prop_string(column, "label")
              let field = match fields.get(label) {
                Some(value) => value
                None =>
                  fields.get(label.to_lower()).unwrap_or(OpenUiValue::Null)
              }
              row.push(field.to_text())
            }
          _ => row.push(value.to_text())
        }
        while row.length() < columns.length() {
          row.push("")
        }
        rows.push(row)
      }
    _ => {
      let mut max_rows = 0
      for column in columns {
        match column.prop_or_null("data") {
          OpenUiValue::Array(items) =>
            if items.length() > max_rows {
              max_rows = items.length()
            }
          _ => ()
        }
      }
      for row_index in 0..<max_rows {
        let row : Array[String] = []
        for column in columns {
          let value = match column.prop_or_null("data") {
            OpenUiValue::Array(items) =>
              if row_index < items.length() {
                items[row_index]
              } else {
                OpenUiValue::Null
              }
            _ => OpenUiValue::Null
          }
          row.push(value.to_text())
        }
        rows.push(row)
      }
    }
  }
  rows
}

///|
fn openui_bar_pairs(
  series_value : OpenUiValue,
  rows_value : OpenUiValue,
) -> Array[(String, OpenUiValue)] {
  let series = match series_value {
    OpenUiValue::Array(items) => items
    _ => []
  }
  let rows = match rows_value {
    OpenUiValue::Array(items) => items
    _ => []
  }
  let output : Array[(String, OpenUiValue)] = []
  if rows.length() > 0 {
    for index, row in rows {
      match row {
        OpenUiValue::Object(fields) => {
          let label = match fields.get("label") {
            Some(value) => value.to_text()
            None =>
              match fields.get("name") {
                Some(value) => value.to_text()
                None => "\{index + 1}"
              }
          }
          let value = match fields.get("value") {
            Some(value) => value
            None => fields.get("amount").unwrap_or(OpenUiValue::Number(0.0))
          }
          output.push((label, value))
        }
        _ => {
          let label = if index < series.length() {
            series[index].to_text()
          } else {
            "\{index + 1}"
          }
          output.push((label, row))
        }
      }
    }
  } else {
    for index, item in series {
      match item {
        OpenUiValue::Object(fields) => {
          let label = match fields.get("label") {
            Some(value) => value.to_text()
            None => "\{index + 1}"
          }
          let value = fields.get("value").unwrap_or(OpenUiValue::Number(0.0))
          output.push((label, value))
        }
        _ => output.push(("\{index + 1}", item))
      }
    }
  }
  output
}
