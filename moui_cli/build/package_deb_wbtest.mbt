///|
test "Debian package names are lowercased and sanitized" {
  inspect(debian_package_name("Demo"), content="demo")
  inspect(debian_package_name("My App!"), content="my-app")
  inspect(debian_package_name("--Demo--"), content="demo")
  inspect(debian_package_name("9Lives.App"), content="9lives.app")
  inspect(debian_package_name("!!!"), content="moui-app")
  inspect(debian_package_name("Ünïcode App"), content="n-code-app")
}

///|
test "Debian host architectures map to dpkg names" {
  let mapped = fn(input : String) -> String {
    match debian_architecture(input) {
      Ok(value) => value
      Err(message) => "<error: " + message + ">"
    }
  }
  inspect(mapped("x86_64"), content="amd64")
  inspect(mapped("aarch64"), content="arm64")
  inspect(mapped("arm64"), content="arm64")
  inspect(mapped("riscv64"), content="riscv64")
  let unsupported = match debian_architecture("mips64") {
    Ok(value) => "<unexpected: " + value + ">"
    Err(message) => message
  }
  assert_true(unsupported.contains("unsupported Debian architecture"))
  assert_true(unsupported.contains("mips64"))
}

///|
test "Debian control metadata is complete and ordered" {
  let control = debian_control_contents("demo", "1.0.0", "amd64", "Demo", 2L)
  inspect(
    control,
    content=(
        #|Package: demo
        #|Version: 1.0.0
        #|Architecture: amd64
        #|Maintainer: MoUI Packaging <moui@wzzc.dev>
        #|Description: Demo
        #|Section: utils
        #|Priority: optional
        #|Installed-Size: 2
      ) +
      "\n",
  )
}

///|
test "Installed-Size rounds staged bytes up to KiB" {
  inspect(debian_installed_size([]), content="0")
  inspect(debian_installed_size([0L]), content="0")
  inspect(debian_installed_size([1L]), content="1")
  inspect(debian_installed_size([1023L]), content="1")
  inspect(debian_installed_size([1024L]), content="1")
  inspect(debian_installed_size([1025L]), content="2")
}

///|
test "Debian data entries have deterministic sorted order" {
  let paths = debian_data_entry_paths("demo")
  inspect(paths.length(), content="9")
  inspect(
    paths.join("\n"),
    content=(
      #|usr/
      #|usr/bin/
      #|usr/bin/demo
      #|usr/share/
      #|usr/share/applications/
      #|usr/share/applications/demo.desktop
      #|usr/share/doc/
      #|usr/share/doc/demo/
      #|usr/share/doc/demo/moui-package.json
    ),
  )
  let sorted = debian_sorted_paths(["usr/share/doc/demo", "usr/bin", "usr/"])
  inspect(sorted.join(","), content="usr/,usr/bin,usr/share/doc/demo")
}

///|
test "ar headers use 60-byte deterministic member metadata" {
  let header = ar_header("debian-binary", 4L)
  inspect(header.length(), content="60")
  inspect(
    header,
    content="debian-binary   0           0     0     100644  4         `\n",
  )
  let archive = ar_archive([{ name: "odd", data: b"abc", }])
  inspect(archive.length(), content="72")
  assert_true(@utf8.decode_lossy(archive[:8]) == "!<arch>\n")
  inspect(archive[71].to_int(), content="10")
}

///|
fn package_deb_test_run(
  argv : Array[String],
  cwd~ : String = "",
) -> ProcessResult {
  match process_exec_argv(argv, cwd~, capture=true) {
    Ok(result) =>
      if result.exit_code == 0 {
        result
      } else {
        abort(
          "command failed (" +
          result.exit_code.to_string() +
          "): " +
          argv.join(" ") +
          "\n" +
          result.stderr,
        )
      }
    Err(message) => abort("command could not start: " + message)
  }
}

