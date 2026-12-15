///|
fn string_member(value : Json?, allowed : Array[String]) -> Bool {
  match value {
    Some(Json::String(text)) => allowed.contains(text)
    _ => false
  }
}

///|
fn text_member(value : String?, allowed : Array[String]) -> Bool {
  match value {
    Some(text) => allowed.contains(text)
    None => false
  }
}

///|
fn record_status(record : Json, key : String) -> String? {
  match json_field(record, key) {
    Some(Json::Object(fields)) => json_string_value(fields.get("status"))
    _ => None
  }
}

///|
fn status_is(record : Json, key : String, expected : String) -> Bool {
  match record_status(record, key) {
    Some(status) => status == expected
    None => false
  }
}

///|
fn has_passed_status(record : Json) -> Bool {
  status_is(record, "sourceBuild", "passed") ||
  status_is(record, "rendererL2", "passed") ||
  status_is(record, "runtimeL3", "passed")
}

///|
fn validate_provenance(
  record : Json,
  label : String,
  errors : Array[String],
) -> Unit {
  let provenance = json_field(record, "evidenceProvenance")
  let is_object = match provenance {
    Some(value) => json_is_object_like(value)
    None => false
  }
  if !is_object {
    if has_passed_status(record) {
      errors.push(
        label +
        ": a passed platform fact requires evidenceProvenance with a date and artifact",
      )
    }
    return
  }
  let fields = match provenance {
    Some(value) => json_fields(value)
    None => Map([])
  }
  if !string_member(fields.get("kind"), provenance_kinds()) {
    errors.push(
      label +
      ".evidenceProvenance.kind must be one of " +
      provenance_kinds().join(", "),
    )
  }
  if !string_member(fields.get("status"), provenance_statuses()) {
    errors.push(
      label +
      ".evidenceProvenance.status must be one of " +
      provenance_statuses().join(", "),
    )
  }
  let provenance_verified = fields.get("verifiedOn")
  if !is_iso_date_value(provenance_verified) {
    errors.push(
      label +
      ".evidenceProvenance.verifiedOn must be a real ISO date (YYYY-MM-DD)",
    )
  }
  if !is_non_empty_string(fields.get("artifact")) {
    errors.push(label + ".evidenceProvenance.artifact must not be empty")
  }
  let renderer_passed = status_is(record, "rendererL2", "passed")
  let runtime_passed = status_is(record, "runtimeL3", "passed")
  if (renderer_passed || runtime_passed) &&
    json_string_value(fields.get("status")) != Some("passed") {
    errors.push(
      label +
      ": rendererL2/runtimeL3 passed requires evidenceProvenance.status=passed (found " +
      json_string_of(fields.get("status")) +
      ")",
    )
  }
  let kind = json_string_value(fields.get("kind"))
  if kind == Some("github-actions") {
    let run_id = fields.get("runId")
    if !is_ascii_digit_text(json_string_or_empty(run_id)) {
      errors.push(
        label +
        ".evidenceProvenance.runId must be a numeric GitHub Actions run id",
      )
    }
    if !is_non_empty_string(fields.get("workflow")) {
      errors.push(label + ".evidenceProvenance.workflow must not be empty")
    }
    match fields.get("url") {
      Some(Json::String(url)) if url.trim().to_owned().length() > 0 =>
        if !url.contains("/actions/runs/" + json_string_of(run_id)) {
          errors.push(
            label +
            ".evidenceProvenance.url must point at run " +
            json_string_of(run_id),
          )
        }
      _ =>
        errors.push(
          label +
          ".evidenceProvenance.url must point at run " +
          json_string_of(run_id),
        )
    }
    if !is_git_sha(json_string_or_empty(fields.get("headSha"))) {
      errors.push(
        label + ".evidenceProvenance.headSha must be a 7-40 character git sha",
      )
    }
  }
  if kind == Some("matching-host-artifact") {
    if !is_non_empty_string(fields.get("host")) {
      errors.push(label + ".evidenceProvenance.host must not be empty")
    }
  }
  let source_build_verified = json_nested_field(
    json_field(record, "sourceBuild"),
    "verifiedOn",
  )
  match (source_build_verified, provenance_verified) {
    (Some(Json::String(source)), Some(Json::String(verified))) =>
      if is_iso_date_string(source) &&
        is_iso_date_string(verified) &&
        source != verified {
        errors.push(
          label +
          ": sourceBuild.verifiedOn must match evidenceProvenance.verifiedOn",
        )
      }
    _ => ()
  }
}

