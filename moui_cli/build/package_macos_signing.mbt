///|
fn macos_codesign_sign_args(identity : String, app : String) -> Array[String] {
  [
    "/usr/bin/codesign", "--force", "--options", "runtime", "--timestamp", "--sign",
    identity, app,
  ]
}

///|
fn macos_codesign_verify_args(app : String) -> Array[String] {
  ["/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2", app]
}

///|
fn macos_codesign_display_args(app : String) -> Array[String] {
  ["/usr/bin/codesign", "-d", "--verbose=4", app]
}

///|
fn macos_notarytool_submit_args(
  archive : String,
  profile : String,
) -> Array[String] {
  [
    "/usr/bin/xcrun", "notarytool", "submit", archive, "--keychain-profile", profile,
    "--wait", "--output-format", "json", "--no-progress",
  ]
}

///|
fn macos_notarytool_history_args(profile : String) -> Array[String] {
  [
    "/usr/bin/xcrun", "notarytool", "history", "--keychain-profile", profile, "--output-format",
    "json", "--no-progress",
  ]
}

///|
fn macos_stapler_args(staple : Bool, app : String) -> Array[String] {
  if staple {
    ["/usr/bin/stapler", "staple", app]
  } else {
    ["/usr/bin/stapler", "validate", app]
  }
}

///|
fn macos_process_detail(result : ProcessResult) -> String {
  let stderr = result.stderr.trim().to_owned()
  let stdout = result.stdout.trim().to_owned()
  if stderr != "" {
    stderr
  } else if stdout != "" {
    stdout
  } else {
    "exit code " + result.exit_code.to_string()
  }
}

///|
fn ascii_lower_identity(value : String) -> String {
  let builder = StringBuilder()
  for char in value {
    builder.write_char(
      match char {
        'A' => 'a'
        'B' => 'b'
        'C' => 'c'
        'D' => 'd'
        'E' => 'e'
        'F' => 'f'
        'G' => 'g'
        'H' => 'h'
        'I' => 'i'
        'J' => 'j'
        'K' => 'k'
        'L' => 'l'
        'M' => 'm'
        'N' => 'n'
        'O' => 'o'
        'P' => 'p'
        'Q' => 'q'
        'R' => 'r'
        'S' => 's'
        'T' => 't'
        'U' => 'u'
        'V' => 'v'
        'W' => 'w'
        'X' => 'x'
        'Y' => 'y'
        'Z' => 'z'
        _ => char
      },
    )
  }
  builder.to_string()
}

///|
/// A `security find-identity -v -p codesigning` line has the form
/// `1) SHA-1 "Developer ID Application: Name (TEAM)"`. Accept either the exact
/// quoted identity or the SHA-1 token, but never a substring match.
fn security_identity_line_matches(line : String, identity : String) -> Bool {
  let wanted = identity.trim().to_owned()
  if wanted == "" {
    return false
  }
  if line.contains("\"" + wanted + "\"") {
    return true
  }
  let tokens = line.trim().split(" ").to_array().filter(token => token != "")
  tokens.length() >= 2 &&
  ascii_lower_identity(tokens[1].to_owned()) == ascii_lower_identity(wanted)
}

///|
fn security_output_has_codesigning_identity(
  output : String,
  identity : String,
) -> Bool {
  for line in output.split("\n") {
    if security_identity_line_matches(line.to_owned(), identity) {
      return true
    }
  }
  false
}

///|
fn macos_verify_signing_identity(identity : String) -> Result[Unit, String] {
  let result = process_exec_argv(
    ["/usr/bin/security", "find-identity", "-v", "-p", "codesigning"],
    capture=true,
  )
  let result = match result {
    Ok(value) => value
    Err(message) =>
      return Err("could not run security find-identity: " + message)
  }
  if result.exit_code != 0 {
    return Err("security find-identity failed: " + macos_process_detail(result))
  }
  let output = result.stdout + "\n" + result.stderr
  if security_output_has_codesigning_identity(output, identity) {
    Ok(())
  } else {
    Err(
      "macOS signing identity not found: " +
      identity +
      "; security find-identity reported: " +
      output.trim().to_owned(),
    )
  }
}

