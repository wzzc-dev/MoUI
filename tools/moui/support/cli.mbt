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
