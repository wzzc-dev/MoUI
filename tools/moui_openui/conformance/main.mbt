// OpenUI 1.0 conformance runner.
//
// This executable is deliberately offline: every input and expected result
// comes from the vendored fixture tree. It prints one row per area and then
// the failures, so CI and local runs use the same deterministic output.

///|
struct Options {
  fixtures : String
  area : String?
  level : String
  help : Bool
}

///|
enum CaseStatus {
  Passed
  Failed(Array[String])
}

///|
struct CaseResult {
  area : String
  name : String
  status : CaseStatus
}

///|
struct AreaSummary {
  area : String
  passed : Int32
  failed : Int32
}

///|
fn conformance_usage() -> String {
  "usage: moui_openui_conformance [--fixtures PATH] [--area NAME] [--level 1|2|all] [--help]\n\nRuns the vendored OpenUI 1.0 fixture suite. Level 1 checks canonical program results; level 2 replays interactions.json through the in-process runtime."
}

///|
fn conformance_parse_cli(args : Array[String]) -> Result[Options, String] {
  let mut fixtures = "moui_openui/testdata/openui-1.0"
  let mut area : String? = None
  let mut level = "all"
  let mut help = false
  let mut index = 0
  while index < args.length() {
    let arg = args[index]
    match arg {
      "--fixtures" => {
        if index + 1 >= args.length() {
          return Err("--fixtures requires a path")
        }
        fixtures = args[index + 1]
        index += 2
      }
      "--area" => {
        if index + 1 >= args.length() {
          return Err("--area requires a name")
        }
        area = Some(args[index + 1])
        index += 2
      }
      "--level" => {
        if index + 1 >= args.length() {
          return Err("--level requires 1, 2, or all")
        }
        let value = args[index + 1]
        if value != "1" && value != "2" && value != "all" {
          return Err("--level expects 1, 2, or all")
        }
        level = value
        index += 2
      }
      "--help" | "-h" => {
        help = true
        index += 1
      }
      _ => return Err("unknown argument: " + arg)
    }
  }
  Ok({ fixtures, area, level, help, })
}

///|
fn conformance_read_text(path : String) -> Result[String, String] {
  let text = @fs.read_file_to_string(path) catch {
    _ => return Err("could not read " + path)
  }
  Ok(text)
}

///|
fn conformance_read_json(path : String) -> Result[Json, String] {
  let text = match conformance_read_text(path) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let value = @json.parse(text) catch {
    _ => return Err(path + " is not valid JSON")
  }
  Ok(value)
}

///|
fn conformance_is_dir(path : String) -> Bool {
  @fs.is_dir(path) catch {
    _ => false
  }
}

///|
fn conformance_is_file(path : String) -> Bool {
  @fs.is_file(path) catch {
    _ => false
  }
}

///|
fn conformance_sorted_dirs(path : String) -> Result[Array[String], String] {
  let entries : Array[String] = @fs.read_dir(path).to_owned() catch {
    _ => return Err("could not read " + path)
  }
  let dirs : Array[String] = []
  for entry in entries {
    let child = @tools.join_path(path, entry)
    if conformance_is_dir(child) {
      dirs.push(entry)
    }
  }
  dirs.sort_by((left, right) => left.lexical_compare(right))
  Ok(dirs)
}

///|
fn conformance_json_field(json : Json, key : String) -> Json? {
  match json {
    Json::Object(fields) => fields.get(key)
    _ => None
  }
}

///|
fn conformance_error(
  area : String,
  name : String,
  message : String,
) -> CaseResult {
  { area, name, status: Failed([message]), }
}

///|
fn conformance_compare_program(
  expected : Json,
  actual : Json,
  label : String,
) -> Array[String] {
  let diffs = openui_check_canonical(expected, actual)
  let output : Array[String] = []
  for diff in diffs {
    output.push(label + ": " + diff)
  }
  output
}

