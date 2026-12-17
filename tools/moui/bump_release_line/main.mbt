///|
using @support {
  type SupportError,
  array_at,
  fail,
  is_numeric_semver,
  object_at,
  parse_args,
  read_text,
  replace_dependency_pin,
  replace_quoted_assignment,
  replace_scaffold_constant,
  require_some,
  string_field,
  workspace_member_paths,
  write_text,
}

///|
fn usage() -> String {
  "usage: node scripts/bump-release-line.mjs <major.minor.patch>"
}

///|
fn parse_cli(args : Array[String]) -> Result[(String, String, Bool), String] {
  let (repo_root, help, positional) = match parse_args(args, 1) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let version = positional.get(0).unwrap_or("")
  if !help && !is_numeric_semver(version) {
    return Err(usage())
  }
  Ok((version, repo_root, help))
}

///|
fn load_public_modules(
  text : String,
) -> Array[(String, String)] raise SupportError {
  let root = @json.parse(text) catch {
    _ => fail("checks/release-modules.json contains invalid JSON")
  }
  let fields = object_at(Some(root), "checks/release-modules.json")
  let modules = array_at(fields.get("modules"), "modules")
  let public : Array[(String, String)] = []
  for index, entry in modules {
    let label = "modules[\{index}]"
    let module_fields = object_at(Some(entry), label)
    if string_field(module_fields, "publication", label) == "public" {
      let name = string_field(module_fields, "name", label)
      let directory = string_field(module_fields, "directory", label)
      public.push((name, directory))
    }
  }
  public
}

///|
fn update_manifest(
  repo_root : String,
  relative : String,
  version : String,
) -> Unit raise SupportError {
  let path = @tools.resolve_path(repo_root, relative)
  let source = read_text(path, relative)
  let next = require_some(
    replace_quoted_assignment(source, "version", version),
    "missing version declaration: " + path,
  )
  write_text(path, next, "moon.mod")
}

///|
fn update_workspace_member(
  repo_root : String,
  member_path : String,
  names : Array[String],
  version : String,
) -> Unit raise SupportError {
  let path = @tools.resolve_path(
    repo_root,
    @tools.join_path(member_path, "moon.mod"),
  )
  if !@tools.file_exists(path) {
    return
  }
  let source = read_text(path, "moon.mod")
  let mut next = source
  for name in names {
    next = replace_dependency_pin(next, name, version)
  }
  if next != source {
    write_text(path, next, "moon.mod")
  }
}

///|
fn update_scaffold(
  repo_root : String,
  version : String,
) -> Unit raise SupportError {
  let relative = "moui_cli/scaffold_plan/model.mbt"
  let path = @tools.resolve_path(repo_root, relative)
  let mut source = read_text(path, relative)
  let names = [
    "default_moui_dependency_version", "default_web_renderer_dependency_version",
    "default_moui_skia_renderer_dependency_version",
  ]
  for name in names {
    source = require_some(
      replace_scaffold_constant(source, name, version),
      "missing scaffold version constant: " + name,
    )
  }
  write_text(path, source, relative)
}

///|
fn bump_release_line(
  repo_root : String,
  version : String,
) -> String raise SupportError {
  let path = @tools.resolve_path(repo_root, "checks/release-modules.json")
  let public_modules = load_public_modules(
    read_text(path, "checks/release-modules.json"),
  )
  for entry in public_modules {
    update_manifest(repo_root, entry.1 + "/moon.mod", version)
  }
  let work = @tools.resolve_path(repo_root, "moon.work")
  let members = workspace_member_paths(read_text(work, "moon.work"))
  let names = public_modules.map(entry => entry.0)
  for member_path in members {
    update_workspace_member(repo_root, member_path, names, version)
  }
  update_scaffold(repo_root, version)
  "release line \{version}: updated \{public_modules.length()} modules, workspace pins, and scaffold defaults"
}

///|
fn run(args : Array[String]) -> Int32 {
  let (version, repo_root, help) = match parse_cli(args) {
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
  let summary = bump_release_line(repo_root, version) catch {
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
