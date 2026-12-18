///|
pub fn normalized_path(path : String) -> String {
  @plan.normalized_path(path)
}

///|
pub fn path_is_absolute(path : String) -> Bool {
  let path = normalized_path(path)
  path.has_prefix("/") ||
  (path.length() >= 3 && path[1] == ':' && path[2] == '/')
}

///|
pub fn join_path(root : String, child : String) -> String {
  if root == "" || path_is_absolute(child) {
    child
  } else if root.has_suffix("/") || root.has_suffix("\\") {
    root + child
  } else {
    root + "/" + child
  }
}

///|
pub fn parent_dir(path : String) -> String {
  let path = normalized_path(path)
  let mut slash = -1
  for index in 0..<path.length() {
    if path[index] == '/' {
      slash = index
    }
  }
  if slash < 0 {
    "."
  } else if slash == 0 {
    "/"
  } else {
    path[:slash].to_owned()
  }
}

///|
pub fn base_name(path : String) -> String {
  @plan.base_name(path)
}

///|
pub fn basename(path : String) -> String {
  base_name(path)
}

///|
pub fn read_file_string_optional(path : String) -> String? {
  let text = @fs.read_file_to_string(path) catch { _ => return None }
  Some(text)
}

///|
pub fn resolve_path(root : String, path : String) -> String {
  let normalized = normalized_path(path)
  if path_is_absolute(normalized) {
    normalized
  } else {
    let mut relative = if normalized == "." || normalized == "./" {
      ""
    } else if normalized.has_prefix("./") {
      normalized[2:].to_owned()
    } else {
      normalized
    }
    while relative.length() > 2 && relative.has_suffix("/.") {
      relative = relative[:relative.length() - 2].to_owned()
    }
    if relative == "" {
      normalized_path(root)
    } else {
      join_path(normalized_path(root), relative)
    }
  }
}

///|
/// Walk up from `project_root` until a directory holding `marker` is found.
pub fn ancestor_holding_file(project_root : String, marker : String) -> String? {
  let current = Ref(normalized_path(project_root))
  for _ in 0..<64 {
    let candidate = join_path(current.val, marker)
    let has_marker = @fs.is_file(candidate) catch { _ => false }
    if has_marker {
      return Some(current.val)
    }
    let drive_root = current.val.length() == 2 && current.val[1] == ':'
    if current.val == "/" || drive_root {
      return None
    }
    let parent = parent_dir(current.val)
    if parent == current.val {
      return None
    }
    current.val = parent
  }
  None
}

///|
pub fn moon_workspace_root(project_root : String) -> String? {
  ancestor_holding_file(project_root, "moon.work")
}

///|
/// Module root: the nearest ancestor holding `moon.mod`. `moon build` writes
/// `_build` there for standalone modules that have no `moon.work`.
pub fn moon_module_root(project_root : String) -> String? {
  ancestor_holding_file(project_root, "moon.mod")
}

///|
/// Module name declared by `moon.mod` text (`name = "user/module"`). Keys
/// that merely start with `name` (for example `namespace`) are ignored.
pub fn moon_mod_name(moon_mod_text : String) -> String? {
  for line_view in moon_mod_text.split("\n") {
    let line = line_view.trim()
    if line.has_prefix("name") {
      let rest = line[4:].trim()
      if rest.has_prefix("=") {
        let value = rest[1:].trim()
        match value.find("\"") {
          Some(start) =>
            match value[start + 1:].find("\"") {
              Some(end) =>
                return Some(value[start + 1:start + 1 + end].to_owned())
              None => ()
            }
          None => ()
        }
      }
    }
  }
  None
}

///|
/// Number of modules listed in the `members` array of a `moon.work` manifest.
pub fn moon_work_member_count(moon_work_text : String) -> Int32 {
  let mut line_start = 0
  while line_start < moon_work_text.length() {
    let mut line_end = line_start
    while line_end < moon_work_text.length() && moon_work_text[line_end] != '\n' {
      line_end += 1
    }
    let line = moon_work_text[line_start:line_end].trim()
    if line.has_prefix("members") && !line.has_prefix("//") {
      let rest = line[7:].trim()
      if rest.has_prefix("=") {
        return moon_work_members_from(moon_work_text, line_start)
      }
    }
    line_start = line_end + 1
  }
  0
}

///|
/// Count the quoted entries of the `members` array starting at or after
/// `offset`, stopping at the closing `]` and skipping `//` comments.
fn moon_work_members_from(text : String, offset : Int32) -> Int32 {
  let open = match text[offset:].find("[") {
    Some(index) => offset + index + 1
    None => return 0
  }
  let mut count = 0
  let mut index = open
  let mut in_string = false
  let mut in_comment = false
  while index < text.length() {
    let ch = text[index]
    if in_comment {
      if ch == '\n' {
        in_comment = false
      }
    } else if ch == '/' && index + 1 < text.length() && text[index + 1] == '/' {
      in_comment = true
      index += 1
    } else if ch == '"' {
      if in_string {
        in_string = false
      } else {
        in_string = true
        count += 1
      }
    } else if ch == ']' && !in_string {
      return count
    }
    index += 1
  }
  count
}

