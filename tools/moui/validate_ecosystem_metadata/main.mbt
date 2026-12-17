///|
using @support {
  type SupportError,
  array_at,
  declared_assignment_value,
  ensure,
  fail,
  int_at,
  is_numeric_semver,
  object_at,
  parse_repo_root_result,
  read_json,
  read_text,
  release_line,
  require_some,
  string_at,
  string_field,
}

///|
fn usage() -> String {
  "Usage: tools/moui/validate_ecosystem_metadata [--repo-root PATH]\n\nValidates compatibility, component-quality, and portfolio-governance\nmetadata against the release line declared by moui/moon.mod.\n"
}

///|
fn coupled_release_line(
  fields : Map[String, Json],
  expected : String,
) -> String raise SupportError {
  let label = "portfolio governance releaseCoupling"
  let message = label + ".line must equal module manifest line " + expected
  let coupling = object_at(fields.get("releaseCoupling"), label) catch {
    _ => fail(message)
  }
  string_at(coupling.get("line"), label + ".line") catch {
    _ => fail(message)
  }
}

///|
fn validate_component(
  component : Json,
  label : String,
  ids : Set[String],
  evidence_exists : (String) -> Bool,
) -> Unit raise SupportError {
  let fields = object_at(Some(component), label)
  let displayed = match fields.get("id") {
    Some(Json::String(id)) => id
    _ => "<unknown>"
  }
  for field in ["id", "package", "level", "status", "evidence"] {
    ensure(fields.contains(field), "component \{displayed} is missing \{field}")
  }
  let id = string_field(fields, "id", label)
  ignore(string_field(fields, "package", label))
  let level = string_field(fields, "level", label)
  let status = string_field(fields, "status", label)
  ensure(!ids.contains(id), "duplicate component id: \{id}")
  ids.insert(id)
  ensure(
    ["stable", "preview", "experimental"].contains(level) &&
    ["ready", "partial", "contract-only"].contains(status),
    "invalid quality classification for \{id}",
  )
  let evidence = array_at(fields.get("evidence"), label + ".evidence") catch {
    _ => fail("component \{id} needs evidence paths")
  }
  ensure(!evidence.is_empty(), "component \{id} needs evidence paths")
  for index, entry in evidence {
    let path = string_at(Some(entry), label + ".evidence[\{index}]")
    ensure(evidence_exists(path), "missing evidence for \{id}: \{path}")
  }
}

///|
fn validate_ecosystem_metadata_raising(
  policy : Json,
  quality : Json,
  governance : Json,
  module_version : String,
  evidence_exists : (String) -> Bool,
) -> String raise SupportError {
  let p = "compatibility policy"
  let q = "component quality"
  let g = "portfolio governance"
  let pf = object_at(Some(policy), p)
  let qf = object_at(Some(quality), q)
  let gf = object_at(Some(governance), g)
  for entry in [(p, pf), (q, qf), (g, gf)] {
    ensure(
      int_at(entry.1.get("schemaVersion"), entry.0 + " schemaVersion") == 1,
      "ecosystem metadata must use schemaVersion 1",
    )
  }
  ensure(
    is_numeric_semver(module_version),
    "moui/moon.mod must declare a numeric semantic version",
  )
  let line = release_line(module_version)
  let policy_line = string_field(pf, "currentReleaseLine", p)
  ensure(
    policy_line == line,
    "compatibility policy currentReleaseLine \{policy_line} must equal module manifest line \{line}",
  )
  let governance_line = coupled_release_line(gf, line)
  ensure(
    governance_line == line,
    "portfolio governance releaseCoupling.line \{governance_line} must equal module manifest line \{line}",
  )
  let versioning = object_at(pf.get("versioning"), p + ".versioning")
  let scheme = string_field(versioning, "scheme", p)
  ensure(
    scheme == "semver",
    "compatibility policy must declare semver versioning",
  )
  let notice_message = "deprecation policy must retain at least two release notices"
  let deprecation = object_at(pf.get("deprecation"), p + ".deprecation")
  let minimum_notice = int_at(
    deprecation.get("minimumNoticeReleases"),
    p + ".minimumNoticeReleases",
  ) catch {
    _ => fail(notice_message)
  }
  ensure(minimum_notice >= 2, notice_message)
  let components = array_at(qf.get("components"), "components")
  let ids : Set[String] = Set([])
  for index, component in components {
    validate_component(component, "components[\{index}]", ids, evidence_exists)
  }
  let gate = object_at(pf.get("consumerGate"), p + ".consumerGate")
  let command = string_field(gate, "command", p)
  ensure(
    command.contains("external-consumer-ci.mjs"),
    "compatibility policy must point at the external consumer gate",
  )
  "ecosystem metadata: ok (\{components.length()} quality records; release line \{line})"
}

///|
fn validate_repository_raising(repo_root : String) -> String raise SupportError {
  let policy = read_json(repo_root, "checks/compatibility-policy.json")
  let quality = read_json(repo_root, "checks/component-quality.json")
  let governance = read_json(repo_root, "checks/portfolio-governance.json")
  let module_path = @tools.resolve_path(repo_root, "moui/moon.mod")
  if !@tools.file_exists(module_path) {
    fail("missing module manifest: moui/moon.mod")
  }
  let module_version = require_some(
    declared_assignment_value(
      read_text(module_path, "moui/moon.mod"),
      "version",
    ),
    "moui/moon.mod must declare a numeric semantic version",
  )
  validate_ecosystem_metadata_raising(
    policy,
    quality,
    governance,
    module_version,
    path => @tools.file_exists(@tools.resolve_path(repo_root, path)),
  )
}

///|
fn run(args : Array[String]) -> Int32 {
  let (repo_root, help) = match parse_repo_root_result(args) {
    Ok(value) => value
    Err(message) => {
      eprintln(message)
      return 2
    }
  }
  if help {
    println(usage())
    return 0
  }
  let summary = validate_repository_raising(repo_root) catch {
    SupportError::Invalid(message) => {
      eprintln(message)
      return 1
    }
  }
  println(summary)
  0
}

///|
fn main {
  let code = run(@tools.args_without_program(@env.args()))
  if code != 0 {
    @sys.exit(code)
  }
}