///|
test "package linux deb writes a valid deterministic archive" {
  if detect_host_platform() != @plan.HostPlatform::Linux {
    return
  }
  let root = "/tmp/moui-package-linux-deb-test"
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let artifact = join_path(root, "demo")
  @fs.write_bytes_to_file(
    artifact,
    @utf8.encode("binary payload for deb packaging", bom=false),
  ) catch {
    _ => fail("could not write the fake artifact")
  }
  let target : DesktopTarget = {
    platform: "linux",
    package_path: "demo",
    target: "native",
  }
  let flow : DesktopFlow = {
    app_root: root,
    build_base: root,
    package_path: "demo",
    target,
  }
  let options : PackageBuildOptions = {
    output_dir: None,
    name: None,
    version: "1.0.0",
    build_number: "7",
    bundle_id: None,
    icon: None,
    signing_identity: None,
    notary_profile: None,
    notarize: false,
    renderer: "auto",
    release: true,
    allow_cross: true,
    no_build: true,
    dry_run: false,
    linux_format: "deb",
  }
  let architecture = match debian_host_architecture() {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let first_dist = join_path(root, "dist")
  let outcome = package_linux_deb(
    flow, options, "Demo", first_dist, artifact, false,
  )
  inspect(outcome.exit_code, content="0")
  let deb_path = join_path(first_dist, "demo_1.0.0_" + architecture + ".deb")
  let manifest_path = deb_path + ".moui-package.json"
  assert_true(path_is_file(deb_path))
  assert_true(path_is_file(manifest_path))
  let manifest = @fs.read_file_to_string(manifest_path) catch {
    _ => fail("could not read the generated manifest")
  }
  assert_true(manifest.contains("\"outputKind\": \"debian-package\""))
  assert_true(
    manifest.contains("\"debPath\": \"demo_1.0.0_" + architecture + ".deb\""),
  )
  let host = detect_host_platform()
  match find_in_path("dpkg-deb", host) {
    Some(_) => {
      let info = package_deb_test_run(["dpkg-deb", "--info", deb_path])
      assert_true(info.stdout.contains("Package: demo"))
      assert_true(info.stdout.contains("Version: 1.0.0"))
      assert_true(info.stdout.contains("Architecture: " + architecture))
      assert_true(info.stdout.contains("Maintainer: MoUI Packaging"))
      assert_true(info.stdout.contains("Installed-Size:"))
      let contents = package_deb_test_run(["dpkg-deb", "--contents", deb_path])
      assert_true(contents.stdout.contains("usr/bin/demo"))
      assert_true(
        contents.stdout.contains("usr/share/applications/demo.desktop"),
      )
      assert_true(
        contents.stdout.contains("usr/share/doc/demo/moui-package.json"),
      )
      let mut executable_mode = false
      for line in contents.stdout.split("\n") {
        if line.contains("usr/bin/demo") && line.contains("-rwxr-xr-x") {
          executable_mode = true
        }
      }
      assert_true(executable_mode)
    }
    None => {
      let listed = package_deb_test_run(["ar", "t", deb_path])
      assert_true(listed.stdout.contains("debian-binary"))
      assert_true(listed.stdout.contains("control.tar.gz"))
      assert_true(listed.stdout.contains("data.tar.gz"))
      let extract = join_path(root, "extract")
      let control_dir = join_path(root, "control")
      let data_dir = join_path(root, "data")
      for directory in [extract, control_dir, data_dir] {
        match mkdir_p(directory) {
          Ok(_) => ()
          Err(message) => fail(message)
        }
      }
      ignore(package_deb_test_run(["ar", "x", deb_path], cwd=extract))
      ignore(
        package_deb_test_run([
          "tar",
          "-xzf",
          join_path(extract, "control.tar.gz"),
          "-C",
          control_dir,
        ]),
      )
      ignore(
        package_deb_test_run([
          "tar",
          "-xzf",
          join_path(extract, "data.tar.gz"),
          "-C",
          data_dir,
        ]),
      )
      assert_true(path_is_file(join_path(control_dir, "control")))
      assert_true(path_is_file(join_path(data_dir, "usr/bin/demo")))
      assert_true(path_is_executable(join_path(data_dir, "usr/bin/demo")))
      assert_true(
        path_is_file(join_path(data_dir, "usr/share/applications/demo.desktop")),
      )
      assert_true(
        path_is_file(
          join_path(data_dir, "usr/share/doc/demo/moui-package.json"),
        ),
      )
    }
  }
  let second_dist = join_path(root, "dist-second")
  let second = package_linux_deb(
    flow, options, "Demo", second_dist, artifact, false,
  )
  inspect(second.exit_code, content="0")
  let second_deb = join_path(second_dist, "demo_1.0.0_" + architecture + ".deb")
  let first_bytes = @fs.read_file_to_bytes(deb_path) catch {
    _ => fail("could not read the first Debian package")
  }
  let second_bytes = @fs.read_file_to_bytes(second_deb) catch {
    _ => fail("could not read the second Debian package")
  }
  assert_eq(first_bytes.length(), second_bytes.length())
  assert_true(first_bytes == second_bytes)
}
