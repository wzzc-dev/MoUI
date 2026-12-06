///|
struct CliOptions {
  repo_root : String
  manifest : String
  help : Bool
}

///|
fn usage() -> String {
  (
    #|Usage: node scripts/desktop-capabilities-check.mjs [options]
    #|       moon run moui/validate_desktop_capabilities --target native -- [options]
    #|
    #|Validates the desktop capability matrix without claiming native readiness.
    #|
    #|Options:
    #|  --repo-root PATH   Repository root. Defaults to cwd.
    #|  --manifest PATH    Matrix path. Default: checks/desktop-capabilities.json.
    #|  -h, --help         Show this help.
  )
}

///|
fn parse_cli(args : Array[String]) -> Result[CliOptions, String] {
  let repo_root = Ref(@env.current_dir().unwrap_or(""))
  let manifest = Ref("checks/desktop-capabilities.json")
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
      "--manifest" => {
        if index + 1 >= args.length() {
          return Err("missing value for --manifest")
        }
        manifest.val = args[index + 1]
        index += 2
      }
      "-h" | "--help" => {
        help.val = true
        index += 1
      }
      other => return Err("unknown argument: " + other)
    }
  }
  Ok({ repo_root: repo_root.val, manifest: manifest.val, help: help.val, })
}

///|
fn run(options : CliOptions) -> Int32 {
  let path = @tools.resolve_path(options.repo_root, options.manifest)
  let text = match @tools.read_required_text(path, options.manifest) {
    Ok(text) => text
    Err(message) => {
      println(message)
      return 1
    }
  }
  let manifest = match parse_desktop_capabilities(text) {
    Ok(manifest) => manifest
    Err(failures) => {
      for failure in failures {
        println(failure)
      }
      return 1
    }
  }
  let failures = validate_desktop_capabilities(manifest)
  if failures.is_empty() {
    println(
      "desktop capabilities: " +
      manifest.entries.length().to_string() +
      " rows valid",
    )
    for line in summary_lines(manifest) {
      println(line)
    }
    0
  } else {
    for failure in failures {
      println(failure)
    }
    1
  }
}

///|
fn main {
  match parse_cli(@tools.args_without_program(@env.args())) {
    Ok(options) if options.help => println(usage())
    Ok(options) => {
      let code = run(options)
      if code != 0 {
        @sys.exit(code)
      }
    }
    Err(message) => {
      println(message)
      println(usage())
      @sys.exit(2)
    }
  }
}
