///|
struct CliOptions {
  repo_root : String
  today : String
  help : Bool
}

///|
fn usage() -> String {
  let text =
    #|Usage: tools/moui/validate_guidance_consistency [options]
    #|
    #|Checks that repository guidance, docs, skills, workflows, and validation
    #|scripts stay synchronized around the current MoUI development contracts.
    #|
    #|Options:
    #|  --repo-root PATH   Repository root used to resolve paths. Defaults to cwd.
    #|  --today YYYY-MM-DD Reference date for the active-plan freshness gate.
    #|                     Required; pass the current UTC date.
    #|  -h, --help         Show this help.
    #|
  text
}

///|
fn parse_cli(args : Array[String]) -> Result[CliOptions, String] {
  let repo_root = Ref(@env.current_dir().unwrap_or(""))
  let today = Ref("")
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
      "--today" => {
        if index + 1 >= args.length() {
          return Err("missing value for --today")
        }
        today.val = args[index + 1]
        index += 2
      }
      "-h" | "--help" => {
        help.val = true
        index += 1
      }
      other => return Err("unknown argument: " + other)
    }
  }
  if !help.val && today.val == "" {
    return Err(
      "missing required --today YYYY-MM-DD (the active-plan freshness gate needs a reference date)",
    )
  }
  Ok({ repo_root: repo_root.val, today: today.val, help: help.val, })
}
