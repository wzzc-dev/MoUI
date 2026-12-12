///|
fn signing_test_options(
  signing_identity : String?,
  notary_profile : String?,
  notarize : Bool,
  dry_run : Bool,
) -> PackageBuildOptions {
  {
    output_dir: None,
    name: None,
    version: "1.0.0",
    build_number: "1",
    bundle_id: None,
    icon: None,
    signing_identity,
    notary_profile,
    notarize,
    renderer: "auto",
    release: true,
    allow_cross: false,
    no_build: true,
    dry_run,
    linux_format: "bundle",
  }
}

///|
fn package_parse_error(args : Array[String]) -> String {
  match parse_package_build_args(args, ".") {
    Err(message) => message
    Ok(_) => "<ok>"
  }
}

///|
test "package parser accepts explicit macOS signing and notarization" {
  let defaults = match parse_package_build_args(["macos", "app"], ".") {
    Ok(parsed) => parsed.options
    Err(message) => fail(message)
  }
  assert_true(defaults.signing_identity is None)
  assert_true(defaults.notary_profile is None)
  assert_eq(defaults.notarize, false)
  let signed = match
    parse_package_build_args(
      [
        "macos", "app", "--signing-identity", "Developer ID Application: Demo", "--notarize",
        "--notary-profile", "moui-notary",
      ],
      ".",
    ) {
    Ok(parsed) => parsed.options
    Err(message) => fail(message)
  }
  inspect(
    signed.signing_identity.unwrap(),
    content="Developer ID Application: Demo",
  )
  inspect(signed.notary_profile.unwrap(), content="moui-notary")
  assert_eq(signed.notarize, true)
}

///|
test "package parser fails closed on incomplete notarization flags" {
  assert_eq(
    package_parse_error([
      "windows", "app", "--notarize", "--notary-profile", "p",
    ]),
    "--notarize is supported only by moui package macos",
  )
  assert_eq(
    package_parse_error(["windows", "app", "--signing-identity", "id"]),
    "--signing-identity is supported only by moui package macos",
  )
  assert_eq(
    package_parse_error([
      "windows", "app", "--signing-identity", "id", "--notarize", "--notary-profile",
      "p",
    ]),
    "--notarize is supported only by moui package macos",
  )
  assert_eq(
    package_parse_error(["macos", "app", "--notarize"]),
    "--notarize requires --signing-identity ID",
  )
  assert_eq(
    package_parse_error([
      "macos", "app", "--signing-identity", "id", "--notarize",
    ]),
    "--notarize requires --notary-profile NAME",
  )
  assert_eq(
    package_parse_error([
      "macos", "app", "--signing-identity", "id", "--notary-profile", "p",
    ]),
    "--notary-profile requires --notarize",
  )
  assert_eq(
    package_parse_error(["macos", "app", "--signing-identity", ""]),
    "--signing-identity must not be empty",
  )
  assert_eq(
    package_parse_error(["macos", "app", "--notary-profile", ""]),
    "--notary-profile must not be empty",
  )
}

///|
test "macOS signing commands harden, timestamp, and verify deeply" {
  let sign = macos_codesign_sign_args(
    "Developer ID Application: Demo", "/tmp/Demo.app",
  )
  inspect(sign[0], content="/usr/bin/codesign")
  assert_true(sign.contains("--force"))
  assert_true(sign.contains("--options"))
  assert_true(sign.contains("runtime"))
  assert_true(sign.contains("--timestamp"))
  assert_true(sign.contains("--sign"))
  assert_true(sign.contains("Developer ID Application: Demo"))
  inspect(sign[sign.length() - 1], content="/tmp/Demo.app")
  let verify = macos_codesign_verify_args("/tmp/Demo.app")
  assert_true(verify.contains("--verify"))
  assert_true(verify.contains("--deep"))
  assert_true(verify.contains("--strict"))
  assert_true(verify.contains("--verbose=2"))
  let display = macos_codesign_display_args("/tmp/Demo.app")
  assert_true(display.contains("-d"))
  assert_true(display.contains("--verbose=4"))
}

///|
test "notarytool and stapler commands wait and require evidence" {
  let args = macos_notarytool_submit_args("/tmp/Demo.notary.zip", "moui-notary")
  assert_true(args.contains("notarytool"))
  assert_true(args.contains("submit"))
  assert_true(args.contains("/tmp/Demo.notary.zip"))
  assert_true(args.contains("--keychain-profile"))
  assert_true(args.contains("moui-notary"))
  assert_true(args.contains("--wait"))
  assert_true(args.contains("--output-format"))
  assert_true(args.contains("json"))
  assert_true(args.contains("--no-progress"))
  inspect(macos_stapler_args(true, "/tmp/Demo.app")[1], content="staple")
  inspect(macos_stapler_args(false, "/tmp/Demo.app")[1], content="validate")
  let history = macos_notarytool_history_args("moui-notary")
  assert_true(history.contains("history"))
  assert_true(history.contains("--keychain-profile"))
  assert_true(history.contains("moui-notary"))
  assert_true(history.contains("--no-progress"))
}

