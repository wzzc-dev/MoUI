///|
pub fn is_numeric_semver(version : String) -> Bool {
  let parts = version.split(".").to_array()
  parts.length() == 3 &&
  parts.all(part => part != "" && part.all(char => char.is_ascii_digit()))
}

///|
pub fn release_line(version : String) -> String {
  let parts = version.split(".").to_array()
  parts[0].to_owned() + "." + parts[1].to_owned() + ".x"
}
