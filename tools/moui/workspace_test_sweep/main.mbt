///|
struct CliOptions {
  dry_run : Bool
  platform : String?
  test_args : Array[String]
}

///|
fn parse_cli(args : Array[String]) -> Result[CliOptions, String] {
  let test_args : Array[String] = []
  let mut dry_run = false
  let mut platform = None
  let mut index = 0
  while index < args.length() {
    let arg = args[index]
    match arg {
      "--dry-run" => {
        dry_run = true
        index = index + 1
      }
      "--platform" => {
        if index + 1 >= args.length() {
          return Err("missing value for --platform")
        }
        platform = Some(args[index + 1])
        index = index + 2
      }
      _ => {
        if arg.has_prefix("--platform=") {
          let value = arg[11:].to_owned()
          if value == "" {
            return Err("missing value for --platform")
          }
          platform = Some(value)
        } else {
          test_args.push(arg)
        }
        index = index + 1
      }
    }
  }
  Ok({ dry_run, platform, test_args, })
}

///|
fn is_member_whitespace(ch : Char) -> Bool {
  ch == ' ' ||
  ch == '\t' ||
  ch == '\r' ||
  ch == '\n' ||
  ch == '\u{000b}' ||
  ch == '\u{000c}'
}

///|
fn parse_workspace_members(work_text : String) -> Result[Array[String], String] {
  let marker = "members"
  let mut offset = 0
  let mut searching = true
  while searching && offset <= work_text.length() {
    match work_text[offset:].find(marker) {
      Some(relative_start) => {
        let mut cursor = offset + relative_start + marker.length()
        while cursor < work_text.length() &&
              is_member_whitespace(work_text[cursor].unsafe_to_char()) {
          cursor = cursor + 1
        }
        if cursor < work_text.length() &&
          work_text[cursor].unsafe_to_char() == '=' {
          cursor = cursor + 1
          while cursor < work_text.length() &&
                is_member_whitespace(work_text[cursor].unsafe_to_char()) {
            cursor = cursor + 1
          }
          if cursor < work_text.length() &&
            work_text[cursor].unsafe_to_char() == '[' {
            let block_start = cursor + 1
            let mut block_end = block_start
            while block_end < work_text.length() &&
                  work_text[block_end].unsafe_to_char() != ']' {
              block_end = block_end + 1
            }
            if block_end >= work_text.length() {
              return Err("moon.work does not define a members array")
            }
            let block = work_text[block_start:block_end]
            let members : Array[String] = []
            let mut quote = 0
            while quote < block.length() {
              if block[quote].unsafe_to_char() == '"' {
                let value_start = quote + 1
                match block[value_start:].find("\"") {
                  Some(relative_end) => {
                    if relative_end > 0 {
                      let mut member_path = block[value_start:value_start +
                      relative_end].to_owned()
                      if member_path.has_prefix("./") {
                        member_path = member_path[2:].to_owned()
                      }
                      members.push(member_path)
                    }
                    quote = value_start + relative_end + 1
                  }
                  None => quote = block.length()
                }
              } else {
                quote = quote + 1
              }
            }
            if members.is_empty() {
              return Err("moon.work members array is empty")
            }
            return Ok(members)
          }
        }
        offset = offset + relative_start + 1
      }
      None => searching = false
    }
  }
  Err("moon.work does not define a members array")
}

///|
fn is_package_directory(directory : String) -> Bool {
  @tools.file_exists(@tools.join_path(directory, "moon.pkg")) ||
  @tools.file_exists(@tools.join_path(directory, "moon.pkg.json"))
}

///|
fn is_module_root(directory : String) -> Bool {
  @tools.file_exists(@tools.join_path(directory, "moon.mod")) ||
  @tools.file_exists(@tools.join_path(directory, "moon.mod.json"))
}

///|
fn skipped_directory_name(name : String) -> Bool {
  name == "_build" ||
  name == ".git" ||
  name == ".repos" ||
  name == "node_modules" ||
  name == "dist" ||
  name == "target" ||
  name == "artifacts"
}

///|
fn read_package_manifest(
  repo_root : String,
  package_path : String,
) -> Result[String, String] {
  for name in ["moon.pkg", "moon.pkg.json"] {
    let path = @tools.resolve_path(
      repo_root,
      @tools.join_path(package_path, name),
    )
    if @tools.file_exists(path) {
      let text = @fs.read_file_to_string(path) catch {
        _ => return Err("could not read package manifest: " + path)
      }
      return Ok(text)
    }
  }
  Ok("")
}

///|
fn walk_packages(
  repo_root : String,
  relative_dir : String,
  packages : Array[WorkspacePackage],
) -> Result[Unit, String] {
  let absolute_dir = @tools.resolve_path(repo_root, relative_dir)
  if !@tools.directory_exists(absolute_dir) {
    return Ok(())
  }
  if is_package_directory(absolute_dir) {
    let manifest = match read_package_manifest(repo_root, relative_dir) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    packages.push({ path: relative_dir, manifest, })
  }
  let entries : Array[String] = @fs.read_dir(absolute_dir).to_owned() catch {
    _ => return Err("could not read directory: " + relative_dir)
  }
  for entry in entries {
    if skipped_directory_name(entry) {
      continue
    }
    let child_relative = @tools.join_path(relative_dir, entry)
    let child_absolute = @tools.resolve_path(repo_root, child_relative)
    if !@tools.directory_exists(child_absolute) {
      continue
    }
    if is_module_root(child_absolute) {
      continue
    }
    match walk_packages(repo_root, child_relative, packages) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
  }
  Ok(())
}

///|
fn runtime_host_platform() -> String? {
  match @async.platform {
    @types.Platform::Linux => Some("linux")
    @types.Platform::MacOS => Some("macos")
    @types.Platform::Windows => Some("windows")
    @types.Platform::.. => None
  }
}

