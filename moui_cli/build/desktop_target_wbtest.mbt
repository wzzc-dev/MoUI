// White-box tests for desktop target resolution. Directory-dependent tests
// build their fixtures under a temporary directory.

///|
test "desktop_entrypoint_candidates_default_prefers_skia" {
  let candidates = desktop_entrypoint_candidates("windows").unwrap()
  inspect(
    candidates.join(","),
    content="windows_skia,windows,cmd/windows_skia,cmd/windows",
  )
}

///|
test "desktop_entrypoint_candidates_renderer_override" {
  let candidates = desktop_entrypoint_candidates("linux", renderer="wgpu").unwrap()
  inspect(candidates.join(","), content="linux_wgpu,cmd/linux_wgpu")
  let web = desktop_entrypoint_candidates("web").unwrap()
  inspect(web.join(","), content="web_wasm")
  let error = desktop_entrypoint_candidates("macos", renderer="vulkan")
  match error {
    Ok(_) => fail("expected unknown-renderer error")
    Err(message) => assert_true(message.contains("unknown renderer"))
  }
}

///|
test "relative_path_under_strips_root" {
  inspect(
    relative_path_under("/repo", "/repo/examples/showcase"),
    content="examples/showcase",
  )
  inspect(relative_path_under("/repo", "/repo"), content=".")
  inspect(relative_path_under("/repo", "/other"), content="/other")
  inspect(relative_path_under("", "windows_skia"), content="windows_skia")
}

///|
test "desktop_artifact_path_native_and_web" {
  inspect(
    desktop_artifact_path("/repo", "examples/counter/macos_skia", "native"),
    content="/repo/_build/native/debug/build/examples/counter/macos_skia/macos_skia.exe",
  )
  inspect(
    desktop_artifact_path("/repo", "web_wasm", "wasm-gc", release=true),
    content="/repo/_build/wasm-gc/release/build/web_wasm/web_wasm.wasm",
  )
}

///|
test "desktop_artifact_relative_path_namespaced_and_module_relative" {
  // A multi-module workspace keeps `_build` paths unique by module name.
  inspect(
    desktop_artifact_relative_path(
      "monexus/desktop",
      "macos_skia",
      "macos_skia",
      "native",
      release=true,
    ),
    content="_build/native/release/build/monexus/desktop/macos_skia/macos_skia.exe",
  )
  inspect(
    desktop_artifact_relative_path(
      "example/sample_app",
      "web_wasm",
      "web_wasm",
      "wasm-gc",
      release=true,
    ),
    content="_build/wasm-gc/release/build/example/sample_app/web_wasm/web_wasm.wasm",
  )
  // Standalone modules and single-module workspaces omit the module name and
  // stay relative to the module root.
  inspect(
    desktop_artifact_relative_path("", "macos_skia", "macos_skia", "native"),
    content="_build/native/debug/build/macos_skia/macos_skia.exe",
  )
}

