///|
/// A deterministic matcher for the small regular-expression subset accepted
/// by OpenUI validation patterns: anchors, groups, alternation, character
/// classes, `.`, `\d` / `\w` / `\s`, and `?`, `*`, `+`, `{n}`, `{n,}`,
/// `{n,m}` quantifiers.
priv enum OpenUiRegexNode {
  Empty
  Literal(Char)
  AnyChar
  CharClass(Array[(Char, Char)], Bool)
  DigitClass
  WordClass
  SpaceClass
  Sequence(Array[OpenUiRegexNode])
  Alternation(Array[OpenUiRegexNode])
  Repeat(OpenUiRegexNode, Int32, Int32)
  StartAnchor
  EndAnchor
}

///|
priv struct OpenUiRegexParser {
  chars : Array[Char]
  mut index : Int32
}

///|
fn openui_regex_match(pattern : String, text : String) -> Bool {
  let parser : OpenUiRegexParser = { chars: pattern.to_array(), index: 0, }
  let node = openui_regex_parse_alternation(parser)
  let ends = openui_regex_match_node(node, text.to_array(), 0)
  for position in ends {
    if position == text.length() {
      return true
    }
  }
  false
}

///|
fn openui_regex_parse_alternation(
  parser : OpenUiRegexParser,
) -> OpenUiRegexNode {
  let alternatives : Array[OpenUiRegexNode] = []
  alternatives.push(openui_regex_parse_sequence(parser))
  while parser.index < parser.chars.length() &&
        parser.chars[parser.index] == '|' {
    parser.index += 1
    alternatives.push(openui_regex_parse_sequence(parser))
  }
  if alternatives.length() == 1 {
    alternatives[0]
  } else {
    OpenUiRegexNode::Alternation(alternatives)
  }
}

///|
fn openui_regex_parse_sequence(parser : OpenUiRegexParser) -> OpenUiRegexNode {
  let pieces : Array[OpenUiRegexNode] = []
  while parser.index < parser.chars.length() &&
        parser.chars[parser.index] != '|' &&
        parser.chars[parser.index] != ')' {
    pieces.push(openui_regex_parse_piece(parser))
  }
  if pieces.length() == 1 {
    pieces[0]
  } else {
    OpenUiRegexNode::Sequence(pieces)
  }
}

///|
fn openui_regex_parse_piece(parser : OpenUiRegexParser) -> OpenUiRegexNode {
  let atom = openui_regex_parse_atom(parser)
  if parser.index >= parser.chars.length() {
    return atom
  }
  let ch = parser.chars[parser.index]
  match ch {
    '?' => {
      parser.index += 1
      OpenUiRegexNode::Repeat(atom, 0, 1)
    }
    '*' => {
      parser.index += 1
      OpenUiRegexNode::Repeat(atom, 0, -1)
    }
    '+' => {
      parser.index += 1
      OpenUiRegexNode::Repeat(atom, 1, -1)
    }
    '{' => {
      parser.index += 1
      let minimum = openui_regex_parse_int(parser, 0)
      let mut maximum = minimum
      if parser.index < parser.chars.length() &&
        parser.chars[parser.index] == ',' {
        parser.index += 1
        maximum = openui_regex_parse_int(parser, -1)
      }
      if parser.index < parser.chars.length() &&
        parser.chars[parser.index] == '}' {
        parser.index += 1
      }
      OpenUiRegexNode::Repeat(atom, minimum, maximum)
    }
    _ => atom
  }
}

///|
fn openui_regex_parse_int(
  parser : OpenUiRegexParser,
  fallback : Int32,
) -> Int32 {
  let mut value = 0
  let mut digits = 0
  while parser.index < parser.chars.length() &&
        parser.chars[parser.index] >= '0' &&
        parser.chars[parser.index] <= '9' {
    value = value * 10 + parser.chars[parser.index].to_int() - '0'.to_int()
    digits += 1
    parser.index += 1
  }
  if digits == 0 {
    fallback
  } else {
    value
  }
}

///|
fn openui_regex_parse_atom(parser : OpenUiRegexParser) -> OpenUiRegexNode {
  if parser.index >= parser.chars.length() {
    return OpenUiRegexNode::Empty
  }
  let ch = parser.chars[parser.index]
  parser.index += 1
  match ch {
    '^' => OpenUiRegexNode::StartAnchor
    '$' => OpenUiRegexNode::EndAnchor
    '.' => OpenUiRegexNode::AnyChar
    '\\' =>
      if parser.index < parser.chars.length() {
        let escaped = parser.chars[parser.index]
        parser.index += 1
        match escaped {
          'd' => OpenUiRegexNode::DigitClass
          'w' => OpenUiRegexNode::WordClass
          's' => OpenUiRegexNode::SpaceClass
          'n' => OpenUiRegexNode::Literal('\n')
          't' => OpenUiRegexNode::Literal('\t')
          _ => OpenUiRegexNode::Literal(escaped)
        }
      } else {
        OpenUiRegexNode::Literal('\\')
      }
    '[' => openui_regex_parse_class(parser)
    '(' => {
      let inner = openui_regex_parse_alternation(parser)
      if parser.index < parser.chars.length() &&
        parser.chars[parser.index] == ')' {
        parser.index += 1
      }
      inner
    }
    _ => OpenUiRegexNode::Literal(ch)
  }
}

