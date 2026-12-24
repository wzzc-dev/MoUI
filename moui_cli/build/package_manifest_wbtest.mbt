///|
fn manifest_base_text(platform : String, output_kind : String) -> String {
  "{\n" +
  "  \"schemaVersion\": 1,\n" +
  "  \"platform\": \"" +
  platform +
  "\",\n" +
  "  \"outputKind\": \"" +
  output_kind +
  "\",\n" +
  "  \"appName\": \"MoReader\",\n" +
  "  \"moonPackage\": \"app\",\n" +
  "  \"version\": \"0.1.0\",\n" +
  "  \"buildNumber\": \"1\",\n" +
  "  \"executable\": \"MoReader\",\n" +
  "  \"bundleName\": \"MoReader\",\n" +
  "  \"runtimeFiles\": [\"runtime.js\"]\n" +
  "}\n"
}

///|
fn manifest_validation_error(text : String, platform : String) -> String {
  match validate_package_manifest_text(text, platform) {
    Err(message) => message
    Ok(_) => "<ok>"
  }
}

///|
test "pure validator accepts web manifests without a repository script" {
  let web = manifest_base_text("web", "static-bundle").replace(
    old="\"executable\": \"MoReader\"",
    new="\"executable\": \"app.wasm\"",
  )
  match validate_package_manifest_text(web, "web") {
    Ok((platform, output_kind)) => {
      assert_eq(platform, "web")
      assert_eq(output_kind, "static-bundle")
    }
    Err(message) => fail(message)
  }
}

///|
test "pure validator rejects web and runtime-file contract errors" {
  let wrong_kind = manifest_base_text("web", "portable-folder").replace(
    old="\"executable\": \"MoReader\"",
    new="\"executable\": \"app.wasm\"",
  )
  assert_true(
    manifest_validation_error(wrong_kind, "web").contains(
      "web outputKind must be 'static-bundle'",
    ),
  )
  let wrong_executable = manifest_base_text("web", "static-bundle")
  assert_true(
    manifest_validation_error(wrong_executable, "web").contains(
      "web executable must end with .wasm",
    ),
  )
  let duplicate_runtime = manifest_base_text("web", "static-bundle")
    .replace(
      old="\"executable\": \"MoReader\"",
      new="\"executable\": \"app.wasm\"",
    )
    .replace(
      old="\"runtimeFiles\": [\"runtime.js\"]",
      new="\"runtimeFiles\": [\"runtime.js\", \"runtime.js\"]",
    )
  assert_true(
    manifest_validation_error(duplicate_runtime, "web").contains(
      "runtimeFiles contains duplicate entry 'runtime.js'",
    ),
  )
  let bad_runtime = manifest_base_text("web", "static-bundle")
    .replace(
      old="\"executable\": \"MoReader\"",
      new="\"executable\": \"app.wasm\"",
    )
    .replace(old="[\"runtime.js\"]", new="[\"\"]")
  assert_true(
    manifest_validation_error(bad_runtime, "web").contains(
      "runtimeFiles must contain non-empty strings",
    ),
  )
}

///|
test "pure validator checks platform-specific signing states" {
  let windows = manifest_base_text("windows", "portable-folder").replace(
    old="\"executable\": \"MoReader\"",
    new="\"executable\": \"MoReader.exe\"",
  )
  match validate_package_manifest_text(windows, "windows") {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let wrong_linux = manifest_base_text("linux", "native-bundle").replace(
    old="\"executable\": \"MoReader\"",
    new="\"executable\": \"MoReader.exe\"",
  )
  assert_true(
    manifest_validation_error(wrong_linux, "linux").contains(
      "Linux executable must not end with .exe",
    ),
  )
  let invalid_signing = windows.replace(
    old="\"runtimeFiles\": [\"runtime.js\"]",
    new="\"runtimeFiles\": [\"runtime.js\"],\n  \"signing\": {\"status\":\"unsigned\"}",
  )
  assert_true(
    manifest_validation_error(invalid_signing, "windows").contains(
      "signing state is supported only for macOS manifests",
    ),
  )
}
