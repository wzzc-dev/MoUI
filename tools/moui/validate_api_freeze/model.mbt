///|
struct TierSpec {
  name : String
  roots : Array[String]
}

///|
struct FreezePolicy {
  release_line : String
  tiers : Array[TierSpec]
}

///|
struct ManifestPackage {
  root : String
  path : String
  package_name : String
  tier : String
  declarations : Array[String]
}

///|
struct Approval {
  kind : String
  line_at_approval : String
  release : String
  release_note : String
  exception : String
  packages : Array[String]
  added : Array[String]
  changed : Array[String]
  removed : Array[String]
  declaration_count : Int32
}

///|
struct Manifest {
  schema_version : Int32
  release_line : String
  policy : String
  packages : Array[ManifestPackage]
  approvals : Array[Approval]
}

///|
fn json_string_field(fields : Map[String, Json], name : String) -> String? {
  match fields.get(name) {
    Some(Json::String(value)) => Some(value)
    _ => None
  }
}

///|
fn json_int_field(fields : Map[String, Json], name : String) -> Int32? {
  match fields.get(name) {
    Some(Json::Number(value, repr=_)) => Some(value.to_int())
    _ => None
  }
}

///|
fn json_object_field(
  fields : Map[String, Json],
  name : String,
) -> Map[String, Json]? {
  match fields.get(name) {
    Some(Json::Object(value)) => Some(value)
    _ => None
  }
}

///|
fn json_string_array(value : Json?) -> Array[String] {
  let result : Array[String] = []
  match value {
    Some(Json::Array(values)) =>
      for item in values {
        match item {
          Json::String(text) => result.push(text)
          _ => ()
        }
      }
    _ => ()
  }
  result
}

///|
fn json_string_array_field(
  fields : Map[String, Json],
  name : String,
) -> Array[String] {
  json_string_array(fields.get(name))
}

///|
fn load_policy(repo_root : String) -> Result[FreezePolicy, String] {
  let relative = "checks/compatibility-policy.json"
  let path = @tools.resolve_path(repo_root, relative)
  let text = match @tools.read_required_text(path, "compatibility policy") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let json = @json.parse(text) catch {
    _ => return Err(relative + " is not valid JSON")
  }
  let fields = match json {
    Json::Object(value) => value
    _ => return Err(relative + " must be an object")
  }
  let release_line = match json_string_field(fields, "currentReleaseLine") {
    Some(value) => value
    None => return Err(relative + " is missing currentReleaseLine")
  }
  let tier_object = match json_object_field(fields, "apiTiers") {
    Some(value) => value
    None => return Err(relative + " is missing apiTiers")
  }
  let tiers : Array[TierSpec] = []
  for name in ["stable", "integration", "advanced"] {
    let roots = json_string_array(tier_object.get(name))
    if !roots.is_empty() {
      tiers.push({ name, roots, })
    }
  }
  Ok({ release_line, tiers, })
}

///|
fn manifest_package_from_json(
  value : Json,
  index : Int32,
) -> Result[ManifestPackage, String] {
  let label = "packages[" + index.to_string() + "]"
  let fields = match value {
    Json::Object(value) => value
    _ => return Err(label + " must be an object")
  }
  let root = match json_string_field(fields, "root") {
    Some(value) if value != "" => value
    _ => return Err(label + ".root must be a non-empty string")
  }
  let path = match json_string_field(fields, "path") {
    Some(value) if value != "" => value
    _ => return Err(label + ".path must be a non-empty string")
  }
  let package_name = match json_string_field(fields, "package") {
    Some(value) if value != "" => value
    _ => return Err(label + ".package must be a non-empty string")
  }
  let tier = match json_string_field(fields, "tier") {
    Some(value) if value != "" => value
    _ => return Err(label + ".tier must be a non-empty string")
  }
  let declarations = json_string_array_field(fields, "declarations")
  if declarations.is_empty() {
    return Err(label + ".declarations must list at least one declaration")
  }
  Ok({ root, path, package_name, tier, declarations, })
}

