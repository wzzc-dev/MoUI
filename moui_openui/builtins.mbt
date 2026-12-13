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
  let left_number = left.to_number()
  let right_number = right.to_number()
  let numeric_pair = match (left, right) {
    (OpenUiValue::Number(_), OpenUiValue::Number(_)) => true
    (OpenUiValue::String(a), OpenUiValue::String(b)) =>
      openui_parse_number(a) != 0.0 ||
      a.trim() == "0" ||
      openui_parse_number(b) != 0.0 ||
      b.trim() == "0"
    _ => false
  }
  if numeric_pair {
    if left_number < right_number {
      -1
    } else if left_number > right_number {
      1
    } else {
      0
    }
  } else {
    let left_text = left.to_text()
    let right_text = right.to_text()
    if left_text < right_text {
      -1
    } else if left_text > right_text {
      1
    } else {
      0
    }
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
