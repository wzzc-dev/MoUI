///|
/// Incremental OpenUI Lang client.
///
/// The raw response is accumulated and reparsed after reconciliation, so a
/// late fence opener or marker can restart the prepared prefix safely. The
/// completed prefix is found with the same continuation rules as the batch
/// parser; everything after it is the pending tail and is closed implicitly
/// before parsing.
pub struct OpenUiStream {
  mut raw : String
  mut prepared : String
  mut cached : OpenUiProgram?
  mut finalized : OpenUiProgram?
  mut ended : Bool
  library : OpenUiLibrary
  state : OpenUiStateStore
}

///|
pub fn OpenUiStream::new(
  library~ : OpenUiLibrary? = None,
  state~ : OpenUiStateStore? = None,
) -> OpenUiStream {
  let library = match library {
    Some(value) => value
    None => OpenUiLibrary::default()
  }
  let state = match state {
    Some(value) => value
    None => OpenUiStateStore::new()
  }
  let empty = openui_parse_prepared("", library)
  {
    raw: "",
    prepared: "",
    cached: Some(empty),
    finalized: None,
    ended: false,
    library,
    state,
  }
}

///|
pub fn OpenUiStream::feed(self : OpenUiStream, chunk : String) -> Unit {
  if self.ended {
    self.raw = ""
    self.prepared = ""
    self.cached = None
    self.finalized = None
    self.ended = false
  }
  self.raw = self.raw + chunk
  self.prepared = openui_prepare_source(self.raw)
  self.cached = None
}

///|
pub fn OpenUiStream::program(self : OpenUiStream) -> OpenUiProgram {
  match self.finalized {
    Some(program) => program
    None =>
      match self.cached {
        Some(program) => program
        None => {
          let program = openui_stream_parse(self.prepared, self.library)
          self.cached = Some(program)
          program
        }
      }
  }
}

///|
/// Signal end of stream. The finalized program is always a batch parse of the
/// concatenated chunks, including final redefinitions and state declarations.
pub fn OpenUiStream::finish(self : OpenUiStream) -> OpenUiProgram {
  match self.finalized {
    Some(program) => program
    None => {
      let program = openui_parse(self.raw, self.library)
      self.finalized = Some(program)
      self.cached = Some(program)
      self.ended = true
      let _ = openui_evaluate_program(program, self.library, self.state)
      program
    }
  }
}

///|
pub fn OpenUiStream::incomplete(self : OpenUiStream) -> Bool {
  self.program().incomplete
}

///|
pub fn OpenUiStream::finished(self : OpenUiStream) -> Bool {
  self.ended
}

///|
pub fn OpenUiStream::source(self : OpenUiStream) -> String {
  self.prepared
}

///|
pub fn OpenUiStream::state(self : OpenUiStream) -> OpenUiStateStore {
  self.state
}

///|
/// Evaluate the current renderable program against the stream's state store.
/// Query and mutation descriptors stay empty until `finish`, so a host cannot
/// accidentally start side effects while the response is still arriving.
pub fn OpenUiStream::evaluation(self : OpenUiStream) -> OpenUiEvaluation {
  let program = self.program()
  let result = openui_evaluate_program(program, self.library, self.state)
  if self.ended {
    result
  } else {
    { ..result, queries: [], mutations: [], }
  }
}

///|
pub fn OpenUiStream::apply_action(
  self : OpenUiStream,
  action : OpenUiAction,
) -> Unit {
  self.state.apply_action(action)
}

///|
fn openui_parse_prepared(
  prepared : String,
  library : OpenUiLibrary,
) -> OpenUiProgram {
  openui_parse_prepared_text(prepared, library)
}

///|
fn openui_stream_parse(
  prepared : String,
  library : OpenUiLibrary,
) -> OpenUiProgram {
  let completed_end = openui_stream_completed_end(prepared)
  let completed = prepared.substring(start=0, end=completed_end)
  let pending = prepared.substring(start=completed_end)
  let closed = openui_close_pending(pending)
  let full = completed + closed.text
  let parsed = openui_parse_prepared_text(full, library)
  let kept : Array[OpenUiStatement] = []
  let completed_names : Array[String] = []
  for statement in parsed.statements {
    if statement.start < completed_end {
      completed_names.push(statement.name)
    }
  }
  for statement in parsed.statements {
    if statement.start < completed_end {
      kept.push(statement)
      continue
    }
    if closed.unfinished_ternary || openui_expr_has_unknown(statement.expr) {
      continue
    }
    if closed.did_close && completed_names.contains(statement.name) {
      continue
    }
    kept.push(statement)
  }
  let diagnostics : Array[OpenUiDiagnostic] = []
  for diagnostic in parsed.diagnostics {
    if diagnostic.code == "no-root" || diagnostic.code == "parse-failed" {
      continue
    }
    diagnostics.push(diagnostic)
  }
  let program = openui_make_program(
    statements=kept,
    diagnostics~,
    incomplete=openui_source_incomplete(prepared),
    source=prepared,
    library~,
  )
  let streaming_diagnostics : Array[OpenUiDiagnostic] = []
  for diagnostic in program.diagnostics {
    if diagnostic.code == "no-root" || diagnostic.code == "parse-failed" {
      continue
    }
    streaming_diagnostics.push(diagnostic)
  }
  { ..program, diagnostics: streaming_diagnostics, }
}

