///|
pub(all) struct DoctorProvenance {
  invoked : String
  path : String?
  version : String?
  expected_version : String
  sha256 : String?
  path_executable : String?
  path_version : String?
  path_sha256 : String?
  stale : Bool
  reason : String
}

///|
fn provenance_optional_json(value : String?) -> Json {
  match value {
    Some(text) => Json::string(text)
    None => Json::null()
  }
}

///|
pub fn doctor_provenance_json(provenance : DoctorProvenance) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["invoked"] = Json::string(provenance.invoked)
  fields["path"] = provenance_optional_json(provenance.path)
  fields["version"] = provenance_optional_json(provenance.version)
  fields["expectedVersion"] = Json::string(provenance.expected_version)
  fields["sha256"] = provenance_optional_json(provenance.sha256)
  fields["pathExecutable"] = provenance_optional_json(
    provenance.path_executable,
  )
  fields["pathVersion"] = provenance_optional_json(provenance.path_version)
  fields["pathSha256"] = provenance_optional_json(provenance.path_sha256)
  fields["stale"] = Json::boolean(provenance.stale)
  fields["reason"] = Json::string(provenance.reason)
  Json::object(fields)
}

///|
fn provenance_text_value(value : String?, fallback : String) -> String {
  match value {
    Some(text) => text
    None => fallback
  }
}

///|
pub fn doctor_provenance_detail(provenance : DoctorProvenance) -> String {
  "invoked=" +
  provenance.invoked +
  " | path=" +
  provenance_text_value(provenance.path, "unresolved") +
  " | version=" +
  provenance_text_value(provenance.version, "unavailable") +
  " | expected=" +
  provenance.expected_version +
  " | sha256=" +
  provenance_text_value(provenance.sha256, "unavailable") +
  " | pathExecutable=" +
  provenance_text_value(provenance.path_executable, "not-found") +
  " | pathVersion=" +
  provenance_text_value(provenance.path_version, "unavailable") +
  " | pathSha256=" +
  provenance_text_value(provenance.path_sha256, "unavailable")
}

///|
fn is_hex_character(unit : UInt16) -> Bool {
  (unit >= '0' && unit <= '9') ||
  (unit >= 'a' && unit <= 'f') ||
  (unit >= 'A' && unit <= 'F')
}

///|
pub fn sha256_token(text : String) -> String? {
  if text.length() != 64 {
    return None
  }
  for index in 0..<text.length() {
    if !is_hex_character(text[index]) {
      return None
    }
  }
  Some(text.to_lower())
}

///|
pub fn sha256_hex_from_output(output : String) -> String? {
  for line in output.split("\n") {
    let trimmed = line.trim().to_owned()
    for token in trimmed.split(" ") {
      match sha256_token(token.trim().to_owned()) {
        Some(hash) => return Some(hash)
        None => ()
      }
    }
    let compact = trimmed
      .replace_all(old=" ", new="")
      .replace_all(old="\t", new="")
    match sha256_token(compact) {
      Some(hash) => return Some(hash)
      None => ()
    }
  }
  let mut buffer = ""
  for line in output.split("\n") {
    let trimmed = line.trim().to_owned()
    if trimmed == "" {
      continue
    }
    let compact = trimmed
      .replace_all(old=" ", new="")
      .replace_all(old="\t", new="")
    let mut hex_only = compact.length() > 0
    for index in 0..<compact.length() {
      if !is_hex_character(compact[index]) {
        hex_only = false
      }
    }
    if hex_only {
      buffer = buffer + compact
      if buffer.length() == 64 {
        match sha256_token(buffer) {
          Some(hash) => return Some(hash)
          None => ()
        }
      } else if buffer.length() > 64 {
        buffer = ""
      }
    } else {
      buffer = ""
    }
  }
  None
}

///|
fn normalized_executable_path(path : String) -> String {
  canonical_path(path).unwrap_or(path)
}

///|
pub fn resolve_cli_executable(
  invoked : String,
  host : @plan.HostPlatform,
) -> String? {
  let invoked = invoked.trim().to_owned()
  if invoked == "" {
    return None
  }
  let candidate = if invoked.contains("/") || invoked.contains("\\") {
    invoked
  } else {
    match find_in_path(invoked, host) {
      Some(path) => path
      None => return None
    }
  }
  if !path_is_file(candidate) {
    return None
  }
  Some(normalized_executable_path(candidate))
}

///|
pub fn cli_version_at_path(path : String) -> String? {
  let probe = run_doctor_probe(path, DoubleDashVersion)
  if probe.status != 0 {
    return None
  }
  match detected_version(probe.output, "moui") {
    Some(version) => Some(numeric_version_text(version))
    None => None
  }
}

