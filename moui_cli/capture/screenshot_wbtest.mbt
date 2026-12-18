///|
test "screenshot parser takes project defaults and options" {
  let parsed = parse_screenshot_args(
    [
      "examples/gallery", "--out", "shot.png", "--width", "800", "--height=600",
      "--scale", "1.5", "--scheme", "dark", "--renderer", "sun", "--json",
    ],
    "/workspace",
  )
  guard parsed is Ok({ options, json, .. }) else {
    fail("expected screenshot arguments to parse")
  }
  inspect(options.project_root, content="/workspace/examples/gallery")
  inspect(options.app_package, content="app")
  inspect(options.out, content="/workspace/shot.png")
  inspect(options.width, content="800")
  inspect(options.height, content="600")
  inspect(options.scale.to_string(), content="1.5")
  inspect(options.scheme, content="dark")
  inspect(options.renderer, content="sun")
  inspect(json, content="true")
}

///|
test "screenshot parser resolves the project renderer and flag override" {
  let cwd = @env.current_dir().unwrap_or(".")
  let root = resolve_path(
    cwd,
    join_path(process_tmp_dir(), "moui-shot-renderer-" + @env.now().to_string()),
  )
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @env.unset_env_var("MOUI_RENDERER")
  let manifest =
    #|{
    #|  "schemaVersion": 1,
    #|  "id": "demo",
    #|  "title": "Demo",
    #|  "module": "example/demo",
    #|  "mouiVersion": "0.11.1",
    #|  "renderer": "sun",
    #|  "platforms": ["linux"]
    #|}
  match
    write_file_bytes_result(
      join_path(root, "moui.project.json"),
      @utf8.encode(manifest[:], bom=false),
    ) {
    Ok(_) => ()
    Err(message) => {
      remove_tree(root)
      fail(message)
    }
  }
  inspect(@rt.project_manifest_root(root).unwrap_or("none"), content=root)
  match @rt.project_renderer_at(root) {
    Ok(Some(value)) => inspect(value, content="sun")
    Ok(None) => fail("expected the project manifest renderer to resolve")
    Err(message) => fail(message)
  }
  match @rt.resolve_project_renderer(root, None) {
    Ok(value) => inspect(value, content="sun")
    Err(message) => fail(message)
  }
  let from_manifest = match parse_screenshot_args([root], cwd) {
    Ok(parsed) => {
      inspect(parsed.options.project_root, content=root)
      parsed.options.renderer
    }
    Err(message) => {
      remove_tree(root)
      fail(message)
    }
  }
  inspect(from_manifest, content="sun")
  let from_flag = match
    parse_screenshot_args([root, "--renderer", "skia"], cwd) {
    Ok(parsed) => parsed.options.renderer
    Err(message) => {
      remove_tree(root)
      fail(message)
    }
  }
  inspect(from_flag, content="skia")
  remove_tree(root)
}

///|
test "screenshot parser rejects invalid dimensions and schemes" {
  match parse_screenshot_args(["--width", "0"], "/workspace") {
    Err(message) =>
      inspect(message, content="--width must be a positive integer")
    Ok(_) => fail("expected zero width to be rejected")
  }
  match parse_screenshot_args(["--scale", "9"], "/workspace") {
    Err(message) => inspect(message, content="--scale must be in (0, 8]")
    Ok(_) => fail("expected an oversized scale to be rejected")
  }
  match parse_screenshot_args(["--scheme", "sepia"], "/workspace") {
    Err(message) =>
      inspect(message, content="--scheme must be light, dark, or system")
    Ok(_) => fail("expected an unknown scheme to be rejected")
  }
}

///|
test "screenshot explicit sun fails closed when the dependency is absent" {
  let cwd = @env.current_dir().unwrap_or(".")
  let root = resolve_path(
    cwd,
    join_path(
      process_tmp_dir(),
      "moui-shot-sun-missing-" + @env.now().to_string(),
    ),
  )
  let app_dir = join_path(root, "app")
  remove_tree(root)
  match mkdir_p(app_dir) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let write = fn(path : String, text : String) {
    match write_file_bytes_result(path, @utf8.encode(text[:], bom=false)) {
      Ok(_) => ()
      Err(message) => abort(message)
    }
  }
  write(
    join_path(root, "moon.mod"),
    (
      #|name = "example/demo"
      #|version = "0.1.0"
      #|import {
      #|  "wzzc-dev/moui@0.11.1",
      #|}
    ),
  )
  write(join_path(app_dir, "moon.pkg"), "import {\n  \"wzzc-dev/moui\",\n}\n")
  write(join_path(app_dir, "app.mbt"), "pub fn program() -> Unit { () }\n")
  let outcome = run_screenshot([root, "--renderer", "sun"], cwd)
  let message = outcome.stderr
  remove_tree(root)
  inspect(outcome.exit_code, content="2")
  assert_true(message.contains("wzzc-dev/moui_sun_renderer"))
  assert_true(message.contains("Refusing to fall back to skia"))
}

