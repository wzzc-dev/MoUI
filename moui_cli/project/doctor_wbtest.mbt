///|
test "doctor statuses use the stable machine-readable vocabulary" {
  inspect(DoctorStatus::Pass.name(), content="pass")
  inspect(DoctorStatus::Warn.name(), content="warn")
  inspect(DoctorStatus::Fail.name(), content="fail")
  inspect(DoctorStatus::Skip.name(), content="skip")
}

///|
test "Android doctor versions match the window-hosted toolchain floor" {
  inspect(android_compile_sdk, content="36")
  inspect(android_target_sdk, content="35")
  inspect(android_build_tools_version, content="35.0.0")
  inspect(android_cmake_version, content="3.22.1")
  inspect(android_ndk_version, content="28.2.13676358")
  inspect(android_gradle_version, content="9.6.1")
  inspect(xcode_minimum_version, content="15.4")
  inspect(swift_minimum_version, content="5.0")
  inspect(harmonyos_compatible_api, content="20")
  inspect(harmonyos_target_api, content="21")
  inspect(harmonyos_model_version, content="6.0.1")
}

///|
test "doctor JSON preserves status, required, and ok fields" {
  let report : DoctorReport = {
    schema_version: 1,
    ok: false,
    host: "linux",
    project_root: "/project",
    platforms: ["web", "linux"],
    checks: [
      {
        id: "moonbit",
        status: Pass,
        required: true,
        summary: "available",
        detail: "/bin/moon",
        remediation: "",
      },
      {
        id: "wayland",
        status: Fail,
        required: true,
        summary: "missing",
        detail: "",
        remediation: "install it",
      },
      {
        id: "android",
        status: Skip,
        required: false,
        summary: "not selected",
        detail: "",
        remediation: "",
      },
    ],
    evidence: Map([]),
    provenance: {
      invoked: "moui",
      path: Some("/bin/moui"),
      version: Some("0.11.2"),
      expected_version: "0.11.2",
      sha256: Some(
        "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
      ),
      path_executable: Some("/bin/moui"),
      path_version: Some("0.11.2"),
      path_sha256: Some(
        "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
      ),
      stale: false,
      reason: "PATH moui matches the active executable",
    },
  }
  let text = report.to_json_text()
  let parsed = @json.parse(text) catch { _ => fail("doctor JSON must parse") }
  guard parsed is Object(root) else { fail("doctor JSON must be an object") }
  inspect(root.get("ok") is Some(False), content="true")
  inspect(root.get("host") is Some(String("linux")), content="true")
  guard root.get("provenance") is Some(Object(provenance)) else {
    fail("doctor JSON must contain provenance")
  }
  inspect(
    provenance.get("version") == Some(Json::string("0.11.2")),
    content="true",
  )
  inspect(
    provenance.get("sha256") ==
    Some(
      Json::string(
        "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
      ),
    ),
    content="true",
  )
  inspect(provenance.get("stale") == Some(Json::boolean(false)), content="true")
  guard root.get("checks") is Some(Array(checks)) else {
    fail("doctor JSON must contain checks")
  }
  inspect(checks.length(), content="3")
  inspect(text.contains("\"status\": \"pass\""), content="true")
  inspect(text.contains("\"status\": \"fail\""), content="true")
  inspect(text.contains("\"status\": \"skip\""), content="true")
}

///|
test "Web-only doctor has no required environment failure under the test toolchain" {
  let report = match
    run_doctor({ project_root: ".", platforms: ["web"], all: false, }) {
    Ok(report) => report
    Err(message) => fail(message)
  }
  inspect(report.platforms.join(","), content="web")
  inspect(
    report.checks.any(check => check.id == "skia" && check.status == Skip),
    content="true",
  )
  inspect(
    report.ok ==
    !report.checks.any(check => check.required && check.status == Fail),
    content="true",
  )
  inspect(report.to_human_text().contains("MoUI doctor host="), content="true")
}

///|
test "doctor rejects unsupported platform names" {
  inspect(
    run_doctor({ project_root: ".", platforms: ["plan9"], all: false, })
    is Err(_),
    content="true",
  )
}

