///|
/// `moui.project.json` 的纯两面：渲染（写）与解析+校验（读）。读盘由调用方
/// 负责（CLI 的 `read_project_manifest`），本包只吃文本。

///|
fn manifest_json(manifest : ProjectManifest) -> Json {
  let file_associations : Array[Json] = []
  for association in manifest.file_associations {
    file_associations.push(
      Json::object(
        Map([
          ("extension", Json::string(association.extension)),
          ("mimeType", Json::string(association.mime_type)),
          ("handler", Json::string(association.handler)),
        ]),
      ),
    )
  }
  let url_schemes : Array[Json] = []
  for registration in manifest.url_schemes {
    url_schemes.push(
      Json::object(
        Map([
          ("scheme", Json::string(registration.scheme)),
          ("handler", Json::string(registration.handler)),
        ]),
      ),
    )
  }
  let root : Map[String, Json] = Map([
    ("schemaVersion", Json(manifest.schema_version)),
    ("id", Json(manifest.id)),
    ("title", Json(manifest.title)),
    ("module", Json(manifest.module_name)),
    ("mouiVersion", Json(manifest.moui_version)),
    ("renderer", Json(manifest.renderer)),
    ("platforms", Json(manifest.platforms)),
    ("fileAssociations", Json::array(file_associations)),
    ("urlSchemes", Json::array(url_schemes)),
  ])
  match manifest.bundle_id {
    Some(value) => root["bundleId"] = Json(value)
    None => ()
  }
  Json::object(root)
}

///|
pub fn ProjectManifest::to_json_text(self : ProjectManifest) -> String {
  manifest_json(self).stringify(indent=2) + "\n"
}

///|
fn required_json_string(
  fields : Map[String, Json],
  key : String,
) -> Result[String, String] {
  match fields.get(key) {
    Some(String(value)) if value != "" => Ok(value)
    _ => Err("moui.project.json is missing string field: " + key)
  }
}

///|
fn manifest_scheme_valid(scheme : String) -> Bool {
  if scheme == "" || scheme.length() > 64 {
    return false
  }
  let chars = scheme.to_array()
  let first = chars[0].to_int()
  if first < 97 || first > 122 {
    return false
  }
  for index in 1..<chars.length() {
    let code = chars[index].to_int()
    if !((code >= 97 && code <= 122) ||
      (code >= 48 && code <= 57) ||
      code == 43 ||
      code == 45 ||
      code == 46) {
      return false
    }
  }
  true
}

///|
fn manifest_extension_valid(extension : String) -> Bool {
  if extension == "" || extension.length() > 32 || extension.has_prefix(".") {
    return false
  }
  for ch in extension.to_array() {
    let code = ch.to_int()
    if !((code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) ||
      (code >= 48 && code <= 57) ||
      code == 95 ||
      code == 43 ||
      code == 45) {
      return false
    }
  }
  true
}

///|
fn manifest_mime_type_valid(mime_type : String) -> Bool {
  if mime_type == "" || mime_type.trim().to_owned() != mime_type {
    return false
  }
  let chars = mime_type.to_array()
  let mut slash_count = 0
  for index in 0..<chars.length() {
    let ch = chars[index]
    let code = ch.to_int()
    if code < 33 || code > 126 {
      return false
    }
    if ch == '/' {
      slash_count = slash_count + 1
      if index == 0 || index == chars.length() - 1 {
        return false
      }
    }
  }
  slash_count == 1
}

///|
fn manifest_file_associations(
  fields : Map[String, Json],
  default_handler : String,
) -> Result[Array[ManifestFileAssociation], String] {
  let values = match fields.get("fileAssociations") {
    Some(Array(values)) => values
    Some(_) => return Err("moui.project.json fileAssociations must be an array")
    None => return Ok([])
  }
  let result : Array[ManifestFileAssociation] = []
  let seen : Map[String, Bool] = Map([])
  for value in values {
    guard value is Object(entry) else {
      return Err("moui.project.json fileAssociations must contain objects")
    }
    let extension = match entry.get("extension") {
      Some(String(value)) if value != "" => value
      _ =>
        return Err(
          "moui.project.json fileAssociations entry is missing extension",
        )
    }
    let mime_type = match entry.get("mimeType") {
      Some(String(value)) if value != "" => value
      _ =>
        return Err(
          "moui.project.json fileAssociations entry is missing mimeType",
        )
    }
    let handler = match entry.get("handler") {
      Some(String(value)) if value.trim().to_owned() != "" => value
      Some(_) =>
        return Err(
          "moui.project.json fileAssociations handler must be a non-empty string",
        )
      None => default_handler
    }
    if !manifest_extension_valid(extension) ||
      !manifest_mime_type_valid(mime_type) ||
      handler.trim().to_owned() == "" {
      return Err(
        "moui.project.json fileAssociations entry has an invalid extension, mimeType, or handler",
      )
    }
    if seen.contains(extension) {
      return Err(
        "moui.project.json contains duplicate file association extension: " +
        extension,
      )
    }
    seen[extension] = true
    result.push({ extension, mime_type, handler, })
  }
  Ok(result)
}

