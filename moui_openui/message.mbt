///|
/// A recoverable problem in the OpenUI message envelope. Parsing keeps the
/// recoverable content and reports the problem here instead of failing.
pub(all) struct OpenUiMessageDiagnostic {
  code : String
  message : String
  line : Int32
}

///|
pub fn OpenUiMessageDiagnostic::new(
  code : String,
  message : String,
  line~ : Int32 = 0,
) -> OpenUiMessageDiagnostic {
  { code, message, line, }
}

///|
pub fn OpenUiMessageDiagnostic::summary(
  self : OpenUiMessageDiagnostic,
) -> String {
  if self.line > 0 {
    self.code + ": " + self.message + " (line " + self.line.to_string() + ")"
  } else {
    self.code + ": " + self.message
  }
}

///|
/// A parsed `]]>openui:` message envelope.
///
/// `content` is the body of the last `content` section, or the whole input
/// when there is no content marker. `context_raw` preserves the exact context
/// body; `context` is the same body parsed as JSON when possible.
pub(all) struct OpenUiMessage {
  content : String
  context : @json.Json?
  context_raw : String?
  attributes : Array[(String, String)]
  ended : Bool
  diagnostics : Array[OpenUiMessageDiagnostic]
}

///|
pub fn OpenUiMessage::new(
  content : String,
  context~ : @json.Json? = None,
  context_raw~ : String? = None,
  attributes~ : Array[(String, String)] = [],
  ended~ : Bool = false,
  diagnostics~ : Array[OpenUiMessageDiagnostic] = [],
) -> OpenUiMessage {
  { content, context, context_raw, attributes, ended, diagnostics, }
}

///|
pub fn OpenUiMessage::attribute(self : OpenUiMessage, name : String) -> String? {
  for attribute in self.attributes {
    if attribute.0 == name {
      return Some(attribute.1)
    }
  }
  None
}

///|
pub fn OpenUiMessage::parse(
  raw : String,
  streaming~ : Bool = false,
) -> OpenUiMessage {
  let prefix = "]]>openui:"
  let diagnostics : Array[OpenUiMessageDiagnostic] = []
  if !raw.contains("]]>") {
    let newline = openui_message_last_newline(raw)
    let last = if newline >= 0 { raw.substring(start=newline + 1) } else { raw }
    let held = streaming && last != "" && prefix.has_prefix(last)
    let content = if held {
      let end = if newline < 0 { 0 } else { newline }
      openui_message_strip_trailing_cr(raw.substring(start=0, end~))
    } else {
      raw
    }
    return {
      content,
      context: None,
      context_raw: None,
      attributes: [],
      ended: false,
      diagnostics,
    }
  }
  let mut text = openui_message_insert_retry_lines(raw)
  if streaming {
    let cut = openui_message_streaming_cut(text)
    if cut >= 0 {
      text = text.substring(start=0, end=cut)
    }
  }
  let lines = text.split("\n").to_array()
  let held = streaming &&
    lines.length() > 0 &&
    lines[lines.length() - 1] != "" &&
    (
      lines[lines.length() - 1].has_prefix(prefix) ||
      prefix.has_prefix(lines[lines.length() - 1])
    )
  let line_count = if held { lines.length() - 1 } else { lines.length() }
  let sections : Array[OpenUiMessageSection] = [
    OpenUiMessageSection::new(None, []),
  ]
  let mut end_at = -1
  let mut index = 0
  while index < line_count {
    let line = lines[index].to_string()
    match openui_message_parse_marker(line) {
      OpenUiMessageMarker::NotMarker =>
        sections[sections.length() - 1].lines.push(line)
      OpenUiMessageMarker::Malformed => {
        sections[sections.length() - 1].lines.push(line)
        diagnostics.push(
          OpenUiMessageDiagnostic::new(
            "malformed-marker",
            "A line beginning with ]]>openui: was not a valid marker and was kept as text.",
            line=(index + 1).to_int(),
          ),
        )
      }
      OpenUiMessageMarker::Marker(kind, query) => {
        openui_message_close_section(sections)
        if kind == "end" {
          end_at = sections.length() - 1
          if index == line_count - 2 && lines[index + 1] == "" {
            break
          }
          index += 1
          continue
        }
        let attributes = openui_message_read_attributes(
          query,
          index + 1,
          diagnostics,
        )
        if kind != "content" && kind != "context" {
          diagnostics.push(
            OpenUiMessageDiagnostic::new(
              "unknown-marker",
              "Unknown message marker " + kind + " was skipped with its body.",
              line=(index + 1).to_int(),
            ),
          )
        }
        sections.push(OpenUiMessageSection::new(Some(kind), attributes))
      }
    }
    index += 1
  }
  if held {
    openui_message_close_section(sections)
  }
  let mut winner = 0
  let mut context_section = -1
  let mut position = 0
  for section in sections {
    match section.kind {
      Some("content") => winner = position
      Some("context") => context_section = position
      _ => ()
    }
    position += 1
  }
  let winner_section = sections[winner]
  let context_raw = if context_section > winner {
    Some(sections[context_section].lines.join("\n"))
  } else {
    None
  }
  let context = match context_raw {
    Some(body) => Some(@json.parse(body)) catch { _ => None }
    None => None
  }
  {
    content: winner_section.lines.join("\n"),
    context,
    context_raw,
    attributes: winner_section.attributes,
    ended: end_at >= winner,
    diagnostics,
  }
}