///|
priv struct OpenUiPendingClose {
  text : String
  did_close : Bool
  unfinished_ternary : Bool
}

///|
fn openui_close_pending(source : String) -> OpenUiPendingClose {
  let chars = source.to_array()
  let brackets : Array[Char] = []
  let mut in_double = false
  let mut in_single = false
  let mut escaped = false
  let mut ternary_depth = 0
  for ch in chars {
    if in_double || in_single {
      if escaped {
        escaped = false
      } else if ch == '\\' {
        escaped = true
      } else if (in_double && ch == '"') || (in_single && ch == '\'') {
        in_double = false
        in_single = false
      }
      continue
    }
    match ch {
      '"' => in_double = true
      '\'' => in_single = true
      '(' | '[' | '{' => brackets.push(ch)
      ')' | ']' | '}' =>
        if brackets.length() > 0 {
          let top = brackets[brackets.length() - 1]
          if openui_bracket_matches(top, ch) {
            ignore(brackets.pop())
          }
        }
      '?' => if brackets.length() == 0 { ternary_depth += 1 }
      ':' =>
        if brackets.length() == 0 && ternary_depth > 0 {
          ternary_depth -= 1
        }
      _ => ()
    }
  }
  let pieces : Array[String] = [source]
  let mut did_close = false
  if in_double || in_single {
    did_close = true
    if escaped {
      pieces.push("\\")
    }
    pieces.push(if in_double { "\"" } else { "'" })
  }
  if brackets.length() > 0 {
    did_close = true
  }
  let mut index = brackets.length() - 1
  while index >= 0 {
    pieces.push(openui_bracket_close(brackets[index]).to_string())
    index -= 1
  }
  { text: pieces.join(""), did_close, unfinished_ternary: ternary_depth > 0, }
}

///|
fn openui_bracket_matches(open : Char, close : Char) -> Bool {
  match open {
    '(' => close == ')'
    '[' => close == ']'
    '{' => close == '}'
    _ => false
  }
}

///|
fn openui_bracket_close(open : Char) -> Char {
  match open {
    '(' => ')'
    '[' => ']'
    '{' => '}'
    _ => '\u{0}'
  }
}

///|
/// Return the byte offset after the last newline that can end a statement.
fn openui_stream_completed_end(source : String) -> Int32 {
  let chars = source.to_array()
  let brackets : Array[Char] = []
  let mut in_double = false
  let mut in_single = false
  let mut escaped = false
  let mut ternary_depth = 0
  let mut completed_end = 0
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
      '(' | '[' | '{' => brackets.push(ch)
      ')' | ']' | '}' =>
        if brackets.length() > 0 {
          let top = brackets[brackets.length() - 1]
          if openui_bracket_matches(top, ch) {
            ignore(brackets.pop())
          }
        }
      '?' => if brackets.length() == 0 { ternary_depth += 1 }
      ':' =>
        if brackets.length() == 0 && ternary_depth > 0 {
          ternary_depth -= 1
        }
      '\n' =>
        if brackets.length() == 0 &&
          ternary_depth == 0 &&
          !openui_stream_next_line_starts_ternary(chars, index + 1) {
          completed_end = index + 1
        }
      _ => ()
    }
    index += 1
  }
  completed_end
}

///|
fn openui_stream_next_line_starts_ternary(
  chars : Array[Char],
  start : Int32,
) -> Bool {
  let mut index = start
  while index < chars.length() {
    let ch = chars[index]
    if ch == ' ' || ch == '\t' || ch == '\r' {
      index += 1
      continue
    }
    return ch == '?'
  }
  false
}

///|
fn openui_expr_has_unknown(expr : OpenUiExpr) -> Bool {
  match expr {
    OpenUiExpr::Unknown => true
    OpenUiExpr::Array(items) => items.any(item => openui_expr_has_unknown(item))
    OpenUiExpr::Object(fields) =>
      fields.any(pair => openui_expr_has_unknown(pair.1))
    OpenUiExpr::Unary(_, value) => openui_expr_has_unknown(value)
    OpenUiExpr::Binary(_, left, right) =>
      openui_expr_has_unknown(left) || openui_expr_has_unknown(right)
    OpenUiExpr::Ternary(cond, then_value, else_value) =>
      openui_expr_has_unknown(cond) ||
      openui_expr_has_unknown(then_value) ||
      openui_expr_has_unknown(else_value)
    OpenUiExpr::Member(base, _) => openui_expr_has_unknown(base)
    OpenUiExpr::Index(base, index) =>
      openui_expr_has_unknown(base) || openui_expr_has_unknown(index)
    OpenUiExpr::Call(call) => call.args.any(arg => openui_expr_has_unknown(arg))
    OpenUiExpr::Binding(_, value) => openui_expr_has_unknown(value)
    _ => false
  }
}
