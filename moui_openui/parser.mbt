///|
priv struct OpenUiParser {
  source : String
  tokens : Array[OpenUiToken]
  mut index : Int32
  diagnostics : Array[OpenUiDiagnostic]
}

///|
fn openui_parser_new(source : String) -> OpenUiParser {
  { source, tokens: openui_lex(source), index: 0, diagnostics: [], }
}

///|
fn openui_current(parser : OpenUiParser) -> OpenUiToken {
  if parser.index < parser.tokens.length() {
    parser.tokens[parser.index]
  } else {
    parser.tokens[parser.tokens.length() - 1]
  }
}

///|
fn openui_peek(parser : OpenUiParser, offset : Int32) -> OpenUiToken {
  let index = parser.index + offset
  if index >= 0 && index < parser.tokens.length() {
    parser.tokens[index]
  } else {
    parser.tokens[parser.tokens.length() - 1]
  }
}

///|
fn openui_advance(parser : OpenUiParser) -> Unit {
  if parser.index < parser.tokens.length() - 1 {
    parser.index += 1
  }
}

///|
fn openui_skip_newlines(parser : OpenUiParser) -> Unit {
  while openui_current(parser).kind is OpenUiTokenKind::Newline {
    openui_advance(parser)
  }
}

///|
fn openui_skip_newlines_if_deep(parser : OpenUiParser, deep : Bool) -> Unit {
  if deep {
    openui_skip_newlines(parser)
  }
}

///|
fn openui_token_is_op(token : OpenUiToken, op : OpenUiOp) -> Bool {
  match token.kind {
    OpenUiTokenKind::Op(value) => value == op
    _ => false
  }
}

///|
fn openui_token_is_punct(token : OpenUiToken, kind : OpenUiTokenKind) -> Bool {
  match token.kind {
    OpenUiTokenKind::LParen => kind is OpenUiTokenKind::LParen
    OpenUiTokenKind::RParen => kind is OpenUiTokenKind::RParen
    OpenUiTokenKind::LBracket => kind is OpenUiTokenKind::LBracket
    OpenUiTokenKind::RBracket => kind is OpenUiTokenKind::RBracket
    OpenUiTokenKind::LBrace => kind is OpenUiTokenKind::LBrace
    OpenUiTokenKind::RBrace => kind is OpenUiTokenKind::RBrace
    OpenUiTokenKind::Comma => kind is OpenUiTokenKind::Comma
    OpenUiTokenKind::Dot => kind is OpenUiTokenKind::Dot
    OpenUiTokenKind::Question => kind is OpenUiTokenKind::Question
    OpenUiTokenKind::Colon => kind is OpenUiTokenKind::Colon
    _ => false
  }
}

///|
fn openui_parse(source : String, library : OpenUiLibrary) -> OpenUiProgram {
  let prepared = openui_prepare_source(source)
  openui_parse_prepared_text(prepared, library)
}

///|
fn openui_parse_prepared_text(
  prepared : String,
  library : OpenUiLibrary,
) -> OpenUiProgram {
  let parser = openui_parser_new(prepared)
  let statements : Array[OpenUiStatement] = []
  while !(openui_current(parser).kind is OpenUiTokenKind::Eof) {
    if openui_current(parser).kind is OpenUiTokenKind::Newline {
      openui_advance(parser)
      continue
    }
    let statement = openui_parse_statement(parser)
    match statement {
      Some(value) => statements.push(value)
      None => openui_skip_to_newline(parser)
    }
  }
  let diagnostics = parser.diagnostics
  let incomplete = openui_source_incomplete(prepared)
  openui_make_program(
    statements~,
    diagnostics~,
    incomplete~,
    source=prepared,
    library~,
  )
}

///|
fn openui_skip_to_newline(parser : OpenUiParser) -> Unit {
  while !(openui_current(parser).kind is OpenUiTokenKind::Newline) &&
        !(openui_current(parser).kind is OpenUiTokenKind::Eof) {
    openui_advance(parser)
  }
  if openui_current(parser).kind is OpenUiTokenKind::Newline {
    openui_advance(parser)
  }
}