///|
fn validate_latest_attempt(
  record : Json,
  label : String,
  errors : Array[String],
) -> Unit {
  let attempt = json_field(record, "latestAttempt")
  let attempt_value = match attempt {
    None | Some(Json::Null) => return
    Some(value) => value
  }
  if !json_is_object(attempt_value) {
    errors.push(label + ".latestAttempt must be an object")
    return
  }
  let fields = json_fields(attempt_value)
  if !string_member(fields.get("kind"), provenance_kinds()) {
    errors.push(
      label +
      ".latestAttempt.kind must be one of " +
      provenance_kinds().join(", "),
    )
  }
  let attempt_status = json_string_value(fields.get("status"))
  if !string_member(fields.get("status"), attempt_statuses()) {
    errors.push(
      label +
      ".latestAttempt.status must be one of " +
      attempt_statuses().join(", "),
    )
  }
  let attempt_verified = fields.get("verifiedOn")
  if !is_iso_date_value(attempt_verified) {
    errors.push(
      label + ".latestAttempt.verifiedOn must be a real ISO date (YYYY-MM-DD)",
    )
  }
  if !is_non_empty_string(fields.get("artifact")) {
    errors.push(label + ".latestAttempt.artifact must not be empty")
  }
  if json_string_value(fields.get("kind")) == Some("github-actions") {
    let run_id = fields.get("runId")
    if !is_ascii_digit_text(json_string_or_empty(run_id)) {
      errors.push(
        label + ".latestAttempt.runId must be a numeric GitHub Actions run id",
      )
    }
    if !is_non_empty_string(fields.get("workflow")) {
      errors.push(label + ".latestAttempt.workflow must not be empty")
    }
    match fields.get("url") {
      Some(Json::String(url)) if url.trim().to_owned().length() > 0 =>
        if !url.contains("/actions/runs/" + json_string_of(run_id)) {
          errors.push(
            label +
            ".latestAttempt.url must point at run " +
            json_string_of(run_id),
          )
        }
      _ =>
        errors.push(
          label +
          ".latestAttempt.url must point at run " +
          json_string_of(run_id),
        )
    }
    if !is_git_sha(json_string_or_empty(fields.get("headSha"))) {
      errors.push(
        label + ".latestAttempt.headSha must be a 7-40 character git sha",
      )
    }
  }
  let provenance_verified = json_nested_field(
    json_field(record, "evidenceProvenance"),
    "verifiedOn",
  )
  match (attempt_verified, provenance_verified) {
    (Some(Json::String(attempt_date)), Some(Json::String(provenance_date))) =>
      if is_iso_date_string(attempt_date) &&
        is_iso_date_string(provenance_date) &&
        attempt_date.compare(provenance_date) < 0 {
        errors.push(
          label +
          ".latestAttempt.verifiedOn must not predate evidenceProvenance.verifiedOn",
        )
      }
    _ => ()
  }
  if attempt_status != Some("passed") &&
    status_is(record, "runtimeL3", "passed") {
    errors.push(
      label +
      ": a later " +
      json_string_of(fields.get("status")) +
      " attempt cannot keep runtimeL3=passed; record the failed runtime state",
    )
  }
}

///|
fn validate_evidence_age(
  verified : String?,
  today : Int64,
  label : String,
  policy : EvidenceAgePolicy,
  errors : Array[String],
) -> Unit {
  let days = match verified {
    Some(text) => parse_iso_date_days(text)
    _ => None
  }
  match days {
    None =>
      errors.push(
        label + ": a passed platform fact must carry a dated evidenceProvenance",
      )
    Some(day) => {
      let age = today - day
      if age < 0 {
        errors.push(label + ": evidenceProvenance.verifiedOn is in the future")
      } else if age > policy.max_age_days {
        errors.push(
          label +
          ": evidence is stale (" +
          age.to_string() +
          " days old; max " +
          policy.max_age_days.to_string() +
          " days for " +
          policy.evidence_level +
          "); refresh the platform evidence",
        )
      }
    }
  }
}