///|
pub fn OpenUiMessage::build(self : OpenUiMessage) -> String {
  let query = openui_message_build_attributes(self.attributes)
  let mut output = "]]>openui:content"
  if query != "" {
    output += "?" + query
  }
  output += "\n" + self.content
  let context_text = match self.context_raw {
    Some(raw) => Some(raw)
    None =>
      match self.context {
        Some(json) => Some(json.stringify())
        None => None
      }
  }
  match context_text {
    Some(body) => output += "\n]]>openui:context\n" + body
    None => ()
  }
  if self.ended {
    output += "\n]]>openui:end"
  }
  output
}

///|
priv enum OpenUiMessageMarker {
  NotMarker
  Malformed
  Marker(String, String?)
}

///|
priv struct OpenUiMessageSection {
  kind : String?
  attributes : Array[(String, String)]
  lines : Array[String]
}

///|
fn OpenUiMessageSection::new(
  kind : String?,
  attributes : Array[(String, String)],
) -> OpenUiMessageSection {
  { kind, attributes, lines: [], }
}

///|
fn openui_message_parse_marker(line : String) -> OpenUiMessageMarker {
  let prefix = "]]>openui:"
  let clean = openui_message_strip_trailing_cr(line)
  if !clean.has_prefix(prefix) {
    return OpenUiMessageMarker::NotMarker
  }
  let rest = clean.substring(start=prefix.length())
  let question = rest.find("?")
  let kind = match question {
    Some(position) => rest.substring(start=0, end=position)
    None => rest
  }
  if kind == "" {
    return OpenUiMessageMarker::Malformed
  }
  for ch in kind {
    if ch < 'a' || ch > 'z' {
      return OpenUiMessageMarker::Malformed
    }
  }
  let query = match question {
    Some(position) => Some(rest.substring(start=position + 1))
    None => None
  }
  OpenUiMessageMarker::Marker(kind, query)
}

///|
fn openui_message_close_section(sections : Array[OpenUiMessageSection]) -> Unit {
  if sections.length() == 0 {
    return
  }
  let body = sections[sections.length() - 1].lines
  if body.length() > 0 {
    let last = body.length() - 1
    body[last] = openui_message_strip_trailing_cr(body[last])
  }
}

///|
fn openui_message_strip_trailing_cr(text : String) -> String {
  if text.has_suffix("\r") {
    text.substring(start=0, end=text.length() - 1)
  } else {
    text
  }
}

///|
fn openui_message_last_newline(text : String) -> Int32 {
  let mut index = text.length() - 1
  while index >= 0 {
    if text.get_char(index).unwrap_or('\u{0}') == '\n' {
      return index
    }
    index -= 1
  }
  -1
}

