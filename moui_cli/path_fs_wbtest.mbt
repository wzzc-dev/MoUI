///|
test "atomic directory move never replaces an existing target" {
  let root = test_temp_path("rename-no-replace")
  let source = join_path(root, "source")
  let destination = join_path(root, "destination")
  remove_tree(root)
  match mkdir_p(source) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match mkdir_p(destination) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let result = rename_path(source, destination)
  let source_remains = @fs.path_exists(source)
  let destination_remains = @fs.path_exists(destination)
  remove_tree(root)
  inspect(result is Err(_), content="true")
  inspect(source_remains, content="true")
  inspect(destination_remains, content="true")
}

///|
test "executable probe rejects an ordinary data file" {
  let root = test_temp_path("executable-probe")
  let path = join_path(root, "not-a-command")
  remove_tree(root)
  match mkdir_p(root) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(path, "data") catch {
    _ => {
      remove_tree(root)
      fail("could not write executable probe fixture")
    }
  }
  let executable = path_is_executable(path)
  remove_tree(root)
  inspect(executable, content="false")
}

///|
test "atomic generation supports Unicode project paths" {
  let root = test_temp_path("unicode-path")
  let target = join_path(root, "项目")
  remove_tree(root)
  let result = write_file_plan_atomic(target, [
    @plan.text_file("目录/说明.txt", "ok"),
  ])
  let content = @fs.read_file_to_string(join_path(target, "目录/说明.txt")) catch {
    _ => "missing"
  }
  remove_tree(root)
  inspect(result is Ok(_), content="true")
  inspect(content, content="ok\n")
}

///|
test "project search roots include the nearest MoonBit workspace" {
  let root = test_temp_path("workspace-search")
  let project = join_path(root, "examples/sample")
  remove_tree(root)
  match mkdir_p(project) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  @fs.write_string_to_file(join_path(root, "moon.work"), "members = []\n") catch {
    _ => {
      remove_tree(root)
      fail("could not write workspace marker fixture")
    }
  }
  let roots = project_search_roots(project)
  remove_tree(root)
  inspect(roots.length(), content="2")
  inspect(roots[0], content=project)
  inspect(roots[1], content=root)
}

///|
test "resolve_path normalises the current directory" {
  inspect(resolve_path("/workspace", "."), content="/workspace")
  inspect(resolve_path("/workspace", "./"), content="/workspace")
  inspect(resolve_path("/workspace", "./app"), content="/workspace/app")
  inspect(
    resolve_path("/workspace", "examples/counter/."),
    content="/workspace/examples/counter",
  )
  inspect(
    resolve_path("/workspace", "examples/counter"),
    content="/workspace/examples/counter",
  )
  inspect(resolve_path("/workspace", "/abs/path"), content="/abs/path")
}

///|
test "moon_mod_name_reads_only_the_name_key" {
  match moon_mod_name("name = \"monexus/desktop\"\nversion = \"0.1.0\"\n") {
    Some(value) => assert_eq(value, "monexus/desktop")
    None => fail("expected a module name")
  }
  match moon_mod_name("namespace = \"not-a-name\"\nname=\"acme/app\"\n") {
    Some(value) => assert_eq(value, "acme/app")
    None => fail("expected a module name")
  }
  inspect(moon_mod_name("version = \"0.1.0\"\n") is None, content="true")
  inspect(moon_mod_name("name = \"unterminated\n") is None, content="true")
}

///|
test "moon_work_member_count_counts_members_array_entries" {
  assert_eq(moon_work_member_count("members = [\n  \".\",\n]\n"), 1)
  assert_eq(moon_work_member_count("members = [\"./a\", \"./b\"]\n"), 2)
  assert_eq(
    moon_work_member_count("// members = [\"./comment\"]\nmembers = []\n"),
    0,
  )
  assert_eq(
    moon_work_member_count(
      "members = [\n  \"./a\", // \"./ignored\"\n  \"./b\",\n]\n",
    ),
    2,
  )
  assert_eq(moon_work_member_count(""), 0)
}
