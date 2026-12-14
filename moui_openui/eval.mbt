///|
pub(all) struct OpenUiQueryDescriptor {
  name : String
  tool : String
  args : OpenUiValue
  defaults : OpenUiValue
  refresh_seconds : Double?
}

///|
pub(all) struct OpenUiMutationDescriptor {
  name : String
  tool : String
  args : OpenUiValue
}

///|
pub(all) struct OpenUiEvaluation {
  values : Map[String, OpenUiValue]
  root : OpenUiValue?
  diagnostics : Array[OpenUiDiagnostic]
  queries : Array[OpenUiQueryDescriptor]
  mutations : Array[OpenUiMutationDescriptor]
  state : OpenUiStateStore
  unresolved : Array[String]
}

///|
priv enum OpenUiEvalPosition {
  Value
  Computed
}

///|
priv struct OpenUiEvalContext {
  program : OpenUiProgram
  library : OpenUiLibrary
  state : OpenUiStateStore
  query_results : Map[String, OpenUiValue]
  mutation_results : Map[String, OpenUiValue]
  mut values : Map[String, OpenUiValue]
  mut status : Map[String, Int32]
  diagnostics : Array[OpenUiDiagnostic]
  unresolved : Array[String]
  locals : Array[Map[String, OpenUiValue]]
  mut current_statement : String?
  queries : Array[OpenUiQueryDescriptor]
  mutations : Array[OpenUiMutationDescriptor]
}

///|
fn openui_eval_context(
  program : OpenUiProgram,
  library : OpenUiLibrary,
  state : OpenUiStateStore,
  query_results~ : Map[String, OpenUiValue] = Map([]),
  mutation_results~ : Map[String, OpenUiValue] = Map([]),
) -> OpenUiEvalContext {
  {
    program,
    library,
    state,
    query_results,
    mutation_results,
    values: Map([]),
    status: Map([]),
    diagnostics: [],
    unresolved: [],
    locals: [],
    current_statement: None,
    queries: [],
    mutations: [],
  }
}

///|
fn openui_add_diagnostic(
  context : OpenUiEvalContext,
  code : String,
  message : String,
  severity~ : OpenUiSeverity = OpenUiSeverity::Error,
  component~ : String? = None,
  path~ : String? = None,
) -> Unit {
  context.diagnostics.push(
    OpenUiDiagnostic::new(
      code~,
      message~,
      severity~,
      statement_id=context.current_statement,
      component~,
      path~,
    ),
  )
}

///|
fn openui_local_lookup(
  context : OpenUiEvalContext,
  name : String,
) -> OpenUiValue? {
  let mut index = context.locals.length() - 1
  while index >= 0 {
    match context.locals[index].get(name) {
      Some(value) => return Some(value)
      None => ()
    }
    index -= 1
  }
  None
}

///|
fn openui_mark_unresolved(context : OpenUiEvalContext, name : String) -> Unit {
  if !context.unresolved.contains(name) {
    context.unresolved.push(name)
  }
}

///|
fn openui_eval_ref(context : OpenUiEvalContext, name : String) -> OpenUiValue {
  match openui_local_lookup(context, name) {
    Some(value) => return value
    None => ()
  }
  match context.values.get(name) {
    Some(value) => return value
    None => ()
  }
  let status = context.status.get(name).unwrap_or(0)
  if status == 1 {
    openui_mark_unresolved(context, name)
    return OpenUiValue::Null
  }
  if status == 2 {
    return context.values.get(name).unwrap_or(OpenUiValue::Null)
  }
  let statement = match
    openui_find_statement(context.program.statements, name) {
    Some(value) => value
    None => {
      openui_mark_unresolved(context, name)
      return OpenUiValue::Null
    }
  }
  context.status.set(name, 1)
  let previous_statement = context.current_statement
  context.current_statement = Some(name)
  let value = match statement.kind {
    OpenUiStatementKind::Query => openui_query_default(context, statement)
    OpenUiStatementKind::Mutation =>
      openui_mutation_value(context, statement.name)
    OpenUiStatementKind::State => context.state.get(name)
    OpenUiStatementKind::Value =>
      openui_eval_expr(context, statement.expr, OpenUiEvalPosition::Computed)
  }
  context.current_statement = previous_statement
  context.status.set(name, 2)
  context.values.set(name, value)
  value
}

