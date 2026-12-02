///|
pub(all) struct CliOutcome {
  exit_code : Int32
  stdout : String
  stderr : String
}

///|
pub fn stdout_outcome(text : String) -> CliOutcome {
  { exit_code: 0, stdout: text, stderr: "", }
}

///|
pub fn failed_outcome(
  message : String,
  json : Bool,
  usage : String,
  exit_code~ : Int32 = 2,
) -> CliOutcome {
  let stderr = if json {
    let value : Json = {
      "schemaVersion": 1,
      "ok": false,
      "error": { "kind": "command", "message": message },
    }
    value.stringify(indent=2) + "\n"
  } else if usage == "" {
    "error: " + message + "\n"
  } else {
    "error: " + message + "\n\n" + usage
  }
  { exit_code, stdout: "", stderr, }
}
