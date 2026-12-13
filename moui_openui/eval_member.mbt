///|
fn openui_member_value(base : OpenUiValue, field : String) -> OpenUiValue {
  if field == "length" {
    if base is OpenUiValue::Array(items) {
      return OpenUiValue::Number(items.length().to_double())
    }
  }
  match base {
    OpenUiValue::Object(fields) =>
      fields.get(field).unwrap_or(OpenUiValue::Null)
    OpenUiValue::Component(component) => component.prop_or_null(field)
    OpenUiValue::Array(items) => {
      let output : Array[OpenUiValue] = []
      let numeric = field.length() > 0 &&
        field.to_array().all(ch => ch >= '0' && ch <= '9')
      for item in items {
        if numeric {
          let position = openui_parse_number(field).to_int()
          match item {
            OpenUiValue::Array(values) =>
              if position >= 0 && position < values.length() {
                output.push(values[position])
              } else {
                output.push(OpenUiValue::Null)
              }
            OpenUiValue::String(text) =>
              if position >= 0 && position < text.length() {
                output.push(
                  OpenUiValue::String(
                    text.substring(start=position, end=position + 1),
                  ),
                )
              } else {
                output.push(OpenUiValue::Null)
              }
            _ => output.push(OpenUiValue::Null)
          }
        } else {
          output.push(openui_member_value(item, field))
        }
      }
      OpenUiValue::Array(output)
    }
    _ => OpenUiValue::Null
  }
}

///|
fn openui_index_value(base : OpenUiValue, index : OpenUiValue) -> OpenUiValue {
  match base {
    OpenUiValue::Array(items) => {
      let position = index.to_number().to_int()
      if position >= 0 && position < items.length() {
        items[position]
      } else {
        OpenUiValue::Null
      }
    }
    OpenUiValue::Object(fields) =>
      match index {
        OpenUiValue::String(key) => fields.get(key).unwrap_or(OpenUiValue::Null)
        OpenUiValue::Number(number) =>
          fields.get(number.to_string()).unwrap_or(OpenUiValue::Null)
        _ => OpenUiValue::Null
      }
    OpenUiValue::String(text) => {
      let position = index.to_number().to_int()
      if position >= 0 && position < text.length() {
        OpenUiValue::String(text.substring(start=position, end=position + 1))
      } else {
        OpenUiValue::Null
      }
    }
    _ => OpenUiValue::Null
  }
}
