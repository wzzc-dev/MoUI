///|
fn is_space(ch : Char) -> Bool {
  " \t\r\n".to_array().contains(ch)
}

///|
fn skip_space(source : String, start : Int32) -> Int32 {
  let mut index = start
  while index < source.length() && is_space(source[index].unsafe_to_char()) {
    index += 1
  }
  index
}

///|
fn quoted_end(source : String, start : Int32, limit : Int32) -> Int32? {
  source[start:limit].find("\"").map(end => start + end)
}

///|
fn assignment_value(source : String, key : String) -> (Int32, Int32)? {
  let mut offset = 0
  for line in source.split("\n") {
    let trimmed = line.trim_start(chars=" \t")
    let line_start = offset + line.length() - trimmed.length()
    offset += line.length() + 1
    guard trimmed.has_prefix(key) else { continue }
    let rest = trimmed[key.length():].trim_start(chars=" \t")
    guard rest.has_prefix("=") else { continue }
    let value = rest[1:].trim_start(chars=" \t")
    guard value.has_prefix("\"") else { continue }
    guard value[1:].find("\"") is Some(end) else { continue }
    let quote = line_start + trimmed.length() - value.length()
    return Some((quote + 1, quote + 1 + end))
  }
  None
}

///|
pub fn declared_assignment_value(source : String, key : String) -> String? {
  assignment_value(source, key).map(value => source[value.0:value.1].to_owned())
}

///|
pub fn replace_quoted_assignment(
  source : String,
  key : String,
  version : String,
) -> String? {
  assignment_value(source, key).map(value => {
    source[:value.0].to_owned() + version + source[value.1:].to_owned()
  })
}

///|
fn scaffold_value(source : String, name : String) -> (Int32, Int32)? {
  let mut segment_start = 0
  for segment in source.split("let") {
    let keyword = segment_start + segment.length()
    segment_start = keyword + 3
    let mut index = skip_space(source, keyword + 3)
    guard index > keyword + 3 else { continue }
    let mut valid = true
    for token in [name, ":", "String", "="] {
      if index + token.length() > source.length() ||
        source[index:index + token.length()] != token {
        valid = false
        break
      }
      index = skip_space(source, index + token.length())
    }
    if valid && index < source.length() && source[index] == '"' {
      match quoted_end(source, index + 1, source.length()) {
        Some(end) => return Some((index + 1, end))
        None => return None
      }
    }
  }
  None
}

///|
pub fn replace_scaffold_constant(
  source : String,
  name : String,
  version : String,
) -> String? {
  scaffold_value(source, name).map(value => {
    source[:value.0].to_owned() + version + source[value.1:].to_owned()
  })
}

///|
pub fn replace_dependency_pin(
  source : String,
  name : String,
  version : String,
) -> String {
  let needle = "\"" + name + "@"
  let mut result = source
  let mut cursor = 0
  while true {
    guard result[cursor:].find(needle) is Some(relative) else { break }
    let start = cursor + relative
    let value_start = start + needle.length()
    guard quoted_end(result, value_start, result.length()) is Some(end) else {
      break
    }
    result = result[:value_start].to_owned() + version + result[end:].to_owned()
    cursor = value_start + version.length()
  }
  result
}

///|
pub fn workspace_member_paths(text : String) -> Array[String] {
  let members : Array[String] = []
  for line in text.split("\n") {
    let trimmed = line.trim()
    guard trimmed.strip_prefix("\"./") is Some(rest) else { continue }
    guard rest.find("\"") is Some(end) else { continue }
    let suffix = rest[end + 1:].trim()
    if end > 0 && (suffix == "" || suffix == ",") {
      members.push(rest[:end].to_owned())
    }
  }
  members
}