///|
fn openui_message_insert_retry_lines(raw : String) -> String {
  let marker = "]]>openui:content"
  let output = StringBuilder(capacity=raw.length())
  let mut index = 0
  while index < raw.length() {
    let ch = raw.get_char(index).unwrap_or('\u{0}')
    output.write_char(ch)
    if ch != '\n' &&
      index + 1 < raw.length() &&
      openui_message_has_at(raw, index + 1, marker) &&
      openui_message_retry_suffix(raw, index + 1 + marker.length()) {
      output.write_char('\n')
    }
    index += 1
  }
  output.to_string()
}

///|
fn openui_message_retry_suffix(text : String, position : Int32) -> Bool {
  if position >= text.length() {
    return true
  }
  let ch = text.get_char(position).unwrap_or('\u{0}')
  if ch == '?' || ch == '\n' {
    return true
  }
  ch == '\r' &&
  position + 1 < text.length() &&
  text.get_char(position + 1).unwrap_or('\u{0}') == '\n'
}

///|
fn openui_message_has_at(
  text : String,
  position : Int32,
  needle : String,
) -> Bool {
  if position < 0 || position + needle.length() > text.length() {
    return false
  }
  let candidate = text.substring(start=position, end=position + needle.length())
  candidate == needle
}

///|
fn openui_message_streaming_cut(text : String) -> Int32 {
  let newline = openui_message_last_newline(text)
  let line_start = newline + 1
  let line = text.substring(start=line_start)
  let marker = "]]>openui:content"
  let mut index = 1
  while index < line.length() {
    if openui_message_has_at(line, index, "]]>") {
      let suffix = line.substring(start=index)
      if marker.has_prefix(suffix) {
        return line_start + index
      }
    }
    index += 1
  }
  -1
}

///|
fn openui_message_read_attributes(
  query : String?,
  line : Int32,
  diagnostics : Array[OpenUiMessageDiagnostic],
) -> Array[(String, String)] {
  let attributes : Array[(String, String)] = []
  let query_text = match query {
    Some(value) => value
    None => return attributes
  }
  for pair in query_text.split("&").to_array() {
    let raw_pair = pair.to_string()
    let separator = raw_pair.find("=")
    let (raw_key, raw_value) = match separator {
      Some(position) =>
        (
          raw_pair.substring(start=0, end=position),
          raw_pair.substring(start=position + 1),
        )
      None => (raw_pair, "")
    }
    let key = openui_message_decode_attribute(raw_key, line, diagnostics)
    if key == "" {
      continue
    }
    let value = openui_message_decode_attribute(raw_value, line, diagnostics)
    openui_message_set_attribute(attributes, key, value)
  }
  attributes
}

///|
fn openui_message_decode_attribute(
  raw : String,
  line : Int32,
  diagnostics : Array[OpenUiMessageDiagnostic],
) -> String {
  let spaced = raw.replace_all(old="+", new=" ")
  let decoded : String? = Some(@percent.decode(spaced)) catch {
    _ => {
      diagnostics.push(
        OpenUiMessageDiagnostic::new(
          "malformed-attribute",
          "Malformed percent-encoding in message attribute " + raw + ".",
          line=line.to_int(),
        ),
      )
      None
    }
  }
  match decoded {
    Some(value) => value
    None => raw
  }
}

///|
fn openui_message_set_attribute(
  attributes : Array[(String, String)],
  key : String,
  value : String,
) -> Unit {
  let mut index = 0
  while index < attributes.length() {
    if attributes[index].0 == key {
      attributes[index] = (key, value)
      return
    }
    index += 1
  }
  attributes.push((key, value))
}

///|
fn openui_message_build_attributes(
  attributes : Array[(String, String)],
) -> String {
  let parts : Array[String] = []
  for attribute in attributes {
    parts.push(
      openui_message_encode_attribute(attribute.0) +
      "=" +
      openui_message_encode_attribute(attribute.1),
    )
  }
  parts.join("&")
}

///|
fn openui_message_encode_attribute(raw : String) -> String {
  @percent.encode(raw)
  .replace_all(old="%20", new="+")
  .replace_all(old="%2A", new="*")
  .replace_all(old="~", new="%7E")
}
