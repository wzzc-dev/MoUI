///|
async fn write_fixture(root : String, path : String, text : String) -> Unit {
  let parent = match path.rev_find("/") {
    Some(index) => path[:index].to_owned()
    None => ""
  }
  @async_fs.mkdir(
    @tools.join_path(root, parent),
    recursive=true,
    allow_existing=true,
  ) catch {
    err => abort("failed to create fixture directory: " + err.to_string())
  }
  @async_fs.write_text(@tools.resolve_path(root, path), text) catch {
    err => abort("failed to write fixture: " + err.to_string())
  }
}

///|
async fn fixture_root(prefix : String) -> String {
  @async_fs.tmpdir(prefix~)
}

///|
async fn cleanup_fixture(root : String) -> Unit {
  @async_fs.remove(root, recursive=true, allow_missing=true) catch {
    _ => ()
  }
}

///|
async fn write_release_fixture(root : String) -> Unit {
  let files = [
    (
      "checks/release-modules.json", "{\"modules\":[{\"name\":\"wzzc-dev/moui\",\"directory\":\"moui\",\"publication\":\"public\"},{\"name\":\"wzzc-dev/moui_theme\",\"directory\":\"moui_theme\",\"publication\":\"public\"},{\"name\":\"wzzc-dev/internal\",\"directory\":\"internal\",\"publication\":\"internal\"}]}",
    ),
    ("moui/moon.mod", "name = \"wzzc-dev/moui\"\nversion = \"0.1.0\"\n"),
    (
      "moui_theme/moon.mod", "name = \"wzzc-dev/moui_theme\"\nversion = \"0.1.0\"\n",
    ),
    ("internal/moon.mod", "name = \"wzzc-dev/internal\"\nversion = \"0.1.0\"\n"),
    (
      "moon.work", "members = [\n  \"./moui\",\n  \"./moui_theme\",\n  \"./app\"\n]\n",
    ),
    (
      "app/moon.mod", "import {\n  \"wzzc-dev/moui@0.1.0\",\n  \"wzzc-dev/other@9.9.9\",\n}\n",
    ),
    (
      "moui_cli/scaffold_plan/model.mbt", "let default_moui_dependency_version : String = \"0.1.0\"\nlet default_web_renderer_dependency_version : String = \"0.1.0\"\nlet default_moui_skia_renderer_dependency_version : String = \"0.1.0\"\n",
    ),
  ]
  for file in files {
    write_fixture(root, file.0, file.1)
  }
}

///|
async test "release bump updates manifests, pins, and scaffold defaults" {
  let root = fixture_root("moui-bump-release-line-")
  write_release_fixture(root)
  let summary = bump_release_line(root, "0.2.0") catch {
    @support.SupportError::Invalid(message) => abort("bump failed: " + message)
  }
  assert_eq(
    summary, "release line 0.2.0: updated 2 modules, workspace pins, and scaffold defaults",
  )
  for path in ["moui/moon.mod", "moui_theme/moon.mod"] {
    assert_true(
      @async_fs.read_text(@tools.resolve_path(root, path)).contains(
        "version = \"0.2.0\"",
      ),
    )
  }
  assert_true(
    @async_fs.read_text(@tools.resolve_path(root, "app/moon.mod")).contains(
      "\"wzzc-dev/moui@0.2.0\"",
    ),
  )
  let scaffold = @async_fs.read_text(
    @tools.resolve_path(root, "moui_cli/scaffold_plan/model.mbt"),
  )
  for
    name in [
      "default_moui_dependency_version", "default_web_renderer_dependency_version",
      "default_moui_skia_renderer_dependency_version",
    ] {
    assert_true(scaffold.contains("let " + name + " : String = \"0.2.0\""))
  }
  cleanup_fixture(root)
}

///|
async test "release bump reports missing declarations on a temporary copy" {
  let root = fixture_root("moui-bump-release-line-missing-")
  write_release_fixture(root)
  write_fixture(root, "moui/moon.mod", "name = \"wzzc-dev/moui\"\n")
  let message = bump_release_line(root, "0.2.0") catch {
    @support.SupportError::Invalid(value) => value
  }
  assert_true(message.contains("missing version declaration"))
  cleanup_fixture(root)
}