///|
async fn write_stdout_line(line : String) -> Unit {
  @stdio.stdout.write(@utf8.encode(line + "\n", bom=false)) catch {
    _ => ()
  }
}

///|
async fn run_sweep(options : CliOptions) -> Int32 {
  let repo_root = match @env.current_dir() {
    Some(path) => path
    None => {
      eprintln("could not determine the repository root")
      return 1
    }
  }
  let work_path = @tools.join_path(repo_root, "moon.work")
  let work_text = match @tools.read_required_text(work_path, "moon.work") {
    Ok(value) => value
    Err(message) => {
      eprintln(message)
      return 1
    }
  }
  let members = match parse_workspace_members(work_text) {
    Ok(value) => value
    Err(message) => {
      eprintln(message)
      return 1
    }
  }
  let packages : Array[WorkspacePackage] = []
  for member_path in members {
    match walk_packages(repo_root, member_path, packages) {
      Ok(_) => ()
      Err(message) => {
        eprintln(message)
        return 1
      }
    }
  }
  if packages.is_empty() {
    eprintln("no package directories found under the workspace members")
    return 1
  }
  let platform = match options.platform {
    Some(value) => value
    None =>
      match runtime_host_platform() {
        Some(value) => value
        None => {
          eprintln("unknown host platform")
          return 1
        }
      }
  }
  let selection = select_host_packages(packages, platform)
  let host_tag = match selection.host_tag {
    Some(value) => value
    None => {
      eprintln("unknown host platform: " + platform)
      return 1
    }
  }
  if selection.selected.is_empty() {
    eprintln("no packages match the " + host_tag + " host")
    return 1
  }
  let golden_package = "moui_tests/golden"
  // Packages whose assertions require a linked real Skia provider. They
  // fail closed on the no-Skia stub (`require_*` helpers in the test
  // sources), so the sweep must never run them in its generic pass: it
  // routes them to `scripts/run-real-skia-tests.mjs`, which strips the stub
  // override and requires the declared (`--outline`) vs executed
  // (`Total tests: N`) counts to match. Keep this list in sync with the
  // groups in that script.
  let real_skia_packages = [
    "moui_skia_renderer", "moui_skia/native", "moui_tests/text_conformance/native",
    // Linux-only (fontconfig provider + fonts-dejavu-core); the host-tag
    // selection keeps it out of non-Linux sweeps, and the runner only
    // declares its group on Linux.
     "moui_tests/text_conformance/linux_fontconfig",
  ]
  let run_real_skia_separately = selection.selected.any(package_path => {
    real_skia_packages.contains(package_path)
  })
  let separate_packages = real_skia_packages + [golden_package]
  let run_golden_separately = selection.selected.contains(golden_package)
  let sweep_packages = selection.selected.filter(package_path => {
    !separate_packages.contains(package_path)
  })
  if sweep_packages.is_empty() {
    eprintln("no packages remain after separating real-Skia packages")
    return 1
  }
  let golden_note = if run_golden_separately {
    " (golden runs separately with real Skia)"
  } else {
    ""
  }
  let real_skia_note = if run_real_skia_separately {
    " (real-Skia packages run separately with the locked provider)"
  } else {
    ""
  }
  write_stdout_line(
    "workspace tests: " +
    sweep_packages.length().to_string() +
    " packages in " +
    members.length().to_string() +
    " members" +
    golden_note +
    real_skia_note +
    "; skipped " +
    selection.skipped.length().to_string() +
    " host-mismatched packages for " +
    host_tag,
  )
  if !selection.skipped.is_empty() {
    write_stdout_line("workspace tests skipped on " + host_tag + ":")
    for skipped in selection.skipped {
      write_stdout_line(
        "  " +
        skipped.package_path +
        " [" +
        @tools.comma_join(skipped.host_tags) +
        "]",
      )
    }
  }
  if options.dry_run {
    return 0
  }
  let moon_args : Array[String] = ["test"]
  for package_path in sweep_packages {
    moon_args.push(package_path)
  }
  for arg in options.test_args {
    moon_args.push(arg)
  }
  let result = @process.run("moon", moon_args, cwd=repo_root) catch {
    err => {
      eprintln("failed to spawn moon test: " + err.to_string())
      return 1
    }
  }
  if result.exit_code != 0 {
    return result.exit_code
  }
  if run_real_skia_separately {
    write_stdout_line(
      "workspace real-Skia packages: running serially with the locked provider",
    )
    let real_skia = @process.run(
      "node",
      ["scripts/run-real-skia-tests.mjs"],
      cwd=repo_root,
    ) catch {
      err => {
        eprintln("failed to spawn real-Skia test runner: " + err.to_string())
        return 1
      }
    }
    if real_skia.exit_code != 0 {
      return real_skia.exit_code
    }
  }
  if run_golden_separately {
    write_stdout_line("workspace golden: running serially with real Skia")
    let golden = @process.run(
      "node",
      ["scripts/run-golden-skia.mjs"],
      cwd=repo_root,
    ) catch {
      err => {
        eprintln("failed to spawn golden Skia runner: " + err.to_string())
        return 1
      }
    }
    if golden.exit_code != 0 {
      return golden.exit_code
    }
  }
  0
}

///|
fn main {
  let exit_code = Ref(0)
  @async.run_async_main(() => {
    let args = @tools.args_without_program(@env.args())
    exit_code.val = match parse_cli(args) {
      Ok(options) => run_sweep(options)
      Err(message) => {
        eprintln(message)
        1
      }
    }
  })
  if exit_code.val != 0 {
    @env.exit(exit_code.val)
  }
}