///|
fn openui_eval_state_ref(
  context : OpenUiEvalContext,
  name : String,
) -> OpenUiValue {
  match openui_local_lookup(context, name) {
    Some(value) => value
    None =>
      match openui_find_statement(context.program.statements, name) {
        Some(statement) =>
          match statement.kind {
            OpenUiStatementKind::Query =>
              openui_query_default(context, statement)
            OpenUiStatementKind::Mutation =>
              openui_mutation_value(context, statement.name)
            _ => context.state.get(name)
          }
        None => context.state.get(name)
      }
  }
}

///|
fn openui_idle_mutation_value() -> OpenUiValue {
  let fields : Map[String, OpenUiValue] = Map([])
  fields.set("status", OpenUiValue::String("idle"))
  fields.set("data", OpenUiValue::Null)
  fields.set("error", OpenUiValue::Null)
  OpenUiValue::Object(fields)
}

///|
fn openui_mutation_value(
  context : OpenUiEvalContext,
  name : String,
) -> OpenUiValue {
  let key = openui_query_name(name)
  match context.mutation_results.get(key) {
    Some(value) => value
    None =>
      match context.mutation_results.get(name) {
        Some(value) => value
        None => openui_idle_mutation_value()
      }
  }
}

///|
fn openui_eval_expr(
  context : OpenUiEvalContext,
  expr : OpenUiExpr,
  position : OpenUiEvalPosition,
) -> OpenUiValue {
  match expr {
    OpenUiExpr::Null => OpenUiValue::Null
    OpenUiExpr::Bool(value) => OpenUiValue::Bool(value)
    OpenUiExpr::Number(value) => OpenUiValue::Number(value)
    OpenUiExpr::String(value) => OpenUiValue::String(value)
    OpenUiExpr::Ref(name) => openui_eval_ref(context, name)
    OpenUiExpr::StateRef(name) => openui_eval_state_ref(context, name)
    OpenUiExpr::Array(items) => {
      let output : Array[OpenUiValue] = []
      for item in items {
        if item is OpenUiExpr::Ref(name) &&
          openui_find_statement(context.program.statements, name) is None &&
          openui_local_lookup(context, name) is None {
          openui_mark_unresolved(context, name)
          continue
        }
        let value = openui_eval_expr(context, item, OpenUiEvalPosition::Value)
        if value is OpenUiValue::Null {
          match item {
            OpenUiExpr::Call(call) =>
              if call.kind is OpenUiCallKind::Component {
                continue
              }
            OpenUiExpr::Ref(_) => continue
            _ => ()
          }
        }
        output.push(value)
      }
      OpenUiValue::Array(output)
    }
    OpenUiExpr::Object(fields) => {
      let output : Map[String, OpenUiValue] = Map([])
      for pair in fields {
        output.set(
          pair.0,
          openui_eval_expr(context, pair.1, OpenUiEvalPosition::Computed),
        )
      }
      OpenUiValue::Object(output)
    }
    OpenUiExpr::Unary(op, value) => {
      let value = openui_eval_expr(context, value, OpenUiEvalPosition::Computed)
      match op {
        OpenUiUnaryOp::Not => OpenUiValue::Bool(!value.is_truthy())
        OpenUiUnaryOp::Negate => OpenUiValue::Number(-value.to_number())
      }
    }
    OpenUiExpr::Binary(op, left, right) => {
      let left = openui_eval_expr(context, left, OpenUiEvalPosition::Computed)
      if op is OpenUiBinaryOp::And && !left.is_truthy() {
        return left
      }
      if op is OpenUiBinaryOp::Or && left.is_truthy() {
        return left
      }
      let right = openui_eval_expr(context, right, OpenUiEvalPosition::Computed)
      openui_apply_binary(op, left, right)
    }
    OpenUiExpr::Ternary(condition, then_value, else_value) => {
      let condition = openui_eval_expr(
        context,
        condition,
        OpenUiEvalPosition::Computed,
      )
      if condition.is_truthy() {
        openui_eval_expr(context, then_value, position)
      } else {
        openui_eval_expr(context, else_value, position)
      }
    }
    OpenUiExpr::Member(base, field) => {
      let base = openui_eval_expr(context, base, OpenUiEvalPosition::Computed)
      openui_member_value(base, field)
    }
    OpenUiExpr::Index(base, index) => {
      let base = openui_eval_expr(context, base, OpenUiEvalPosition::Computed)
      let index = openui_eval_expr(context, index, OpenUiEvalPosition::Computed)
      openui_index_value(base, index)
    }
    OpenUiExpr::Call(call) => openui_eval_call(context, call, position)
    OpenUiExpr::Binding(name, value) => {
      let marker : Map[String, OpenUiValue] = Map([])
      marker.set("$binding", OpenUiValue::String(name))
      let _ = openui_eval_expr(context, value, OpenUiEvalPosition::Computed)
      OpenUiValue::Object(marker)
    }
    OpenUiExpr::Unknown => OpenUiValue::Null
  }
}

