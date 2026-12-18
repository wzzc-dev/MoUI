///|
fn write_test_project_manifest(
  root : String,
  renderer : String?,
) -> Result[Unit, String] {
  let renderer_field = match renderer {
    Some(value) => "  \"renderer\": \"" + value + "\",\n"
    None => ""
  }
  let text = "{\n" +
    "  \"schemaVersion\": 1,\n" +
    "  \"id\": \"demo\",\n" +
    "  \"title\": \"Demo\",\n" +
    "  \"module\": \"example/demo\",\n" +
    "  \"mouiVersion\": \"0.11.1\",\n" +
    renderer_field +
    "  \"platforms\": [\"linux\"]\n" +
    "}\n"
  match
    write_file_bytes_result(
      join_path(root, "moui.project.json"),
      @utf8.encode(text[:], bom=false),
    ) {
    Ok(_) => Ok(())
    Err(message) => Err(message)
  }
}

///|
test "renderer resolution defaults legacy manifests to skia and honors precedence" {
  let root = test_temp_path("renderer-resolution")
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @env.unset_env_var(@plan.moui_renderer_env_var)
  // No manifest: capture/scaffold default to Skia, while desktop commands
  // retain the legacy bare-entrypoint auto mode.
  inspect(resolve_project_renderer(root, None).unwrap_or(""), content="skia")
  inspect(resolve_desktop_renderer(root, None).unwrap_or(""), content="auto")
  // A legacy manifest without the field is Skia for every command.
  match write_test_project_manifest(root, None) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  inspect(resolve_project_renderer(root, None).unwrap_or(""), content="skia")
  inspect(resolve_desktop_renderer(root, None).unwrap_or(""), content="skia")
  // Manifest Sun is selected unless a higher-precedence source overrides it.
  match write_test_project_manifest(root, Some("sun")) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  inspect(resolve_project_renderer(root, None).unwrap_or(""), content="sun")
  inspect(resolve_desktop_renderer(root, None).unwrap_or(""), content="sun")
  inspect(
    resolve_project_renderer(root, Some("skia")).unwrap_or(""),
    content="skia",
  )
  inspect(
    resolve_desktop_renderer(root, Some("wgpu")).unwrap_or(""),
    content="wgpu",
  )
  // Environment overrides the manifest, and the CLI overrides the environment.
  @env.set_env_var(@plan.moui_renderer_env_var, "skia")
  inspect(resolve_project_renderer(root, None).unwrap_or(""), content="skia")
  inspect(
    resolve_project_renderer(root, Some("sun")).unwrap_or(""),
    content="sun",
  )
  inspect(resolve_desktop_renderer(root, None).unwrap_or(""), content="skia")
  inspect(
    resolve_desktop_renderer(root, Some("sun")).unwrap_or(""),
    content="sun",
  )
  // Invalid explicit values fail closed instead of silently using Skia.
  @env.set_env_var(@plan.moui_renderer_env_var, "metal")
  match resolve_project_renderer(root, None) {
    Err(message) =>
      inspect(
        message,
        content="MOUI_RENDERER must be skia or sun, got: metal (refusing to fall back to skia)",
      )
    Ok(_) => fail("expected an invalid MOUI_RENDERER to fail closed")
  }
  inspect(
    resolve_project_renderer(root, Some("skia")).unwrap_or(""),
    content="skia",
  )
  match resolve_project_renderer(root, Some("metal")) {
    Err(message) =>
      inspect(
        message,
        content="--renderer must be skia or sun, got: metal (refusing to fall back to skia)",
      )
    Ok(_) => fail("expected an invalid --renderer to fail closed")
  }
  @env.unset_env_var(@plan.moui_renderer_env_var)
  remove_tree(root)
}

///|
test "desktop command renderer treats auto as no explicit override" {
  let root = test_temp_path("renderer-command")
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @env.unset_env_var(@plan.moui_renderer_env_var)
  let text =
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
      @utf8.encode(text[:], bom=false),
    ) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  inspect(
    resolve_desktop_command_renderer(root, Some("auto")).unwrap_or(""),
    content="sun",
  )
  inspect(
    resolve_desktop_command_renderer(root, Some("skia")).unwrap_or(""),
    content="skia",
  )
  remove_tree(root)
}