///|
fn approval_from_json(value : Json, index : Int32) -> Result[Approval, String] {
  let label = "approvals[" + index.to_string() + "]"
  let fields = match value {
    Json::Object(value) => value
    _ => return Err(label + " must be an object")
  }
  let kind = match json_string_field(fields, "kind") {
    Some(value) if value != "" => value
    _ => return Err(label + ".kind must be a non-empty string")
  }
  let line_at_approval = match json_string_field(fields, "lineAtApproval") {
    Some(value) => value
    None => return Err(label + ".lineAtApproval must be a string")
  }
  let release = match json_string_field(fields, "release") {
    Some(value) => value
    None => ""
  }
  let release_note = match json_string_field(fields, "releaseNote") {
    Some(value) => value
    None => ""
  }
  let exception = match json_string_field(fields, "exception") {
    Some(value) => value
    None => ""
  }
  let declaration_count = match json_int_field(fields, "declarationCount") {
    Some(value) => value
    None => 0
  }
  Ok({
    kind,
    line_at_approval,
    release,
    release_note,
    exception,
    packages: json_string_array_field(fields, "packages"),
    added: json_string_array_field(fields, "added"),
    changed: json_string_array_field(fields, "changed"),
    removed: json_string_array_field(fields, "removed"),
    declaration_count,
  })
}

///|
fn load_manifest(repo_root : String) -> Result[Manifest, String] {
  let relative = "checks/api-freeze.json"
  let path = @tools.resolve_path(repo_root, relative)
  let text = match @tools.read_required_text(path, "API freeze manifest") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let json = @json.parse(text) catch {
    _ => return Err(relative + " is not valid JSON")
  }
  let fields = match json {
    Json::Object(value) => value
    _ => return Err(relative + " must be an object")
  }
  let schema_version = match json_int_field(fields, "schemaVersion") {
    Some(value) => value
    None => return Err(relative + " is missing schemaVersion")
  }
  let release_line = match json_string_field(fields, "releaseLine") {
    Some(value) => value
    None => return Err(relative + " is missing releaseLine")
  }
  let policy = match json_string_field(fields, "policy") {
    Some(value) => value
    None => return Err(relative + " is missing policy")
  }
  let packages : Array[ManifestPackage] = []
  match fields.get("packages") {
    Some(Json::Array(values)) =>
      for index, value in values {
        match manifest_package_from_json(value, index) {
          Ok(entry) => packages.push(entry)
          Err(message) => return Err(relative + ": " + message)
        }
      }
    _ => return Err(relative + " is missing packages")
  }
  let approvals : Array[Approval] = []
  match fields.get("approvals") {
    Some(Json::Array(values)) =>
      for index, value in values {
        match approval_from_json(value, index) {
          Ok(approval) => approvals.push(approval)
          Err(message) => return Err(relative + ": " + message)
        }
      }
    _ => return Err(relative + " is missing approvals")
  }
  Ok({ schema_version, release_line, policy, packages, approvals, })
}

///|
fn json_strings(values : Array[String]) -> Json {
  let items : Array[Json] = []
  for value in values {
    items.push(Json::string(value))
  }
  Json::array(items)
}

///|
fn manifest_to_json(manifest : Manifest) -> Json {
  let packages : Array[Json] = []
  for entry in manifest.packages {
    packages.push(
      Json::object(
        Map([
          ("root", Json::string(entry.root)),
          ("path", Json::string(entry.path)),
          ("package", Json::string(entry.package_name)),
          ("tier", Json::string(entry.tier)),
          ("declarations", json_strings(entry.declarations)),
        ]),
      ),
    )
  }
  let approvals : Array[Json] = []
  for approval in manifest.approvals {
    approvals.push(
      Json::object(
        Map([
          ("kind", Json::string(approval.kind)),
          ("lineAtApproval", Json::string(approval.line_at_approval)),
          ("release", Json::string(approval.release)),
          ("releaseNote", Json::string(approval.release_note)),
          ("exception", Json::string(approval.exception)),
          ("packages", json_strings(approval.packages)),
          ("added", json_strings(approval.added)),
          ("changed", json_strings(approval.changed)),
          ("removed", json_strings(approval.removed)),
          (
            "declarationCount",
            Json::number(
              approval.declaration_count.to_double(),
              repr=approval.declaration_count.to_string(),
            ),
          ),
        ]),
      ),
    )
  }
  Json::object(
    Map([
      ("schemaVersion", Json::number(1.0, repr="1")),
      ("releaseLine", Json::string(manifest.release_line)),
      ("policy", Json::string(manifest.policy)),
      ("packages", Json::array(packages)),
      ("approvals", Json::array(approvals)),
    ]),
  )
}

///|
fn declaration_count(packages : Array[ManifestPackage]) -> Int32 {
  let mut total = 0
  for entry in packages {
    total += entry.declarations.length()
  }
  total
}