///|
fn openui_regex_parse_class(parser : OpenUiRegexParser) -> OpenUiRegexNode {
  let ranges : Array[(Char, Char)] = []
  let mut negated = false
  if parser.index < parser.chars.length() && parser.chars[parser.index] == '^' {
    negated = true
    parser.index += 1
  }
  let mut first = true
  while parser.index < parser.chars.length() {
    let ch = parser.chars[parser.index]
    if ch == ']' && !first {
      parser.index += 1
      return OpenUiRegexNode::CharClass(ranges, negated)
    }
    first = false
    let start = if ch == '\\' && parser.index + 1 < parser.chars.length() {
      parser.index += 1
      openui_regex_escaped_class_char(parser.chars[parser.index])
    } else {
      ch
    }
    parser.index += 1
    let mut end = start
    if parser.index + 1 < parser.chars.length() &&
      parser.chars[parser.index] == '-' &&
      parser.chars[parser.index + 1] != ']' {
      parser.index += 1
      let range_end = parser.chars[parser.index]
      parser.index += 1
      end = if range_end == '\\' && parser.index < parser.chars.length() {
        let escaped = parser.chars[parser.index]
        parser.index += 1
        openui_regex_escaped_class_char(escaped)
      } else {
        range_end
      }
    }
    ranges.push((start, end))
  }
  OpenUiRegexNode::CharClass(ranges, negated)
}

///|
fn openui_regex_escaped_class_char(ch : Char) -> Char {
  match ch {
    'n' => '\n'
    't' => '\t'
    _ => ch
  }
}

///|
fn openui_regex_match_node(
  node : OpenUiRegexNode,
  text : Array[Char],
  position : Int32,
) -> Array[Int32] {
  match node {
    OpenUiRegexNode::Empty => [position]
    OpenUiRegexNode::Literal(ch) =>
      if position < text.length() && text[position] == ch {
        [position + 1]
      } else {
        []
      }
    OpenUiRegexNode::AnyChar =>
      if position < text.length() && text[position] != '\n' {
        [position + 1]
      } else {
        []
      }
    OpenUiRegexNode::DigitClass =>
      if position < text.length() &&
        text[position] >= '0' &&
        text[position] <= '9' {
        [position + 1]
      } else {
        []
      }
    OpenUiRegexNode::WordClass =>
      if position < text.length() && openui_regex_is_word(text[position]) {
        [position + 1]
      } else {
        []
      }
    OpenUiRegexNode::SpaceClass =>
      if position < text.length() && openui_regex_is_space(text[position]) {
        [position + 1]
      } else {
        []
      }
    OpenUiRegexNode::CharClass(ranges, negated) => {
      if position >= text.length() {
        return []
      }
      let ch = text[position]
      let mut inside = false
      for range in ranges {
        if ch.to_int() >= range.0.to_int() && ch.to_int() <= range.1.to_int() {
          inside = true
          break
        }
      }
      if inside != negated {
        [position + 1]
      } else {
        []
      }
    }
    OpenUiRegexNode::StartAnchor => if position == 0 { [position] } else { [] }
    OpenUiRegexNode::EndAnchor =>
      if position == text.length() {
        [position]
      } else {
        []
      }
    OpenUiRegexNode::Sequence(items) => {
      let mut current : Array[Int32] = [position]
      for item in items {
        let next : Array[Int32] = []
        for cursor in current {
          for end in openui_regex_match_node(item, text, cursor) {
            if !next.contains(end) {
              next.push(end)
            }
          }
        }
        current = next
        if current.length() == 0 {
          break
        }
      }
      current
    }
    OpenUiRegexNode::Alternation(items) => {
      let ends : Array[Int32] = []
      for item in items {
        for end in openui_regex_match_node(item, text, position) {
          if !ends.contains(end) {
            ends.push(end)
          }
        }
      }
      ends
    }
    OpenUiRegexNode::Repeat(item, minimum, maximum) =>
      openui_regex_match_repeat(item, text, position, minimum, maximum)
  }
}

///|
fn openui_regex_match_repeat(
  item : OpenUiRegexNode,
  text : Array[Char],
  position : Int32,
  minimum : Int32,
  maximum : Int32,
) -> Array[Int32] {
  let results : Array[Int32] = []
  let mut levels : Array[Int32] = [position]
  let mut count = 0
  while count < minimum {
    levels = openui_regex_advance_levels(item, text, levels)
    if levels.length() == 0 {
      return []
    }
    count += 1
  }
  for level in levels {
    if !results.contains(level) {
      results.push(level)
    }
  }
  let limit = if maximum < 0 { 256 } else { maximum }
  let mut explored = count
  while explored < limit && levels.length() > 0 {
    levels = openui_regex_advance_levels(item, text, levels)
    let mut advanced = false
    for level in levels {
      if !results.contains(level) {
        results.push(level)
        advanced = true
      }
    }
    if !advanced || levels.length() == 0 {
      break
    }
    explored += 1
  }
  results
}

///|
fn openui_regex_advance_levels(
  item : OpenUiRegexNode,
  text : Array[Char],
  levels : Array[Int32],
) -> Array[Int32] {
  let next : Array[Int32] = []
  for level in levels {
    for end in openui_regex_match_node(item, text, level) {
      if !next.contains(end) {
        next.push(end)
      }
    }
  }
  next
}

///|
fn openui_regex_is_word(ch : Char) -> Bool {
  (ch >= '0' && ch <= '9') ||
  (ch >= 'a' && ch <= 'z') ||
  (ch >= 'A' && ch <= 'Z') ||
  ch == '_'
}

///|
fn openui_regex_is_space(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}
