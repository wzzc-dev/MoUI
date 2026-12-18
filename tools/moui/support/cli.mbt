///|
pub fn parse_args(
  args : Array[String],
  max_positionals : Int32,
) -> Result[(String, Bool, Array[String]), String] {
  let positional : Array[String] = []
  let mut repo_root = "."
  let mut help = false
  let mut index = 0
  while index < args.length() {
    match args[index] {
      "--help" | "-h" => {
        help = true
        index += 1
      }
      "--repo-root" => {
        if index + 1 >= args.length() {
          return Err("missing value for --repo-root")
        }
        repo_root = args[index + 1]
        index += 2
      }
      value => {
        if value.has_prefix("-") || positional.length() >= max_positionals {
          return Err("Unknown argument: " + value)
        }
        positional.push(value)
        index += 1
      }
    }
  }
  Ok((repo_root, help, positional))
}

///|
pub fn parse_repo_root_result(
  args : Array[String],
) -> Result[(String, Bool), String] {
  match parse_args(args, 0) {
    Ok((repo_root, help, _)) => Ok((repo_root, help))
    Err(message) => Err(message)
  }
}

///|
pub(all) struct ToolCli {
  repo_root : String
  help : Bool
  flags : Set[String]
  values : Map[String, String]
}

///|
/// Parse `--help`/`-h`, `--repo-root PATH`, boolean flags, and value flags.
/// Positional or unknown arguments are rejected, matching the Node CLIs.
pub fn parse_tool_cli(
  args : Array[String],
  valued : Array[String],
  boolean_flags : Array[String],
) -> Result[ToolCli, String] {
  let mut repo_root = "."
  let mut help = false
  let flags : Set[String] = Set([])
  let values : Map[String, String] = Map([])
  let mut index = 0
  while index < args.length() {
    let arg = args[index]
    match arg {
      "--help" | "-h" => {
        help = true
        index += 1
      }
      "--repo-root" => {
        if index + 1 >= args.length() {
          return Err("missing value for --repo-root")
        }
        repo_root = args[index + 1]
        index += 2
      }
      _ =>
        if boolean_flags.contains(arg) {
          flags.insert(arg)
          index += 1
        } else if valued.contains(arg) {
          if index + 1 >= args.length() {
            return Err("missing value for " + arg)
          }
          values[arg] = args[index + 1]
          index += 2
        } else {
          return Err("Unknown argument: " + arg)
        }
    }
  }
  Ok({ repo_root, help, flags, values, })
}
