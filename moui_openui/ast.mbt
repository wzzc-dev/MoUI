///|
pub(all) enum OpenUiCallKind {
  Component
  Function
}

///|
pub(all) struct OpenUiCall {
  name : String
  args : Array[OpenUiExpr]
  kind : OpenUiCallKind
}

///|
pub(all) enum OpenUiUnaryOp {
  Not
  Negate
}

///|
pub(all) enum OpenUiBinaryOp {
  Add
  Subtract
  Multiply
  Divide
  Modulo
  Equal
  NotEqual
  Greater
  Less
  GreaterEqual
  LessEqual
  And
  Or
}

///|
pub(all) enum OpenUiExpr {
  Null
  Bool(Bool)
  Number(Double)
  String(String)
  Ref(String)
  StateRef(String)
  Array(Array[OpenUiExpr])
  Object(Array[(String, OpenUiExpr)])
  Unary(OpenUiUnaryOp, OpenUiExpr)
  Binary(OpenUiBinaryOp, OpenUiExpr, OpenUiExpr)
  Ternary(OpenUiExpr, OpenUiExpr, OpenUiExpr)
  Member(OpenUiExpr, String)
  Index(OpenUiExpr, OpenUiExpr)
  Call(OpenUiCall)
  Binding(String, OpenUiExpr)
  Unknown
}

///|
pub(all) enum OpenUiStatementKind {
  Query
  Mutation
  State
  Value
}

///|
pub(all) struct OpenUiStatement {
  name : String
  is_state : Bool
  expr : OpenUiExpr
  kind : OpenUiStatementKind
  start : Int32
  end : Int32
  source : String
}

///|
pub(all) struct OpenUiProgram {
  statements : Array[OpenUiStatement]
  diagnostics : Array[OpenUiDiagnostic]
  entry : String?
  entry_is_fallback : Bool
  unresolved : Array[String]
  orphans : Array[String]
  incomplete : Bool
  source : String
  library : OpenUiLibrary
}

///|
pub fn OpenUiExpr::is_component_call(self : OpenUiExpr) -> Bool {
  match self {
    OpenUiExpr::Call(call) => call.kind is OpenUiCallKind::Component
    _ => false
  }
}

///|
pub fn OpenUiExpr::as_call(self : OpenUiExpr) -> OpenUiCall? {
  match self {
    OpenUiExpr::Call(call) => Some(call)
    _ => None
  }
}

///|
pub fn OpenUiExpr::refs(self : OpenUiExpr) -> Array[String] {
  let refs : Array[String] = []
  openui_collect_refs(self, refs)
  refs
}

///|
fn openui_collect_refs(expr : OpenUiExpr, out : Array[String]) -> Unit {
  match expr {
    OpenUiExpr::Ref(name) => out.push(name)
    OpenUiExpr::Array(items) =>
      for item in items {
        openui_collect_refs(item, out)
      }
    OpenUiExpr::Object(fields) =>
      for pair in fields {
        openui_collect_refs(pair.1, out)
      }
    OpenUiExpr::Unary(_, value) => openui_collect_refs(value, out)
    OpenUiExpr::Binary(_, left, right) => {
      openui_collect_refs(left, out)
      openui_collect_refs(right, out)
    }
    OpenUiExpr::Ternary(cond, then_value, else_value) => {
      openui_collect_refs(cond, out)
      openui_collect_refs(then_value, out)
      openui_collect_refs(else_value, out)
    }
    OpenUiExpr::Member(base, _) => openui_collect_refs(base, out)
    OpenUiExpr::Index(base, index) => {
      openui_collect_refs(base, out)
      openui_collect_refs(index, out)
    }
    OpenUiExpr::Call(call) =>
      for arg in call.args {
        openui_collect_refs(arg, out)
      }
    OpenUiExpr::Binding(_, value) => openui_collect_refs(value, out)
    _ => ()
  }
}