///|
fn manifest_url_schemes(
  fields : Map[String, Json],
  default_handler : String,
) -> Result[Array[ManifestUrlScheme], String] {
  let values = match fields.get("urlSchemes") {
    Some(Array(values)) => values
    Some(_) => return Err("moui.project.json urlSchemes must be an array")
    None => return Ok([])
  }
  let result : Array[ManifestUrlScheme] = []
  let seen : Map[String, Bool] = Map([])
  for value in values {
    guard value is Object(entry) else {
      return Err("moui.project.json urlSchemes must contain objects")
    }
    let scheme = match entry.get("scheme") {
      Some(String(value)) if value != "" => value
      _ => return Err("moui.project.json urlSchemes entry is missing scheme")
    }
    let handler = match entry.get("handler") {
      Some(String(value)) if value.trim().to_owned() != "" => value
      Some(_) =>
        return Err(
          "moui.project.json urlSchemes handler must be a non-empty string",
        )
      None => default_handler
    }
    if !manifest_scheme_valid(scheme) || handler.trim().to_owned() == "" {
      return Err(
        "moui.project.json urlSchemes entry has an invalid scheme or handler",
      )
    }
    if seen.contains(scheme) {
      return Err("moui.project.json contains duplicate URL scheme: " + scheme)
    }
    seen[scheme] = true
    result.push({ scheme, handler, })
  }
  Ok(result)
}

///|
pub fn parse_project_manifest(text : String) -> Result[ProjectManifest, String] {
  let parsed = @json.parse(text) catch {
    _ => return Err("moui.project.json is invalid JSON")
  }
  guard parsed is Object(fields) else {
    return Err("moui.project.json root must be an object")
  }
  guard fields.get("schemaVersion") is Some(Number(1.0, repr=_)) else {
    return Err("moui.project.json schemaVersion must be 1")
  }
  let id = match required_json_string(fields, "id") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let title = match required_json_string(fields, "title") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let module_name = match required_json_string(fields, "module") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let moui_version = match required_json_string(fields, "mouiVersion") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let renderer = match fields.get("renderer") {
    Some(String(value)) =>
      match normalize_renderer(value) {
        Some(renderer) => renderer
        None =>
          return Err(
            "moui.project.json renderer must be skia or sun, got: " + value,
          )
      }
    Some(_) => return Err("moui.project.json renderer must be a string")
    None => default_renderer
  }
  let platforms = match fields.get("platforms") {
    Some(Array(values)) => {
      let result : Array[String] = []
      for value in values {
        match value {
          String(name) => result.push(name)
          _ => return Err("moui.project.json platforms must contain strings")
        }
      }
      result
    }
    _ => return Err("moui.project.json is missing array field: platforms")
  }
  let bundle_id = match fields.get("bundleId") {
    Some(String(value)) => Some(value)
    Some(_) => return Err("moui.project.json bundleId must be a string")
    None => None
  }
  let default_handler = match bundle_id {
    Some(value) if value.trim().to_owned() != "" => value
    _ => id
  }
  let file_associations = match
    manifest_file_associations(fields, default_handler) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let url_schemes = match manifest_url_schemes(fields, default_handler) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let manifest : ProjectManifest = {
    schema_version: 1,
    id,
    title,
    module_name,
    moui_version,
    renderer,
    platforms,
    bundle_id,
    file_associations,
    url_schemes,
  }
  let options : ProjectOptions = {
    target: ".",
    id: manifest.id,
    module_name: manifest.module_name,
    title: manifest.title,
    moui_version: manifest.moui_version,
    moui_skia_renderer_version: default_moui_skia_renderer_dependency_version,
    renderer: manifest.renderer,
    template: "counter",
    platforms: manifest.platforms,
    bundle_id: manifest.bundle_id,
  }
  match validate_project_options(options) {
    Ok(_) => ()
    Err(message) => return Err("moui.project.json is invalid: " + message)
  }
  if manifest.platforms.is_empty() {
    return Err("moui.project.json platforms must not be empty")
  }
  let seen : Map[String, Bool] = Map([])
  for platform in manifest.platforms {
    if seen.contains(platform) {
      return Err("moui.project.json contains duplicate platform: " + platform)
    }
    seen[platform] = true
  }
  Ok(manifest)
}