///|
fn macos_verify_notarytool() -> Result[Unit, String] {
  let result = process_exec_argv(
    ["/usr/bin/xcrun", "--find", "notarytool"],
    capture=true,
  )
  let result = match result {
    Ok(value) => value
    Err(message) => return Err("could not run xcrun: " + message)
  }
  if result.exit_code != 0 || result.stdout.trim() == "" {
    return Err(
      "xcrun notarytool is unavailable: " + macos_process_detail(result),
    )
  }
  Ok(())
}

///|
fn macos_verify_notary_profile(profile : String) -> Result[Unit, String] {
  let result = process_exec_argv(
    macos_notarytool_history_args(profile),
    capture=true,
    timeout_ms=60_000,
  )
  let result = match result {
    Ok(value) => value
    Err(message) => return Err("could not run notarytool history: " + message)
  }
  if result.exit_code == 0 {
    Ok(())
  } else {
    Err(
      "notary credential profile is unusable: " + macos_process_detail(result),
    )
  }
}

///|
fn macos_package_signing_preflight(
  options : PackageBuildOptions,
) -> Result[Unit, String] {
  if options.notarize {
    if options.signing_identity is None {
      return Err("notarization requires --signing-identity ID")
    }
    match options.notary_profile {
      Some(profile) if profile.trim().to_owned() != "" => ()
      _ => return Err("notarization requires --notary-profile NAME")
    }
    match macos_verify_notarytool() {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
    match macos_verify_notary_profile(options.notary_profile.unwrap_or("")) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
  } else if options.notary_profile is Some(_) {
    return Err("--notary-profile requires --notarize")
  }
  match options.signing_identity {
    Some(identity) => macos_verify_signing_identity(identity)
    None => Ok(())
  }
}

///|
fn macos_signature_display_is_valid(output : String) -> Bool {
  (output.contains("Authority=") || output.contains("Signature size=")) &&
  output.contains("runtime") &&
  output.contains("Timestamp=") &&
  !output.contains("Signature=adhoc")
}

///|
fn macos_sign_and_verify_app(
  app : String,
  identity : String,
) -> Result[Unit, String] {
  let sign = process_exec_argv(
    macos_codesign_sign_args(identity, app),
    capture=true,
  )
  let sign = match sign {
    Ok(value) => value
    Err(message) => return Err("could not run codesign: " + message)
  }
  if sign.exit_code != 0 {
    return Err("codesign signing failed: " + macos_process_detail(sign))
  }
  let verify = process_exec_argv(macos_codesign_verify_args(app), capture=true)
  let verify = match verify {
    Ok(value) => value
    Err(message) =>
      return Err("could not run codesign verification: " + message)
  }
  if verify.exit_code != 0 {
    return Err(
      "codesign --verify --deep --strict failed: " +
      macos_process_detail(verify),
    )
  }
  let display = process_exec_argv(
    macos_codesign_display_args(app),
    capture=true,
  )
  let display = match display {
    Ok(value) => value
    Err(message) =>
      return Err("could not display codesign signature: " + message)
  }
  if display.exit_code != 0 {
    return Err(
      "codesign signature display failed: " + macos_process_detail(display),
    )
  }
  let display_output = display.stdout + "\n" + display.stderr
  if macos_signature_display_is_valid(display_output) {
    Ok(())
  } else {
    Err(
      "codesign signature display did not report a hardened-runtime, timestamped signature: " +
      display_output.trim().to_owned(),
    )
  }
}

///|
fn notarytool_submission_status(
  output : String,
) -> Result[(String, String), String] {
  let parsed = @json.parse(output) catch {
    _ => return Err("notarytool did not return valid JSON")
  }
  let fields = match parsed {
    Object(fields) => fields
    _ => return Err("notarytool JSON result must be an object")
  }
  let status = match fields.get("status") {
    Some(String(value)) if value.trim().to_owned() != "" => value
    _ => return Err("notarytool JSON result is missing status")
  }
  let id = match fields.get("id") {
    Some(String(value)) if value.trim().to_owned() != "" => value
    _ => return Err("notarytool JSON result is missing id")
  }
  Ok((status, id))
}

///|
fn macos_submit_notarization(
  archive : String,
  profile : String,
) -> Result[String, String] {
  let result = process_exec_argv(
    macos_notarytool_submit_args(archive, profile),
    capture=true,
    timeout_ms=1_800_000,
  )
  let result = match result {
    Ok(value) => value
    Err(message) => return Err("could not run notarytool submit: " + message)
  }
  if result.exit_code != 0 {
    return Err(
      "notarytool submit failed with exit code " +
      result.exit_code.to_string() +
      ": " +
      macos_process_detail(result),
    )
  }
  match notarytool_submission_status(result.stdout) {
    Ok((status, id)) =>
      if status == "Accepted" {
        Ok(id)
      } else {
        Err(
          "notarytool submission " +
          id +
          " finished with status " +
          status +
          "; queued or in-progress submissions are not notarized",
        )
      }
    Err(message) =>
      Err(
        message +
        "; notarytool output: " +
        (result.stdout + "\n" + result.stderr).trim().to_owned(),
      )
  }
}

///|
fn macos_run_stapler(app : String, staple : Bool) -> Result[Unit, String] {
  let result = process_exec_argv(macos_stapler_args(staple, app), capture=true)
  let result = match result {
    Ok(value) => value
    Err(message) => return Err("could not run stapler: " + message)
  }
  if result.exit_code == 0 {
    Ok(())
  } else {
    Err(
      "stapler " +
      (if staple { "staple" } else { "validate" }) +
      " failed: " +
      macos_process_detail(result),
    )
  }
}

///|
fn macos_notarize_and_staple(
  app : String,
  archive : String,
  profile : String,
) -> Result[String, String] {
  remove_tree(archive)
  defer remove_tree(archive)
  let archive_result = process_exec_argv(
    ["/usr/bin/ditto", "-c", "-k", "--keepParent", app, archive],
    capture=true,
  )
  let archive_result = match archive_result {
    Ok(value) => value
    Err(message) => return Err("could not run ditto: " + message)
  }
  if archive_result.exit_code != 0 {
    return Err(
      "could not archive the signed app for notarization: " +
      macos_process_detail(archive_result),
    )
  }
  let submission_id = match macos_submit_notarization(archive, profile) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  match macos_run_stapler(app, true) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  match macos_run_stapler(app, false) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let verify = process_exec_argv(macos_codesign_verify_args(app), capture=true)
  let verify = match verify {
    Ok(value) => value
    Err(message) =>
      return Err("could not verify the stapled signature: " + message)
  }
  if verify.exit_code != 0 {
    return Err(
      "codesign --verify --deep --strict failed after stapling: " +
      macos_process_detail(verify),
    )
  }
  Ok(submission_id)
}

///|
fn macos_signing_manifest_state(options : PackageBuildOptions) -> Json {
  let fields : Map[String, Json] = Map([])
  match options.signing_identity {
    Some(identity) => {
      fields["status"] = Json("signed")
      fields["identity"] = Json(identity)
      fields["hardenedRuntime"] = Json(true)
      fields["timestamp"] = Json(true)
      fields["verified"] = Json(true)
    }
    None => {
      fields["status"] = Json("unsigned")
      fields["hardenedRuntime"] = Json(false)
      fields["timestamp"] = Json(false)
      fields["verified"] = Json(false)
    }
  }
  Json::object(fields)
}

///|
fn macos_notarization_manifest_state(options : PackageBuildOptions) -> Json {
  let fields : Map[String, Json] = Map([])
  if options.notarize {
    fields["status"] = Json("notarized")
    fields["profile"] = Json(options.notary_profile.unwrap_or(""))
    fields["tool"] = Json("notarytool")
    fields["wait"] = Json(true)
    fields["accepted"] = Json(true)
    fields["stapled"] = Json(true)
  } else {
    fields["status"] = Json("not-requested")
    fields["accepted"] = Json(false)
    fields["wait"] = Json(false)
    fields["stapled"] = Json(false)
  }
  Json::object(fields)
}
