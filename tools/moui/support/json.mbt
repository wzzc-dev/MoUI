///|
pub fn object_at(
  value : Json?,
  label : String,
) -> Map[String, Json] raise SupportError {
  match value {
    Some(Json::Object(fields)) => fields
    _ => raise SupportError::Invalid(label + " must be a JSON object")
  }
}

///|
pub fn array_at(
  value : Json?,
  label : String,
) -> Array[Json] raise SupportError {
  match value {
    Some(Json::Array(items)) => items
    _ => raise SupportError::Invalid(label + " must be an array")
  }
}

///|
pub fn string_at(value : Json?, label : String) -> String raise SupportError {
  match value {
    Some(Json::String(text)) => text
    _ => raise SupportError::Invalid(label + " must be a string")
  }
}

///|
pub fn int_at(value : Json?, label : String) -> Int32 raise SupportError {
  match value {
    Some(Json::Number(number, repr=_)) if number.to_int().to_double() == number =>
      number.to_int()
    Some(Json::Number(_)) =>
      raise SupportError::Invalid(label + " must be an integer")
    _ => raise SupportError::Invalid(label + " must be a number")
  }
}

///|
pub fn string_field(
  fields : Map[String, Json],
  key : String,
  label : String,
) -> String raise SupportError {
  string_at(fields.get(key), label + "." + key)
}

///|
pub fn read_text(path : String, label : String) -> String raise SupportError {
  match @tools.read_required_text(path, label) {
    Ok(value) => value
    Err(message) => raise SupportError::Invalid(message)
  }
}

///|
pub fn write_text(
  path : String,
  text : String,
  label : String,
) -> Unit raise SupportError {
  match @tools.write_text_file(path, text, label) {
    Ok(_) => ()
    Err(message) => raise SupportError::Invalid(message)
  }
}

///|
pub fn read_json(repo_root : String, path : String) -> Json raise SupportError {
  let full_path = @tools.resolve_path(repo_root, path)
  if !@tools.file_exists(full_path) {
    raise SupportError::Invalid("missing metadata file: " + path)
  }
  let text = read_text(full_path, path)
  @json.parse(text) catch {
    err =>
      raise SupportError::Invalid(
        "invalid JSON in " + path + ": " + err.to_string(),
      )
  }
}
