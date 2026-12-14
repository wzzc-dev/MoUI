///|
#derive(Eq)
priv enum OpenUiOp {
  Assign
  Eq
  Ne
  Gt
  Lt
  Ge
  Le
  Plus
  Minus
  Star
  Slash
  Percent
  And
  Or
  Not
}

///|
priv enum OpenUiTokenKind {
  Ident(String)
  State(String)
  Function(String)
  StringLit(String)
  NumberLit(Double)
  BoolLit(Bool)
  NullLit
  Op(OpenUiOp)
  LParen
  RParen
  LBracket
  RBracket
  LBrace
  RBrace
  Comma
  Dot
  Question
  Colon
  Newline
  Eof
}

///|
priv struct OpenUiToken {
  kind : OpenUiTokenKind
  start : Int32
  end : Int32
}

///|
fn openui_token_text(source : String, token : OpenUiToken) -> String {
  source.substring(start=token.start, end=token.end)
}

///|
fn openui_token_is_value(kind : OpenUiTokenKind) -> Bool {
  match kind {
    OpenUiTokenKind::Ident(_) => true
    OpenUiTokenKind::State(_) => true
    OpenUiTokenKind::Function(_) => true
    OpenUiTokenKind::StringLit(_) => true
    OpenUiTokenKind::NumberLit(_) => true
    OpenUiTokenKind::BoolLit(_) => true
    OpenUiTokenKind::NullLit => true
    OpenUiTokenKind::RParen => true
    OpenUiTokenKind::RBracket => true
    _ => false
  }
}