///|
fn openui_apply_binary(
  op : OpenUiBinaryOp,
  left : OpenUiValue,
  right : OpenUiValue,
) -> OpenUiValue {
  match op {
    OpenUiBinaryOp::Add =>
      if left is OpenUiValue::String(_) || right is OpenUiValue::String(_) {
        OpenUiValue::String(openui_join_text(left) + openui_join_text(right))
      } else {
        OpenUiValue::Number(left.to_number() + right.to_number())
      }
    OpenUiBinaryOp::Subtract =>
      OpenUiValue::Number(left.to_number() - right.to_number())
    OpenUiBinaryOp::Multiply =>
      OpenUiValue::Number(left.to_number() * right.to_number())
    OpenUiBinaryOp::Divide => {
      let divisor = right.to_number()
      if divisor == 0.0 {
        OpenUiValue::Number(0.0)
      } else {
        OpenUiValue::Number(left.to_number() / divisor)
      }
    }
    OpenUiBinaryOp::Modulo => {
      let divisor = right.to_number()
      if divisor == 0.0 {
        OpenUiValue::Number(0.0)
      } else {
        OpenUiValue::Number(left.to_number() % divisor)
      }
    }
    OpenUiBinaryOp::Equal => OpenUiValue::Bool(openui_loose_equal(left, right))
    OpenUiBinaryOp::NotEqual =>
      OpenUiValue::Bool(!openui_loose_equal(left, right))
    OpenUiBinaryOp::Greater =>
      OpenUiValue::Bool(left.to_number() > right.to_number())
    OpenUiBinaryOp::Less =>
      OpenUiValue::Bool(left.to_number() < right.to_number())
    OpenUiBinaryOp::GreaterEqual =>
      OpenUiValue::Bool(left.to_number() >= right.to_number())
    OpenUiBinaryOp::LessEqual =>
      OpenUiValue::Bool(left.to_number() <= right.to_number())
    OpenUiBinaryOp::And => right
    OpenUiBinaryOp::Or => right
  }
}

///|
fn openui_join_text(value : OpenUiValue) -> String {
  match value {
    OpenUiValue::Null => ""
    _ => value.to_text()
  }
}

///|
fn openui_loose_equal(left : OpenUiValue, right : OpenUiValue) -> Bool {
  match (left, right) {
    (OpenUiValue::Null, OpenUiValue::Null) => true
    (OpenUiValue::Bool(a), OpenUiValue::Bool(b)) => a == b
    (OpenUiValue::Number(a), OpenUiValue::Number(b)) => a == b
    (OpenUiValue::String(a), OpenUiValue::String(b)) => a == b
    (OpenUiValue::Bool(a), OpenUiValue::Number(b)) => openui_bool_number(a) == b
    (OpenUiValue::Number(a), OpenUiValue::Bool(b)) => a == openui_bool_number(b)
    (OpenUiValue::Bool(a), OpenUiValue::String(b)) =>
      openui_bool_number(a) == openui_parse_number(b)
    (OpenUiValue::String(a), OpenUiValue::Bool(b)) =>
      openui_parse_number(a) == openui_bool_number(b)
    (OpenUiValue::Number(a), OpenUiValue::String(b)) =>
      a == openui_parse_number(b)
    (OpenUiValue::String(a), OpenUiValue::Number(b)) =>
      openui_parse_number(a) == b
    (OpenUiValue::Null, OpenUiValue::Number(_)) => false
    (OpenUiValue::Number(_), OpenUiValue::Null) => false
    (OpenUiValue::Null, OpenUiValue::String(_)) => false
    (OpenUiValue::String(_), OpenUiValue::Null) => false
    (OpenUiValue::Array(_), OpenUiValue::Array(_)) => false
    (OpenUiValue::Object(_), OpenUiValue::Object(_)) => false
    _ => false
  }
}