///|
fn validate_staleness(
  record : Json,
  label : String,
  policy : EvidenceAgePolicy,
  errors : Array[String],
) -> Unit {
  if !has_passed_status(record) {
    return
  }
  let verified = json_nested_field(
    json_field(record, "evidenceProvenance"),
    "verifiedOn",
  )
  let verified_date = match verified {
    Some(Json::String(text)) => Some(text)
    _ => None
  }
  validate_evidence_age(
    verified_date,
    current_epoch_day(),
    label,
    policy,
    errors,
  )
}

///|
fn validate_status_section(
  record : Json,
  key : String,
  label : String,
  errors : Array[String],
) -> Unit {
  let section = json_field(record, key)
  let is_object = match section {
    Some(value) => json_is_object_like(value)
    None => false
  }
  if !is_object {
    errors.push(label + "." + key + " must be an object")
    return
  }
  let status = match section {
    Some(value) => json_string_field(value, "status")
    None => None
  }
  if !text_member(status, status_values()) {
    errors.push(
      label + "." + key + ".status must be passed, partial, or failed",
    )
  }
}

///|
fn has_passed_first_frame_marker(markers : Array[Json]) -> Bool {
  for marker_value in markers {
    match marker_value {
      Json::String(marker) =>
        if marker.has_prefix("stability:first_frame=") {
          let value = marker["stability:first_frame=".length():].to_owned()
          if value != "fail" && value != "unobserved" {
            return true
          }
        }
      _ => ()
    }
  }
  false
}