///|
test "signing identity matcher requires the exact identity or SHA" {
  let line = "1) ABCDEF0123456789 \"Developer ID Application: Example (TEAM123)\""
  assert_true(
    security_output_has_codesigning_identity(
      line, "Developer ID Application: Example (TEAM123)",
    ),
  )
  assert_true(
    security_output_has_codesigning_identity(line, "abcdef0123456789"),
  )
  assert_true(!security_output_has_codesigning_identity(line, "Example"))
  assert_true(
    !security_output_has_codesigning_identity(line, "Developer ID Application"),
  )
}

///|
test "notarytool status parsing distinguishes accepted and queued" {
  let accepted =
    #|{"status":"Accepted","id":"submission-accepted","message":"Success"}
  assert_eq(notarytool_submission_status(accepted).unwrap().0, "Accepted")
  let queued =
    #|{"status":"In Progress","id":"submission-queued"}
  assert_eq(notarytool_submission_status(queued).unwrap().0, "In Progress")
  match notarytool_submission_status("# not json") {
    Ok(_) => fail("invalid notarytool JSON must be rejected")
    Err(message) => assert_true(message.contains("valid JSON"))
  }
}

///|
test "missing signing identity fails before writing a bundle" {
  let root = "/tmp/moui-package-macos-missing-identity-test"
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let artifact = join_path(root, "demo")
  @fs.write_bytes_to_file(artifact, @utf8.encode("binary", bom=false)) catch {
    _ => fail("could not write the fake artifact")
  }
  let target : DesktopTarget = {
    platform: "macos",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options = signing_test_options(
    Some("Developer ID Application: Definitely Missing (0000000000)"),
    None,
    false,
    false,
  )
  let outcome = package_macos_bundle(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    artifact,
    false,
  )
  assert_true(outcome.exit_code != 0)
  assert_true(outcome.stderr.contains("security find-identity"))
  assert_true(!path_is_dir(join_path(root, "dist/Demo.app")))
}

///|
test "notarization without a usable profile fails closed" {
  let root = "/tmp/moui-package-macos-missing-profile-test"
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let artifact = join_path(root, "demo")
  @fs.write_bytes_to_file(artifact, @utf8.encode("binary", bom=false)) catch {
    _ => fail("could not write the fake artifact")
  }
  let target : DesktopTarget = {
    platform: "macos",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options = signing_test_options(
    Some("Developer ID Application: Definitely Missing (0000000000)"),
    Some("missing-profile"),
    true,
    false,
  )
  let outcome = package_macos_bundle(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    artifact,
    false,
  )
  assert_true(outcome.exit_code != 0)
  assert_true(
    outcome.stderr.contains("notary credential profile") ||
    outcome.stderr.contains("notarytool") ||
    outcome.stderr.contains("security find-identity") ||
    outcome.stderr.contains("xcrun"),
  )
  assert_true(!path_is_dir(join_path(root, "dist/Demo.app")))
}

///|
test "notarization without a profile fails before identity lookup" {
  let root = "/tmp/moui-package-macos-missing-notary-profile-test"
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let artifact = join_path(root, "demo")
  @fs.write_bytes_to_file(artifact, @utf8.encode("binary", bom=false)) catch {
    _ => fail("could not write the fake artifact")
  }
  let target : DesktopTarget = {
    platform: "macos",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options = signing_test_options(
    Some("Developer ID Application: Definitely Missing (0000000000)"),
    None,
    true,
    false,
  )
  let outcome = package_macos_bundle(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    artifact,
    false,
  )
  assert_true(outcome.exit_code != 0)
  assert_true(outcome.stderr.contains("notarization requires --notary-profile"))
  assert_true(!path_is_dir(join_path(root, "dist/Demo.app")))
}

///|
test "macOS signing dry-run prints the plan without writing a bundle" {
  let root = "/tmp/moui-package-macos-signing-dry-run-test"
  remove_tree(root)
  let target : DesktopTarget = {
    platform: "macos",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options = signing_test_options(
    Some("Developer ID Application: Demo"),
    Some("moui-notary"),
    true,
    true,
  )
  let outcome = package_macos_bundle(
    flow,
    options,
    "Demo",
    join_path(root, "dist"),
    join_path(root, "does-not-exist"),
    false,
  )
  inspect(outcome.exit_code, content="0")
  assert_true(outcome.stdout.contains("codesign --options runtime --timestamp"))
  assert_true(outcome.stdout.contains("verify --deep --strict"))
  assert_true(outcome.stdout.contains("notarytool submit --wait"))
  assert_true(!path_is_dir(join_path(root, "dist/Demo.app")))
}