///|
test "doctor rejects an invalid existing project manifest" {
  let root = test_temp_path("doctor-invalid-manifest")
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(
    join_path(root, "moui.project.json"),
    "{ invalid json",
  ) catch {
    _ => {
      remove_tree(root)
      fail("could not write invalid doctor fixture")
    }
  }
  let result = run_doctor({ project_root: root, platforms: [], all: false, })
  let explicit = run_doctor({
    project_root: root,
    platforms: ["web"],
    all: false,
  })
  remove_tree(root)
  inspect(
    result is Err(message) && message.contains("invalid JSON"),
    content="true",
  )
  inspect(
    explicit is Err(message) && message.contains("invalid JSON"),
    content="true",
  )
}

///|
test "missing required Skia package is a failure" {
  let root = test_temp_path("doctor-missing-skia")
  remove_tree(root)
  match mkdir_p(join_path(root, "moui_skia")) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let check = skia_doctor_check(root, true)
  remove_tree(root)
  inspect(check.status == Fail, content="true")
  inspect(check.required, content="true")
}

///|
test "Vulkan doctor accepts resolved runtime soname and flags missing runtime" {
  let root = test_temp_path("doctor-vulkan-soname")
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let runtime = join_path(root, "libvulkan.so.1")
  @fs.write_bytes_to_file(runtime, @utf8.encode("elf", bom=false)) catch {
    _ => {
      remove_tree(root)
      fail("could not write the Vulkan fixture")
    }
  }
  let resolved = vulkan_doctor_check_from_evidence(
    Some("/usr/bin/cc"),
    Some({ status: 0, output: runtime, }),
    None,
  )
  inspect(resolved.status == Pass, content="true")
  inspect(resolved.detail.contains(runtime), content="true")
  let resolved_by_dir = vulkan_doctor_check_from_evidence(
    Some("/usr/bin/cc"),
    Some({ status: 0, output: "libvulkan.so.1", }),
    Some(runtime),
  )
  inspect(resolved_by_dir.status == Pass, content="true")
  let missing = vulkan_doctor_check_from_evidence(
    Some("/usr/bin/cc"),
    Some({ status: 0, output: "libvulkan.so.1", }),
    None,
  )
  inspect(missing.status == Fail, content="true")
  inspect(missing.remediation.contains("libvulkan1"), content="true")
  inspect(
    missing.remediation.contains("MOUI_SKIA_VULKAN_LIBRARY"),
    content="true",
  )
  let no_compiler = vulkan_doctor_check_from_evidence(None, None, Some(runtime))
  inspect(no_compiler.status == Fail, content="true")
  inspect(no_compiler.summary.contains("C compiler"), content="true")
  remove_tree(root)
}

///|
test "Vulkan doctor searches LIBRARY_PATH before standard runtime directories" {
  let dirs = vulkan_runtime_search_dirs("/tmp/custom-vulkan:/usr/lib/custom")
  inspect(dirs.length() > 2, content="true")
  inspect(dirs[0], content="/tmp/custom-vulkan")
  inspect(dirs[1], content="/usr/lib/custom")
  inspect(dirs.contains("/usr/lib/x86_64-linux-gnu"), content="true")
  inspect(dirs.contains("/lib64"), content="true")
}

///|
pub fn doctor_write_fixture(path : String, value : String) -> Unit raise {
  match mkdir_p(parent_dir(path)) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(path, value) catch {
    _ => fail("could not write doctor fixture: " + path)
  }
}

///|
test "Skia doctor resolves the nearest repository workspace" {
  let root = test_temp_path("doctor-workspace-skia")
  let project = join_path(root, "examples/sample")
  let skia = join_path(root, "moui_skia")
  remove_tree(root)
  doctor_write_fixture(join_path(root, "moon.work"), "members = []\n")
  doctor_write_fixture(join_path(skia, "moon.mod"), "name = \"fixture/skia\"\n")
  doctor_write_fixture(join_path(skia, "build.mbtx"), "// prebuild hook\n")
  doctor_write_fixture(join_path(skia, "skia-provider-lock.json"), "{}\n")
  doctor_write_fixture(join_path(skia, "native/capabilities.json"), "{}\n")
  match mkdir_p(project) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let check = skia_doctor_check(project, true)
  remove_tree(root)
  inspect(check.status == Pass, content="true")
  inspect(check.detail, content=skia)
}

///|
pub fn doctor_mobile_entrypoint_contract_text() -> String {
  let text =
    #|@apphost.run_app("app", runtime)
    #|  .render_all(@render_skia.from_env(platform=@render_skia.NativeGpuPlatform::Android))
    #|  .backend(@platform_host.entry())
    #|  .run()
  text
}

