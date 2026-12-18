///|
using @support {
  type SupportError,
  fail,
  object_at,
  parse_tool_cli,
  read_text,
  string_at,
  write_text,
}

///|
struct IconSource {
  version : String
  set : String
  names : Array[String]
  icons : Map[String, String]
}

///|
struct NumberMatch {
  start : Int32
  end : Int32
}

///|
fn usage() -> String {
  (
    #|Usage: tools/moui/generate_icon_set [--repo-root PATH] [--check]
    #|
    #|Generates moui/views/icon/lucide.generated.mbt from
    #|resource/icons/lucide.json. `--check` compares the generated table with
    #|the committed file instead of writing it.
    #|
  )
}

///|
/// The generic JSON parser does not preserve object insertion order, so the
/// vendored pretty-printed `icons` block is read line by line: one
/// `"name": "path"` pair per line. Compact or nested layouts fail closed
/// because the key count no longer matches the parsed object.
fn source_icon_names(text : String) -> Result[Array[String], String] {
  let names : Array[String] = []
  let mut inside = false
  for line in text.split("\n") {
    let trimmed = line.trim()
    if !inside {
      inside = trimmed.has_prefix("\"icons\"") && trimmed.contains("{")
      continue
    }
    if trimmed == "}" {
      return Ok(names)
    }
    if trimmed.has_prefix("\"") {
      let rest = trimmed[1:].to_owned()
      let end = match rest.find("\"") {
        Some(value) => value
        None => return Err("icons must be a JSON object")
      }
      names.push(rest[:end].to_owned())
    }
  }
  Err("icons must be a JSON object")
}

///|
fn parse_icon_source(text : String) -> IconSource raise SupportError {
  let root = @json.parse(text) catch {
    _ => fail("resource/icons/lucide.json contains invalid JSON")
  }
  let fields = object_at(Some(root), "resource/icons/lucide.json")
  let set = string_at(fields.get("set"), "set")
  let license = string_at(fields.get("license"), "license")
  let version = string_at(fields.get("version"), "version")
  if set != "lucide" || license != "ISC" {
    fail("expected a Lucide/ISC source, got " + set + "/" + license)
  }
  let icon_fields = match fields.get("icons") {
    Some(Json::Object(value)) => value
    None => Map([])
    _ => fail("icons must be a JSON object")
  }
  let source_names = match source_icon_names(text) {
    Ok(value) => value
    Err(_) =>
      if icon_fields.is_empty() {
        []
      } else {
        fail("icons must be a JSON object")
      }
  }
  let names : Array[String] = []
  let seen : Set[String] = Set([])
  for name in source_names {
    if seen.contains(name) {
      continue
    }
    if !icon_fields.contains(name) {
      fail("icons must be a JSON object")
    }
    seen.insert(name)
    names.push(name)
  }
  if names.length() != icon_fields.length() {
    fail("icons must be a JSON object")
  }
  if names.is_empty() {
    fail("source has no icons")
  }
  let icons : Map[String, String] = Map([])
  for name in names {
    let d = string_at(icon_fields.get(name), "icons." + name) catch {
      SupportError::Invalid(_) => fail("invalid path data for " + name)
    }
    if d == "" || d.contains("\"") || d.contains("\\") || d.contains("\n") {
      fail("invalid path data for " + name)
    }
    icons[name] = d
  }
  { version, set, names, icons, }
}

///|
fn is_ascii_digit(value : UInt16) -> Bool {
  value >= 48 && value <= 57
}

///|
let lucide_command_chars : Set[Char] = Set([
  'M', 'm', 'L', 'l', 'H', 'h', 'V', 'v', 'C', 'c', 'S', 's', 'Q', 'q', 'T', 't',
  'A', 'a', 'Z', 'z',
])

///|
let js_whitespace_chars : Set[Char] = Set([
  ' ', '\t', '\n', '\r', '\u{000b}', '\u{000c}', '\u{00a0}', '\u{1680}', '\u{2028}',
  '\u{2029}', '\u{202f}', '\u{205f}', '\u{3000}', '\u{feff}',
])

///|
fn is_command_char(value : UInt16) -> Bool {
  lucide_command_chars.contains(value.unsafe_to_char())
}

///|
fn is_js_whitespace(ch : Char) -> Bool {
  js_whitespace_chars.contains(ch) || (ch >= '\u{2000}' && ch <= '\u{200a}')
}