///|
test "desktop_artifact_path_follows_multi_module_workspace_layout" {
  let root = "/tmp/moui-cli-artifact-workspace"
  remove_tree(root)
  let workspace = join_path(root, "workspace")
  let app_dir = join_path(workspace, "apps/desktop")
  for
    directory in [
      join_path(app_dir, "macos_skia"),
      join_path(app_dir, "web_wasm"),
      join_path(workspace, "apps/other"),
    ] {
    match mkdir_p(directory) {
      Ok(_) => ()
      Err(message) => fail(message)
    }
  }
  @fs.write_string_to_file(
    join_path(workspace, "moon.work"),
    "// MoNexus-style workspace.\nmembers = [\n  \"./apps/desktop\",\n  \"./apps/other\",\n]\n",
  ) catch {
    _ => fail("could not write moon.work")
  }
  @fs.write_string_to_file(
    join_path(app_dir, "moon.mod"),
    "name = \"monexus/desktop\"\nversion = \"0.1.0\"\n",
  ) catch {
    _ => fail("could not write moon.mod")
  }
  // The entrypoint package path passed by the CLI is workspace-relative; the
  // predicted artifact resolves the module root and inserts the module name.
  let native = desktop_artifact_path(
    workspace,
    "apps/desktop/macos_skia",
    "native",
    release=true,
  )
  inspect(
    native,
    content=workspace +
      "/_build/native/release/build/monexus/desktop/macos_skia/macos_skia.exe",
  )
  inspect(
    desktop_artifact_path(
      workspace,
      "apps/desktop/web_wasm",
      "wasm-gc",
      release=true,
    ),
    content=workspace +
      "/_build/wasm-gc/release/build/monexus/desktop/web_wasm/web_wasm.wasm",
  )
  // `resolve_desktop_flow` feeds the same build base and package path.
  let flow = resolve_desktop_flow(workspace, "apps/desktop", "macos").unwrap()
  assert_eq(flow.build_base, workspace)
  assert_eq(flow.package_path, "apps/desktop/macos_skia")
  assert_eq(
    desktop_artifact_path(
      flow.build_base,
      flow.package_path,
      "native",
      release=true,
    ),
    native,
  )
  remove_tree(root)
}

///|
test "desktop_artifact_path_standalone_module_omits_module_name" {
  let root = "/tmp/moui-cli-artifact-standalone"
  remove_tree(root)
  let project = join_path(root, "renamed-project-directory")
  match mkdir_p(join_path(project, "macos_skia")) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(
    join_path(project, "moon.mod"),
    "name = \"probe/different-name\"\nversion = \"0.1.0\"\n",
  ) catch {
    _ => fail("could not write moon.mod")
  }
  // Standalone `moon build` writes `_build` under the module root and keys
  // packages by their module-relative path without the module-name prefix.
  assert_eq(desktop_build_base(project), project)
  inspect(
    desktop_artifact_path(project, "macos_skia", "native", release=true),
    content=project + "/_build/native/release/build/macos_skia/macos_skia.exe",
  )
  remove_tree(root)
}

///|
test "desktop_artifact_path_single_member_workspace_stays_module_relative" {
  let root = "/tmp/moui-cli-artifact-single-member"
  remove_tree(root)
  let workspace = join_path(root, "workspace")
  let app_dir = join_path(workspace, "apps/demo")
  match mkdir_p(join_path(app_dir, "cmd/macos_skia")) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(
    join_path(workspace, "moon.work"),
    "members = [\n  \"./apps/demo\",\n]\n",
  ) catch {
    _ => fail("could not write moon.work")
  }
  @fs.write_string_to_file(
    join_path(app_dir, "moon.mod"),
    "name = \"acme/demo\"\nversion = \"0.1.0\"\n",
  ) catch {
    _ => fail("could not write moon.mod")
  }
  // One workspace module -> no module-name prefix, but the path is still
  // module-relative (`cmd/macos_skia`), not workspace-relative.
  inspect(
    desktop_artifact_path(
      workspace,
      "apps/demo/cmd/macos_skia",
      "native",
      release=true,
    ),
    content=workspace +
      "/_build/native/release/build/cmd/macos_skia/macos_skia.exe",
  )
  remove_tree(root)
}

///|
test "resolve_desktop_root_accepts_project_dir_and_entrypoint_dir" {
  let root = "/tmp/moui-cli-desktop-target-test"
  let app_dir = join_path(root, "my_app")
  let entry_dir = join_path(app_dir, "windows_skia")
  ignore(mkdir_p(entry_dir))
  @fs.write_bytes_to_file(join_path(entry_dir, "moon.pkg"), b"{}\n") catch {
    _ => ()
  }
  let resolved_project = resolve_desktop_root(root, "my_app", "windows").unwrap()
  assert_true(resolved_project.has_suffix("my_app"))
  let resolved_entry = resolve_desktop_root(
    root,
    join_path("my_app", "windows_skia"),
    "windows",
  ).unwrap()
  assert_true(resolved_entry.has_suffix("my_app"))
  let flow = resolve_desktop_flow(root, "my_app", "windows").unwrap()
  assert_eq(flow.target.package_path, "windows_skia")
  assert_eq(flow.target.target, "native")
  remove_tree(root)
}

