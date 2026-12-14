///|
/// Prepare a complete OpenUI response: markers, markdown fences, comments,
/// then trimming. The returned source has no host prose outside the program.
pub fn openui_prepare_source(raw : String) -> String {
  let marked = openui_extract_markers(raw)
  let fenced = openui_extract_fences(marked)
  openui_strip_comments(fenced).trim().to_string()
}

///|
fn openui_extract_markers(raw : String) -> String {
  let lines = raw.split("\n").to_array()
  let mut has_protocol_marker = false
  for raw_line in lines {
    match openui_message_parse_marker(raw_line.to_string()) {
      OpenUiMessageMarker::Marker(_, _) => has_protocol_marker = true
      _ => ()
    }
  }
  if has_protocol_marker {
    return OpenUiMessage::parse(raw).content
  }
  let content : Array[String] = []
  let mut had_marker = false
  let mut in_content = false
  for raw_line in lines {
    let line = raw_line.to_string()
    let trimmed = line.trim().to_string()
    if trimmed.has_prefix("]]>openui:") {
      had_marker = true
      in_content = true
      let body = trimmed.substring(start=10)
      if body.trim() != "" {
        content.push(body)
      }
    } else if trimmed.has_prefix("]]>") {
      in_content = false
    } else if had_marker {
      if in_content {
        content.push(line)
      }
    } else {
      content.push(line)
    }
  }
  if had_marker {
    content.join("\n")
  } else {
    raw
  }
}

///|
fn openui_count_char(text : String, target : Char) -> Int32 {
  let mut count = 0
  for ch in text {
    if ch == target {
      count += 1
    }
  }
  count
}

///|
fn openui_line_starts_statement(line : String) -> Bool {
  let trimmed = line.trim().to_string()
  if trimmed == "" {
    return false
  }
  let mut index = 0
  let length = trimmed.length()
  let first = trimmed.get_char(0).unwrap_or('\u{0}')
  if first == '$' {
    index = 1
  }
  if index >= length {
    return false
  }
  let ch = trimmed.get_char(index).unwrap_or('\u{0}')
  if !openui_is_ident_start(ch) {
    return false
  }
  while index < length &&
        openui_is_ident_continue(trimmed.get_char(index).unwrap_or('\u{0}')) {
    index += 1
  }
  while index < length {
    let ch = trimmed.get_char(index).unwrap_or('\u{0}')
    if ch == ' ' || ch == '\t' || ch == '\r' {
      index += 1
    } else {
      break
    }
  }
  index < length && trimmed.get_char(index).unwrap_or('\u{0}') == '='
}

///|
fn openui_is_fence_line(line : String) -> Bool {
  let trimmed = line.trim().to_string()
  if !trimmed.has_prefix("```") {
    return false
  }
  let rest = trimmed.substring(start=3)
  // A second triple backtick on the same line is inline code, not a fence.
  !rest.contains("```")
}

///|
fn openui_fence_tag(line : String) -> String {
  let trimmed = line.trim().to_string()
  if trimmed.length() <= 3 {
    return ""
  }
  let mut index = 3
  let length = trimmed.length()
  while index < length {
    let ch = trimmed.get_char(index).unwrap_or('\u{0}')
    if ch == ' ' || ch == '\t' {
      index += 1
    } else {
      break
    }
  }
  let mut end = index
  while end < length {
    let ch = trimmed.get_char(end).unwrap_or('\u{0}')
    if ch == ' ' || ch == '\t' {
      break
    }
    end += 1
  }
  trimmed.substring(start=index, end~)
}

///|
fn openui_fence_body(line : String) -> String {
  let trimmed = line.trim().to_string()
  if trimmed.length() <= 3 {
    return ""
  }
  let mut index = 3
  let length = trimmed.length()
  while index < length {
    let ch = trimmed.get_char(index).unwrap_or('\u{0}')
    if ch == ' ' || ch == '\t' {
      index += 1
    } else {
      break
    }
  }
  while index < length {
    let ch = trimmed.get_char(index).unwrap_or('\u{0}')
    if ch == ' ' || ch == '\t' {
      index += 1
    } else {
      break
    }
  }
  if index < length {
    let mut cursor = index
    while cursor < length {
      let ch = trimmed.get_char(cursor).unwrap_or('\u{0}')
      if ch == ' ' || ch == '\t' {
        break
      }
      cursor += 1
    }
    trimmed.substring(start=cursor)
  } else {
    ""
  }
}