///|
/// Match the JavaScript number grammar used by the Lucide normalizer:
/// `[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?`.
fn match_number_at(text : StringView, start : Int32) -> Int32? {
  let length = text.length()
  let mut index = start
  if index < length &&
    (text[index].unsafe_to_char() == '+' || text[index].unsafe_to_char() == '-') {
    index += 1
  }
  let digits_start = index
  while index < length && is_ascii_digit(text[index]) {
    index += 1
  }
  let digits = index - digits_start
  let mut fraction = false
  if index < length && text[index].unsafe_to_char() == '.' {
    let mut after = index + 1
    while after < length && is_ascii_digit(text[after]) {
      after += 1
    }
    if after > index + 1 {
      fraction = true
      index = after
    } else if digits > 0 {
      index += 1
    }
  }
  if digits == 0 && !fraction {
    return None
  }
  if index < length &&
    (text[index].unsafe_to_char() == 'e' || text[index].unsafe_to_char() == 'E') {
    let mut exponent = index + 1
    if exponent < length &&
      (
        text[exponent].unsafe_to_char() == '+' ||
        text[exponent].unsafe_to_char() == '-'
      ) {
      exponent += 1
    }
    let exponent_digits = exponent
    while exponent < length && is_ascii_digit(text[exponent]) {
      exponent += 1
    }
    if exponent > exponent_digits {
      index = exponent
    }
  }
  Some(index)
}

///|
fn number_matches(text : StringView) -> Array[NumberMatch] {
  let matches : Array[NumberMatch] = []
  let mut index = 0
  while index < text.length() {
    match match_number_at(text, index) {
      Some(end) => {
        matches.push({ start: index, end, })
        index = end
      }
      None => index += 1
    }
  }
  matches
}

///|
fn has_only_separators(text : StringView, matches : Array[NumberMatch]) -> Bool {
  let mut index = 0
  for entry in matches {
    while index < entry.start {
      let ch = text[index].unsafe_to_char()
      if ch != ',' && !is_js_whitespace(ch) {
        return false
      }
      index += 1
    }
    index = entry.end
  }
  while index < text.length() {
    let ch = text[index].unsafe_to_char()
    if ch != ',' && !is_js_whitespace(ch) {
      return false
    }
    index += 1
  }
  true
}

///|
fn normalize_lucide_path(name : String, d : String) -> Result[String, String] {
  let commands : Array[Int32] = []
  let mut index = 0
  while index < d.length() {
    if is_command_char(d[index]) {
      commands.push(index)
    }
    index += 1
  }
  let result = StringBuilder()
  let mut cursor = 0
  let mut command_index = 0
  while command_index < commands.length() {
    let start = commands[command_index]
    if d[start].unsafe_to_char() == 'm' {
      let end = if command_index + 1 < commands.length() {
        commands[command_index + 1]
      } else {
        d.length()
      }
      let body = d[start + 1:end]
      let matches = number_matches(body)
      if !has_only_separators(body, matches) ||
        matches.length() < 2 ||
        matches.length() % 2 != 0 {
        return Err(
          "invalid relative moveto for " + name + ": " + d[start:end].to_owned(),
        )
      }
      let params = matches.map(entry => body[entry.start:entry.end].to_owned())
      result.write_string(d[cursor:start].to_owned())
      result.write_string("M" + params[0] + " " + params[1])
      if params.length() > 2 {
        result.write_string("l" + params[2:].join(" "))
      }
      result.write_string(body[matches[matches.length() - 1].end:].to_owned())
      cursor = end
    }
    command_index += 1
  }
  result.write_string(d[cursor:].to_owned())
  Ok(result.to_string())
}

///|
fn json_string_literal(value : String) -> String {
  Json::string(value).stringify()
}