///|
fn openui_hex_value(ch : Char) -> Int32? {
  if ch >= '0' && ch <= '9' {
    Some(ch.to_int() - '0'.to_int())
  } else if ch >= 'a' && ch <= 'f' {
    Some(ch.to_int() - 'a'.to_int() + 10)
  } else if ch >= 'A' && ch <= 'F' {
    Some(ch.to_int() - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
fn openui_lex(source : String) -> Array[OpenUiToken] {
  let tokens : Array[OpenUiToken] = []
  let chars = source.to_array()
  let length = chars.length()
  let mut index = 0
  let mut previous_value = false
  while index < length {
    let ch = chars[index]
    if ch == ' ' || ch == '\t' || ch == '\r' {
      index += 1
      continue
    }
    if ch == '\n' {
      tokens.push({
        kind: OpenUiTokenKind::Newline,
        start: index,
        end: index + 1,
      })
      previous_value = false
      index += 1
      continue
    }
    let start = index
    if openui_is_ident_start(ch) {
      index += 1
      while index < length && openui_is_ident_continue(chars[index]) {
        index += 1
      }
      let text = source.substring(start~, end=index)
      let kind = if text == "true" {
        OpenUiTokenKind::BoolLit(true)
      } else if text == "false" {
        OpenUiTokenKind::BoolLit(false)
      } else if text == "null" {
        OpenUiTokenKind::NullLit
      } else {
        OpenUiTokenKind::Ident(text)
      }
      tokens.push({ kind, start, end: index, })
      previous_value = openui_token_is_value(kind)
      continue
    }
    if ch == '$' || ch == '@' {
      if index + 1 < length && openui_is_ident_start(chars[index + 1]) {
        index += 2
        while index < length && openui_is_ident_continue(chars[index]) {
          index += 1
        }
        let text = source.substring(start=start + 1, end=index)
        let kind = if ch == '$' {
          OpenUiTokenKind::State(text)
        } else {
          OpenUiTokenKind::Function(text)
        }
        tokens.push({ kind, start, end: index, })
        previous_value = ch == '$'
        continue
      }
    }
    if ch == '"' || ch == '\'' {
      let quote = ch
      index += 1
      let value : Array[Char] = []
      while index < length {
        let current = chars[index]
        if current == quote {
          index += 1
          break
        }
        if current == '\\' && index + 1 < length {
          let escaped = chars[index + 1]
          let mut consumed = 2
          if quote == '"' {
            match escaped {
              '"' => value.push('"')
              '\\' => value.push('\\')
              '/' => value.push('/')
              'b' => value.push('\u{8}')
              'f' => value.push('\u{c}')
              'n' => value.push('\n')
              'r' => value.push('\r')
              't' => value.push('\t')
              'u' =>
                if index + 5 < length &&
                  openui_hex_value(chars[index + 2]) is Some(_) &&
                  openui_hex_value(chars[index + 3]) is Some(_) &&
                  openui_hex_value(chars[index + 4]) is Some(_) &&
                  openui_hex_value(chars[index + 5]) is Some(_) {
                  let mut code = 0
                  let mut offset = 2
                  while offset < 6 {
                    code = code * 16 +
                      openui_hex_value(chars[index + offset]).unwrap()
                    offset += 1
                  }
                  value.push(Char::from_int(code))
                  consumed = 6
                } else {
                  value.push('\\')
                  value.push('u')
                }
              _ => {
                value.push('\\')
                value.push(escaped)
              }
            }
          } else {
            match escaped {
              '\'' => value.push('\'')
              '\\' => value.push('\\')
              'n' => value.push('\n')
              't' => value.push('\t')
              _ => {
                value.push('\\')
                value.push(escaped)
              }
            }
          }
          index += consumed
          continue
        }
        value.push(current)
        index += 1
      }
      let text = String::from_array(value)
      tokens.push({ kind: OpenUiTokenKind::StringLit(text), start, end: index, })
      previous_value = true
      continue
    }
    let number_start = openui_is_digit(ch) ||
      (
        ch == '-' &&
        index + 1 < length &&
        openui_is_digit(chars[index + 1]) &&
        !previous_value
      )
    if ch == '-' && !number_start {
      tokens.push({
        kind: OpenUiTokenKind::Op(OpenUiOp::Minus),
        start,
        end: index + 1,
      })
      previous_value = false
      index += 1
      continue
    }
    if number_start {
      index += 1
      while index < length && openui_is_digit(chars[index]) {
        index += 1
      }
      if index + 1 < length &&
        chars[index] == '.' &&
        openui_is_digit(chars[index + 1]) {
        index += 2
        while index < length && openui_is_digit(chars[index]) {
          index += 1
        }
      }
      let mut dangling_exponent = false
      if index < length && (chars[index] == 'e' || chars[index] == 'E') {
        index += 1
        let mut exponent_digits = 0
        if index < length && (chars[index] == '+' || chars[index] == '-') {
          index += 1
        }
        while index < length && openui_is_digit(chars[index]) {
          index += 1
          exponent_digits += 1
        }
        dangling_exponent = exponent_digits == 0
      }
      let text = source.substring(start~, end=index)
      let value = if dangling_exponent {
        0.0
      } else {
        openui_parse_number(text)
      }
      tokens.push({
        kind: OpenUiTokenKind::NumberLit(value),
        start,
        end: index,
      })
      previous_value = true
      continue
    }
    let two = if index + 1 < length {
      source.substring(start=index, end=index + 2)
    } else {
      ""
    }
    let op = match two {
      "==" => Some(OpenUiOp::Eq)
      "!=" => Some(OpenUiOp::Ne)
      ">=" => Some(OpenUiOp::Ge)
      "<=" => Some(OpenUiOp::Le)
      "&&" => Some(OpenUiOp::And)
      "||" => Some(OpenUiOp::Or)
      _ => None
    }
    if op is Some(operator) {
      tokens.push({
        kind: OpenUiTokenKind::Op(operator),
        start,
        end: index + 2,
      })
      previous_value = false
      index += 2
      continue
    }
    let single : OpenUiTokenKind? = match ch {
      '=' => Some(OpenUiTokenKind::Op(OpenUiOp::Assign))
      '>' => Some(OpenUiTokenKind::Op(OpenUiOp::Gt))
      '<' => Some(OpenUiTokenKind::Op(OpenUiOp::Lt))
      '+' => Some(OpenUiTokenKind::Op(OpenUiOp::Plus))
      '*' => Some(OpenUiTokenKind::Op(OpenUiOp::Star))
      '/' => Some(OpenUiTokenKind::Op(OpenUiOp::Slash))
      '%' => Some(OpenUiTokenKind::Op(OpenUiOp::Percent))
      '&' => Some(OpenUiTokenKind::Op(OpenUiOp::And))
      '|' => Some(OpenUiTokenKind::Op(OpenUiOp::Or))
      '!' => Some(OpenUiTokenKind::Op(OpenUiOp::Not))
      '(' => Some(OpenUiTokenKind::LParen)
      ')' => Some(OpenUiTokenKind::RParen)
      '[' => Some(OpenUiTokenKind::LBracket)
      ']' => Some(OpenUiTokenKind::RBracket)
      '{' => Some(OpenUiTokenKind::LBrace)
      '}' => Some(OpenUiTokenKind::RBrace)
      ',' => Some(OpenUiTokenKind::Comma)
      '.' => Some(OpenUiTokenKind::Dot)
      '?' => Some(OpenUiTokenKind::Question)
      ':' => Some(OpenUiTokenKind::Colon)
      _ => None
    }
    match single {
      Some(kind) => {
        tokens.push({ kind, start, end: index + 1, })
        previous_value = openui_token_is_value(kind)
      }
      None => ()
    }
    index += 1
  }
  tokens.push({ kind: OpenUiTokenKind::Eof, start: length, end: length, })
  tokens
}
