///|
/// Shared temporary-directory helper for CLI package tests.
pub fn test_temp_path(label : String) -> String {
  let root = process_tmp_dir()
  join_path(root, "moui-cli-" + label + "-" + @env.now().to_string())
}