///|
fn openui_bool_number(value : Bool) -> Double {
  if value {
    1.0
  } else {
    0.0
  }
}

///|
fn openui_eval_call(
  context : OpenUiEvalContext,
  call : OpenUiCall,
  position : OpenUiEvalPosition,
) -> OpenUiValue {
  if call.kind is OpenUiCallKind::Function {
    return openui_eval_function(context, call)
  }
  if call.name == "Action" {
    return openui_eval_action_wrapper(context, call.args)
  }
  if call.name == "Query" || call.name == "Mutation" {
    if position is OpenUiEvalPosition::Value {
      openui_add_diagnostic(
        context,
        "inline-reserved",
        call.name + " is reserved and cannot be used in a value position.",
      )
    }
    return OpenUiValue::Null
  }
  openui_eval_component_call(context, call)
}

///|
fn openui_binding_marker(name : String) -> OpenUiValue {
  let marker : Map[String, OpenUiValue] = Map([])
  marker.set("$binding", OpenUiValue::String(name))
  OpenUiValue::Object(marker)
}

///|
fn openui_value_matches_type(value : OpenUiValue, type_name : String) -> Bool {
  if type_name == "any" || type_name == "ActionExpression" {
    return true
  }
  if type_name == "string" {
    return value is OpenUiValue::String(_)
  }
  if type_name == "boolean" {
    return value is OpenUiValue::Bool(_)
  }
  if type_name == "number" {
    return value is OpenUiValue::Number(_)
  }
  if type_name == "object" {
    return value is OpenUiValue::Object(_)
  }
  if type_name.has_prefix("$binding") {
    return value is OpenUiValue::Object(_) || value is OpenUiValue::String(_)
  }
  if type_name.ends_with("[]") {
    return value is OpenUiValue::Array(_)
  }
  if type_name.has_prefix("enum(") {
    if value is OpenUiValue::String(text) {
      let choices = type_name
        .substring(start=5, end=type_name.length() - 1)
        .split("|")
      for choice in choices {
        if choice == text {
          return true
        }
      }
      return false
    }
    return false
  }
  true
}

///|
fn openui_eval_action_wrapper(
  context : OpenUiEvalContext,
  args : Array[OpenUiExpr],
) -> OpenUiValue {
  let actions : Array[OpenUiAction] = []
  for arg in args {
    let value = openui_eval_expr(context, arg, OpenUiEvalPosition::Computed)
    match value {
      OpenUiValue::Action(items) =>
        for action in items {
          actions.push(action)
        }
      OpenUiValue::Array(items) =>
        for item in items {
          match item {
            OpenUiValue::Action(nested) =>
              for action in nested {
                actions.push(action)
              }
            _ => ()
          }
        }
      _ => ()
    }
  }
  OpenUiValue::Action(actions)
}