///|
fn validate_physical_device(
  record : Json,
  platform : String,
  label : String,
  errors : Array[String],
) -> Unit {
  let contract = match mobile_physical_route(platform) {
    Some(value) => value
    None => return
  }
  let physical = json_field(record, "physicalDevice")
  if !(match physical {
      Some(value) => json_is_object(value)
      None => false
    }) {
    errors.push(
      label +
      ".physicalDevice must be an object with an explicit passed, unverified, or blocked status",
    )
    return
  }
  let fields = match physical {
    Some(value) => json_fields(value)
    None => Map([])
  }
  let status = json_string_value(fields.get("status"))
  if !string_member(fields.get("status"), physical_device_statuses()) {
    errors.push(
      label + ".physicalDevice.status must be passed, unverified, or blocked",
    )
  }
  if !string_member(fields.get("deviceKind"), physical_device_kinds()) {
    errors.push(
      label +
      ".physicalDevice.deviceKind must be physical, emulator, simulator, or unknown",
    )
  }
  if !is_non_empty_string(fields.get("os")) {
    errors.push(label + ".physicalDevice.os must not be empty")
  }
  if !is_non_empty_string(fields.get("transport")) {
    errors.push(label + ".physicalDevice.transport must not be empty")
  }
  if !is_iso_timestamp_value(fields.get("observedAt")) {
    errors.push(
      label + ".physicalDevice.observedAt must be a real UTC ISO timestamp",
    )
  }
  let markers = fields.get("firstFrameMarkers")
  match markers {
    Some(Json::Array(items)) =>
      for marker in items {
        if !is_non_empty_string(Some(marker)) {
          errors.push(
            label +
            ".physicalDevice.firstFrameMarkers entries must be non-empty strings",
          )
        }
      }
    _ =>
      errors.push(label + ".physicalDevice.firstFrameMarkers must be an array")
  }
  if !is_string_value(fields.get("presenterRoute")) {
    errors.push(
      label + ".physicalDevice.presenterRoute must be a string or unverified",
    )
  }
  if !is_string_value(fields.get("surfaceRoute")) {
    errors.push(
      label + ".physicalDevice.surfaceRoute must be a string or unverified",
    )
  }
  if !is_non_empty_string(fields.get("command")) {
    errors.push(label + ".physicalDevice.command must not be empty")
  }
  if !is_non_empty_string(fields.get("reason")) {
    errors.push(label + ".physicalDevice.reason must not be empty")
  }
  match fields.get("deviceIdentity") {
    None | Some(Json::Null) => ()
    Some(Json::Object(identity)) =>
      for key in ["id", "name", "model", "serial", "state"] {
        if !is_non_empty_string(identity.get(key)) {
          errors.push(
            label +
            ".physicalDevice.deviceIdentity." +
            key +
            " must not be empty",
          )
        }
      }
    _ =>
      errors.push(
        label + ".physicalDevice.deviceIdentity must be an object or null",
      )
  }
  if status != Some("passed") {
    if !is_actionable_string_at_least(fields.get("reason"), 20) {
      errors.push(
        label + ".physicalDevice.reason must explain the non-passed status",
      )
    }
    match fields.get("presenterRoute") {
      Some(Json::String(text)) =>
        if text.trim().to_owned().length() > 0 && text != "unverified" {
          errors.push(
            label +
            ".physicalDevice.presenterRoute must stay unverified unless status=passed",
          )
        }
      _ => ()
    }
    match fields.get("surfaceRoute") {
      Some(Json::String(text)) =>
        if text.trim().to_owned().length() > 0 && text != "unverified" {
          errors.push(
            label +
            ".physicalDevice.surfaceRoute must stay unverified unless status=passed",
          )
        }
      _ => ()
    }
    if status == Some("blocked") {
      match markers {
        Some(Json::Array(items)) =>
          if items.length() > 0 {
            errors.push(
              label +
              ".physicalDevice.firstFrameMarkers must be empty when status=blocked",
            )
          }
        _ => ()
      }
    }
    return
  }
  if json_string_value(fields.get("deviceKind")) != Some("physical") {
    errors.push(
      label +
      ".physicalDevice passed requires deviceKind=physical; " +
      json_string_of(fields.get("deviceKind")) +
      " evidence cannot satisfy the physical-device boundary",
    )
  }
  match fields.get("deviceIdentity") {
    Some(Json::Object(identity)) => {
      let state = identity.get("state")
      if !string_member(state, online_device_states()) {
        errors.push(
          label +
          ".physicalDevice.deviceIdentity.state must be online (found " +
          json_found(state) +
          ")",
        )
      }
    }
    _ =>
      errors.push(
        label + ".physicalDevice passed requires a concrete deviceIdentity",
      )
  }
  if !is_actionable_string(fields.get("os")) ||
    json_string_value(fields.get("os")) == Some("unknown") {
    errors.push(label + ".physicalDevice passed requires a concrete os")
  }
  if !is_actionable_string(fields.get("transport")) ||
    json_string_value(fields.get("transport")) == Some("unknown") {
    errors.push(label + ".physicalDevice passed requires a concrete transport")
  }
  let marker_passed = match markers {
    Some(Json::Array(items)) => has_passed_first_frame_marker(items)
    _ => false
  }
  if !marker_passed {
    errors.push(
      label +
      ".physicalDevice passed requires a passed stability:first_frame marker",
    )
  }
  if json_string_value(fields.get("presenterRoute")) !=
    Some(contract.presenter_route) {
    errors.push(
      label +
      ".physicalDevice.presenterRoute must be " +
      contract.presenter_route +
      " when status=passed",
    )
  }
  if json_string_value(fields.get("surfaceRoute")) !=
    Some(contract.surface_route) {
    errors.push(
      label +
      ".physicalDevice.surfaceRoute must be " +
      contract.surface_route +
      " when status=passed",
    )
  }
  if !is_actionable_string(fields.get("artifact")) {
    errors.push(label + ".physicalDevice passed requires a concrete artifact")
  }
  let run_provenance = json_string_value(fields.get("runProvenance"))
  if !is_actionable_string(fields.get("runProvenance")) ||
    run_provenance == Some("blocked") ||
    run_provenance == Some("unverified") {
    errors.push(
      label + ".physicalDevice passed requires concrete runProvenance",
    )
  }
  if !is_actionable_string(fields.get("command")) {
    errors.push(
      label +
      ".physicalDevice passed requires the exact command that produced the evidence",
    )
  }
  if !is_actionable_string_at_least(fields.get("reason"), 20) {
    errors.push(
      label + ".physicalDevice passed requires a concrete supporting reason",
    )
  }
}