///|
test "resolve_desktop_target_reports_missing_entrypoints" {
  let root = "/tmp/moui-cli-desktop-target-missing"
  ignore(mkdir_p(root))
  let result = resolve_desktop_target(root, "linux")
  match result {
    Ok(_) => fail("expected missing-entrypoint error")
    Err(message) => assert_true(message.contains("linux_skia"))
  }
  remove_tree(root)
}

///|
test "resolve_desktop_flow_accepts_cmd_platform_layout" {
  let root = "/tmp/moui-cli-desktop-cmd-layout"
  remove_tree(root)
  let app_dir = join_path(root, "MoSpace")
  for directory in [app_dir, join_path(app_dir, "cmd/linux")] {
    match mkdir_p(directory) {
      Ok(_) => ()
      Err(message) => fail(message)
    }
  }
  for marker in ["moon.mod", "cmd/linux/moon.pkg"] {
    @fs.write_bytes_to_file(
      join_path(app_dir, marker),
      @utf8.encode("{}\n", bom=false),
    ) catch {
      _ => fail("could not write " + marker)
    }
  }
  // `moui package linux .` from the project root.
  let flow = resolve_desktop_flow(root, "MoSpace", "linux").unwrap()
  assert_eq(flow.target.package_path, "cmd/linux")
  assert_eq(flow.package_path, "cmd/linux")
  assert_eq(flow.build_base, app_dir)
  // `moui package linux cmd` from the project root: the package path stays
  // relative to the module root (`moon.mod`), not to the `cmd` directory.
  let from_cmd = resolve_desktop_flow(root, "MoSpace/cmd", "linux").unwrap()
  assert_eq(from_cmd.target.package_path, "linux")
  assert_eq(from_cmd.package_path, "cmd/linux")
  assert_eq(from_cmd.build_base, app_dir)
  // Passing the entrypoint package itself is accepted too.
  let from_entry = resolve_desktop_flow(root, "MoSpace/cmd/linux", "linux").unwrap()
  assert_eq(from_entry.build_base, app_dir)
  assert_eq(from_entry.package_path, "cmd/linux")
  remove_tree(root)
}

///|
test "desktop_build_base_prefers_workspace_then_module_root" {
  let root = "/tmp/moui-cli-build-base"
  remove_tree(root)
  let workspace = join_path(root, "work")
  let app_dir = join_path(workspace, "apps/my_app")
  for directory in [app_dir] {
    match mkdir_p(directory) {
      Ok(_) => ()
      Err(message) => fail(message)
    }
  }
  @fs.write_bytes_to_file(
    join_path(app_dir, "moon.mod"),
    @utf8.encode("{}\n", bom=false),
  ) catch {
    _ => fail("could not write moon.mod")
  }
  // No workspace: `moon build` writes `_build` under the module root.
  assert_eq(desktop_build_base(app_dir), app_dir)
  // A workspace above the module root wins.
  @fs.write_bytes_to_file(
    join_path(workspace, "moon.work"),
    @utf8.encode("{}\n", bom=false),
  ) catch {
    _ => fail("could not write moon.work")
  }
  assert_eq(desktop_build_base(app_dir), workspace)
  remove_tree(root)
}

///|
test "strip_native_artifact_reports_missing_target" {
  match strip_native_artifact("/tmp/moui-cli-strip-missing/nothing") {
    Ok(_) => fail("expected a missing-target error")
    Err(message) => assert_true(message.contains("missing"))
  }
}
