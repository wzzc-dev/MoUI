///|
struct CliOptions {
  repo_root : String
  write : Bool
  release_note : String
  release : String
  exception : String
  help : Bool
}

///|
struct SurfaceChanges {
  packages : Array[String]
  added : Array[String]
  changed : Array[String]
  removed : Array[String]
  details : Array[String]
}

///|
fn usage() -> String {
  let text =
    #|Usage: node scripts/validate-api-freeze.mjs [options]
    #|       moon -C tools run moui/validate_api_freeze --target native -- [options]
    #|
    #|Checks the public API freeze manifest against the tracked generated
    #|interfaces. Any unrecorded declaration change fails the gate.
    #|
    #|Options:
    #|  --repo-root PATH    Repository root used to resolve paths. Defaults to cwd.
    #|  --write             Refresh checks/api-freeze.json from pkg.generated.mbti.
    #|  --release-note PATH Release note that documents the approved API change.
    #|  --release VERSION   Release that ships a breaking change (e.g. 0.11.0).
    #|  --exception VALUE   adr:docs/decisions/<file>.md for a security/legal
    #|                      removal that must shorten the deprecation window.
    #|  -h, --help          Show this help.
    #|
    #|A plain run is the gate. --write is the approval act: additive changes
    #|need a release note; removed or changed declarations also need the next
    #|minor line before 1.0.0 (or the next major after 1.0.0).
    #|
  text
}

///|
fn parse_cli(args : Array[String]) -> Result[CliOptions, String] {
  let repo_root = Ref(@env.current_dir().unwrap_or(""))
  let write = Ref(false)
  let release_note = Ref("")
  let release = Ref("")
  let exception = Ref("")
  let help = Ref(false)
  let mut index = 0
  while index < args.length() {
    match args[index] {
      "--repo-root" => {
        if index + 1 >= args.length() {
          return Err("missing value for --repo-root")
        }
        repo_root.val = args[index + 1]
        index += 2
      }
      "--write" => {
        write.val = true
        index += 1
      }
      "--release-note" => {
        if index + 1 >= args.length() {
          return Err("missing value for --release-note")
        }
        release_note.val = args[index + 1]
        index += 2
      }
      "--release" => {
        if index + 1 >= args.length() {
          return Err("missing value for --release")
        }
        release.val = args[index + 1]
        index += 2
      }
      "--exception" => {
        if index + 1 >= args.length() {
          return Err("missing value for --exception")
        }
        exception.val = args[index + 1]
        index += 2
      }
      "-h" | "--help" => {
        help.val = true
        index += 1
      }
      other => return Err("unknown argument: " + other)
    }
  }
  Ok({
    repo_root: repo_root.val,
    write: write.val,
    release_note: release_note.val,
    release: release.val,
    exception: exception.val,
    help: help.val,
  })
}

///|
fn policy_tier_map(
  policy : FreezePolicy,
) -> Result[Map[String, String], String] {
  let map : Map[String, String] = Map([])
  for tier in policy.tiers {
    for root in tier.roots {
      match map.get(root) {
        Some(_) => return Err("apiTiers lists " + root + " more than once")
        None => map[root] = tier.name
      }
    }
  }
  match map.get("moui/core") {
    Some(tier) =>
      if tier != "advanced" {
        return Err("apiTiers.advanced must list moui/core (ViewNode contract)")
      }
    None =>
      return Err("apiTiers.advanced must list moui/core (ViewNode contract)")
  }
  match map.get("moui/views") {
    Some(tier) =>
      if tier != "stable" {
        return Err("apiTiers.stable must list moui/views")
      }
    None => return Err("apiTiers.stable must list moui/views")
  }
  Ok(map)
}

///|
fn build_surfaces(
  repo_root : String,
  policy : FreezePolicy,
) -> Result[Array[ManifestPackage], String] {
  let tier_by_root = match policy_tier_map(policy) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let roots = @tools.sorted_map_keys(tier_by_root)
  let packages : Array[ManifestPackage] = []
  for root in roots {
    let tier = match tier_by_root.get(root) {
      Some(value) => value
      None => return Err("internal error: missing tier for " + root)
    }
    let relative = root + "/pkg.generated.mbti"
    let path = @tools.resolve_path(repo_root, relative)
    let text = match
      @tools.read_required_text(path, "generated interface " + relative) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    let package_name = match parse_package_name(text) {
      Some(value) => value
      None => return Err(relative + " is missing its package declaration")
    }
    let declarations = parse_declarations(text)
    let duplicates = duplicate_declaration_ids(declarations)
    if !duplicates.is_empty() {
      return Err(
        relative +
        " has duplicate public declaration ids: " +
        @tools.comma_join(duplicates),
      )
    }
    packages.push({ root, path: relative, package_name, tier, declarations, })
  }
  Ok(packages)
}

///|
fn package_map(
  packages : Array[ManifestPackage],
) -> Map[String, ManifestPackage] {
  let map : Map[String, ManifestPackage] = Map([])
  for entry in packages {
    map[entry.root] = entry
  }
  map
}