///|
/// `moon build` keys `_build` artifacts by module name only when the
/// enclosing workspace lists more than one module. Standalone modules and
/// single-module workspaces keep the module-relative layout.
pub fn moon_workspace_namespaces_modules(project_root : String) -> Bool {
  match moon_workspace_root(project_root) {
    Some(root) =>
      match read_file_string_optional(join_path(root, "moon.work")) {
        Some(text) => moon_work_member_count(text) > 1
        None => false
      }
    None => false
  }
}

///|
pub fn project_search_roots(project_root : String) -> Array[String] {
  let project_root = normalized_path(project_root)
  let roots = [project_root]
  match moon_workspace_root(project_root) {
    Some(root) if root != project_root => roots.push(root)
    _ => ()
  }
  roots
}

///|
pub fn validate_relative_path(path : String) -> Result[Unit, String] {
  let normalized = normalized_path(path)
  if normalized == "" || path_is_absolute(normalized) {
    return Err("generated file path must be a non-empty relative path: " + path)
  }
  for part in normalized.split("/") {
    if part == "" || part == "." || part == ".." {
      return Err("generated file path contains an unsafe segment: " + path)
    }
  }
  Ok(())
}

///|
pub fn create_dir_if_missing(path : String) -> Result[Unit, String] {
  if path == "" || path == "." || @fs.path_exists(path) {
    return if path == "" ||
      path == "." ||
      (@fs.is_dir(path) catch { _ => false }) {
      Ok(())
    } else {
      Err("path exists and is not a directory: " + path)
    }
  }
  @fs.create_dir(path) catch {
    _ => return Err("could not create directory: " + path)
  }
  Ok(())
}

///|
pub fn mkdir_p(path : String) -> Result[Unit, String] {
  let normalized = normalized_path(path)
  if normalized == "" || normalized == "." || @fs.path_exists(normalized) {
    return create_dir_if_missing(normalized)
  }
  let rooted = normalized.has_prefix("/")
  let has_drive = normalized.length() >= 3 &&
    normalized[1] == ':' &&
    normalized[2] == '/'
  let current = Ref(
    if rooted {
      "/"
    } else if has_drive {
      normalized[:2].to_owned()
    } else {
      ""
    },
  )
  for part_index, part_view in normalized.split("/") {
    let part = part_view.to_owned()
    if part == "" || (has_drive && part_index == 0) {
      continue
    }
    current.val = if current.val == "" {
      part
    } else if current.val == "/" || current.val.has_suffix(":") {
      current.val + (if current.val.has_suffix(":") { "/" } else { "" }) + part
    } else {
      current.val + "/" + part
    }
    match create_dir_if_missing(current.val) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
  }
  Ok(())
}

///|
pub fn nul_terminated(value : String) -> Bytes {
  let source = @utf8.encode(value[:], bom=false)
  source + b"\x00"
}

///|
#borrow(source, destination)
extern "C" fn rename_path_native(source : Bytes, destination : Bytes) -> Int32 = "moui_cli_rename_path"

///|
#borrow(source, destination)
extern "C" fn replace_path_native(source : Bytes, destination : Bytes) -> Int32 = "moui_cli_replace_path"

///|
#borrow(path)
extern "C" fn path_is_executable_native(path : Bytes) -> Int32 = "moui_cli_path_is_executable"

///|
#borrow(path)
extern "C" fn make_executable_native(path : Bytes) -> Int32 = "moui_cli_make_executable"

///|
pub fn make_executable(path : String) -> Result[Unit, String] {
  if make_executable_native(nul_terminated(path)) == 0 {
    Ok(())
  } else {
    Err("could not mark file as executable: " + path)
  }
}

///|
#borrow(path)
extern "C" fn path_is_symlink_native(path : Bytes) -> Int32 = "moui_cli_path_is_symlink"

///|
#borrow(path)
extern "C" fn canonical_path_native(path : Bytes) -> Bytes = "moui_cli_canonical_path"

///|
pub fn path_is_executable(path : String) -> Bool {
  path_is_executable_native(nul_terminated(path)) == 1
}

///|
pub fn path_is_symlink(path : String) -> Bool {
  path_is_symlink_native(nul_terminated(path)) == 1
}

///|
pub fn canonical_path(path : String) -> String? {
  let bytes = canonical_path_native(nul_terminated(path))
  if bytes.is_empty() {
    None
  } else {
    Some(@utf8.decode_lossy(bytes))
  }
}