///|
fn openui_eval_function(
  context : OpenUiEvalContext,
  call : OpenUiCall,
) -> OpenUiValue {
  if call.name == "Each" {
    if call.args.length() < 3 {
      return OpenUiValue::Array([])
    }
    let array = openui_eval_expr(
      context,
      call.args[0],
      OpenUiEvalPosition::Computed,
    )
    let name = openui_eval_expr(
      context,
      call.args[1],
      OpenUiEvalPosition::Computed,
    ).to_text()
    let items = match array {
      OpenUiValue::Array(values) => values
      _ => []
    }
    let output : Array[OpenUiValue] = []
    for item in items {
      let scope : Map[String, OpenUiValue] = Map([])
      scope.set(name, item)
      context.locals.push(scope)
      output.push(
        openui_eval_expr(context, call.args[2], OpenUiEvalPosition::Value),
      )
      ignore(context.locals.pop())
    }
    return OpenUiValue::Array(output)
  }
  if call.name == "Set" {
    if call.args.length() >= 2 {
      let target = openui_expr_target_name(call.args[0])
      let value = openui_eval_expr(
        context,
        call.args[1],
        OpenUiEvalPosition::Computed,
      )
      return OpenUiValue::Action([OpenUiAction::Set(target, value)])
    }
    return OpenUiValue::Action([])
  }
  if call.name == "Reset" {
    let names : Array[String] = []
    for arg in call.args {
      names.push(openui_expr_target_name(arg))
    }
    return OpenUiValue::Action([OpenUiAction::Reset(names)])
  }
  if call.name == "Run" {
    if call.args.length() >= 1 {
      return OpenUiValue::Action([
        OpenUiAction::Run(openui_expr_target_name(call.args[0])),
      ])
    }
    return OpenUiValue::Null
  }
  match context.library.function(call.name) {
    Some(spec) => return openui_eval_library_function(context, call, spec)
    None => ()
  }
  let args : Array[OpenUiValue] = []
  for arg in call.args {
    args.push(openui_eval_expr(context, arg, OpenUiEvalPosition::Computed))
  }
  let builtin = openui_eval_builtin(context, call.name, args)
  match builtin {
    Some(value) => value
    None => openui_eval_action_or_custom(context, call, args)
  }
}

///|
/// Validate and call a LibrarySpec function. Only literal arguments are
/// checked statically; a required argument that evaluates to null returns
/// null without an error, matching the stream-end reference behavior.
fn openui_eval_library_function(
  context : OpenUiEvalContext,
  call : OpenUiCall,
  spec : OpenUiFunctionSpec,
) -> OpenUiValue {
  let invalid = openui_check_function_arguments(
    context,
    call,
    spec.params,
    spec.name,
  )
  if call.args.length() > spec.params.length() {
    openui_add_diagnostic(
      context,
      "excess-args",
      "Too many arguments for @" + spec.name + ".",
    )
  }
  let values : Array[OpenUiValue] = []
  for index, param in spec.params {
    if index >= call.args.length() {
      continue
    }
    let value = openui_eval_expr(
      context,
      call.args[index],
      OpenUiEvalPosition::Computed,
    )
    if param.required && value is OpenUiValue::Null {
      return OpenUiValue::Null
    }
    values.push(value)
  }
  if invalid {
    return OpenUiValue::Null
  }
  match context.library.custom_function {
    Some(handler) =>
      match handler(spec.name, values) {
        Some(value) => value
        None => OpenUiValue::Null
      }
    None =>
      if spec.name == "Upper" {
        if values.length() >= 1 {
          OpenUiValue::String(values[0].to_text().to_upper())
        } else {
          OpenUiValue::Null
        }
      } else {
        OpenUiValue::Null
      }
  }
}

///|
fn openui_check_function_arguments(
  context : OpenUiEvalContext,
  call : OpenUiCall,
  params : Array[OpenUiPropSpec],
  name : String,
) -> Bool {
  let mut invalid = false
  for index, param in params {
    if index >= call.args.length() {
      if param.required {
        openui_add_diagnostic(
          context,
          "missing-required",
          "Missing required argument " + param.name + " for @" + name + ".",
        )
        invalid = true
      }
      continue
    }
    match openui_expr_literal(call.args[index]) {
      Some(value) =>
        if value is OpenUiValue::Null {
          if param.required {
            openui_add_diagnostic(
              context,
              "null-required",
              "Required argument " + param.name + " for @" + name + " is null.",
            )
            invalid = true
          }
        } else if !openui_value_matches_type(value, param.type_name) {
          openui_add_diagnostic(
            context,
            "type-mismatch",
            "Argument " + param.name + " for @" + name + " has the wrong type.",
          )
          invalid = true
        }
      None => ()
    }
  }
  invalid
}

