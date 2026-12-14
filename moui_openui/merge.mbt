///|
/// Parse a current source text and merge a complete edit-mode reply into it.
/// The reply may be prose plus an `openui` fenced patch; only the fenced
/// statements are merged. Call this after the reply has finished streaming.
pub fn merge(source : String, patch : String) -> OpenUiProgram {
  merge_with_library(source, patch, OpenUiLibrary::default())
}

///|
/// Parse a current source text and merge a complete edit-mode reply with an
/// explicit LibrarySpec.
pub fn merge_with_library(
  source : String,
  patch : String,
  library : OpenUiLibrary,
) -> OpenUiProgram {
  let program = openui_parse(source, library)
  program.merge(patch, library=Some(library))
}

///|
/// Merge a complete edit-mode patch into this program.
///
/// Patch statements replace an existing name in place and new names append.
/// `name = null` deletes a statement; when the merged program still has a
/// `root`, unreachable statements are garbage-collected. State declarations
/// and `$`-named statements are always kept; query and mutation argument
/// values stay reachable. An incomplete patch (an open bracket or string) is
/// ignored in full instead of half-merging.
pub fn OpenUiProgram::merge(
  self : OpenUiProgram,
  patch : String,
  library~ : OpenUiLibrary? = None,
) -> OpenUiProgram {
  let library = match library {
    Some(value) => value
    None => OpenUiLibrary::default()
  }
  let prepared_patch = openui_prepare_source(patch)
  if openui_source_incomplete(prepared_patch) {
    return self
  }
  let patch_program = openui_parse_prepared_text(prepared_patch, library)
  if patch_program.statements.length() == 0 {
    return self
  }
  let merged : Array[OpenUiStatement] = []
  for statement in self.statements {
    openui_merge_replace_or_append(merged, statement)
  }
  for statement in patch_program.statements {
    if statement.expr is OpenUiExpr::Null {
      openui_merge_remove_name(merged, statement.name)
    } else {
      openui_merge_replace_or_append(merged, statement)
    }
  }
  if openui_merge_index(merged, "root") is Some(_) {
    openui_merge_gc(merged)
  }
  let source = openui_serialize_statements(merged)
  openui_parse_prepared_text(source, library)
}

///|
fn openui_merge_index(
  statements : Array[OpenUiStatement],
  name : String,
) -> Int32? {
  let mut index = 0
  while index < statements.length() {
    if statements[index].name == name {
      return Some(index)
    }
    index += 1
  }
  None
}

///|
fn openui_merge_remove_name(
  statements : Array[OpenUiStatement],
  name : String,
) -> Unit {
  let mut index = 0
  while index < statements.length() {
    if statements[index].name == name {
      ignore(statements.remove(index))
      return
    }
    index += 1
  }
}

///|
/// A duplicate name replaces the first occurrence in place, so the last
/// definition wins without changing the statement order.
fn openui_merge_replace_or_append(
  statements : Array[OpenUiStatement],
  statement : OpenUiStatement,
) -> Unit {
  match openui_merge_index(statements, statement.name) {
    Some(index) => statements[index] = statement
    None => statements.push(statement)
  }
}

///|
fn openui_merge_gc(statements : Array[OpenUiStatement]) -> Unit {
  let reachable : Array[String] = []
  let queue : Array[String] = ["root"]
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
  let kept : Array[OpenUiStatement] = []
  for statement in statements {
    let keep = statement.is_state ||
      statement.name.has_prefix("$") ||
      reachable.contains(statement.name)
    if keep {
      kept.push(statement)
    }
  }
  statements.clear()
  for statement in kept {
    statements.push(statement)
  }
}
