///|
fn openui_eval_builtin(
  context : OpenUiEvalContext,
  name : String,
  args : Array[OpenUiValue],
) -> OpenUiValue? {
  match name {
    "Count" => {
      let count = if args.length() >= 1 && args[0] is OpenUiValue::Array(items) {
        items.length()
      } else {
        0
      }
      Some(OpenUiValue::Number(count.to_double()))
    }
    "First" => Some(openui_builtin_first(args, false))
    "Last" => Some(openui_builtin_first(args, true))
    "Sum" => Some(OpenUiValue::Number(openui_builtin_numeric_total(args, 0)))
    "Avg" => Some(OpenUiValue::Number(openui_builtin_numeric_avg(args)))
    "Min" => Some(OpenUiValue::Number(openui_builtin_minmax(args, true)))
    "Max" => Some(OpenUiValue::Number(openui_builtin_minmax(args, false)))
    "Filter" => Some(openui_builtin_filter(args))
    "Sort" => Some(openui_builtin_sort(args))
    "Round" => Some(openui_builtin_numeric_map(args, 0, "round"))
    "Abs" => Some(openui_builtin_numeric_map(args, 0, "abs"))
    "Floor" => Some(openui_builtin_numeric_map(args, 0, "floor"))
    "Ceil" => Some(openui_builtin_numeric_map(args, 0, "ceil"))
    _ => {
      let _ = context
      None
    }
  }
}

///|
fn openui_builtin_first(args : Array[OpenUiValue], last : Bool) -> OpenUiValue {
  if args.length() < 1 {
    return OpenUiValue::Null
  }
  let items = match openui_value_array(args[0]) {
    Some(values) => values
    None => return OpenUiValue::Null
  }
  if items.length() == 0 {
    return OpenUiValue::Null
  }
  if last {
    items[items.length() - 1]
  } else {
    items[0]
  }
}

///|
fn openui_builtin_numeric_total(
  args : Array[OpenUiValue],
  depth : Int32,
) -> Double {
  if args.length() < 1 {
    return 0.0
  }
  openui_numeric_sum(args[0], depth)
}

///|
fn openui_numeric_sum(value : OpenUiValue, depth : Int32) -> Double {
  match value {
    OpenUiValue::Array(items) => {
      let mut total = 0.0
      for item in items {
        total += if item is OpenUiValue::Array(_) && depth < 64 {
          openui_numeric_sum(item, depth + 1)
        } else {
          item.to_number()
        }
      }
      total
    }
    _ => value.to_number()
  }
}

///|
fn openui_builtin_numeric_avg(args : Array[OpenUiValue]) -> Double {
  if args.length() < 1 {
    return 0.0
  }
  let items = match openui_value_array(args[0]) {
    Some(values) => values
    None => return 0.0
  }
  if items.length() == 0 {
    return 0.0
  }
  openui_numeric_sum(args[0], 0) / items.length().to_double()
}

///|
fn openui_builtin_minmax(args : Array[OpenUiValue], minimum : Bool) -> Double {
  if args.length() < 1 {
    return 0.0
  }
  let items = match openui_value_array(args[0]) {
    Some(values) => values
    None => return 0.0
  }
  if items.length() == 0 {
    return 0.0
  }
  let mut result = items[0].to_number()
  for index in 1..<items.length() {
    let number = items[index].to_number()
    if minimum {
      if number < result {
        result = number
      }
    } else if number > result {
      result = number
    }
  }
  result
}

///|
fn openui_field_value(value : OpenUiValue, field : String) -> OpenUiValue {
  if field == "" {
    return value
  }
  let segments = field.split(".").to_array()
  let mut current = value
  for raw in segments {
    current = openui_member_value(current, raw.to_string())
  }
  current
}

