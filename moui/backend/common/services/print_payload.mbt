///|
/// Decode and validate the `print.document` platform-channel payload.
/// `title` must be present as a string and may be empty; `text` must be a
/// non-empty string containing at least one non-whitespace character;
/// `mime_type` must be present as a string, with an empty value normalized to
/// `text/plain`. Only text/plain is supported.
pub fn decode_print_request_payload(
  payload : String,
) -> Result[@app_services.PrintRequest, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("print.document payload is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("print.document payload must be an object")
  }
  let title = match fields.get("title") {
    Some(String(value)) => value
    Some(_) => return Err("print.document title must be a string")
    None => return Err("print.document payload is missing title")
  }
  let text = match fields.get("text") {
    Some(String(value)) => value
    Some(_) => return Err("print.document text must be a string")
    None => return Err("print.document payload is missing text")
  }
  if text.trim().to_owned() == "" {
    return Err(
      "print.document text must contain at least one non-whitespace character",
    )
  }
  let mime_type = match fields.get("mime_type") {
    Some(String(value)) if value == "" || value == "text/plain" => "text/plain"
    Some(String(value)) =>
      return Err(
        "print.document unsupported mime_type: " +
        value +
        "; only text/plain is supported",
      )
    Some(_) => return Err("print.document mime_type must be a string")
    None => return Err("print.document payload is missing mime_type")
  }
  Ok(@app_services.PrintRequest::new(title~, text~, mime_type~))
}