///|
fn openui_parse_statement(parser : OpenUiParser) -> OpenUiStatement? {
  let first = openui_current(parser)
  let (name, is_state) = match first.kind {
    OpenUiTokenKind::Ident(value) => (value, false)
    OpenUiTokenKind::State(value) => ("$" + value, true)
    _ => return None
  }
  let equals = openui_peek(parser, 1)
  if !openui_token_is_op(equals, OpenUiOp::Assign) {
    return None
  }
  let start = first.start
  openui_advance(parser)
  openui_advance(parser)
  if openui_current(parser).kind is OpenUiTokenKind::Newline ||
    openui_current(parser).kind is OpenUiTokenKind::Eof {
    return None
  }
  let expr = openui_parse_expression(parser, true)
  if expr is OpenUiExpr::Unknown {
    return None
  }
  let end_token = if parser.index > 0 {
    parser.tokens[parser.index - 1]
  } else {
    first
  }
  let end = end_token.end
  if openui_current(parser).kind is OpenUiTokenKind::Newline {
    openui_advance(parser)
  }
  let kind = if is_query_expr(expr) {
    OpenUiStatementKind::Query
  } else if is_mutation_expr(expr) {
    OpenUiStatementKind::Mutation
  } else if is_state {
    OpenUiStatementKind::State
  } else {
    OpenUiStatementKind::Value
  }
  Some({
    name,
    is_state,
    expr,
    kind,
    start,
    end,
    source: parser.source.substring(start~, end~),
  })
}

///|
fn is_query_expr(expr : OpenUiExpr) -> Bool {
  match expr {
    OpenUiExpr::Call(call) =>
      call.kind is OpenUiCallKind::Component && call.name == "Query"
    _ => false
  }
}

///|
fn is_mutation_expr(expr : OpenUiExpr) -> Bool {
  match expr {
    OpenUiExpr::Call(call) =>
      call.kind is OpenUiCallKind::Component && call.name == "Mutation"
    _ => false
  }
}

///|
fn openui_parse_expression(
  parser : OpenUiParser,
  stop_at_newline : Bool,
) -> OpenUiExpr {
  openui_parse_ternary(parser, stop_at_newline)
}

///|
fn openui_parse_ternary(
  parser : OpenUiParser,
  stop_at_newline : Bool,
) -> OpenUiExpr {
  let condition = openui_parse_binary(parser, stop_at_newline, 0)
  if stop_at_newline {
    let mut look = 0
    while openui_peek(parser, look).kind is OpenUiTokenKind::Newline {
      look += 1
    }
    if openui_peek(parser, look).kind is OpenUiTokenKind::Question {
      openui_skip_newlines(parser)
    } else {
      return condition
    }
  } else {
    openui_skip_newlines(parser)
  }
  if !(openui_current(parser).kind is OpenUiTokenKind::Question) {
    return condition
  }
  openui_advance(parser)
  openui_skip_newlines(parser)
  let then_value = openui_parse_ternary(parser, true)
  openui_skip_newlines(parser)
  if openui_current(parser).kind is OpenUiTokenKind::Colon {
    openui_advance(parser)
    openui_skip_newlines(parser)
    let else_value = openui_parse_ternary(parser, stop_at_newline)
    OpenUiExpr::Ternary(condition, then_value, else_value)
  } else {
    condition
  }
}