///|
fn openui_builtin_filter(args : Array[OpenUiValue]) -> OpenUiValue {
  if args.length() < 1 {
    return OpenUiValue::Array([])
  }
  let items = match openui_value_array(args[0]) {
    Some(values) => values
    None => return OpenUiValue::Array([])
  }
  let field = if args.length() >= 2 { args[1].to_text() } else { "" }
  let op = if args.length() >= 3 { args[2].to_text() } else { "==" }
  let expected = if args.length() >= 4 { args[3] } else { OpenUiValue::Null }
  let output : Array[OpenUiValue] = []
  for item in items {
    let actual = openui_field_value(item, field)
    let matches = match op {
      "==" => openui_loose_equal(actual, expected)
      "!=" => !openui_loose_equal(actual, expected)
      ">" => actual.to_number() > expected.to_number()
      "<" => actual.to_number() < expected.to_number()
      ">=" => actual.to_number() >= expected.to_number()
      "<=" => actual.to_number() <= expected.to_number()
      "contains" => actual.to_text().contains(expected.to_text())
      _ => false
    }
    if matches {
      output.push(item)
    }
  }
  OpenUiValue::Array(output)
}

///|
fn openui_builtin_sort(args : Array[OpenUiValue]) -> OpenUiValue {
  if args.length() < 1 {
    return OpenUiValue::Array([])
  }
  let items = match openui_value_array(args[0]) {
    Some(values) => values
    None => return args[0]
  }
  let field = if args.length() >= 2 { args[1].to_text() } else { "" }
  let descending = args.length() >= 3 && args[2].to_text() == "desc"
  let copy : Array[OpenUiValue] = []
  for item in items {
    copy.push(item)
  }
  openui_stable_sort(copy, field, descending)
  OpenUiValue::Array(copy)
}

///|
fn openui_stable_sort(
  items : Array[OpenUiValue],
  field : String,
  descending : Bool,
) -> Unit {
  let mut index = 1
  while index < items.length() {
    let current = items[index]
    let mut position = index
    while position > 0 {
      let previous = items[position - 1]
      let order = openui_compare_values(
        openui_field_value(previous, field),
        openui_field_value(current, field),
      )
      let should_move = if descending { order < 0 } else { order > 0 }
      if !should_move {
        break
      }
      items[position] = previous
      position -= 1
    }
    items[position] = current
    index += 1
  }
}

///|
fn openui_compare_values(left : OpenUiValue, right : OpenUiValue) -> Int32 {
  let numeric_pair = match (left, right) {
    (OpenUiValue::Number(_), OpenUiValue::Number(_)) => true
    (OpenUiValue::String(a), OpenUiValue::String(b)) =>
      openui_is_number_string(a) && openui_is_number_string(b)
    _ => false
  }
  if numeric_pair {
    let left_number = left.to_number()
    let right_number = right.to_number()
    if left_number < right_number {
      -1
    } else if left_number > right_number {
      1
    } else {
      0
    }
  } else {
    openui_collation_compare(left.to_text(), right.to_text())
  }
}

///|
fn openui_is_number_string(text : String) -> Bool {
  let trimmed = text.trim()
  let chars = trimmed.to_array()
  let length = chars.length()
  if length == 0 {
    return false
  }
  let mut index = 0
  if chars[index] == '+' || chars[index] == '-' {
    index += 1
  }
  let mut digits = 0
  while index < length && chars[index] >= '0' && chars[index] <= '9' {
    digits += 1
    index += 1
  }
  if index < length && chars[index] == '.' {
    index += 1
    while index < length && chars[index] >= '0' && chars[index] <= '9' {
      digits += 1
      index += 1
    }
  }
  if digits == 0 {
    return false
  }
  if index < length && (chars[index] == 'e' || chars[index] == 'E') {
    index += 1
    if index < length && (chars[index] == '+' || chars[index] == '-') {
      index += 1
    }
    let mut exponent_digits = 0
    while index < length && chars[index] >= '0' && chars[index] <= '9' {
      exponent_digits += 1
      index += 1
    }
    if exponent_digits == 0 {
      return false
    }
  }
  index == length
}