///|
fn mark_package(packages : Array[String], root : String) -> Unit {
  if !packages.contains(root) {
    packages.push(root)
  }
}

///|
fn diff_surfaces(
  before : Array[ManifestPackage],
  after : Array[ManifestPackage],
) -> SurfaceChanges {
  let before_map = package_map(before)
  let after_map = package_map(after)
  let before_roots = @tools.sorted_map_keys(before_map)
  let after_roots = @tools.sorted_map_keys(after_map)
  let added : Array[String] = []
  let changed : Array[String] = []
  let removed : Array[String] = []
  let packages : Array[String] = []
  let details : Array[String] = []
  for root in after_roots {
    let after_package = match after_map.get(root) {
      Some(value) => value
      None => continue
    }
    let before_declarations = match before_map.get(root) {
      Some(value) => value.declarations
      None => []
    }
    let diff = diff_declarations(
      before_declarations,
      after_package.declarations,
    )
    if !diff.added.is_empty() ||
      !diff.changed.is_empty() ||
      !diff.removed.is_empty() {
      mark_package(packages, root)
    }
    for id in diff.added {
      let value = root + "!" + id
      added.push(value)
      details.push("  + " + value)
    }
    for id in diff.changed {
      let value = root + "!" + id
      changed.push(value)
      details.push("  ~ " + value)
    }
    for id in diff.removed {
      let value = root + "!" + id
      removed.push(value)
      details.push("  - " + value)
    }
  }
  for root in before_roots {
    if after_map.get(root) is None {
      let before_package = match before_map.get(root) {
        Some(value) => value
        None => continue
      }
      mark_package(packages, root)
      for
        id in @tools.sorted_map_keys(
          declaration_map(before_package.declarations),
        ) {
        let value = root + "!" + id
        removed.push(value)
        details.push("  - " + value)
      }
    }
  }
  { packages, added, changed, removed, details, }
}

///|
fn has_changes(changes : SurfaceChanges) -> Bool {
  !changes.added.is_empty() ||
  !changes.changed.is_empty() ||
  !changes.removed.is_empty()
}

///|
fn check_manifest_metadata(
  repo_root : String,
  policy : FreezePolicy,
  manifest : Manifest,
) -> Array[String] {
  let failures : Array[String] = []
  if manifest.schema_version != 1 {
    failures.push("checks/api-freeze.json schemaVersion must be 1")
  }
  if manifest.policy != "docs/compatibility-policy.md" {
    failures.push(
      "checks/api-freeze.json policy must be docs/compatibility-policy.md",
    )
  }
  if !@tools.file_exists(
      @tools.resolve_path(repo_root, "docs/compatibility-policy.md"),
    ) {
    failures.push("docs/compatibility-policy.md is missing")
  }
  if manifest.release_line != policy.release_line {
    failures.push(
      "checks/api-freeze.json releaseLine " +
      manifest.release_line +
      " must equal compatibility policy currentReleaseLine " +
      policy.release_line,
    )
  }
  let tier_by_root = match policy_tier_map(policy) {
    Ok(value) => value
    Err(message) => {
      failures.push(message)
      Map([])
    }
  }
  let expected_roots = @tools.sorted_map_keys(tier_by_root)
  let seen : Map[String, Bool] = Map([])
  for entry in manifest.packages {
    match seen.get(entry.root) {
      Some(_) =>
        failures.push(
          "checks/api-freeze.json lists package " + entry.root + " twice",
        )
      None => seen[entry.root] = true
    }
    match tier_by_root.get(entry.root) {
      None =>
        failures.push(
          "checks/api-freeze.json has unknown frozen package " + entry.root,
        )
      Some(tier) => {
        if entry.tier != tier {
          failures.push(
            entry.root + " tier must be " + tier + ", got " + entry.tier,
          )
        }
        let expected_path = entry.root + "/pkg.generated.mbti"
        if entry.path != expected_path {
          failures.push(
            entry.root +
            " path must be " +
            expected_path +
            ", got " +
            entry.path,
          )
        }
      }
    }
  }
  for root in expected_roots {
    match seen.get(root) {
      None =>
        failures.push(
          "checks/api-freeze.json is missing frozen package " + root,
        )
      Some(_) => ()
    }
  }
  failures
}

///|
fn run_check(options : CliOptions) -> Int32 {
  let policy = match load_policy(options.repo_root) {
    Ok(value) => value
    Err(message) => {
      println(message)
      return 1
    }
  }
  let manifest = match load_manifest(options.repo_root) {
    Ok(value) => value
    Err(message) => {
      println(message)
      println(
        "run node scripts/validate-api-freeze.mjs --write --release-note <path> to create the freeze baseline",
      )
      return 1
    }
  }
  let failures = check_manifest_metadata(options.repo_root, policy, manifest)
  let current = match build_surfaces(options.repo_root, policy) {
    Ok(value) => value
    Err(message) => {
      failures.push(message)
      []
    }
  }
  let changes = diff_surfaces(manifest.packages, current)
  if has_changes(changes) {
    failures.push(
      "public API changed without a frozen-manifest refresh (" +
      changes.added.length().to_string() +
      " added, " +
      changes.changed.length().to_string() +
      " changed, " +
      changes.removed.length().to_string() +
      " removed)",
    )
    for detail in changes.details {
      failures.push(detail)
    }
    failures.push(
      "approve with node scripts/validate-api-freeze.mjs --write --release-note <path>",
    )
  }
  for failure in validate_approvals(options.repo_root, manifest) {
    failures.push(failure)
  }
  if failures.is_empty() {
    println(
      "api freeze: ok (" +
      manifest.packages.length().to_string() +
      " packages, " +
      declaration_count(manifest.packages).to_string() +
      " declarations, " +
      manifest.approvals.length().to_string() +
      " approvals)",
    )
    0
  } else {
    for failure in failures {
      println(failure)
    }
    1
  }
}