///|
test "screenshot reads the module name from moon.mod" {
  let text =
    #|name = "local/demo"
    #|version = "0.1.0"
    #|import {
    #|  "wzzc-dev/moui@0.6.1",
    #|}
  inspect(screenshot_module_name(text).unwrap_or(""), content="local/demo")
  inspect(
    screenshot_module_name("version = \"0.1.0\"").unwrap_or("none"),
    content="none",
  )
}

///|
test "screenshot resolves a module and app package on disk" {
  let root = join_path(
    process_tmp_dir(),
    "moui-shot-resolve-" + @env.now().to_string(),
  )
  let module_root = join_path(root, "demo")
  let app_dir = join_path(module_root, "app")
  let cleanup = fn() { remove_tree(root) }
  match mkdir_p(app_dir) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let write = fn(path : String, text : String) {
    match write_file_bytes_result(path, @utf8.encode(text[:], bom=false)) {
      Ok(_) => ()
      Err(message) => abort(message)
    }
  }
  write(
    join_path(module_root, "moon.mod"),
    (
      #|name = "local/demo"
      #|import {
      #|  "wzzc-dev/moui@0.6.1",
      #|  "wzzc-dev/moui_skia_renderer@0.6.1",
      #|}
    ),
  )
  write(join_path(app_dir, "moon.pkg"), "import {\n  \"wzzc-dev/moui\",\n}\n")
  let target = match screenshot_resolve_target(module_root, "app") {
    Ok(target) => target
    Err(message) => {
      cleanup()
      fail("resolve failed: " + message)
    }
  }
  inspect(target.module_name, content="local/demo")
  inspect(target.app_relative, content="app")
  if !screenshot_has_dependency(
      read_file_string_optional(join_path(module_root, "moon.mod")).unwrap_or(
        "",
      ),
      "wzzc-dev/moui_skia_renderer",
    ) {
    cleanup()
    fail("expected the renderer dependency to be detected")
  }
  cleanup()
}

///|
test "screenshot package templates select the requested renderer" {
  let skia = screenshot_package_main("skia")
  let sun = screenshot_package_main("sun")
  assert_true(skia.contains("SkiaPresentTarget"))
  assert_true(!skia.contains("SunPresentTarget"))
  assert_true(sun.contains("SunPresentTarget"))
  assert_true(!sun.contains("SkiaPresentTarget"))
  assert_true(
    screenshot_package_moon_pkg("skia").contains("wzzc-dev/moui_skia_renderer"),
  )
  // Offscreen screenshots must lay out with the renderer's text metrics: the
  // fallback system measures wide system faces differently and clips labels.
  assert_true(skia.contains("runtime.set_text_system(renderer.text_system())"))
  assert_true(sun.contains("runtime.set_text_system(renderer.text_system())"))
  assert_true(
    skia.contains("fn[T] session_fail(stage : String, message : String) -> T"),
  )
  assert_true(skia.contains("@env.exit(1)"))
  assert_true(skia.contains("renderer-bind"))
  assert_true(skia.contains("runtime.draw_frame_checked()"))
  assert_true(sun.contains("runtime.draw_frame_checked()"))
  assert_true(!skia.contains("abort(\"moui screenshot"))
  assert_true(!sun.contains("abort(\"moui screenshot"))
  assert_true(!skia.contains("write_or_abort"))
}

///|
test "screenshot output keeps png paths and appends a suffix otherwise" {
  inspect(screenshot_output_png_path("/tmp/shot.png"), content="/tmp/shot.png")
  inspect(screenshot_output_png_path("/tmp/"), content="/tmp/screenshot.png")
  // A bare path must not depend on whether `/tmp/shot` happens to exist.
  let stem = join_path(
    process_tmp_dir(),
    "moui-shot-stem-" + @env.now().to_string(),
  )
  inspect(screenshot_output_png_path(stem), content=stem + ".png")
}

///|
test "screenshot help is reachable through the CLI" {
  let outcome = run_screenshot(["--help"], "/workspace")
  inspect(outcome.exit_code, content="0")
  assert_true(outcome.stdout.contains("Usage: moui screenshot"))
}

///|
test "screenshot detects the app program constructor" {
  let root = join_path(
    process_tmp_dir(),
    "moui-shot-program-" + @env.now().to_string(),
  )
  let cleanup = fn() { remove_tree(root) }
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let source = join_path(root, "app.mbt")
  match
    write_file_bytes_result(
      source,
      @utf8.encode("pub fn view() -> Unit { () }\n"[:], bom=false),
    ) {
    Ok(_) => ()
    Err(message) => {
      cleanup()
      fail(message)
    }
  }
  match screenshot_app_exposes_program(root) {
    Ok(false) => ()
    Ok(true) => {
      cleanup()
      fail("expected a package without program() to be reported as unsupported")
    }
    Err(message) => {
      cleanup()
      fail(message)
    }
  }
  match
    write_file_bytes_result(
      source,
      @utf8.encode("pub fn program() -> Unit { () }\n"[:], bom=false),
    ) {
    Ok(_) => ()
    Err(message) => {
      cleanup()
      fail(message)
    }
  }
  match screenshot_app_exposes_program(root) {
    Ok(true) => ()
    Ok(false) => {
      cleanup()
      fail("expected program() to be detected")
    }
    Err(message) => {
      cleanup()
      fail(message)
    }
  }
  cleanup()
}