///|
test "mobile entrypoint requires nonempty package and main files" {
  let root = test_temp_path("doctor-entrypoint")
  remove_tree(root)
  let package_path = join_path(root, "android_window_hosted/moon.pkg")
  match mkdir_p(parent_dir(package_path)) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(package_path, "supported_targets = \"native\"\n") catch {
    _ => {
      remove_tree(root)
      fail("could not write entrypoint package fixture")
    }
  }
  let incomplete = project_entrypoint_checks(root, ["android"])
  @fs.write_string_to_file(
    join_path(root, "android_window_hosted/main.mbt"),
    doctor_mobile_entrypoint_contract_text(),
  ) catch {
    _ => {
      remove_tree(root)
      fail("could not write entrypoint main fixture")
    }
  }
  @fs.write_string_to_file(
    package_path, "wzzc-dev/moui/runtime\nwzzc-dev/moui/apphost\nwzzc-dev/moui/backend/android\nwzzc-dev/moui_skia_renderer\n",
  ) catch {
    _ => {
      remove_tree(root)
      fail("could not write entrypoint export fixture")
    }
  }
  let complete = project_entrypoint_checks(root, ["android"])
  remove_tree(root)
  inspect(incomplete.length(), content="1")
  inspect(incomplete[0].status == Warn, content="true")
  inspect(complete.length(), content="1")
  inspect(complete[0].status == Pass, content="true")
}

///|
test "mobile entrypoint accepts the repository app layout" {
  let root = test_temp_path("doctor-repository-entrypoint")
  let package_path = join_path(root, "android/moon.pkg")
  let main_path = join_path(root, "android/main.mbt")
  remove_tree(root)
  match mkdir_p(parent_dir(package_path)) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let contract = doctor_mobile_entrypoint_contract_text()
  @fs.write_string_to_file(
    package_path, "wzzc-dev/moui/runtime\nwzzc-dev/moui/apphost\nwzzc-dev/moui/backend/android\nwzzc-dev/moui_skia_renderer\n",
  ) catch {
    _ => {
      remove_tree(root)
      fail("could not write repository entrypoint package fixture")
    }
  }
  @fs.write_string_to_file(main_path, contract) catch {
    _ => {
      remove_tree(root)
      fail("could not write repository entrypoint main fixture")
    }
  }
  let checks = project_entrypoint_checks(root, ["android"])
  remove_tree(root)
  inspect(checks.length(), content="1")
  inspect(checks[0].status == Pass, content="true")
  inspect(checks[0].detail.contains("android/moon.pkg"), content="true")
}

///|
test "platform prerequisite structures reject empty placeholders" {
  let root = test_temp_path("doctor-prerequisites")
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  inspect(valid_android_ndk(join_path(root, "ndk")), content="false")
  inspect(valid_msvc_zlib_root(join_path(root, "zlib")), content="false")
  inspect(xcode_root_supports_ios(join_path(root, "xcode")), content="false")
  inspect(valid_skia_root(join_path(root, "skia")), content="false")
  let fake_command = join_path(root, "fake-command")
  @fs.write_bytes_to_file(fake_command, b"") catch {
    _ => {
      remove_tree(root)
      fail("could not write empty command fixture")
    }
  }
  inspect(first_executable([fake_command]) is None, content="true")
  remove_tree(root)
}

///|
test "MSVC zlib accepts the vcpkg lib/z.lib import library" {
  let root = test_temp_path("doctor-zlib-z-lib")
  remove_tree(root)
  let zlib = join_path(root, "zlib")
  doctor_write_fixture(join_path(zlib, "include/zlib.h"), "zlib header\n")
  doctor_write_fixture(join_path(zlib, "lib/z.lib"), "zlib import library\n")
  inspect(valid_msvc_zlib_root(zlib), content="true")
  remove_tree(root)
}

///|
test "invalid manifest is a CLI contract error with valid JSON" {
  let root = test_temp_path("doctor-cli-invalid")
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(
    join_path(root, "moui.project.json"),
    "{ invalid json",
  ) catch {
    _ => {
      remove_tree(root)
      fail("could not write invalid CLI manifest fixture")
    }
  }
  let outcome = run_doctor_command(["--project-root", root, "--json"], ".")
  remove_tree(root)
  inspect(outcome.exit_code, content="2")
  inspect(outcome.stdout, content="")
  inspect(@json.parse(outcome.stderr) is Object(_), content="true")
}