///|
fn read_json_file(
  repo_root : String,
  relative_path : String,
) -> Result[Json, String] {
  let path = @tools.resolve_path(repo_root, relative_path)
  if !@tools.file_exists(path) {
    return Err("missing required file: " + relative_path)
  }
  let text = @fs.read_file_to_string(path) catch {
    _ => return Err("could not read " + relative_path)
  }
  let parsed = @json.parse(text) catch {
    _ => return Err("invalid JSON in " + relative_path)
  }
  Ok(parsed)
}

///|
fn index_routes(items : Array[Json]) -> Map[String, Json] {
  let routes : Map[String, Json] = Map([])
  for item in items {
    match json_string_field(item, "id") {
      Some(id) => routes[id] = item
      None => ()
    }
  }
  routes
}

///|
fn allowed_presenters(contract : RouteContract) -> Array[String] {
  let allowed : Array[String] = [contract.presenter_route, "unverified"]
  if contract.surface_route is Some(_) {
    allowed.push("skia-raster")
  }
  allowed
}

///|
fn validate_repository(repo_root : String) -> Result[Int32, String] {
  let cwd = @env.current_dir().unwrap_or(".")
  let root = @tools.resolve_path(cwd, repo_root)
  let matrix = match read_json_file(root, "checks/platform-matrix.json") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let governance = match
    read_json_file(root, "checks/portfolio-governance.json") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if !is_schema_one(matrix) || !is_schema_one(governance) {
    return Err(
      "checks/platform-matrix.json and checks/portfolio-governance.json must use schemaVersion 1",
    )
  }
  let matrix_routes = index_routes(json_array_field(matrix, "routes"))
  let governance_routes = index_routes(json_array_field(governance, "routes"))
  let platform_dir = @tools.resolve_path(root, "checks/platforms")
  if !@tools.directory_exists(platform_dir) {
    return Err("missing required directory: checks/platforms")
  }
  let entries : Array[String] = @fs.read_dir(platform_dir).to_owned() catch {
    _ => return Err("could not read checks/platforms")
  }
  let files = entries.filter(entry => entry.has_suffix(".json"))
  files.sort()
  let errors : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for file in files {
    let label = "checks/platforms/" + file
    let record = match read_json_file(root, label) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    let platform = match @tools.strip_suffix(file, ".json") {
      Some(value) => value
      None => file
    }
    if !is_schema_one(record) {
      errors.push(label + ".schemaVersion must be 1")
    }
    if json_string_value(json_field(record, "platform")) != Some(platform) {
      errors.push(label + ".platform must match its filename")
    }
    if seen.get(platform).unwrap_or(false) {
      errors.push(label + ".platform is duplicated: " + platform)
    }
    seen[platform] = true
    let contract = match product_route(platform) {
      Some(value) => value
      None => {
        errors.push(label + ": unsupported platform record " + platform)
        continue
      }
    }
    if !is_non_empty_string(json_field(record, "owner")) {
      errors.push(label + ".owner must not be empty")
    }
    let evidence_policy = match matrix_routes.get(contract.route_id) {
      None => {
        errors.push(
          "checks/platform-matrix.json is missing product route " +
          contract.route_id,
        )
        None
      }
      Some(route) => {
        if json_string_field(route, "platform") != Some(platform) {
          errors.push(
            "checks/platform-matrix.json route " +
            contract.route_id +
            ".platform must be " +
            platform,
          )
        }
        if json_string_field(route, "evidenceFile") != Some(label) {
          errors.push(
            "checks/platform-matrix.json route " +
            contract.route_id +
            ".evidenceFile must be " +
            label,
          )
        }
        match json_string_field(route, "evidenceRequired") {
          Some(level) if level.trim().to_owned().length() > 0 =>
            match evidence_age_policy(level) {
              Ok(policy) => Some(policy)
              Err(message) => {
                errors.push(
                  "checks/platform-matrix.json route " +
                  contract.route_id +
                  ": " +
                  message,
                )
                None
              }
            }
          _ => {
            errors.push(
              "checks/platform-matrix.json route " +
              contract.route_id +
              ".evidenceRequired must be a non-empty string",
            )
            None
          }
        }
      }
    }
    match governance_routes.get(contract.route_id) {
      None =>
        errors.push(
          "checks/portfolio-governance.json is missing route " +
          contract.route_id,
        )
      Some(route) => {
        let governance_owner = json_field(route, "owner")
        if !json_strict_equal(governance_owner, json_field(record, "owner")) {
          errors.push(
            label +
            ".owner must match portfolio governance owner " +
            json_string_of(governance_owner),
          )
        }
      }
    }
    validate_status_section(record, "sourceBuild", label, errors)
    validate_status_section(record, "rendererL2", label, errors)
    validate_status_section(record, "runtimeL3", label, errors)
    validate_physical_device(record, platform, label, errors)
    if !is_non_empty_string(
        json_nested_field(json_field(record, "sourceBuild"), "evidence"),
      ) {
      errors.push(label + ".sourceBuild.evidence must not be empty")
    }
    if !is_non_empty_string(
        json_nested_field(json_field(record, "runtimeL3"), "evidence"),
      ) {
      errors.push(label + ".runtimeL3.evidence must not be empty")
    }
    let renderer = json_field(record, "rendererL2")
    let presenter = json_nested_field(renderer, "presenterRoute")
    if json_string_value(presenter) != Some(contract.presenter_route) {
      let hint = match json_string_value(presenter) {
        Some(route) => experimental_route_hint(route)
        None => None
      }
      match hint {
        Some(text) =>
          errors.push(
            label +
            ".rendererL2.presenterRoute must not be the experimental route \"" +
            json_string_of(presenter) +
            "\" (" +
            text +
            "); use the product route " +
            contract.presenter_route,
          )
        None =>
          errors.push(
            label +
            ".rendererL2.presenterRoute must be the product route " +
            contract.presenter_route +
            " (found " +
            json_found(presenter) +
            ")",
          )
      }
    }
    match contract.surface_route {
      Some(surface) => {
        let actual = json_nested_field(renderer, "surfaceRoute")
        if json_string_value(actual) != Some(surface) {
          errors.push(
            label +
            ".rendererL2.surfaceRoute must be " +
            surface +
            " (found " +
            json_found(actual) +
            ")",
          )
        }
      }
      None => ()
    }
    let actual_presenter = json_field(record, "actualPresenterRoute")
    let allowed = allowed_presenters(contract)
    let presenter_allowed = match json_string_value(actual_presenter) {
      Some(route) => allowed.contains(route)
      None => false
    }
    if !presenter_allowed {
      let hint = match json_string_value(actual_presenter) {
        Some(route) => experimental_route_hint(route)
        None => None
      }
      match hint {
        Some(text) =>
          errors.push(
            label +
            ".actualPresenterRoute must not be the experimental route \"" +
            json_string_of(actual_presenter) +
            "\" (" +
            text +
            "); record \"unverified\" until matching-host evidence proves the product route",
          )
        None =>
          errors.push(
            label +
            ".actualPresenterRoute must be " +
            allowed.join(", ") +
            " (found " +
            json_found(actual_presenter) +
            ")",
          )
      }
    }
    match contract.surface_route {
      Some(surface) => {
        let allowed_surfaces = [surface, "raster", "unverified"]
        let actual_surface = json_field(record, "actualSurfaceRoute")
        let surface_allowed = match json_string_value(actual_surface) {
          Some(route) => allowed_surfaces.contains(route)
          None => false
        }
        if !surface_allowed {
          errors.push(
            label +
            ".actualSurfaceRoute must be " +
            allowed_surfaces.join(", ") +
            " (found " +
            json_found(actual_surface) +
            ")",
          )
        }
      }
      None => ()
    }
    validate_provenance(record, label, errors)
    validate_latest_attempt(record, label, errors)
    match evidence_policy {
      Some(policy) => validate_staleness(record, label, policy, errors)
      None => ()
    }
  }
  for platform in product_platforms() {
    if !seen.get(platform).unwrap_or(false) {
      errors.push("checks/platforms/" + platform + ".json is missing")
    }
  }
  if errors.length() > 0 {
    return Err(errors.join("\n"))
  }
  Ok(files.length())
}
