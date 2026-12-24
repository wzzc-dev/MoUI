///|
/// Pure schema-1 package manifest validation. The CLI generates these
/// manifests itself, so external projects never need a repository-local
/// validator script.
fn manifest_json_object(value : Json) -> Map[String, Json]? {
  match value {
    Json::Object(fields) => Some(fields)
    _ => None
  }
}

///|
fn manifest_json_number_is_one(value : Json?) -> Bool {
  match value {
    Some(Json::Number(number, repr=_)) => number == 1.0
    _ => false
  }
}

///|
fn manifest_json_string_field(
  fields : Map[String, Json],
  key : String,
) -> String? {
  match fields.get(key) {
    Some(Json::String(value)) if value.trim().to_owned() != "" => Some(value)
    _ => None
  }
}

///|
fn manifest_json_bool_field(fields : Map[String, Json], key : String) -> Bool? {
  match fields.get(key) {
    Some(Json::True) => Some(true)
    Some(Json::False) => Some(false)
    _ => None
  }
}

///|
fn manifest_require_string(
  fields : Map[String, Json],
  field : String,
  failures : Array[String],
) -> String {
  match manifest_json_string_field(fields, field) {
    Some(value) => value
    None => {
      failures.push("missing non-empty string field '" + field + "'")
      ""
    }
  }
}

///|
fn manifest_require_nested_string(
  fields : Map[String, Json],
  field : String,
  prefix : String,
  failures : Array[String],
) -> String {
  match manifest_json_string_field(fields, field) {
    Some(value) => value
    None => {
      failures.push(prefix + "." + field + " must be a non-empty string")
      ""
    }
  }
}

///|
fn manifest_require_nested_bool(
  fields : Map[String, Json],
  field : String,
  expected : Bool,
  prefix : String,
  failures : Array[String],
) -> Unit {
  match manifest_json_bool_field(fields, field) {
    Some(value) =>
      if value != expected {
        failures.push(
          prefix +
          "." +
          field +
          " must be " +
          (if expected { "true" } else { "false" }),
        )
      }
    None => failures.push(prefix + "." + field + " must be a boolean")
  }
}

///|
fn manifest_reject_nested_string(
  fields : Map[String, Json],
  field : String,
  prefix : String,
  failures : Array[String],
) -> Unit {
  if fields.get(field) is Some(_) {
    failures.push(prefix + "." + field + " must be absent in this state")
  }
}

///|
fn manifest_ascii_lower_char(char : Char) -> Char {
  let code = char.to_int()
  if code >= 65 && code <= 90 {
    (char.to_int() + 32).unsafe_to_char()
  } else {
    char
  }
}

///|
fn manifest_ascii_lower(value : String) -> String {
  let builder = StringBuilder()
  for char in value {
    builder.write_char(manifest_ascii_lower_char(char))
  }
  builder.to_string()
}

///|
fn validate_manifest_signing_state(
  manifest : Map[String, Json],
  failures : Array[String],
) -> String? {
  match manifest.get("signing") {
    None => None
    Some(Json::Object(fields)) => {
      let status = manifest_require_nested_string(
        fields, "status", "signing", failures,
      )
      match status {
        "unsigned" => {
          manifest_require_nested_bool(
            fields, "hardenedRuntime", false, "signing", failures,
          )
          manifest_require_nested_bool(
            fields, "timestamp", false, "signing", failures,
          )
          manifest_require_nested_bool(
            fields, "verified", false, "signing", failures,
          )
          manifest_reject_nested_string(fields, "identity", "signing", failures)
        }
        "signed" => {
          ignore(
            manifest_require_nested_string(
              fields, "identity", "signing", failures,
            ),
          )
          manifest_require_nested_bool(
            fields, "hardenedRuntime", true, "signing", failures,
          )
          manifest_require_nested_bool(
            fields, "timestamp", true, "signing", failures,
          )
          manifest_require_nested_bool(
            fields, "verified", true, "signing", failures,
          )
        }
        _ => failures.push("signing.status must be 'unsigned' or 'signed'")
      }
      Some(status)
    }
    Some(_) => {
      failures.push("signing must be an object")
      None
    }
  }
}

///|
fn validate_manifest_notarization_state(
  manifest : Map[String, Json],
  signing_status : String?,
  failures : Array[String],
) -> Unit {
  match manifest.get("notarization") {
    None => ()
    Some(Json::Object(fields)) => {
      let status = manifest_require_nested_string(
        fields, "status", "notarization", failures,
      )
      match status {
        "not-requested" => {
          manifest_require_nested_bool(
            fields, "accepted", false, "notarization", failures,
          )
          manifest_require_nested_bool(
            fields, "wait", false, "notarization", failures,
          )
          manifest_require_nested_bool(
            fields, "stapled", false, "notarization", failures,
          )
          manifest_reject_nested_string(
            fields, "profile", "notarization", failures,
          )
          manifest_reject_nested_string(
            fields, "tool", "notarization", failures,
          )
        }
        "notarized" => {
          let signed = match signing_status {
            Some("signed") => true
            _ => {
              failures.push(
                "notarization.status 'notarized' requires signing.status 'signed'",
              )
              false
            }
          }
          if signed {
            ignore(
              manifest_require_nested_string(
                fields, "profile", "notarization", failures,
              ),
            )
            let tool = manifest_require_nested_string(
              fields, "tool", "notarization", failures,
            )
            if tool != "" && tool != "notarytool" {
              failures.push("notarization.tool must be 'notarytool'")
            }
            manifest_require_nested_bool(
              fields, "wait", true, "notarization", failures,
            )
            manifest_require_nested_bool(
              fields, "accepted", true, "notarization", failures,
            )
            manifest_require_nested_bool(
              fields, "stapled", true, "notarization", failures,
            )
          }
        }
        _ =>
          failures.push(
            "notarization.status must be 'not-requested' or 'notarized'",
          )
      }
    }
    Some(_) => failures.push("notarization must be an object")
  }
}