///|
fn run_write(options : CliOptions) -> Int32 {
  let policy = match load_policy(options.repo_root) {
    Ok(value) => value
    Err(message) => {
      println(message)
      return 1
    }
  }
  let manifest_path = @tools.resolve_path(
    options.repo_root,
    "checks/api-freeze.json",
  )
  let existing = if @tools.file_exists(manifest_path) {
    match load_manifest(options.repo_root) {
      Ok(value) => value
      Err(message) => {
        println(message)
        return 1
      }
    }
  } else {
    {
      schema_version: 1,
      release_line: policy.release_line,
      policy: "docs/compatibility-policy.md",
      packages: [],
      approvals: [],
    }
  }
  let current = match build_surfaces(options.repo_root, policy) {
    Ok(value) => value
    Err(message) => {
      println(message)
      return 1
    }
  }
  let changes = diff_surfaces(existing.packages, current)
  let approvals = existing.approvals
  if has_changes(changes) {
    if existing.packages.is_empty() && approvals.is_empty() {
      approvals.push({
        kind: "baseline",
        line_at_approval: policy.release_line,
        release: "",
        release_note: "",
        exception: "",
        packages: changes.packages,
        added: changes.added,
        changed: changes.changed,
        removed: changes.removed,
        declaration_count: declaration_count(current),
      })
      println(
        "api freeze: wrote baseline (" +
        current.length().to_string() +
        " packages, " +
        declaration_count(current).to_string() +
        " declarations)",
      )
    } else {
      if options.release_note == "" {
        println("approving a public API change requires --release-note <path>")
        return 1
      }
      if !approval_release_note_exists(options.repo_root, options.release_note) {
        println("--release-note does not exist: " + options.release_note)
        return 1
      }
      let breaking = !changes.removed.is_empty() || !changes.changed.is_empty()
      if breaking && options.release == "" && options.exception == "" {
        println(
          "breaking API changes require --release <next minor/major version>",
        )
        return 1
      }
      if breaking && options.exception == "" {
        match validate_breaking_release(policy.release_line, options.release) {
          Ok(_) => ()
          Err(message) => {
            println(message)
            return 1
          }
        }
      }
      if options.exception != "" {
        match exception_adr_path(options.exception) {
          Some(path) =>
            if !@tools.file_exists(@tools.resolve_path(options.repo_root, path)) {
              println("--exception ADR does not exist: " + path)
              return 1
            }
          None => {
            println(
              "--exception must use the form adr:docs/decisions/<file>.md",
            )
            return 1
          }
        }
      }
      let kind = if breaking { "breaking" } else { "additive" }
      approvals.push({
        kind,
        line_at_approval: policy.release_line,
        release: options.release,
        release_note: options.release_note,
        exception: options.exception,
        packages: changes.packages,
        added: changes.added,
        changed: changes.changed,
        removed: changes.removed,
        declaration_count: declaration_count(current),
      })
      println(
        "api freeze: approved " +
        kind +
        " change (added " +
        changes.added.length().to_string() +
        ", changed " +
        changes.changed.length().to_string() +
        ", removed " +
        changes.removed.length().to_string() +
        ")",
      )
    }
  } else {
    println(
      "api freeze: public surface unchanged (" +
      current.length().to_string() +
      " packages, " +
      declaration_count(current).to_string() +
      " declarations)",
    )
  }
  let manifest = {
    schema_version: 1,
    release_line: policy.release_line,
    policy: "docs/compatibility-policy.md",
    packages: current,
    approvals,
  }
  let text = manifest_to_json(manifest).stringify(indent=2) + "\n"
  match @tools.write_text_file(manifest_path, text, "API freeze manifest") {
    Ok(_) => 0
    Err(message) => {
      println(message)
      1
    }
  }
}

///|
fn run(args : Array[String]) -> Int32 {
  let options = match parse_cli(args) {
    Ok(value) => value
    Err(message) => {
      println(usage())
      println(message)
      return 2
    }
  }
  if options.help {
    println(usage())
    return 0
  }
  if options.write {
    run_write(options)
  } else {
    run_check(options)
  }
}

///|
fn main {
  let code = run(@tools.args_without_program(@env.args()))
  if code != 0 {
    @sys.exit(code)
  }
}