///|
fn sha256_command_for_path(
  path : String,
  host : @plan.HostPlatform,
) -> Array[String]? {
  if host == @plan.HostPlatform::Windows {
    return match find_in_path("certutil", host) {
      Some(tool) => Some([tool, "-hashfile", path, "SHA256"])
      None => None
    }
  }
  match find_in_path("sha256sum", host) {
    Some(tool) => Some([tool, path])
    None =>
      match find_in_path("shasum", host) {
        Some(tool) => Some([tool, "-a", "256", path])
        None => None
      }
  }
}

///|
pub fn file_sha256(path : String, host : @plan.HostPlatform) -> String? {
  let argv = match sha256_command_for_path(path, host) {
    Some(value) => value
    None => return None
  }
  match process_exec_argv(argv, capture=true, timeout_ms=30000) {
    Ok(result) if result.exit_code == 0 => sha256_hex_from_output(result.stdout)
    _ => None
  }
}

///|
pub fn doctor_provenance_from_evidence(
  invoked : String,
  expected_version : String,
  executable_path : String?,
  version : String?,
  sha256 : String?,
  path_executable : String?,
  path_version : String?,
  path_sha256 : String?,
) -> DoctorProvenance {
  let same_path = match (executable_path, path_executable) {
    (Some(active), Some(path)) => active == path
    _ => false
  }
  let active_mismatch = match version {
    Some(actual) => actual != expected_version
    None => false
  }
  let path_mismatch = !same_path &&
    (match (version, path_version) {
      (Some(active), Some(path)) => path != active
      (None, Some(path)) => path != expected_version
      _ => false
    })
  let stale = active_mismatch || path_mismatch
  let reason = if active_mismatch {
    "active executable reports moui " +
    provenance_text_value(version, "unavailable") +
    " but this CLI expects " +
    expected_version
  } else if path_mismatch {
    "PATH resolves moui " +
    provenance_text_value(path_version, "unavailable") +
    " while the active CLI is " +
    provenance_text_value(version, expected_version)
  } else if executable_path is None {
    "the invoked executable could not be resolved"
  } else if version is None {
    "the active executable version could not be probed"
  } else if path_executable is Some(_) && path_version is None {
    "PATH moui version could not be probed"
  } else if path_executable is None {
    "PATH does not resolve moui"
  } else if !same_path {
    "PATH moui resolves to a different binary with a matching version"
  } else {
    "PATH moui matches the active executable"
  }
  {
    invoked,
    path: executable_path,
    version,
    expected_version,
    sha256,
    path_executable,
    path_version,
    path_sha256,
    stale,
    reason,
  }
}

///|
pub fn doctor_provenance_check(
  host : @plan.HostPlatform,
  executable : String,
) -> DoctorProvenance {
  let requested = if executable.trim().to_owned() == "" {
    "moui"
  } else {
    executable.trim().to_owned()
  }
  let executable_path = resolve_cli_executable(requested, host)
  let version = match executable_path {
    Some(path) => cli_version_at_path(path)
    None => None
  }
  let sha256 = match executable_path {
    Some(path) => file_sha256(path, host)
    None => None
  }
  let path_executable = match find_in_path("moui", host) {
    Some(path) => Some(normalized_executable_path(path))
    None => None
  }
  let same_path = match (executable_path, path_executable) {
    (Some(active), Some(path)) => active == path
    _ => false
  }
  let path_version = if same_path {
    version
  } else {
    match path_executable {
      Some(path) => cli_version_at_path(path)
      None => None
    }
  }
  let path_sha256 = if same_path {
    sha256
  } else {
    match path_executable {
      Some(path) => file_sha256(path, host)
      None => None
    }
  }
  doctor_provenance_from_evidence(
    requested,
    cli_version(),
    executable_path,
    version,
    sha256,
    path_executable,
    path_version,
    path_sha256,
  )
}

///|
pub fn provenance_doctor_check(provenance : DoctorProvenance) -> DoctorCheck {
  let detail = doctor_provenance_detail(provenance)
  if provenance.stale {
    doctor_check(
      "cli",
      Fail,
      true,
      "A stale moui executable was detected",
      detail~,
      remediation="Remove the stale moui entry from PATH or reinstall the current CLI with `moon install wzzc-dev/moui_cli/cmd/moui`.",
    )
  } else if provenance.path is None {
    doctor_check(
      "cli",
      Warn,
      true,
      "The active moui executable path could not be resolved",
      detail~,
      remediation="Invoke moui by its full path or add the current moui executable to PATH.",
    )
  } else if provenance.version is None {
    doctor_check(
      "cli",
      Warn,
      true,
      "The active moui executable version could not be probed",
      detail~,
      remediation="Verify the executable runs `moui --version`, then reinstall if it fails.",
    )
  } else if provenance.path_executable is Some(_) &&
    provenance.path_version is None {
    doctor_check(
      "cli",
      Warn,
      true,
      "The PATH moui executable version could not be probed",
      detail~,
      remediation="Verify the PATH moui runs `moui --version`, or remove it from PATH.",
    )
  } else {
    doctor_check(
      "cli",
      Pass,
      true,
      "CLI executable provenance is resolved and consistent",
      detail~,
    )
  }
}
