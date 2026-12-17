///|
using @support {
  type GeneratedSourceSpec,
  create_temp_dir,
  format_generated,
  parse_tool_cli,
  remove_temp_dir,
  verify_generated_file,
}

///|
fn usage() -> String {
  (
    #|Usage: tools/moui/generate_view_declarations
    #|  [--repo-root PATH] [--manifest PATH] [--output-root PATH] [--check]
    #|
    #|Emits one `declarations.generated.mbt` per `moui/views` pkg from the
    #|declarative manifest `checks/viewnode-declarations.json` (ADR 0034
    #|Option B). Each generated file carries the `ViewNode.declaration` impl
    #|blocks for that pkg's nodes; the P17 coverage gate reads them like
    #|hand-written declarations.
    #|
    #|Defaults: manifest `<repo-root>/checks/viewnode-declarations.json`,
    #|output root `<repo-root>`. Write mode formats every emitted file with
    #|moonfmt. `--check` emits into a temporary root, formats the files, and
    #|byte-compares them with the committed files without modifying the
    #|repository.
    #|
  )
}

///|
/// Create a directory chain level by level (`@fs.create_dir` does not nest).
fn ensure_directory(path : String) -> Result[Unit, String] {
  if @tools.directory_exists(path) {
    return Ok(())
  }
  let segments : Array[String] = []
  let mut start = 0
  let mut index = 0
  while index <= path.length() {
    if index == path.length() || path[index] == '/' {
      if index > start {
        segments.push(path[start:index].to_owned())
      }
      start = index + 1
    }
    index += 1
  }
  let absolute = path.has_prefix("/")
  let mut built = ""
  for segment in segments {
    built = if built == "" {
      if absolute {
        "/" + segment
      } else {
        segment
      }
    } else {
      built + "/" + segment
    }
    if @tools.directory_exists(built) {
      continue
    }
    @fs.create_dir(built) catch {
      _ =>
        if !@tools.directory_exists(built) {
          return Err("could not create directory: " + built)
        }
    }
  }
  Ok(())
}

///|
fn generate_files(
  manifest : Manifest,
  output_root : String,
) -> Result[Array[String], String] {
  // Group nodes by pkg, preserving manifest order of both levels.
  let packages : Array[String] = []
  let grouped : Map[String, Array[NodeSpec]] = Map([])
  for node in manifest.nodes {
    match grouped.get(node.pkg) {
      Some(bucket) => bucket.push(node)
      None => {
        grouped[node.pkg] = [node]
        packages.push(node.pkg)
      }
    }
  }
  let written : Array[String] = []
  for pkg in packages {
    let nodes = match grouped.get(pkg) {
      Some(bucket) => bucket
      None => continue
    }
    let directory = @tools.resolve_path(output_root, pkg)
    match ensure_directory(directory) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
    let path = directory + "/declarations.generated.mbt"
    let content = emit_package_file(pkg, nodes)
    match @tools.write_text_file(path, content, path) {
      Ok(_) => written.push(path)
      Err(message) => return Err(message)
    }
  }
  Ok(written)
}

///|
fn relative_output_path(root : String, path : String) -> String? {
  let prefix = if root.has_suffix("/") { root } else { root + "/" }
  if path.has_prefix(prefix) {
    Some(path[prefix.length():].to_owned())
  } else {
    None
  }
}

///|
let generated_spec : GeneratedSourceSpec = {
  tool: "generate-view-declarations",
  stale: "generated ViewNode declaration source is out of date",
  regenerate: "node scripts/generate-view-declarations.mjs",
  missing: "missing generated declaration source",
}

///|
async fn check_generated(repo_root : String, manifest : Manifest) -> Int32 {
  let temporary = match
    create_temp_dir("moui-view-declarations-", generated_spec.tool) {
    Some(value) => value
    None => return 1
  }
  let output_root = @tools.join_path(temporary, "generated")
  let written = match generate_files(manifest, output_root) {
    Ok(value) => value
    Err(message) => {
      println("generate-view-declarations: ERROR " + message)
      remove_temp_dir(temporary)
      return 1
    }
  }
  if written.is_empty() {
    println("generate-view-declarations: no outputs reported")
    remove_temp_dir(temporary)
    return 1
  }
  let mut status = 0
  for generated in written {
    let relative = match relative_output_path(output_root, generated) {
      Some(value) => value
      None => generated
    }
    let (file_status, fatal) = verify_generated_file(
      generated_spec, repo_root, relative, generated,
    )
    if fatal {
      remove_temp_dir(temporary)
      return file_status
    }
    if file_status != 0 {
      status = file_status
    }
  }
  remove_temp_dir(temporary)
  status
}

///|
async fn run(args : Array[String]) -> Int32 {
  let cli = match
    parse_tool_cli(args, ["--manifest", "--output-root"], ["--check"]) {
    Ok(value) => value
    Err(message) => {
      println(message)
      println(usage())
      return 2
    }
  }
  if cli.help {
    println(usage())
    return 0
  }
  let manifest_path = match cli.values.get("--manifest") {
    Some(path) =>
      if path == "" {
        @tools.resolve_path(cli.repo_root, "checks/viewnode-declarations.json")
      } else {
        path
      }
    None =>
      @tools.resolve_path(cli.repo_root, "checks/viewnode-declarations.json")
  }
  let output_root = match cli.values.get("--output-root") {
    Some(path) => if path == "" { cli.repo_root } else { path }
    None => cli.repo_root
  }
  let text = match @tools.read_required_text(manifest_path, "manifest") {
    Ok(value) => value
    Err(message) => {
      println("generate-view-declarations: ERROR " + message)
      return 1
    }
  }
  let manifest = match parse_manifest(text) {
    Ok(value) => value
    Err(message) => {
      println("generate-view-declarations: ERROR " + message)
      return 1
    }
  }
  for node in manifest.nodes {
    match validate_node(node) {
      Ok(_) => ()
      Err(message) => {
        println("generate-view-declarations: ERROR " + message)
        return 1
      }
    }
  }
  if cli.flags.contains("--check") {
    return check_generated(cli.repo_root, manifest)
  }
  let written = match generate_files(manifest, output_root) {
    Ok(value) => value
    Err(message) => {
      println("generate-view-declarations: ERROR " + message)
      return 1
    }
  }
  for path in written {
    println("wrote " + path)
  }
  for path in written {
    let status = format_generated(path, cli.repo_root, generated_spec.tool)
    if status != 0 {
      return status
    }
  }
  0
}

///|
fn main {
  let exit_code = Ref(0)
  @async.run_async_main(() => {
    exit_code.val = run(@tools.args_without_program(@env.args()))
  })
  if exit_code.val != 0 {
    @env.exit(exit_code.val)
  }
}