///|
fn openui_parse_binary(
  parser : OpenUiParser,
  stop_at_newline : Bool,
  level : Int32,
) -> OpenUiExpr {
  if level > 7 {
    return openui_parse_unary(parser, stop_at_newline)
  }
  let mut left = openui_parse_binary(parser, stop_at_newline, level + 1)
  while true {
    if stop_at_newline &&
      openui_current(parser).kind is OpenUiTokenKind::Newline {
      break
    }
    openui_skip_newlines_if_deep(parser, !stop_at_newline)
    let token = openui_current(parser)
    let op = match level {
      0 =>
        if openui_token_is_op(token, OpenUiOp::Or) {
          Some(OpenUiBinaryOp::Or)
        } else {
          None
        }
      1 =>
        if openui_token_is_op(token, OpenUiOp::And) {
          Some(OpenUiBinaryOp::And)
        } else {
          None
        }
      2 =>
        if openui_token_is_op(token, OpenUiOp::Eq) {
          Some(OpenUiBinaryOp::Equal)
        } else if openui_token_is_op(token, OpenUiOp::Ne) {
          Some(OpenUiBinaryOp::NotEqual)
        } else {
          None
        }
      3 =>
        if openui_token_is_op(token, OpenUiOp::Gt) {
          Some(OpenUiBinaryOp::Greater)
        } else if openui_token_is_op(token, OpenUiOp::Lt) {
          Some(OpenUiBinaryOp::Less)
        } else if openui_token_is_op(token, OpenUiOp::Ge) {
          Some(OpenUiBinaryOp::GreaterEqual)
        } else if openui_token_is_op(token, OpenUiOp::Le) {
          Some(OpenUiBinaryOp::LessEqual)
        } else {
          None
        }
      4 =>
        if openui_token_is_op(token, OpenUiOp::Plus) {
          Some(OpenUiBinaryOp::Add)
        } else if openui_token_is_op(token, OpenUiOp::Minus) {
          Some(OpenUiBinaryOp::Subtract)
        } else {
          None
        }
      5 =>
        if openui_token_is_op(token, OpenUiOp::Star) {
          Some(OpenUiBinaryOp::Multiply)
        } else if openui_token_is_op(token, OpenUiOp::Slash) {
          Some(OpenUiBinaryOp::Divide)
        } else if openui_token_is_op(token, OpenUiOp::Percent) {
          Some(OpenUiBinaryOp::Modulo)
        } else {
          None
        }
      6 =>
        if openui_token_is_op(token, OpenUiOp::Star) {
          Some(OpenUiBinaryOp::Multiply)
        } else if openui_token_is_op(token, OpenUiOp::Slash) {
          Some(OpenUiBinaryOp::Divide)
        } else if openui_token_is_op(token, OpenUiOp::Percent) {
          Some(OpenUiBinaryOp::Modulo)
        } else {
          None
        }
      _ => None
    }
    match op {
      Some(value) => {
        openui_advance(parser)
        openui_skip_newlines(parser)
        let right = openui_parse_binary(parser, stop_at_newline, level + 1)
        left = OpenUiExpr::Binary(value, left, right)
      }
      None => break
    }
  }
  left
}

///|
fn openui_parse_unary(
  parser : OpenUiParser,
  stop_at_newline : Bool,
) -> OpenUiExpr {
  let token = openui_current(parser)
  if openui_token_is_op(token, OpenUiOp::Not) {
    openui_advance(parser)
    OpenUiExpr::Unary(
      OpenUiUnaryOp::Not,
      openui_parse_unary(parser, stop_at_newline),
    )
  } else if openui_token_is_op(token, OpenUiOp::Minus) {
    openui_advance(parser)
    OpenUiExpr::Unary(
      OpenUiUnaryOp::Negate,
      openui_parse_unary(parser, stop_at_newline),
    )
  } else {
    openui_parse_postfix(parser, stop_at_newline)
  }
}

///|
fn openui_parse_postfix(
  parser : OpenUiParser,
  stop_at_newline : Bool,
) -> OpenUiExpr {
  let mut value = openui_parse_primary(parser, stop_at_newline)
  while true {
    if stop_at_newline &&
      openui_current(parser).kind is OpenUiTokenKind::Newline {
      break
    }
    let token = openui_current(parser)
    if token.kind is OpenUiTokenKind::Dot {
      openui_advance(parser)
      let field = openui_parse_field(parser)
      value = OpenUiExpr::Member(value, field)
    } else if token.kind is OpenUiTokenKind::LBracket {
      openui_advance(parser)
      openui_skip_newlines(parser)
      let index = openui_parse_expression(parser, false)
      openui_skip_newlines(parser)
      if openui_current(parser).kind is OpenUiTokenKind::RBracket {
        openui_advance(parser)
      }
      value = OpenUiExpr::Index(value, index)
    } else {
      break
    }
  }
  value
}

