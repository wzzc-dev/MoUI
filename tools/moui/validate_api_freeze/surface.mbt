///|
struct SurfaceDiff {
  added : Array[String]
  changed : Array[String]
  removed : Array[String]
}

///|
fn compact_whitespace(text : String) -> String {
  let builder = StringBuilder()
  let mut in_space = false
  for char in text {
    if char == ' ' || char == '\t' || char == '\n' || char == '\r' {
      if !in_space {
        builder.write_char(' ')
      }
      in_space = true
    } else {
      builder.write_char(char)
      in_space = false
    }
  }
  builder.to_string().trim().to_owned()
}

///|
fn brace_delta(text : String) -> Int32 {
  let mut depth = 0
  for char in text {
    if char == '{' {
      depth += 1
    } else if char == '}' {
      depth -= 1
    }
  }
  depth
}

///|
fn is_alpha(char : Char) -> Bool {
  (char >= 'a' && char <= 'z') || (char >= 'A' && char <= 'Z')
}

///|
fn skip_spaces(chars : Array[Char], start : Int32) -> Int32 {
  let mut index = start
  while index < chars.length() && chars[index] == ' ' {
    index += 1
  }
  index
}

///|
fn read_name(chars : Array[Char], start : Int32) -> String {
  let mut index = start
  while index < chars.length() {
    let char = chars[index]
    if char == ' ' ||
      char == '(' ||
      char == '{' ||
      char == '[' ||
      char == '<' ||
      char == '=' {
      break
    }
    index += 1
  }
  String::from_array(chars[start:index])
}

///|
/// Stable identity of one generated-interface declaration. Methods keep their
/// `Type::method` name; `pub using` aliases are identified by their whole
/// declaration so any retarget is a removal plus an addition.
fn declaration_id(text : String) -> String {
  let compact = compact_whitespace(text)
  let chars = compact.to_array()
  if chars.length() < 3 {
    return "decl:" + compact
  }
  if !(chars[0] == 'p' && chars[1] == 'u' && chars[2] == 'b') {
    return "decl:" + compact
  }
  let mut index = skip_spaces(chars, 3)
  if index + 5 <= chars.length() {
    let marker = String::from_array(chars[index:index + 5])
    if marker == "(all)" {
      index = skip_spaces(chars, index + 5)
    }
  }
  let keyword_start = index
  while index < chars.length() && is_alpha(chars[index]) {
    index += 1
  }
  let keyword = String::from_array(chars[keyword_start:index])
  if keyword == "" {
    return "decl:" + compact
  }
  if keyword == "using" {
    return "using:" + compact
  }
  if keyword == "impl" {
    return "impl:" + compact
  }
  index = skip_spaces(chars, index)
  if keyword == "fn" && index < chars.length() && chars[index] == '[' {
    while index < chars.length() && chars[index] != ']' {
      index += 1
    }
    if index < chars.length() {
      index += 1
    }
    index = skip_spaces(chars, index)
  }
  let name = read_name(chars, index)
  if name == "" {
    return "decl:" + compact
  }
  keyword + ":" + name
}

///|
/// One sorted declaration string per public symbol. A struct/enum/trait block
/// is flattened into a single line so field and variant changes are part of the
/// frozen signature.
fn parse_declarations(text : String) -> Array[String] {
  let lines : Array[String] = []
  for line in text.split("\n") {
    lines.push(line.to_owned())
  }
  let declarations : Array[String] = []
  let mut index = 0
  while index < lines.length() {
    let trimmed = lines[index].trim().to_owned()
    if trimmed == "" || trimmed.has_prefix("//") {
      index += 1
      continue
    }
    if !trimmed.has_prefix("pub") {
      index += 1
      continue
    }
    let mut block = compact_whitespace(trimmed)
    let mut depth = brace_delta(block)
    index += 1
    while depth > 0 && index < lines.length() {
      let inner = lines[index].trim().to_owned()
      index += 1
      if inner == "" || inner.has_prefix("//") {
        continue
      }
      let inner_compact = compact_whitespace(inner)
      block = block + " " + inner_compact
      depth += brace_delta(inner_compact)
    }
    declarations.push(block)
  }
  sort_declarations(declarations)
}

///|
fn sort_declarations(declarations : Array[String]) -> Array[String] {
  declarations.sort_by(fn(left, right) {
    let primary = declaration_id(left).lexical_compare(declaration_id(right))
    if primary != 0 {
      primary
    } else {
      left.lexical_compare(right)
    }
  })
  declarations
}

///|
fn declaration_map(declarations : Array[String]) -> Map[String, String] {
  let map : Map[String, String] = Map([])
  for text in declarations {
    let id = declaration_id(text)
    match map.get(id) {
      None => map[id] = text
      Some(_) => ()
    }
  }
  map
}

///|
fn duplicate_declaration_ids(declarations : Array[String]) -> Array[String] {
  let seen : Map[String, Bool] = Map([])
  let duplicates : Array[String] = []
  for text in declarations {
    let id = declaration_id(text)
    match seen.get(id) {
      Some(_) => duplicates.push(id)
      None => seen[id] = true
    }
  }
  duplicates
}

///|
fn diff_declarations(
  before : Array[String],
  after : Array[String],
) -> SurfaceDiff {
  let before_map = declaration_map(before)
  let after_map = declaration_map(after)
  let added : Array[String] = []
  let changed : Array[String] = []
  let removed : Array[String] = []
  for id in @tools.sorted_map_keys(before_map) {
    match after_map.get(id) {
      None => removed.push(id)
      Some(text) => {
        let previous = match before_map.get(id) {
          Some(value) => value
          None => ""
        }
        if text != previous {
          changed.push(id)
        }
      }
    }
  }
  for id in @tools.sorted_map_keys(after_map) {
    match before_map.get(id) {
      None => added.push(id)
      Some(_) => ()
    }
  }
  { added, changed, removed, }
}

///|
fn parse_package_name(text : String) -> String? {
  for line in text.split("\n") {
    let trimmed = line.trim().to_owned()
    if trimmed.has_prefix("package \"") {
      let rest = trimmed["package \"".length():].to_owned()
      match rest.find("\"") {
        Some(index) => return Some(rest[:index].to_owned())
        None => return None
      }
    }
  }
  None
}