///|
test "doctor SHA-256 parser accepts sha256sum, shasum, and certutil output" {
  let expected = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  match sha256_hex_from_output(expected + "  /tmp/moui") {
    Some(hash) => inspect(hash, content=expected)
    None => fail("sha256sum output did not produce a hash")
  }
  match sha256_hex_from_output(expected.to_upper() + "  ./moui") {
    Some(hash) => inspect(hash, content=expected)
    None => fail("shasum output did not produce a hash")
  }
  match
    sha256_hex_from_output(
      "SHA256 hash of file moui:\n01 23 45 67 89 ab cd ef 01 23 45 67 89 ab cd ef\n01 23 45 67 89 ab cd ef 01 23 45 67 89 ab cd ef\nCertUtil: -hashfile command completed successfully.",
    ) {
    Some(hash) => inspect(hash, content=expected)
    None => fail("certutil output did not produce a hash")
  }
  inspect(sha256_hex_from_output("not a hash") is None, content="true")
  inspect(sha256_token("0123456789abcdef") is None, content="true")
}

///|
test "doctor provenance flags a stale PATH moui against a fresh invocation" {
  let host = detect_host_platform()
  if host == @plan.HostPlatform::Windows || host == @plan.HostPlatform::Unknown {
    return
  }
  let root = test_temp_path("doctor-stale-provenance")
  remove_tree(root)
  let fresh_dir = join_path(root, "fresh-bin")
  let stale_dir = join_path(root, "stale-bin")
  let fresh = join_path(fresh_dir, "moui")
  let stale = join_path(stale_dir, "moui")
  match mkdir_p(fresh_dir) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match mkdir_p(stale_dir) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(fresh, "#!/bin/sh\necho 'moui 0.11.2'\n") catch {
    _ => {
      remove_tree(root)
      fail("could not write fresh moui fixture")
    }
  }
  @fs.write_string_to_file(stale, "#!/bin/sh\necho 'moui 0.10.7'\n") catch {
    _ => {
      remove_tree(root)
      fail("could not write stale moui fixture")
    }
  }
  match @rt.make_executable(fresh) {
    Ok(_) => ()
    Err(message) => {
      remove_tree(root)
      fail(message)
    }
  }
  match @rt.make_executable(stale) {
    Ok(_) => ()
    Err(message) => {
      remove_tree(root)
      fail(message)
    }
  }
  let original_path = @env.get_env_var("PATH")
  @env.set_env_var("PATH", stale_dir + ":" + original_path.unwrap_or(""))
  let stale_provenance = doctor_provenance_check(host, fresh)
  let stale_check = provenance_doctor_check(stale_provenance)
  @env.set_env_var("PATH", fresh_dir + ":" + original_path.unwrap_or(""))
  let fresh_provenance = doctor_provenance_check(host, "moui")
  let fresh_check = provenance_doctor_check(fresh_provenance)
  match original_path {
    Some(value) => @env.set_env_var("PATH", value)
    None => @env.unset_env_var("PATH")
  }
  remove_tree(root)
  match stale_provenance.version {
    Some(version) => inspect(version, content="0.11.2")
    None => fail("fresh moui version was not probed")
  }
  match stale_provenance.path_version {
    Some(version) => inspect(version, content="0.10.7")
    None => fail("stale PATH moui version was not probed")
  }
  inspect(stale_provenance.stale, content="true")
  inspect(stale_provenance.reason.contains("0.10.7"), content="true")
  inspect(
    stale_provenance.sha256 is Some(hash) && sha256_token(hash) is Some(_),
    content="true",
  )
  inspect(stale_check.status == Fail, content="true")
  inspect(stale_check.remediation.contains("PATH"), content="true")
  inspect(fresh_provenance.stale, content="false")
  match fresh_provenance.version {
    Some(version) => inspect(version, content="0.11.2")
    None => fail("PATH moui version was not probed")
  }
  inspect(fresh_check.status == Pass, content="true")
  inspect(fresh_provenance.sha256 is Some(_), content="true")
}

///|
test "doctor provenance evidence reports a missing executable as a warning" {
  let provenance = doctor_provenance_check(
    @plan.HostPlatform::Linux,
    "/definitely/missing/moui",
  )
  inspect(provenance.path is None, content="true")
  inspect(provenance.stale, content="false")
  inspect(provenance_doctor_check(provenance).status == Warn, content="true")
}