///|
fn openui_parse_field(parser : OpenUiParser) -> String {
  let token = openui_current(parser)
  let first = openui_parse_key(parser)
  if token.kind is OpenUiTokenKind::NumberLit &&
    openui_current(parser).kind is OpenUiTokenKind::Dot {
    let after_dot = openui_peek(parser, 1)
    if after_dot.kind is OpenUiTokenKind::NumberLit {
      openui_advance(parser)
      let second = openui_parse_key(parser)
      return first + "." + second
    }
  }
  first
}

///|
fn openui_parse_key(parser : OpenUiParser) -> String {
  let token = openui_current(parser)
  let key = match token.kind {
    OpenUiTokenKind::Ident(value) => value
    OpenUiTokenKind::State(value) => value
    OpenUiTokenKind::StringLit(value) => value
    OpenUiTokenKind::NumberLit(_) => openui_token_text(parser.source, token)
    _ => "?"
  }
  if !(token.kind is OpenUiTokenKind::Eof) {
    openui_advance(parser)
  }
  key
}

///|
fn openui_parse_primary(
  parser : OpenUiParser,
  stop_at_newline : Bool,
) -> OpenUiExpr {
  let token = openui_current(parser)
  match token.kind {
    OpenUiTokenKind::NumberLit(value) => {
      openui_advance(parser)
      OpenUiExpr::Number(value)
    }
    OpenUiTokenKind::StringLit(value) => {
      openui_advance(parser)
      OpenUiExpr::String(value)
    }
    OpenUiTokenKind::BoolLit(value) => {
      openui_advance(parser)
      OpenUiExpr::Bool(value)
    }
    OpenUiTokenKind::NullLit => {
      openui_advance(parser)
      OpenUiExpr::Null
    }
    OpenUiTokenKind::State(value) => {
      openui_advance(parser)
      if openui_current(parser).kind is OpenUiTokenKind::Op(OpenUiOp::Assign) {
        openui_advance(parser)
        let bound = openui_parse_expression(parser, stop_at_newline)
        OpenUiExpr::Binding("$" + value, bound)
      } else {
        OpenUiExpr::StateRef("$" + value)
      }
    }
    OpenUiTokenKind::Function(value) => {
      openui_advance(parser)
      if openui_current(parser).kind is OpenUiTokenKind::LParen {
        let args = openui_parse_arguments(parser)
        OpenUiExpr::Call({ name: value, args, kind: OpenUiCallKind::Function, })
      } else {
        OpenUiExpr::Ref(value)
      }
    }
    OpenUiTokenKind::Ident(value) => {
      openui_advance(parser)
      if openui_current(parser).kind is OpenUiTokenKind::LParen {
        let args = openui_parse_arguments(parser)
        if openui_is_component_call_name(value) {
          OpenUiExpr::Call({
            name: value,
            args,
            kind: OpenUiCallKind::Component,
          })
        } else {
          OpenUiExpr::Ref(value)
        }
      } else {
        OpenUiExpr::Ref(value)
      }
    }
    OpenUiTokenKind::LParen => {
      openui_advance(parser)
      openui_skip_newlines(parser)
      let value = openui_parse_expression(parser, false)
      openui_skip_newlines(parser)
      if openui_current(parser).kind is OpenUiTokenKind::RParen {
        openui_advance(parser)
      }
      value
    }
    OpenUiTokenKind::LBracket => {
      openui_advance(parser)
      OpenUiExpr::Array(openui_parse_arguments(parser))
    }
    OpenUiTokenKind::LBrace => openui_parse_object(parser)
    _ => {
      openui_advance(parser)
      OpenUiExpr::Unknown
    }
  }
}

///|
fn openui_is_component_call_name(name : String) -> Bool {
  if name == "Action" || name == "Query" || name == "Mutation" {
    return true
  }
  if openui_is_reserved_function_name(name) || name.length() == 0 {
    return false
  }
  let first = name.get_char(0).unwrap_or('\u{0}')
  first >= 'A' && first <= 'Z'
}

///|
fn openui_is_reserved_function_name(name : String) -> Bool {
  match name {
    "Count"
    | "First"
    | "Last"
    | "Sum"
    | "Avg"
    | "Min"
    | "Max"
    | "Filter"
    | "Sort"
    | "Round"
    | "Abs"
    | "Floor"
    | "Ceil"
    | "Each"
    | "Set"
    | "Reset"
    | "Run"
    | "ToAssistant"
    | "OpenUrl"
    | "CopyToClipboard" => true
    _ => false
  }
}