///|
fn build_generated(source : IconSource) -> Result[String, String] {
  let table_data = StringBuilder()
  for name_index in 0..<source.names.length() {
    if name_index > 0 {
      table_data.write_string("\n")
    }
    let name = source.names[name_index]
    let path = match source.icons.get(name) {
      Some(value) => value
      None => return Err("missing icon path for " + name)
    }
    let normalized = match normalize_lucide_path(name, path) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    table_data.write_string(name + "\t" + normalized)
  }
  let name_data = source.names.join("\n")
  let lines : Array[String] = []
  lines.push("// Generated by scripts/generate-icon-set.mjs. DO NOT EDIT.")
  lines.push("//")
  lines.push(
    "// Source: resource/icons/lucide.json — lucide-static v" +
    source.version +
    ", ISC.",
  )
  lines.push(
    "// Flattened shape-start movetos are normalized to absolute `M` commands.",
  )
  lines.push("// Regenerate with: node scripts/generate-icon-set.mjs")
  lines.push("")
  lines.push("///|")
  lines.push("/// Vendored Lucide version, for diagnostics and docs.")
  lines.push("pub fn lucide_icon_version() -> String {")
  lines.push("  " + json_string_literal(source.version))
  lines.push("}")
  lines.push("")
  lines.push("///|")
  lines.push(
    "/// One `name<TAB>path` record per line; a flat string keeps the generated",
  )
  lines.push(
    "/// file formatter-stable (long path literals would otherwise reflow).",
  )
  lines.push(
    "let lucide_icon_table_data : String = " +
    json_string_literal(table_data.to_string()),
  )
  lines.push("")
  lines.push("///|")
  lines.push("let lucide_icon_table : Map[String, String] = {")
  lines.push("  let table : Map[String, String] = Map([])")
  lines.push("  for line in lucide_icon_table_data.split(\"\\n\") {")
  lines.push("    let fields = line.split(\"\\t\").to_array()")
  lines.push("    if fields.length() == 2 {")
  lines.push("      table.set(fields[0].to_owned(), fields[1].to_owned())")
  lines.push("    }")
  lines.push("  }")
  lines.push("  table")
  lines.push("}")
  lines.push("")
  lines.push("///|")
  lines.push(
    "/// Path `d` data for a Lucide icon name, or `None` when the vendored",
  )
  lines.push("/// subset does not carry it.")
  lines.push("pub fn lucide_icon_path_data(name : String) -> String? {")
  lines.push("  lucide_icon_table.get(name)")
  lines.push("}")
  lines.push("")
  lines.push("///|")
  lines.push("/// Every icon name in the vendored subset, in source order.")
  lines.push(
    "let lucide_icon_name_data : String = " + json_string_literal(name_data),
  )
  lines.push("")
  lines.push("///|")
  lines.push("pub fn lucide_icon_names() -> Array[String] {")
  lines.push(
    "  lucide_icon_name_data.split(\"\\n\").to_array().map(name => name.to_owned())",
  )
  lines.push("}")
  lines.push("")
  Ok(lines.join("\n"))
}

///|
fn run(args : Array[String]) -> Int32 {
  let cli = match parse_tool_cli(args, [], ["--check"]) {
    Ok(value) => value
    Err(message) => {
      eprintln(message)
      eprintln(usage())
      return 2
    }
  }
  if cli.help {
    println(usage())
    return 0
  }
  let source_path = @tools.resolve_path(
    cli.repo_root,
    "resource/icons/lucide.json",
  )
  let output_path = @tools.resolve_path(
    cli.repo_root,
    "moui/views/icon/lucide.generated.mbt",
  )
  let source_text = read_text(source_path, "resource/icons/lucide.json") catch {
    SupportError::Invalid(message) => {
      eprintln("generate-icon-set: " + message)
      return 1
    }
  }
  let source = parse_icon_source(source_text) catch {
    SupportError::Invalid(message) => {
      eprintln("generate-icon-set: " + message)
      return 2
    }
  }
  let generated = match build_generated(source) {
    Ok(value) => value
    Err(message) => {
      eprintln("generate-icon-set: " + message)
      return 1
    }
  }
  let summary = source.names.length().to_string() +
    " " +
    source.set +
    "@" +
    source.version +
    " icons"
  if cli.flags.contains("--check") {
    if !@tools.file_exists(output_path) {
      eprintln("generate-icon-set: missing " + output_path)
      return 1
    }
    let existing = read_text(output_path, output_path) catch {
      SupportError::Invalid(message) => {
        eprintln("generate-icon-set: " + message)
        return 1
      }
    }
    if existing != generated {
      eprintln(
        "generate-icon-set: " +
        output_path +
        " is stale; run node scripts/generate-icon-set.mjs",
      )
      return 1
    }
    println("icon set: " + summary + " current")
    return 0
  }
  write_text(output_path, generated, output_path) catch {
    SupportError::Invalid(message) => {
      eprintln("generate-icon-set: " + message)
      return 1
    }
  }
  println("icon set: wrote " + summary + " to " + output_path)
  0
}

///|
fn main {
  let code = run(@tools.args_without_program(@env.args()))
  if code != 0 {
    @sys.exit(code)
  }
}
