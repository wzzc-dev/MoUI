///|
pub(all) struct GeneratedSourceSpec {
  tool : String
  stale : String
  regenerate : String
  missing : String
}

///|
pub async fn create_temp_dir(prefix : String, tool : String) -> String? {
  let temporary = @fs.tmpdir(prefix~) catch {
    err => {
      println(
        tool +
        ": ERROR could not create temporary directory: " +
        err.to_string(),
      )
      return None
    }
  }
  Some(temporary)
}

///|
pub async fn remove_temp_dir(path : String) -> Unit {
  @fs.remove(path, recursive=true, allow_missing=true) catch {
    _ => ()
  }
}

///|
pub async fn format_generated(
  path : String,
  repo_root : String,
  tool : String,
) -> Int32 {
  let result = @process.run("moonfmt", ["-w", path], cwd=repo_root) catch {
    err => {
      println(tool + ": ERROR failed to spawn moonfmt: " + err.to_string())
      return 1
    }
  }
  result.exit_code
}

///|
async fn read_optional_text(path : String) -> Result[String?, String] {
  let exists = @fs.exists(path) catch {
    err => return Err("could not inspect " + path + ": " + err.to_string())
  }
  if !exists {
    return Ok(None)
  }
  let text = @fs.read_text(path) catch {
    err => return Err("could not read " + path + ": " + err.to_string())
  }
  Ok(Some(text))
}

///|
pub async fn write_temp_generated(
  path : String,
  text : String,
  tool : String,
) -> Int32 {
  @fs.write_text(path, text) catch {
    err => {
      println(
        tool + ": ERROR could not write temporary output: " + err.to_string(),
      )
      return 1
    }
  }
  0
}

///|
/// Format `generated`, byte-compare it with `<repo_root>/<relative>`, and
/// report the outcome. The `Bool` is true when the caller must stop early
/// (formatter or read failure); stale/missing files are comparison results.
pub async fn verify_generated_file(
  spec : GeneratedSourceSpec,
  repo_root : String,
  relative : String,
  generated : String,
) -> (Int32, Bool) {
  let format_status = format_generated(generated, repo_root, spec.tool)
  if format_status != 0 {
    return (format_status, true)
  }
  let expected = @fs.read_text(generated) catch {
    err => {
      println(
        spec.tool +
        ": ERROR could not read temporary output: " +
        err.to_string(),
      )
      return (1, true)
    }
  }
  let committed = @tools.resolve_path(repo_root, relative)
  let actual = match read_optional_text(committed) {
    Ok(value) => value
    Err(message) => {
      println(spec.tool + ": ERROR " + message)
      return (1, true)
    }
  }
  match actual {
    None => {
      println(relative + ": " + spec.missing)
      (1, false)
    }
    Some(text) =>
      if text == expected {
        println(relative + ": ok")
        (0, false)
      } else {
        println(relative + ": " + spec.stale)
        println("  regenerate with: " + spec.regenerate)
        (1, false)
      }
  }
}