///|
fn openui_parse_arguments(parser : OpenUiParser) -> Array[OpenUiExpr] {
  let args : Array[OpenUiExpr] = []
  let closing = if openui_current(parser).kind is OpenUiTokenKind::LParen {
    OpenUiTokenKind::RParen
  } else {
    OpenUiTokenKind::RBracket
  }
  if openui_current(parser).kind is OpenUiTokenKind::LParen {
    openui_advance(parser)
  }
  while true {
    openui_skip_newlines(parser)
    let token = openui_current(parser)
    if token.kind is OpenUiTokenKind::Eof {
      break
    }
    if openui_token_is_punct(token, closing) {
      openui_advance(parser)
      break
    }
    if token.kind is OpenUiTokenKind::Comma {
      openui_advance(parser)
      continue
    }
    let before = parser.index
    let value = openui_parse_expression(parser, false)
    if parser.index == before {
      openui_advance(parser)
      break
    }
    args.push(value)
    openui_skip_newlines(parser)
    if openui_current(parser).kind is OpenUiTokenKind::Comma {
      openui_advance(parser)
    }
  }
  args
}

///|
fn openui_current_is_closing(
  parser : OpenUiParser,
  closing : OpenUiTokenKind,
) -> Bool {
  openui_token_is_punct(openui_current(parser), closing)
}

///|
fn openui_parse_object(parser : OpenUiParser) -> OpenUiExpr {
  openui_advance(parser)
  let fields : Array[(String, OpenUiExpr)] = []
  let mut count = 0
  while true {
    openui_skip_newlines(parser)
    let token = openui_current(parser)
    if token.kind is OpenUiTokenKind::Eof {
      break
    }
    if token.kind is OpenUiTokenKind::RBrace {
      openui_advance(parser)
      break
    }
    if token.kind is OpenUiTokenKind::Comma {
      openui_advance(parser)
      continue
    }
    let key = openui_parse_key(parser)
    openui_skip_newlines(parser)
    let value = if openui_current(parser).kind is OpenUiTokenKind::Colon {
      openui_advance(parser)
      openui_skip_newlines(parser)
      openui_parse_expression(parser, false)
    } else {
      OpenUiExpr::Null
    }
    fields.push((key, value))
    count += 1
    openui_skip_newlines(parser)
    if openui_current(parser).kind is OpenUiTokenKind::Comma {
      openui_advance(parser)
    }
    if count > 4096 {
      break
    }
  }
  OpenUiExpr::Object(fields)
}

///|
pub fn parse(source : String) -> OpenUiProgram {
  openui_parse(source, OpenUiLibrary::default())
}

///|
pub fn parse_with_library(
  source : String,
  library : OpenUiLibrary,
) -> OpenUiProgram {
  openui_parse(source, library)
}

///|
pub fn OpenUiProgram::statements(
  self : OpenUiProgram,
) -> Array[OpenUiStatement] {
  self.statements
}

///|
pub fn OpenUiProgram::diagnostics(
  self : OpenUiProgram,
) -> Array[OpenUiDiagnostic] {
  self.diagnostics
}

///|
pub fn OpenUiProgram::entry(self : OpenUiProgram) -> String? {
  self.entry
}

///|
pub fn OpenUiProgram::unresolved(self : OpenUiProgram) -> Array[String] {
  self.unresolved
}

///|
pub fn OpenUiProgram::orphans(self : OpenUiProgram) -> Array[String] {
  self.orphans
}

///|
pub fn OpenUiProgram::incomplete(self : OpenUiProgram) -> Bool {
  self.incomplete
}

///|
pub fn OpenUiProgram::source(self : OpenUiProgram) -> String {
  self.source
}

///|
fn openui_find_statement(
  statements : Array[OpenUiStatement],
  name : String,
) -> OpenUiStatement? {
  let mut found : OpenUiStatement? = None
  for statement in statements {
    if statement.name == name {
      found = Some(statement)
    }
  }
  found
}

