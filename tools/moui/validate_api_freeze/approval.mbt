///|
struct SemVer {
  major : Int32
  minor : Int32
}

///|
struct ReleaseLine {
  major : Int32
  minor : Int32
}

///|
fn parse_int_text(text : String) -> Int32? {
  try @string.parse_int(text[:]) catch {
    _ => None
  } noraise {
    value => Some(value)
  }
}

///|
fn parse_semver(value : String) -> SemVer? {
  let parts = value.split(".").map(fn(part) { part.to_owned() }).collect()
  if parts.length() != 3 {
    return None
  }
  let major = match parse_int_text(parts[0]) {
    Some(value) => value
    None => return None
  }
  let minor = match parse_int_text(parts[1]) {
    Some(value) => value
    None => return None
  }
  match parse_int_text(parts[2]) {
    Some(_) => Some({ major, minor, })
    None => None
  }
}

///|
fn parse_release_line(value : String) -> ReleaseLine? {
  let parts = value.split(".").map(fn(part) { part.to_owned() }).collect()
  if parts.length() < 2 {
    return None
  }
  let major = match parse_int_text(parts[0]) {
    Some(value) => value
    None => return None
  }
  let minor = match parse_int_text(parts[1]) {
    Some(value) => value
    None => return None
  }
  Some({ major, minor, })
}

///|
fn validate_breaking_release(
  line : String,
  release : String,
) -> Result[Unit, String] {
  let line_semver = match parse_release_line(line) {
    Some(value) => value
    None => return Err("approval lineAtApproval is not a release line: " + line)
  }
  let release_semver = match parse_semver(release) {
    Some(value) => value
    None => return Err("approval release is not a semantic version: " + release)
  }
  if line_semver.major == 0 {
    if release_semver.major > 0 ||
      (release_semver.major == 0 && release_semver.minor > line_semver.minor) {
      Ok(())
    } else {
      Err(
        "frozen API changes require the next minor line before 1.0.0 (line " +
        line +
        " needs 0." +
        (line_semver.minor + 1).to_string() +
        ".0 or later); got " +
        release,
      )
    }
  } else if release_semver.major > line_semver.major {
    Ok(())
  } else {
    Err(
      "frozen API changes after 1.0.0 require the next major line (line " +
      line +
      " needs " +
      (line_semver.major + 1).to_string() +
      ".0.0 or later); got " +
      release,
    )
  }
}

///|
fn exception_adr_path(value : String) -> String? {
  if value.has_prefix("adr:") {
    let path = value["adr:".length():].to_owned()
    if path != "" {
      return Some(path)
    }
  }
  None
}

///|
fn approval_release_note_exists(repo_root : String, note : String) -> Bool {
  note != "" && @tools.file_exists(@tools.resolve_path(repo_root, note))
}

///|
fn validate_approval(
  repo_root : String,
  approval : Approval,
  index : Int32,
) -> Array[String] {
  let failures : Array[String] = []
  let label = "approvals[" + index.to_string() + "]"
  if approval.kind == "baseline" {
    if approval.packages.is_empty() {
      failures.push(label + ".packages must list the frozen packages")
    }
    if index != 0 {
      failures.push(label + ": baseline must be the first approval")
    }
    return failures
  }
  if approval.kind != "additive" && approval.kind != "breaking" {
    failures.push(label + ".kind must be baseline, additive, or breaking")
  }
  if approval.packages.is_empty() {
    failures.push(label + ".packages must list the changed packages")
  }
  if !approval_release_note_exists(repo_root, approval.release_note) {
    failures.push(
      label +
      ".releaseNote must point at an existing migration note: " +
      approval.release_note,
    )
  }
  if approval.exception != "" {
    match exception_adr_path(approval.exception) {
      Some(path) =>
        if !@tools.file_exists(@tools.resolve_path(repo_root, path)) {
          failures.push(label + ".exception ADR does not exist: " + path)
        }
      None =>
        failures.push(
          label + ".exception must use the form adr:docs/decisions/<file>.md",
        )
    }
  }
  if approval.kind == "additive" {
    if approval.added.is_empty() {
      failures.push(label + ".added must list the additive declarations")
    }
    if !approval.changed.is_empty() || !approval.removed.is_empty() {
      failures.push(
        label +
        ": additive approvals may not remove or change frozen declarations",
      )
    }
  }
  if approval.kind == "breaking" {
    if approval.removed.is_empty() && approval.changed.is_empty() {
      failures.push(
        label + ": breaking approvals must list removed or changed declarations",
      )
    }
    match parse_semver(approval.release) {
      None =>
        failures.push(
          label + ".release must be a semantic version for a breaking approval",
        )
      Some(_) =>
        if approval.exception == "" {
          match
            validate_breaking_release(
              approval.line_at_approval,
              approval.release,
            ) {
            Ok(_) => ()
            Err(message) => failures.push(label + ": " + message)
          }
        }
    }
  }
  failures
}

///|
fn validate_approvals(repo_root : String, manifest : Manifest) -> Array[String] {
  let failures : Array[String] = []
  if manifest.approvals.is_empty() {
    failures.push("checks/api-freeze.json has no approval ledger")
    return failures
  }
  if manifest.approvals[0].kind != "baseline" {
    failures.push("checks/api-freeze.json approvals[0] must be the baseline")
  }
  for index, approval in manifest.approvals {
    for failure in validate_approval(repo_root, approval, index) {
      failures.push(failure)
    }
  }
  let latest = manifest.approvals[manifest.approvals.length() - 1]
  if latest.declaration_count != declaration_count(manifest.packages) {
    failures.push(
      "checks/api-freeze.json latest approval declarationCount (" +
      latest.declaration_count.to_string() +
      ") does not match the frozen declarations (" +
      declaration_count(manifest.packages).to_string() +
      "); refresh the manifest with --write and a release note",
    )
  }
  failures
}