///|
fn openui_expr_literal(expr : OpenUiExpr) -> OpenUiValue? {
  match expr {
    OpenUiExpr::Null => Some(OpenUiValue::Null)
    OpenUiExpr::Bool(value) => Some(OpenUiValue::Bool(value))
    OpenUiExpr::Number(value) => Some(OpenUiValue::Number(value))
    OpenUiExpr::String(value) => Some(OpenUiValue::String(value))
    OpenUiExpr::Array(items) => {
      let output : Array[OpenUiValue] = []
      for item in items {
        match openui_expr_literal(item) {
          Some(value) => output.push(value)
          None => return None
        }
      }
      Some(OpenUiValue::Array(output))
    }
    OpenUiExpr::Object(fields) => {
      let output : Map[String, OpenUiValue] = Map([])
      for pair in fields {
        match openui_expr_literal(pair.1) {
          Some(value) => output.set(pair.0, value)
          None => return None
        }
      }
      Some(OpenUiValue::Object(output))
    }
    _ => None
  }
}

///|
fn openui_expr_target_name(expr : OpenUiExpr) -> String {
  match expr {
    OpenUiExpr::StateRef(name) => name
    OpenUiExpr::Ref(name) => name
    OpenUiExpr::String(name) => name
    _ => ""
  }
}

///|
fn openui_eval_action_or_custom(
  context : OpenUiEvalContext,
  call : OpenUiCall,
  args : Array[OpenUiValue],
) -> OpenUiValue {
  let name = call.name
  match name {
    "ToAssistant" => {
      let message = if args.length() >= 1 { args[0].to_text() } else { "" }
      let context_value = if args.length() >= 2 { Some(args[1]) } else { None }
      OpenUiValue::Action([OpenUiAction::ToAssistant(message, context_value)])
    }
    "OpenUrl" => {
      let url = if args.length() >= 1 { args[0].to_text() } else { "" }
      OpenUiValue::Action([OpenUiAction::OpenUrl(url)])
    }
    _ =>
      match context.library.action(name) {
        Some(spec) => {
          let invalid = openui_check_function_arguments(
            context,
            call,
            spec.params,
            spec.name,
          )
          if call.args.length() > spec.params.length() {
            openui_add_diagnostic(
              context,
              "excess-args",
              "Too many arguments for @" + spec.name + ".",
            )
          }
          let values : Array[OpenUiValue] = []
          for index, _param in spec.params {
            if index < args.length() {
              values.push(args[index])
            }
          }
          if invalid {
            OpenUiValue::Action([])
          } else {
            OpenUiValue::Action([OpenUiAction::Custom(spec.name, values)])
          }
        }
        None =>
          match context.library.custom_function {
            Some(handler) =>
              match handler(name, args) {
                Some(value) => value
                None => {
                  openui_add_diagnostic(
                    context,
                    "unknown-function",
                    "Unknown function @" + name + ".",
                  )
                  OpenUiValue::Null
                }
              }
            None => {
              openui_add_diagnostic(
                context,
                "unknown-function",
                "Unknown function @" + name + ".",
              )
              OpenUiValue::Null
            }
          }
      }
  }
}

///|
fn openui_query_default(
  context : OpenUiEvalContext,
  statement : OpenUiStatement,
) -> OpenUiValue {
  let key = openui_query_name(statement.name)
  match context.query_results.get(key) {
    Some(value) => return value
    None => ()
  }
  match context.query_results.get(statement.name) {
    Some(value) => return value
    None => ()
  }
  match statement.expr {
    OpenUiExpr::Call(call) =>
      if call.args.length() >= 3 {
        openui_eval_expr(context, call.args[2], OpenUiEvalPosition::Computed)
      } else {
        OpenUiValue::Null
      }
    _ => OpenUiValue::Null
  }
}

///|
fn openui_query_descriptor(
  context : OpenUiEvalContext,
  statement : OpenUiStatement,
) -> OpenUiQueryDescriptor? {
  match statement.expr {
    OpenUiExpr::Call(call) => {
      if call.args.length() < 3 {
        return None
      }
      let tool = openui_eval_expr(
        context,
        call.args[0],
        OpenUiEvalPosition::Computed,
      )
      let args = openui_eval_expr(
        context,
        call.args[1],
        OpenUiEvalPosition::Computed,
      )
      let defaults = openui_eval_expr(
        context,
        call.args[2],
        OpenUiEvalPosition::Computed,
      )
      let refresh = if call.args.length() >= 4 {
        match
          openui_eval_expr(context, call.args[3], OpenUiEvalPosition::Computed) {
          OpenUiValue::Number(value) => Some(value)
          _ => None
        }
      } else {
        None
      }
      Some({
        name: openui_query_name(statement.name),
        tool: tool.to_text(),
        args,
        defaults,
        refresh_seconds: refresh,
      })
    }
    _ => None
  }
}