///|
fn validate_manifest_runtime_files(
  manifest : Map[String, Json],
  failures : Array[String],
) -> Unit {
  match manifest.get("runtimeFiles") {
    Some(Json::Array(values)) => {
      let seen : Map[String, Bool] = Map([])
      for value in values {
        match value {
          Json::String(name) if name.trim().to_owned() != "" =>
            if seen.contains(name) {
              failures.push(
                "runtimeFiles contains duplicate entry '" + name + "'",
              )
            } else {
              seen[name] = true
            }
          _ => failures.push("runtimeFiles must contain non-empty strings")
        }
      }
    }
    _ => failures.push("runtimeFiles must be an array")
  }
}

///|
fn validate_manifest_fields(
  manifest : Map[String, Json],
  expected_platform : String,
) -> Array[String] {
  let failures : Array[String] = []
  if !manifest_json_number_is_one(manifest.get("schemaVersion")) {
    failures.push("schemaVersion must be 1")
  }
  let platform = match manifest_json_string_field(manifest, "platform") {
    Some(value) => value
    None => {
      failures.push("missing non-empty string field 'platform'")
      ""
    }
  }
  if expected_platform != "" && platform != expected_platform {
    failures.push("platform must be '" + expected_platform + "'")
  }
  let output_kind = match manifest_json_string_field(manifest, "outputKind") {
    Some(value) => value
    None => {
      failures.push("missing non-empty string field 'outputKind'")
      ""
    }
  }
  ignore(manifest_require_string(manifest, "appName", failures))
  ignore(manifest_require_string(manifest, "moonPackage", failures))
  ignore(manifest_require_string(manifest, "version", failures))
  ignore(manifest_require_string(manifest, "buildNumber", failures))
  let executable = match manifest_json_string_field(manifest, "executable") {
    Some(value) => value
    None => {
      failures.push("missing non-empty string field 'executable'")
      ""
    }
  }
  let bundle_name = match manifest_json_string_field(manifest, "bundleName") {
    Some(value) => value
    None => {
      failures.push("missing non-empty string field 'bundleName'")
      ""
    }
  }
  validate_manifest_runtime_files(manifest, failures)
  match manifest.get("externalRuntimeDependencies") {
    Some(Json::Array(_)) | None => ()
    _ => failures.push("externalRuntimeDependencies must be an array")
  }
  if platform == "macos" {
    if output_kind != "app-bundle" {
      failures.push("macOS outputKind must be 'app-bundle'")
    }
    ignore(manifest_require_string(manifest, "bundleIdentifier", failures))
    if !bundle_name.has_suffix(".app") {
      failures.push("macOS bundleName must end with .app")
    }
    let signing_status = validate_manifest_signing_state(manifest, failures)
    validate_manifest_notarization_state(manifest, signing_status, failures)
  } else if platform == "windows" {
    if output_kind != "portable-folder" {
      failures.push("Windows outputKind must be 'portable-folder'")
    }
    if executable != "" && !manifest_ascii_lower(executable).has_suffix(".exe") {
      failures.push("Windows executable must end with .exe")
    }
    if manifest.get("signing") is Some(_) {
      failures.push("signing state is supported only for macOS manifests")
    }
    if manifest.get("notarization") is Some(_) {
      failures.push("notarization state is supported only for macOS manifests")
    }
  } else if platform == "linux" {
    if output_kind != "native-bundle" && output_kind != "debian-package" {
      failures.push(
        "Linux outputKind must be 'native-bundle' or 'debian-package'",
      )
    }
    if executable != "" && manifest_ascii_lower(executable).has_suffix(".exe") {
      failures.push("Linux executable must not end with .exe")
    }
    if manifest.get("signing") is Some(_) {
      failures.push("signing state is supported only for macOS manifests")
    }
    if manifest.get("notarization") is Some(_) {
      failures.push("notarization state is supported only for macOS manifests")
    }
  } else if platform == "web" {
    if output_kind != "static-bundle" {
      failures.push("web outputKind must be 'static-bundle'")
    }
    if executable != "" && !manifest_ascii_lower(executable).has_suffix(".wasm") {
      failures.push("web executable must end with .wasm")
    }
    if manifest.get("signing") is Some(_) {
      failures.push("signing state is supported only for macOS manifests")
    }
    if manifest.get("notarization") is Some(_) {
      failures.push("notarization state is supported only for macOS manifests")
    }
  } else {
    failures.push("platform must be 'macos', 'windows', 'linux', or 'web'")
  }
  failures
}

///|
pub fn validate_package_manifest_text(
  text : String,
  expected_platform : String,
) -> Result[(String, String), String] {
  let parsed = @json.parse(text) catch {
    _ => return Err("failed to read JSON: invalid JSON")
  }
  let manifest = match manifest_json_object(parsed) {
    Some(fields) => fields
    None => return Err("manifest root must be an object")
  }
  let failures = validate_manifest_fields(manifest, expected_platform)
  if !failures.is_empty() {
    return Err(
      "failed to validate package manifest:\n  " + failures.join("\n  "),
    )
  }
  let platform = manifest_json_string_field(manifest, "platform").unwrap_or("")
  let output_kind = manifest_json_string_field(manifest, "outputKind").unwrap_or(
    "",
  )
  Ok((platform, output_kind))
}