///|
fn conformance_run_program_case(
  area : String,
  name : String,
  case_dir : String,
  library : @openui.OpenUiLibrary,
) -> CaseResult {
  let input = match
    conformance_read_text(@tools.join_path(case_dir, "input.oui")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let expected = match
    conformance_read_json(@tools.join_path(case_dir, "expected.json")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let program = @openui.parse_with_library(input, library)
  let state = @openui.OpenUiStateStore::new()
  let result = openui_canonical_result(program, library, state)
  let diffs = conformance_compare_program(expected, result.json, "program")
  let failures : Array[String] = []
  for diff in diffs {
    failures.push(diff)
  }
  if name.contains("-roundtrip-") {
    let source = program.to_source()
    let reparsed = @openui.parse_with_library(source, library)
    let reparsed_result = openui_canonical_result(
      reparsed,
      library,
      @openui.OpenUiStateStore::new(),
    )
    let expected_root = conformance_json_field(expected, "root")
    let actual_root = conformance_json_field(reparsed_result.json, "root")
    match (expected_root, actual_root) {
      (Some(want), Some(got)) =>
        if !openui_json_equal(want, got) {
          failures.push(
            "roundtrip: expected " +
            want.stringify() +
            ", got " +
            got.stringify(),
          )
        }
      _ => failures.push("roundtrip: expected and actual root must be present")
    }
    let original_names : Array[String] = []
    for statement in program.statements() {
      original_names.push(statement.name)
    }
    let reparsed_names : Array[String] = []
    for statement in reparsed.statements() {
      reparsed_names.push(statement.name)
    }
    if !openui_string_arrays_equal(original_names, reparsed_names) {
      failures.push(
        "roundtrip: statement names changed from " +
        original_names.join(", ") +
        " to " +
        reparsed_names.join(", "),
      )
    }
  }
  if failures.is_empty() {
    { area, name, status: Passed, }
  } else {
    { area, name, status: Failed(failures), }
  }
}

///|
fn conformance_chunks(path : String) -> Result[Array[String], String] {
  let json = match conformance_read_json(path) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let items = match json {
    Json::Array(items) => items
    _ => return Err(path + " must be an array of strings")
  }
  let chunks : Array[String] = []
  for item in items {
    match item {
      Json::String(text) => chunks.push(text)
      _ => return Err(path + " must be an array of strings")
    }
  }
  Ok(chunks)
}

///|
fn conformance_run_streaming_case(
  area : String,
  name : String,
  case_dir : String,
  library : @openui.OpenUiLibrary,
) -> CaseResult {
  let chunks = match
    conformance_chunks(@tools.join_path(case_dir, "chunks.json")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let expected = match
    conformance_read_json(@tools.join_path(case_dir, "expected.json")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let stream = @openui.OpenUiStream::new(
    library=Some(library),
    state=Some(@openui.OpenUiStateStore::new()),
  )
  for chunk in chunks {
    stream.feed(chunk)
  }
  let stream_program = stream.finish()
  let stream_result = openui_canonical_result(
    stream_program,
    library,
    stream.state(),
  )
  let failures = conformance_compare_program(
    expected,
    stream_result.json,
    "streamed",
  )
  let batch = @openui.parse_with_library(chunks.join(""), library)
  let batch_result = openui_canonical_result(
    batch,
    library,
    @openui.OpenUiStateStore::new(),
  )
  for diff in conformance_compare_program(expected, batch_result.json, "batch") {
    failures.push(diff)
  }
  if failures.is_empty() {
    { area, name, status: Passed, }
  } else {
    { area, name, status: Failed(failures), }
  }
}

///|
fn conformance_run_validation_case(
  area : String,
  name : String,
  case_dir : String,
) -> CaseResult {
  let path = @tools.join_path(case_dir, "validation.json")
  let json = match conformance_read_json(path) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let cases = match conformance_json_field(json, "cases") {
    Some(Json::Array(items)) => items
    _ =>
      return conformance_error(area, name, path + " must contain a cases array")
  }
  let failures : Array[String] = []
  let mut index = 0
  for item in cases {
    let fields = match item {
      Json::Object(fields) => fields
      _ => {
        failures.push("validation[" + index.to_string() + "] is not an object")
        index += 1
        continue
      }
    }
    let rules = match fields.get("rules") {
      Some(value) => openui_value_from_json(value)
      None => {
        failures.push(
          "validation[" + index.to_string() + "] has no rules object",
        )
        index += 1
        continue
      }
    }
    let value = match fields.get("value") {
      Some(value) => openui_value_from_json(value)
      None => {
        failures.push("validation[" + index.to_string() + "] has no value")
        index += 1
        continue
      }
    }
    let wanted = match fields.get("valid") {
      Some(Json::True) => true
      Some(Json::False) => false
      _ => {
        failures.push(
          "validation[" + index.to_string() + "] has no valid boolean",
        )
        index += 1
        continue
      }
    }
    let actual = @openui.openui_validate_rules(rules, value)
    if actual != wanted {
      let wanted_text = if wanted { "valid" } else { "invalid" }
      let actual_text = if actual { "valid" } else { "invalid" }
      failures.push(
        "validation[" +
        index.to_string() +
        "]: expected " +
        wanted_text +
        ", got " +
        actual_text +
        " for " +
        value.to_debug_text(),
      )
    }
    index += 1
  }
  if failures.is_empty() {
    { area, name, status: Passed, }
  } else {
    { area, name, status: Failed(failures), }
  }
}

///|
fn conformance_run_editing_case(
  area : String,
  name : String,
  case_dir : String,
  library : @openui.OpenUiLibrary,
) -> CaseResult {
  let input = match
    conformance_read_text(@tools.join_path(case_dir, "input.oui")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let patch = match
    conformance_read_text(@tools.join_path(case_dir, "patch.oui")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let expected = match
    conformance_read_json(@tools.join_path(case_dir, "expected.json")) {
    Ok(value) => value
    Err(message) => return conformance_error(area, name, message)
  }
  let merged = @openui.merge_with_library(input, patch, library)
  let names : Array[String] = []
  for statement in merged.statements() {
    names.push(statement.name)
  }
  let result = openui_canonical_result(
    merged,
    library,
    @openui.OpenUiStateStore::new(),
    statements=Some(names),
  )
  let failures = conformance_compare_program(expected, result.json, "merged")
  if failures.is_empty() {
    { area, name, status: Passed, }
  } else {
    { area, name, status: Failed(failures), }
  }
}

///|
fn conformance_case_result(
  area : String,
  name : String,
  case_dir : String,
  library : @openui.OpenUiLibrary,
) -> CaseResult {
  if area == "editing" {
    return conformance_run_editing_case(area, name, case_dir, library)
  }
  if conformance_is_file(@tools.join_path(case_dir, "validation.json")) {
    return conformance_run_validation_case(area, name, case_dir)
  }
  if conformance_is_file(@tools.join_path(case_dir, "chunks.json")) {
    return conformance_run_streaming_case(area, name, case_dir, library)
  }
  if conformance_is_file(@tools.join_path(case_dir, "input.oui")) {
    return conformance_run_program_case(area, name, case_dir, library)
  }
  conformance_error(area, name, "case has no level-1 input file")
}

///|
fn conformance_load_library(
  fixtures : String,
) -> Result[@openui.OpenUiLibrary, String] {
  let path = @tools.join_path(fixtures, "library.json")
  let text = match conformance_read_text(path) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  openui_load_fixture_library(text)
}

///|
fn conformance_summarize(results : Array[CaseResult]) -> Array[AreaSummary] {
  let areas : Array[String] = []
  for result in results {
    if !areas.contains(result.area) {
      areas.push(result.area)
    }
  }
  areas.sort_by((left, right) => left.lexical_compare(right))
  let summaries : Array[AreaSummary] = []
  for area in areas {
    let mut passed = 0
    let mut failed = 0
    for result in results {
      if result.area != area {
        continue
      }
      match result.status {
        CaseStatus::Passed => passed += 1
        CaseStatus::Failed(_) => failed += 1
      }
    }
    summaries.push({ area, passed, failed, })
  }
  summaries
}

///|
fn conformance_run_all(
  fixtures : String,
  only_area : String?,
) -> Result[Array[CaseResult], String] {
  let library = match conformance_load_library(fixtures) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let all_areas = [
    "grammar", "evaluation", "entry", "actions", "state", "streaming", "errors",
    "editing",
  ]
  let areas : Array[String] = []
  for area in all_areas {
    let matches = match only_area {
      Some(value) => value == area
      None => true
    }
    if matches {
      areas.push(area)
    }
  }
  if areas.is_empty() {
    return Err("unknown --area; expected one of " + all_areas.join(", "))
  }
  let results : Array[CaseResult] = []
  for area in areas {
    let area_dir = @tools.join_path(fixtures, area)
    if !conformance_is_dir(area_dir) {
      return Err("fixture area is missing: " + area_dir)
    }
    let names = match conformance_sorted_dirs(area_dir) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    for name in names {
      let case_dir = @tools.join_path(area_dir, name)
      let has_expected = conformance_is_file(
        @tools.join_path(case_dir, "expected.json"),
      )
      let is_validation = conformance_is_file(
        @tools.join_path(case_dir, "validation.json"),
      )
      if has_expected || is_validation {
        results.push(conformance_case_result(area, name, case_dir, library))
      }
    }
  }
  Ok(results)
}

///|
fn conformance_run_interactions(
  fixtures : String,
  only_area : String?,
) -> Result[Array[CaseResult], String] {
  let library = match conformance_load_library(fixtures) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let all_areas = [
    "grammar", "evaluation", "entry", "actions", "state", "streaming", "errors",
    "editing",
  ]
  let areas : Array[String] = []
  for area in all_areas {
    let matches = match only_area {
      Some(value) => value == area
      None => true
    }
    if matches {
      areas.push(area)
    }
  }
  if areas.is_empty() {
    return Err("unknown --area; expected one of " + all_areas.join(", "))
  }
  let results : Array[CaseResult] = []
  for area in areas {
    let area_dir = @tools.join_path(fixtures, area)
    if !conformance_is_dir(area_dir) {
      return Err("fixture area is missing: " + area_dir)
    }
    let names = match conformance_sorted_dirs(area_dir) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    for name in names {
      let case_dir = @tools.join_path(area_dir, name)
      if conformance_is_file(@tools.join_path(case_dir, "interactions.json")) {
        results.push(
          conformance_run_interaction_case(area, name, case_dir, library),
        )
      }
    }
  }
  Ok(results)
}

///|
fn conformance_print_results(
  results : Array[CaseResult],
  title : String,
) -> Int32 {
  let summaries = conformance_summarize(results)
  let mut passed = 0
  let mut failed = 0
  println(title)
  for summary in summaries {
    println(
      summary.area +
      ": " +
      (summary.passed + summary.failed).to_string() +
      " cases, " +
      summary.passed.to_string() +
      " passed, " +
      summary.failed.to_string() +
      " failed",
    )
    passed += summary.passed
    failed += summary.failed
  }
  for result in results {
    match result.status {
      CaseStatus::Failed(details) => {
        println("FAIL " + result.area + "/" + result.name)
        for detail in details {
          println("  " + detail)
        }
      }
      CaseStatus::Passed => ()
    }
  }
  println(
    "summary: " +
    passed.to_string() +
    " passed, " +
    failed.to_string() +
    " failed, " +
    (passed + failed).to_string() +
    " total",
  )
  if failed == 0 {
    0
  } else {
    1
  }
}

///|
fn conformance_main(args : Array[String]) -> Int32 {
  match conformance_parse_cli(args) {
    Ok(options) if options.help => {
      println(conformance_usage())
      0
    }
    Ok(options) => {
      let mut code = 0
      if options.level != "2" {
        match conformance_run_all(options.fixtures, options.area) {
          Ok(results) =>
            if conformance_print_results(
                results, "OpenUI 1.0 conformance (level 1)",
              ) !=
              0 {
              code = 1
            }
          Err(message) => {
            println("conformance runner: " + message)
            return 2
          }
        }
      }
      if options.level != "1" {
        match conformance_run_interactions(options.fixtures, options.area) {
          Ok(results) =>
            if conformance_print_results(
                results, "OpenUI 1.0 conformance (level 2 interactions)",
              ) !=
              0 {
              code = 1
            }
          Err(message) => {
            println("conformance runner: " + message)
            return 2
          }
        }
      }
      code
    }
    Err(message) => {
      println("conformance runner: " + message)
      println(conformance_usage())
      2
    }
  }
}

///|
fn main {
  let code = conformance_main(@tools.args_without_program(@env.args()))
  if code != 0 {
    @sys.exit(code)
  }
}