///|
fn openui_mutation_descriptor(
  context : OpenUiEvalContext,
  statement : OpenUiStatement,
) -> OpenUiMutationDescriptor? {
  match statement.expr {
    OpenUiExpr::Call(call) => {
      if call.args.length() < 2 {
        return None
      }
      Some({
        name: openui_query_name(statement.name),
        tool: openui_eval_expr(
          context,
          call.args[0],
          OpenUiEvalPosition::Computed,
        ).to_text(),
        args: openui_eval_expr(
          context,
          call.args[1],
          OpenUiEvalPosition::Computed,
        ),
      })
    }
    _ => None
  }
}

///|
fn openui_query_name(name : String) -> String {
  if name.has_prefix("$") {
    name.substring(start=1)
  } else {
    name
  }
}

///|
fn openui_initialize_state(context : OpenUiEvalContext) -> Unit {
  for statement in context.program.statements {
    if statement.kind is OpenUiStatementKind::State {
      let value = openui_eval_expr(
        context,
        statement.expr,
        OpenUiEvalPosition::Computed,
      )
      context.state.ensure_default(statement.name, value)
    }
  }
  let declared : Map[String, Bool] = Map([])
  for statement in context.program.statements {
    declared.set(statement.name, true)
  }
  let implicit : Array[String] = []
  for statement in context.program.statements {
    openui_collect_state_refs(statement.expr, implicit)
  }
  for name in implicit {
    if !declared.get(name).unwrap_or(false) {
      context.state.ensure_default(name, OpenUiValue::Null)
    }
  }
  context.values = Map([])
  context.status = Map([])
}

///|
fn openui_collect_state_refs(expr : OpenUiExpr, out : Array[String]) -> Unit {
  match expr {
    OpenUiExpr::StateRef(name) => if !out.contains(name) { out.push(name) }
    OpenUiExpr::Array(items) =>
      for item in items {
        openui_collect_state_refs(item, out)
      }
    OpenUiExpr::Object(fields) =>
      for pair in fields {
        openui_collect_state_refs(pair.1, out)
      }
    OpenUiExpr::Unary(_, value) => openui_collect_state_refs(value, out)
    OpenUiExpr::Binary(_, left, right) => {
      openui_collect_state_refs(left, out)
      openui_collect_state_refs(right, out)
    }
    OpenUiExpr::Ternary(cond, then_value, else_value) => {
      openui_collect_state_refs(cond, out)
      openui_collect_state_refs(then_value, out)
      openui_collect_state_refs(else_value, out)
    }
    OpenUiExpr::Member(base, _) => openui_collect_state_refs(base, out)
    OpenUiExpr::Index(base, index) => {
      openui_collect_state_refs(base, out)
      openui_collect_state_refs(index, out)
    }
    OpenUiExpr::Call(call) =>
      for arg in call.args {
        openui_collect_state_refs(arg, out)
      }
    OpenUiExpr::Binding(_, value) => openui_collect_state_refs(value, out)
    _ => ()
  }
}

///|
fn openui_detect_query_cycles(context : OpenUiEvalContext) -> Unit {
  let query_names : Array[String] = []
  for statement in context.program.statements {
    if statement.kind is OpenUiStatementKind::Query {
      query_names.push(openui_query_name(statement.name))
    }
  }
  for statement in context.program.statements {
    if statement.kind is OpenUiStatementKind::Query {
      let refs = statement.expr.refs()
      for reference in refs {
        if query_names.contains(reference) {
          openui_add_diagnostic(
            context,
            "query-cycle",
            "Query " +
            statement.name +
            " reads query " +
            reference +
            "; query execution is host-owned.",
          )
          break
        }
      }
    }
  }
}

