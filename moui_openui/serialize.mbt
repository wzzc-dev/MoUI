///|
/// Serialize the full statement tree back to OpenUI source. The result keeps
/// statement names and order, state declarations, queries, mutations,
/// bindings, actions, and every expression form.
pub fn OpenUiProgram::to_source(self : OpenUiProgram) -> String {
  openui_serialize_statements(self.statements)
}

///|
pub fn OpenUiStatement::to_source(self : OpenUiStatement) -> String {
  let name = if self.is_state && !self.name.has_prefix("$") {
    "$" + self.name
  } else {
    self.name
  }
  name + " = " + openui_serialize_expr(self.expr)
}

///|
pub fn OpenUiExpr::to_source(self : OpenUiExpr) -> String {
  openui_serialize_expr(self)
}

///|
fn openui_serialize_statements(statements : Array[OpenUiStatement]) -> String {
  let lines : Array[String] = []
  for statement in statements {
    lines.push(statement.to_source())
  }
  lines.join("\n")
}

///|
fn openui_serialize_expr(expr : OpenUiExpr) -> String {
  match expr {
    OpenUiExpr::Null => "null"
    OpenUiExpr::Bool(value) => if value { "true" } else { "false" }
    OpenUiExpr::Number(value) => value.to_string()
    OpenUiExpr::String(text) => openui_serialize_string(text)
    OpenUiExpr::Ref(name) => name
    OpenUiExpr::StateRef(name) => openui_serialize_state_name(name)
    OpenUiExpr::Array(items) => {
      let parts : Array[String] = []
      for item in items {
        parts.push(openui_serialize_expr(item))
      }
      "[" + parts.join(", ") + "]"
    }
    OpenUiExpr::Object(fields) => {
      let parts : Array[String] = []
      for pair in fields {
        parts.push(
          openui_serialize_string(pair.0) + ": " + openui_serialize_expr(pair.1),
        )
      }
      "{" + parts.join(", ") + "}"
    }
    OpenUiExpr::Unary(op, value) => {
      let operator = match op {
        OpenUiUnaryOp::Not => "!"
        OpenUiUnaryOp::Negate => "-"
      }
      operator + "(" + openui_serialize_expr(value) + ")"
    }
    OpenUiExpr::Binary(op, left, right) =>
      "(" +
      openui_serialize_expr(left) +
      " " +
      openui_serialize_binary_op(op) +
      " " +
      openui_serialize_expr(right) +
      ")"
    OpenUiExpr::Ternary(condition, then_value, else_value) =>
      "(" +
      openui_serialize_expr(condition) +
      " ? " +
      openui_serialize_expr(then_value) +
      " : " +
      openui_serialize_expr(else_value) +
      ")"
    OpenUiExpr::Member(base, field) =>
      "(" + openui_serialize_expr(base) + ")." + openui_serialize_string(field)
    OpenUiExpr::Index(base, index) =>
      "(" +
      openui_serialize_expr(base) +
      ")[" +
      openui_serialize_expr(index) +
      "]"
    OpenUiExpr::Call(call) => {
      let args : Array[String] = []
      for arg in call.args {
        args.push(openui_serialize_expr(arg))
      }
      let prefix = if call.kind is OpenUiCallKind::Function { "@" } else { "" }
      prefix + call.name + "(" + args.join(", ") + ")"
    }
    OpenUiExpr::Binding(name, value) =>
      "(" +
      openui_serialize_state_name(name) +
      " = " +
      openui_serialize_expr(value) +
      ")"
    OpenUiExpr::Unknown => "null"
  }
}

///|
fn openui_serialize_binary_op(op : OpenUiBinaryOp) -> String {
  match op {
    OpenUiBinaryOp::Add => "+"
    OpenUiBinaryOp::Subtract => "-"
    OpenUiBinaryOp::Multiply => "*"
    OpenUiBinaryOp::Divide => "/"
    OpenUiBinaryOp::Modulo => "%"
    OpenUiBinaryOp::Equal => "=="
    OpenUiBinaryOp::NotEqual => "!="
    OpenUiBinaryOp::Greater => ">"
    OpenUiBinaryOp::Less => "<"
    OpenUiBinaryOp::GreaterEqual => ">="
    OpenUiBinaryOp::LessEqual => "<="
    OpenUiBinaryOp::And => "&&"
    OpenUiBinaryOp::Or => "||"
  }
}

///|
fn openui_serialize_state_name(name : String) -> String {
  if name.has_prefix("$") {
    name
  } else {
    "$" + name
  }
}

///|
fn openui_serialize_string(text : String) -> String {
  let builder = StringBuilder()
  builder.write_char('"')
  for ch in text.to_array() {
    match ch {
      '"' => builder.write_string("\\\"")
      '\\' => builder.write_string("\\\\")
      '\n' => builder.write_string("\\n")
      '\t' => builder.write_string("\\t")
      '\r' => builder.write_string("\\r")
      '\u{8}' => builder.write_string("\\b")
      '\u{c}' => builder.write_string("\\f")
      _ => builder.write_char(ch)
    }
  }
  builder.write_char('"')
  builder.to_string()
}