///|
fn openui_extract_fences(source : String) -> String {
  let lines = source.split("\n").to_array()
  let blocks : Array[Array[String]] = []
  let outside : Array[String] = []
  let mut current : Array[String] = []
  let mut in_fence = false
  let mut skip_block = false
  let mut in_double = false
  let mut block_started_at_statement = false
  for raw_line in lines {
    let line = raw_line.to_string()
    let fence = openui_is_fence_line(line)
    let quote_count = openui_count_char(line, '"')
    let fence_inside_string = in_fence && in_double && quote_count % 2 == 0
    if fence && !fence_inside_string {
      if in_fence {
        if !skip_block {
          blocks.push(current)
        }
        current = []
        in_fence = false
        skip_block = false
        in_double = false
        block_started_at_statement = false
      } else {
        let tag = openui_fence_tag(line)
        in_fence = true
        skip_block = tag == "openui-js"
        current = []
        in_double = false
        block_started_at_statement = false
        let body = openui_fence_body(line)
        if body.trim() != "" && !skip_block {
          current.push(body)
        }
      }
    } else if in_fence {
      if quote_count % 2 != 0 {
        in_double = !in_double
      }
      if !skip_block {
        current.push(line)
        if !block_started_at_statement && openui_line_starts_statement(line) {
          block_started_at_statement = true
        }
      }
    } else {
      outside.push(line)
      if quote_count % 2 != 0 && openui_line_starts_statement(line) {
        in_double = !in_double
      }
    }
  }
  if in_fence && !skip_block {
    blocks.push(current)
  }
  if blocks.length() > 0 {
    let joined : Array[String] = []
    for block in blocks {
      for line in block {
        joined.push(line)
      }
    }
    let fenced = joined.join("\n")
    let mut first_statement = false
    for line in joined {
      if openui_line_starts_statement(line) {
        first_statement = true
        break
      }
    }
    if first_statement {
      return fenced
    }
  }
  if outside.length() > 0 {
    let text = outside.join("\n")
    for line in outside {
      if openui_line_starts_statement(line) {
        return text
      }
    }
  }
  if blocks.length() > 0 {
    let joined : Array[String] = []
    for block in blocks {
      for line in block {
        joined.push(line)
      }
    }
    return joined.join("\n")
  }
  source
}

///|
/// Remove `//` and `#` comments except inside strings.
pub fn openui_strip_comments(source : String) -> String {
  let result : Array[Char] = []
  let mut in_double = false
  let mut in_single = false
  let mut escaped = false
  let chars = source.to_array()
  let mut index = 0
  while index < chars.length() {
    let ch = chars[index]
    if in_double || in_single {
      result.push(ch)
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
    if ch == '"' {
      in_double = true
      result.push(ch)
      index += 1
      continue
    }
    if ch == '\'' {
      in_single = true
      result.push(ch)
      index += 1
      continue
    }
    if ch == '/' && index + 1 < chars.length() && chars[index + 1] == '/' {
      while index < chars.length() && chars[index] != '\n' {
        index += 1
      }
      continue
    }
    if ch == '#' {
      while index < chars.length() && chars[index] != '\n' {
        index += 1
      }
      continue
    }
    result.push(ch)
    index += 1
  }
  String::from_array(result)
}

///|
pub fn openui_is_ident_start(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || ch == '_'
}

///|
pub fn openui_is_ident_continue(ch : Char) -> Bool {
  openui_is_ident_start(ch) || (ch >= '0' && ch <= '9')
}

///|
pub fn openui_is_digit(ch : Char) -> Bool {
  ch >= '0' && ch <= '9'
}