///|
fn openui_evaluate_program(
  program : OpenUiProgram,
  library : OpenUiLibrary,
  state : OpenUiStateStore,
  query_results~ : Map[String, OpenUiValue] = Map([]),
  mutation_results~ : Map[String, OpenUiValue] = Map([]),
) -> OpenUiEvaluation {
  let context = openui_eval_context(
    program,
    library,
    state,
    query_results~,
    mutation_results~,
  )
  openui_initialize_state(context)
  openui_detect_query_cycles(context)
  let values : Map[String, OpenUiValue] = Map([])
  for statement in program.statements {
    context.current_statement = Some(statement.name)
    match statement.kind {
      OpenUiStatementKind::Query => {
        match openui_query_descriptor(context, statement) {
          Some(descriptor) => context.queries.push(descriptor)
          None => ()
        }
        values.set(statement.name, openui_query_default(context, statement))
      }
      OpenUiStatementKind::Mutation => {
        match openui_mutation_descriptor(context, statement) {
          Some(descriptor) => context.mutations.push(descriptor)
          None => ()
        }
        values.set(
          statement.name,
          openui_mutation_value(context, statement.name),
        )
      }
      OpenUiStatementKind::State =>
        values.set(statement.name, state.get(statement.name))
      OpenUiStatementKind::Value =>
        values.set(statement.name, openui_eval_ref(context, statement.name))
    }
  }
  context.current_statement = None
  let mut root : OpenUiValue? = None
  match program.entry {
    Some(entry_name) => {
      context.current_statement = Some(entry_name)
      let value = openui_eval_ref(context, entry_name)
      match value {
        OpenUiValue::Component(_) => root = Some(value)
        _ =>
          openui_add_diagnostic(
            context,
            "no-root",
            "The entry statement does not evaluate to a component.",
            severity=OpenUiSeverity::Fatal,
          )
      }
    }
    None => ()
  }
  context.current_statement = None
  {
    values,
    root,
    diagnostics: context.diagnostics,
    queries: context.queries,
    mutations: context.mutations,
    state,
    unresolved: context.unresolved,
  }
}

///|
pub fn OpenUiProgram::evaluate(
  self : OpenUiProgram,
  library~ : OpenUiLibrary? = None,
  state~ : OpenUiStateStore? = None,
  query_results~ : Map[String, OpenUiValue] = Map([]),
  mutation_results~ : Map[String, OpenUiValue] = Map([]),
) -> OpenUiEvaluation {
  let library = match library {
    Some(value) => value
    None => self.library
  }
  let state = match state {
    Some(value) => value
    None => OpenUiStateStore::new()
  }
  openui_evaluate_program(
    self,
    library,
    state,
    query_results~,
    mutation_results~,
  )
}

///|
pub fn OpenUiProgram::eval(
  self : OpenUiProgram,
  library~ : OpenUiLibrary? = None,
  state~ : OpenUiStateStore? = None,
  query_results~ : Map[String, OpenUiValue] = Map([]),
  mutation_results~ : Map[String, OpenUiValue] = Map([]),
) -> OpenUiEvaluation {
  self.evaluate(library~, state~, query_results~, mutation_results~)
}

///|
pub fn OpenUiEvaluation::root(self : OpenUiEvaluation) -> OpenUiValue? {
  self.root
}

///|
pub fn OpenUiEvaluation::values(
  self : OpenUiEvaluation,
) -> Map[String, OpenUiValue] {
  self.values
}

///|
pub fn OpenUiEvaluation::value(
  self : OpenUiEvaluation,
  name : String,
) -> OpenUiValue {
  self.values.get(name).unwrap_or(OpenUiValue::Null)
}

///|
pub fn OpenUiEvaluation::diagnostics(
  self : OpenUiEvaluation,
) -> Array[OpenUiDiagnostic] {
  self.diagnostics
}

///|
pub fn OpenUiEvaluation::queries(
  self : OpenUiEvaluation,
) -> Array[OpenUiQueryDescriptor] {
  self.queries
}

///|
pub fn OpenUiEvaluation::mutations(
  self : OpenUiEvaluation,
) -> Array[OpenUiMutationDescriptor] {
  self.mutations
}

///|
pub fn OpenUiEvaluation::state(self : OpenUiEvaluation) -> OpenUiStateStore {
  self.state
}