///|
/// Deterministic approximation of the reference locale collation: accents
/// fold to their base letter, lowercase sorts before uppercase on a tie, and
/// fully numeric strings compare numerically.
fn openui_collation_compare(left : String, right : String) -> Int32 {
  let left_chars = left.to_array()
  let right_chars = right.to_array()
  let limit = if left_chars.length() < right_chars.length() {
    left_chars.length()
  } else {
    right_chars.length()
  }
  let mut index = 0
  while index < limit {
    let left_fold = openui_fold_char(left_chars[index]).to_int()
    let right_fold = openui_fold_char(right_chars[index]).to_int()
    if left_fold < right_fold {
      return -1
    }
    if left_fold > right_fold {
      return 1
    }
    let left_rank = openui_case_rank(left_chars[index])
    let right_rank = openui_case_rank(right_chars[index])
    if left_rank < right_rank {
      return -1
    }
    if left_rank > right_rank {
      return 1
    }
    index += 1
  }
  if left_chars.length() < right_chars.length() {
    -1
  } else if left_chars.length() > right_chars.length() {
    1
  } else {
    0
  }
}

///|
fn openui_fold_char(ch : Char) -> Char {
  let code = ch.to_int()
  if code >= 65 && code <= 90 {
    return Char::from_int(code + 32)
  }
  if (code >= 192 && code <= 197) ||
    (code >= 224 && code <= 229) ||
    code == 198 ||
    code == 230 {
    return 'a'
  }
  if code == 199 || code == 231 {
    return 'c'
  }
  if (code >= 200 && code <= 203) || (code >= 232 && code <= 235) {
    return 'e'
  }
  if (code >= 204 && code <= 207) || (code >= 236 && code <= 239) {
    return 'i'
  }
  if code == 209 || code == 241 {
    return 'n'
  }
  if (code >= 210 && code <= 214) ||
    (code >= 242 && code <= 246) ||
    code == 338 ||
    code == 339 {
    return 'o'
  }
  if (code >= 217 && code <= 220) || (code >= 249 && code <= 252) {
    return 'u'
  }
  if code == 221 || code == 253 || code == 255 {
    return 'y'
  }
  ch
}

///|
fn openui_case_rank(ch : Char) -> Int32 {
  let code = ch.to_int()
  if (code >= 65 && code <= 90) || (code >= 192 && code <= 220) || code == 221 {
    1
  } else {
    0
  }
}

///|
fn openui_builtin_numeric_map(
  args : Array[OpenUiValue],
  depth : Int32,
  operation : String,
) -> OpenUiValue {
  if args.length() < 1 {
    return OpenUiValue::Null
  }
  let decimals = if args.length() >= 2 { args[1].to_number() } else { 0.0 }
  openui_numeric_apply(args[0], decimals, depth, operation)
}

///|
fn openui_numeric_apply(
  value : OpenUiValue,
  decimals : Double,
  depth : Int32,
  operation : String,
) -> OpenUiValue {
  match value {
    OpenUiValue::Array(items) => {
      let output : Array[OpenUiValue] = []
      for item in items {
        if item is OpenUiValue::Array(_) && depth < 64 {
          output.push(
            openui_numeric_apply(item, decimals, depth + 1, operation),
          )
        } else {
          output.push(
            OpenUiValue::Number(
              openui_apply_numeric(item.to_number(), decimals, operation),
            ),
          )
        }
      }
      OpenUiValue::Array(output)
    }
    _ =>
      OpenUiValue::Number(
        openui_apply_numeric(value.to_number(), decimals, operation),
      )
  }
}

///|
fn openui_value_array(value : OpenUiValue) -> Array[OpenUiValue]? {
  match value {
    OpenUiValue::Array(items) => Some(items)
    _ => None
  }
}

///|
fn openui_apply_numeric(
  value : Double,
  decimals : Double,
  operation : String,
) -> Double {
  match operation {
    "round" => {
      let scale = openui_pow10(decimals.to_int())
      @math.floor(value * scale + 0.5) / scale
    }
    "abs" => if value < 0.0 { -value } else { value }
    "floor" => @math.floor(value)
    "ceil" => @math.ceil(value)
    _ => value
  }
}
