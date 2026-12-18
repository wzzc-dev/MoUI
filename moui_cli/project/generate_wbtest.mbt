///|
pub fn test_project_options(
  platforms : Array[String],
  bundle_id~ : String? = None,
  template~ : String = "counter",
  renderer~ : String = "skia",
) -> @plan.ProjectOptions {
  {
    target: "unused",
    id: "sample_app",
    module_name: "example/sample_app",
    title: "Sample App",
    moui_version: @plan.default_moui_dependency_version,
    moui_skia_renderer_version: @plan.default_moui_skia_renderer_dependency_version,
    renderer,
    template,
    platforms,
    bundle_id,
  }
}

///|
test "generation refuses an existing target without changing it" {
  let target = test_temp_path("existing-target")
  remove_tree(target)
  let options = { ..test_project_options(["web"]), target, }
  let first = generate_project_with_validator(options, _ => Ok(()))
  let marker = join_path(target, "keep.txt")
  @fs.write_string_to_file(marker, "keep") catch {
    _ => {
      remove_tree(target)
      fail("could not write target marker")
    }
  }
  let second = generate_project_with_validator(options, _ => Ok(()))
  let marker_text = @fs.read_file_to_string(marker) catch { _ => "missing" }
  remove_tree(target)
  inspect(first is Ok(_), content="true")
  inspect(second is Err(_), content="true")
  inspect(marker_text, content="keep")
}

///|
test "failed project validation leaves no target directory" {
  let target = test_temp_path("validation-rollback")
  remove_tree(target)
  let options = { ..test_project_options(["web"]), target, }
  let result = generate_project_with_validator(options, _ => {
    Err("injected validation failure")
  })
  let target_exists = @fs.path_exists(target)
  remove_tree(target)
  inspect(result is Err("injected validation failure"), content="true")
  inspect(target_exists, content="false")
}

///|
test "sun scaffold rejects mobile platforms before dependency validation" {
  let target = test_temp_path("sun-mobile-rejected")
  remove_tree(target)
  let options = {
    ..test_project_options(
      ["web", "android"],
      bundle_id=Some("dev.example.sample"),
      renderer="sun",
    ),
    target,
  }
  let result = generate_project(options)
  let target_exists = @fs.path_exists(target)
  remove_tree(target)
  match result {
    Err(message) => {
      assert_true(message.contains("renderer sun"))
      assert_true(message.contains("desktop entrypoints only"))
      assert_false(message.contains("could not be validated"))
    }
    Ok(_) => fail("expected sun + mobile to fail closed")
  }
  inspect(target_exists, content="false")
}
