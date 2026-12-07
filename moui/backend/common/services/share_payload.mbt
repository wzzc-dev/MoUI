///|
/// Decode and validate the `share.open` platform-channel payload. `title` and
/// `text` must be present as strings and may be empty; `url` is absent, null,
/// or a non-empty string. At least one field must be non-empty after trimming.
pub fn decode_share_request_payload(
  payload : String,
) -> Result[@app_services.ShareRequest, String] {
  let parsed = @json.parse(payload) catch {
    _ => return Err("share.open payload is not valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("share.open payload must be an object")
  }
  let title = match fields.get("title") {
    Some(String(value)) => value
    Some(_) => return Err("share.open title must be a string")
    None => return Err("share.open payload is missing title")
  }
  let text = match fields.get("text") {
    Some(String(value)) => value
    Some(_) => return Err("share.open text must be a string")
    None => return Err("share.open payload is missing text")
  }
  let url = match fields.get("url") {
    Some(String(value)) if value.trim().to_owned() != "" => Some(value)
    Some(String(_)) =>
      return Err("share.open url must be non-empty when provided")
    Some(Null) => None
    None => None
    Some(_) => return Err("share.open url must be a string or null")
  }
  if title.trim().to_owned() == "" &&
    text.trim().to_owned() == "" &&
    url == None {
    return Err(
      "share.open payload must contain a non-empty title, text, or url",
    )
  }
  Ok(@app_services.ShareRequest::new(title~, text~, url~))
}
