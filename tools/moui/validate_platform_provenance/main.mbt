///|
enum CliAction {
  Run(String)
  Help
  MissingValue
  Unknown(String)
}

///|
fn usage() -> String {
  "Usage: node scripts/validate-platform-provenance.mjs [--repo-root PATH]"
}

///|
fn parse_cli(args : Array[String]) -> CliAction {
  let cwd = @env.current_dir().unwrap_or(".")
  let mut repo_root = cwd
  let mut index = 0
  while index < args.length() {
    let arg = args[index]
    match arg {
      "--repo-root" => {
        if index + 1 >= args.length() || args[index + 1] == "" {
          return CliAction::MissingValue
        }
        repo_root = @tools.resolve_path(cwd, args[index + 1])
        index += 2
      }
      "--help" | "-h" => return CliAction::Help
      _ => return CliAction::Unknown(arg)
    }
  }
  CliAction::Run(repo_root)
}

///|
fn run(repo_root : String) -> Int32 {
  match validate_repository(repo_root) {
    Ok(platform_count) => {
      println(
        "platform provenance: ok (" +
        platform_count.to_string() +
        " platform records)",
      )
      0
    }
    Err(message) => {
      eprintln(message)
      1
    }
  }
}

///|
fn main {
  let args = @tools.args_without_program(@env.args())
  let code = match parse_cli(args) {
    CliAction::Run(repo_root) => run(repo_root)
    CliAction::Help => {
      eprintln(usage())
      0
    }
    CliAction::MissingValue => {
      eprintln(usage())
      2
    }
    CliAction::Unknown(arg) => {
      eprintln("unknown argument: " + arg)
      eprintln(usage())
      2
    }
  }
  if code != 0 {
    @env.exit(code)
  }
}