///|
pub fn rename_path(
  source : String,
  destination : String,
) -> Result[Unit, String] {
  if rename_path_native(nul_terminated(source), nul_terminated(destination)) ==
    0 {
    Ok(())
  } else {
    Err("could not move generated directory into place: " + destination)
  }
}

///|
pub fn remove_tree(path : String) -> Unit {
  if !@fs.path_exists(path) {
    return
  }
  if path_is_symlink(path) {
    @fs.remove_file(path) catch {
      _ => ()
    }
    return
  }
  let is_directory = @fs.is_dir(path) catch { _ => false }
  if is_directory {
    let entries = @fs.read_dir(path) catch { _ => return }
    for entry in entries {
      if entry == "." || entry == ".." {
        continue
      }
      remove_tree(join_path(path, entry))
    }
    @fs.remove_dir(path) catch {
      _ => ()
    }
  } else {
    @fs.remove_file(path) catch {
      _ => ()
    }
  }
}

///|
pub fn replace_file_atomic(
  path : String,
  bytes : Bytes,
) -> Result[Unit, String] {
  let temp = path + ".moui-tmp-" + @env.now().to_string()
  if @fs.path_exists(temp) {
    return Err("temporary config path already exists: " + temp)
  }
  @fs.write_bytes_to_file(temp, bytes) catch {
    _ => return Err("could not write temporary config file: " + temp)
  }
  if replace_path_native(nul_terminated(temp), nul_terminated(path)) == 0 {
    Ok(())
  } else {
    @fs.remove_file(temp) catch {
      _ => ()
    }
    Err("could not atomically update config file: " + path)
  }
}

///|
pub fn validate_file_plan(
  files : Array[@plan.PlannedFile],
) -> Result[Unit, String] {
  let paths : Map[String, Bool] = Map([])
  for file in files {
    match validate_relative_path(file.path) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
    if paths.contains(file.path) {
      return Err("duplicate generated file path: " + file.path)
    }
    paths[file.path] = true
  }
  Ok(())
}

///|
pub fn stage_file_plan(
  target : String,
  files : Array[@plan.PlannedFile],
) -> Result[String, String] {
  if @fs.path_exists(target) {
    return Err("target already exists: " + target)
  }
  match validate_file_plan(files) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  match mkdir_p(parent_dir(target)) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let temp = target + ".moui-tmp-" + @env.now().to_string()
  if @fs.path_exists(temp) {
    return Err("temporary generation path already exists: " + temp)
  }
  match mkdir_p(temp) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let sorted = files.copy()
  sorted.sort_by((left, right) => left.path.lexical_compare(right.path))
  for file in sorted {
    let destination = join_path(temp, file.path)
    match mkdir_p(parent_dir(destination)) {
      Ok(_) => ()
      Err(message) => {
        remove_tree(temp)
        return Err(message)
      }
    }
    @fs.write_bytes_to_file(destination, file.bytes) catch {
      _ => {
        remove_tree(temp)
        return Err("could not write generated file: " + file.path)
      }
    }
  }
  Ok(temp)
}

///|
pub fn commit_staged_file_plan(
  temp : String,
  target : String,
) -> Result[Unit, String] {
  match rename_path(temp, target) {
    Ok(_) => Ok(())
    Err(message) => {
      remove_tree(temp)
      Err(message)
    }
  }
}

///|
pub fn write_file_plan_atomic(
  target : String,
  files : Array[@plan.PlannedFile],
) -> Result[Unit, String] {
  let temp = match stage_file_plan(target, files) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  commit_staged_file_plan(temp, target)
}

///|

///|
pub fn path_is_file(path : String) -> Bool {
  @fs.is_file(path) catch {
    _ => false
  }
}

///|
pub fn path_is_dir(path : String) -> Bool {
  @fs.is_dir(path) catch {
    _ => false
  }
}

///|
pub fn path_is_nonempty_file(path : String) -> Bool {
  if !path_is_file(path) {
    return false
  }
  let bytes = @fs.read_file_to_bytes(path) catch { _ => return false }
  !bytes.is_empty()
}

///|
pub fn read_file_bytes_optional(path : String) -> Bytes? {
  Some(@fs.read_file_to_bytes(path)) catch {
    _ => None
  }
}

///|
pub fn write_file_bytes_result(
  path : String,
  bytes : Bytes,
) -> Result[Unit, String] {
  @fs.write_bytes_to_file(path, bytes) catch {
    _ => return Err("could not write file: " + path)
  }
  Ok(())
}

///|
/// Relative path of `target` below `root`, or `target` unchanged when it is
/// not below `root`. Both inputs are normalized before comparison.
pub fn relative_path_under(root : String, target : String) -> String {
  let root = normalized_path(root)
  let target = normalized_path(target)
  if root == "" || root == "." {
    return target
  }
  let prefix = root + "/"
  if target == root {
    return "."
  }
  if target.has_prefix(prefix) {
    target[prefix.length():].to_owned()
  } else {
    target
  }
}