///|
fn openui_first_root_call(
  statements : Array[OpenUiStatement],
  root : String?,
) -> OpenUiStatement? {
  match root {
    None => None
    Some(root_name) => {
      for statement in statements {
        if statement.kind is OpenUiStatementKind::Value {
          match statement.expr {
            OpenUiExpr::Call(call) =>
              if call.kind is OpenUiCallKind::Component &&
                call.name == root_name {
                return Some(statement)
              }
            _ => ()
          }
        }
      }
      None
    }
  }
}

///|
fn openui_collect_reachable(
  statements : Array[OpenUiStatement],
  start : String,
) -> Array[String] {
  let reachable : Array[String] = []
  let queue : Array[String] = [start]
  while queue.length() > 0 {
    let name = match queue.pop() {
      Some(value) => value
      None => break
    }
    if reachable.contains(name) {
      continue
    }
    reachable.push(name)
    match openui_find_statement(statements, name) {
      Some(statement) =>
        for reference in statement.expr.refs() {
          if !reachable.contains(reference) {
            queue.push(reference)
          }
        }
      None => ()
    }
  }
  reachable
}

///|
fn openui_make_program(
  statements~ : Array[OpenUiStatement],
  diagnostics~ : Array[OpenUiDiagnostic],
  incomplete~ : Bool,
  source~ : String,
  library~ : OpenUiLibrary,
) -> OpenUiProgram {
  let diagnostics = diagnostics
  let names : Map[String, Bool] = Map([])
  for statement in statements {
    names.set(statement.name, true)
  }
  let unresolved : Array[String] = []
  for statement in statements {
    for reference in statement.expr.refs() {
      if !names.get(reference).unwrap_or(false) &&
        !unresolved.contains(reference) {
        unresolved.push(reference)
      }
    }
  }
  let root_statement = openui_find_statement(statements, "root")
  let fallback = if root_statement is None {
    openui_first_root_call(statements, library.root)
  } else {
    None
  }
  let entry = match root_statement {
    Some(statement) => Some(statement.name)
    None =>
      match fallback {
        Some(statement) => Some(statement.name)
        None => None
      }
  }
  let entry_is_fallback = root_statement is None && fallback is Some(_)
  if source.trim() != "" && statements.length() == 0 {
    diagnostics.push(
      OpenUiDiagnostic::new(
        code="parse-failed",
        message="The response has text but yields no statements.",
        severity=OpenUiSeverity::Fatal,
      ),
    )
  } else if entry is None && source.trim() != "" {
    diagnostics.push(
      OpenUiDiagnostic::new(
        code="no-root",
        message="No OpenUI entry statement was found.",
        severity=OpenUiSeverity::Fatal,
      ),
    )
  } else if entry_is_fallback {
    diagnostics.push(
      OpenUiDiagnostic::new(
        code="no-root",
        message="No root statement was found; rendering the library root fallback.",
        severity=OpenUiSeverity::Warning,
      ),
    )
  }
  let orphans : Array[String] = []
  match entry {
    Some(entry_name) => {
      let reachable = openui_collect_reachable(statements, entry_name)
      for statement in statements {
        if statement.kind is OpenUiStatementKind::Value &&
          !reachable.contains(statement.name) {
          orphans.push(statement.name)
        }
      }
    }
    None => ()
  }
  {
    statements,
    diagnostics,
    entry,
    entry_is_fallback,
    unresolved,
    orphans,
    incomplete,
    source,
    library,
  }
}

///|
pub fn openui_source_incomplete(source : String) -> Bool {
  let mut bracket_depth = 0
  let mut in_double = false
  let mut in_single = false
  let mut escaped = false
  let chars = source.to_array()
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if in_double || in_single {
      if escaped {
        escaped = false
      } else if ch == '\\' {
        escaped = true
      } else if (in_double && ch == '"') || (in_single && ch == '\'') {
        in_double = false
        in_single = false
      }
      index += 1
      continue
    }
    match ch {
      '"' => in_double = true
      '\'' => in_single = true
      '(' | '[' | '{' => bracket_depth += 1
      ')' | ']' | '}' => if bracket_depth > 0 { bracket_depth -= 1 }
      _ => ()
    }
    index += 1
  }
  in_double || in_single || bracket_depth > 0
}
