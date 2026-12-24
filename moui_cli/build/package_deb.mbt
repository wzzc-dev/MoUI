///|
/// Debian package assembly for `moui package linux --linux-format=deb`.
///
/// The archive is written entirely in MoonBit: a GNU-style `ar` sequence with
/// deterministic `tar` members compressed by the core gzip encoder. No
/// dpkg/tar/gzip process is required at package time.
let debian_control_maintainer : String = "MoUI Packaging <moui@wzzc.dev>"

///|
priv struct DebArMember {
  name : String
  data : Bytes
}

///|
priv struct DebTarEntry {
  path : String
  mode : Int64
  is_dir : Bool
  data : Bytes
}

///|
fn debian_package_name(name : String) -> String {
  let builder = StringBuilder()
  let mut started = false
  let mut previous_separator = false
  for index in 0..<name.length() {
    let original = name[index]
    let code = original.to_int()
    let lowered = if code >= 65 && code <= 90 {
      (code + 32).unsafe_to_char()
    } else {
      code.unsafe_to_char()
    }
    let lowered_code = lowered.to_int()
    let is_alnum = (lowered_code >= 97 && lowered_code <= 122) ||
      (lowered_code >= 48 && lowered_code <= 57)
    let is_separator = lowered_code == 43 ||
      lowered_code == 45 ||
      lowered_code == 46
    if is_alnum {
      builder.write_char(lowered)
      started = true
      previous_separator = false
    } else if started && !previous_separator {
      builder.write_char(if is_separator { lowered } else { '-' })
      previous_separator = true
    }
  }
  let mut value = builder.to_string()
  while value.length() > 0 {
    let last = value[value.length() - 1].to_int()
    if last == 43 || last == 45 || last == 46 {
      value = value[:value.length() - 1].to_owned()
    } else {
      break
    }
  }
  if value == "" {
    "moui-app"
  } else {
    value
  }
}

///|
fn debian_architecture(host_arch : String) -> Result[String, String] {
  match host_arch.trim().to_owned().to_lower() {
    "x86_64" | "amd64" => Ok("amd64")
    "aarch64" | "arm64" => Ok("arm64")
    "riscv64" => Ok("riscv64")
    other =>
      Err(
        "unsupported Debian architecture `" +
        other +
        "` (expected x86_64, aarch64, or riscv64)",
      )
  }
}

///|
fn debian_host_architecture() -> Result[String, String] {
  let result = match process_exec_argv(["uname", "-m"], capture=true) {
    Ok(value) => value
    Err(message) =>
      return Err(
        "could not detect the host architecture with `uname -m`: " + message,
      )
  }
  if result.exit_code != 0 {
    return Err("could not detect the host architecture with `uname -m`")
  }
  debian_architecture(result.stdout)
}

///|
fn debian_version_error(version : String) -> String? {
  if version == "" {
    return Some("--version must not be empty for a Debian package")
  }
  for index in 0..<version.length() {
    let code = version[index].to_int()
    let allowed = (code >= 48 && code <= 57) ||
      (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) ||
      code == 43 ||
      code == 45 ||
      code == 46 ||
      code == 58 ||
      code == 126
    if !allowed {
      return Some(
        "--version contains a character that is not allowed in a Debian version: " +
        version,
      )
    }
  }
  None
}

///|
fn debian_control_single_line(value : String) -> String {
  value.replace_all(old="\r", new=" ").replace_all(old="\n", new=" ")
}

///|
fn debian_control_contents(
  package_name : String,
  version : String,
  architecture : String,
  display_name : String,
  installed_size : Int64,
) -> String {
  let trimmed = debian_control_single_line(display_name).trim()
  let description = if trimmed == "" {
    package_name
  } else {
    trimmed.to_owned()
  }
  "Package: " +
  package_name +
  "\n" +
  "Version: " +
  version +
  "\n" +
  "Architecture: " +
  architecture +
  "\n" +
  "Maintainer: " +
  debian_control_maintainer +
  "\n" +
  "Description: " +
  description +
  "\n" +
  "Section: utils\n" +
  "Priority: optional\n" +
  "Installed-Size: " +
  installed_size.to_string() +
  "\n"
}

///|
fn debian_installed_size(file_sizes : Array[Int64]) -> Int64 {
  let mut total = 0L
  for size in file_sizes {
    total += size
  }
  if total == 0L {
    0L
  } else {
    (total + 1023L) / 1024L
  }
}

///|
fn debian_sorted_paths(paths : Array[String]) -> Array[String] {
  let sorted = paths.copy()
  sorted.sort_by((left, right) => left.lexical_compare(right))
  sorted
}

///|
fn debian_data_entry_paths(package_name : String) -> Array[String] {
  debian_sorted_paths([
    "usr/",
    "usr/bin/",
    "usr/bin/" + package_name,
    "usr/share/",
    "usr/share/applications/",
    "usr/share/applications/" + package_name + ".desktop",
    "usr/share/doc/",
    "usr/share/doc/" + package_name + "/",
    "usr/share/doc/" + package_name + "/moui-package.json",
  ])
}

///|
fn debian_desktop_entry(display_name : String, package_name : String) -> String {
  let trimmed = debian_control_single_line(display_name).trim()
  let name = if trimmed == "" { package_name } else { trimmed.to_owned() }
  "[Desktop Entry]\n" +
  "Type=Application\n" +
  "Name=" +
  name +
  "\n" +
  "Exec=" +
  package_name +
  "\n" +
  "TryExec=" +
  package_name +
  "\n" +
  "Terminal=false\n" +
  "Categories=Utility;\n"
}

///|
fn debian_manifest(
  flow : DesktopFlow,
  options : PackageBuildOptions,
  display_name : String,
  package_name : String,
  archive_name : String,
  sidecar_name : String,
) -> String {
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["platform"] = Json::string("linux")
  fields["outputKind"] = Json::string("debian-package")
  fields["appName"] = Json::string(display_name)
  fields["moonPackage"] = Json::string(flow.package_path)
  fields["version"] = Json::string(options.version)
  fields["buildNumber"] = Json::string(options.build_number)
  fields["executable"] = Json::string(package_name)
  fields["bundleName"] = Json::string(package_name)
  fields["runtimeFiles"] = Json(
    (
      [
        "usr/bin/" + package_name,
        "usr/share/applications/" + package_name + ".desktop",
      ] : Array[String]),
  )
  fields["producedFiles"] = Json(([archive_name, sidecar_name] : Array[String]))
  fields["debPath"] = Json::string(archive_name)
  Json::object(fields).stringify(indent=2) + "\n"
}

///|
fn tar_set_ascii(
  header : FixedArray[Byte],
  offset : Int32,
  text : String,
  width : Int32,
) -> Unit {
  let bytes = @utf8.encode(text[:], bom=false)
  let count = if bytes.length() < width { bytes.length() } else { width }
  for index in 0..<count {
    header[offset + index] = bytes[index]
  }
}

///|
fn tar_octal_field(
  header : FixedArray[Byte],
  offset : Int32,
  width : Int32,
  value : Int64,
) -> Unit {
  let digits = width - 1
  let text = value.to_string(radix=8)
  let padded = if text.length() >= digits {
    text
  } else {
    String::make(digits - text.length(), '0') + text
  }
  tar_set_ascii(header, offset, padded, digits)
  header[offset + digits] = b'\x00'
}

///|
fn tar_split_path(path : String) -> Result[(String, String), String] {
  if path.length() <= 100 {
    return Ok((path, ""))
  }
  let mut split_index = -1
  for index in 0..<path.length() {
    if path[index] == '/' {
      let prefix = path[:index]
      let name = path[index + 1:]
      if prefix.length() <= 155 && name.length() <= 100 {
        split_index = index
      }
    }
  }
  if split_index < 0 {
    return Err(
      "Debian install path is too long for a ustar tar header: " + path,
    )
  }
  Ok((path[split_index + 1:].to_owned(), path[:split_index].to_owned()))
}

///|
fn tar_entry_header(entry : DebTarEntry) -> Result[Bytes, String] {
  let (name, prefix) = match tar_split_path(entry.path) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let header = FixedArray::make(512, b'\x00')
  tar_set_ascii(header, 0, name, 100)
  tar_octal_field(header, 100, 8, entry.mode)
  tar_octal_field(header, 108, 8, 0L)
  tar_octal_field(header, 116, 8, 0L)
  let size = if entry.is_dir { 0L } else { entry.data.length().to_int64() }
  tar_octal_field(header, 124, 12, size)
  tar_octal_field(header, 136, 12, 0L)
  header[156] = if entry.is_dir { b'5' } else { b'0' }
  tar_set_ascii(header, 257, "ustar", 5)
  header[262] = b'\x00'
  tar_set_ascii(header, 263, "00", 2)
  tar_set_ascii(header, 265, "root", 32)
  tar_set_ascii(header, 297, "root", 32)
  if prefix != "" {
    tar_set_ascii(header, 345, prefix, 155)
  }
  for index in 148..<156 {
    header[index] = b' '
  }
  let mut sum = 0
  for index in 0..<512 {
    sum += header[index].to_int()
  }
  tar_set_ascii(header, 148, sum.to_string(radix=8), 6)
  header[154] = b'\x00'
  header[155] = b' '
  Ok(Bytes::from_array(header[:]))
}

///|
fn tar_archive(entries : Array[DebTarEntry]) -> Result[Bytes, String] {
  let sorted = entries.copy()
  sorted.sort_by((left, right) => left.path.lexical_compare(right.path))
  let out = @buffer.Buffer()
  for entry in sorted {
    let header = match tar_entry_header(entry) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
    out.write_bytesview(header[:])
    if !entry.is_dir {
      out.write_bytesview(entry.data[:])
      let padding = (512 - entry.data.length() % 512) % 512
      for _ in 0..<padding {
        out.write_byte(b'\x00')
      }
    }
  }
  let zeros = Bytes::make(1024, b'\x00')
  out.write_bytesview(zeros[:])
  Ok(out.to_bytes())
}

///|
fn tar_gzip(entries : Array[DebTarEntry]) -> Result[Bytes, String] {
  match tar_archive(entries) {
    Ok(bytes) => Ok(@gzip.compress(bytes[:]))
    Err(message) => Err(message)
  }
}

///|
fn ar_header(name : String, size : Int64) -> String {
  name +
  String::make((16 - name.length()).max(0), ' ') +
  "0" +
  String::make(11, ' ') +
  "0" +
  String::make(5, ' ') +
  "0" +
  String::make(5, ' ') +
  "100644" +
  String::make(2, ' ') +
  size.to_string() +
  String::make((10 - size.to_string().length()).max(0), ' ') +
  "`\n"
}

///|
fn ar_archive(members : Array[DebArMember]) -> Bytes {
  let out = @buffer.Buffer()
  let magic = @utf8.encode("!<arch>\n"[:], bom=false)
  out.write_bytesview(magic[:])
  for item in members {
    let header = @utf8.encode(
      ar_header(item.name, item.data.length().to_int64())[:],
      bom=false,
    )
    out.write_bytesview(header[:])
    out.write_bytesview(item.data[:])
    if item.data.length() % 2 == 1 {
      out.write_byte(b'\n')
    }
  }
  out.to_bytes()
}

///|
fn debian_archive_bytes(
  artifact : Bytes,
  package_name : String,
  display_name : String,
  version : String,
  architecture : String,
  manifest : String,
) -> Result[Bytes, String] {
  let desktop = debian_desktop_entry(display_name, package_name)
  let desktop_bytes = @utf8.encode(desktop[:], bom=false)
  let manifest_bytes = @utf8.encode(manifest[:], bom=false)
  let installed_size = debian_installed_size([
    artifact.length().to_int64(),
    desktop_bytes.length().to_int64(),
    manifest_bytes.length().to_int64(),
  ])
  let control = debian_control_contents(
    package_name, version, architecture, display_name, installed_size,
  )
  let control_tar = match
    tar_gzip([
      {
        path: "control",
        mode: 0o644L,
        is_dir: false,
        data: @utf8.encode(control[:], bom=false),
      },
    ]) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let data_entries : Array[DebTarEntry] = []
  for path in debian_data_entry_paths(package_name) {
    if path.has_suffix("/") {
      data_entries.push({ path, mode: 0o755L, is_dir: true, data: b"", })
    } else if path == "usr/bin/" + package_name {
      data_entries.push({ path, mode: 0o755L, is_dir: false, data: artifact, })
    } else if path == "usr/share/applications/" + package_name + ".desktop" {
      data_entries.push({
        path,
        mode: 0o644L,
        is_dir: false,
        data: desktop_bytes,
      })
    } else {
      data_entries.push({
        path,
        mode: 0o644L,
        is_dir: false,
        data: manifest_bytes,
      })
    }
  }
  let data_tar = match tar_gzip(data_entries) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  Ok(
    ar_archive([
      { name: "debian-binary", data: @utf8.encode("2.0\n"[:], bom=false), },
      { name: "control.tar.gz", data: control_tar, },
      { name: "data.tar.gz", data: data_tar, },
    ]),
  )
}

///|
fn debian_deb_outcome(
  display_name : String,
  bundle_name : String,
  deb_path : String,
  manifest_path : String,
  install_paths : Array[String],
  validator_note : String,
  json : Bool,
) -> CliOutcome {
  if json {
    let fields : Map[String, Json] = Map([])
    fields["schemaVersion"] = Json::number(1.0)
    fields["ok"] = Json::boolean(true)
    fields["command"] = Json::string("package")
    fields["platform"] = Json::string("linux")
    fields["format"] = Json::string("deb")
    fields["app"] = Json::string(display_name)
    fields["bundleName"] = Json::string(bundle_name)
    fields["output"] = Json::string(deb_path)
    fields["manifest"] = Json::string(manifest_path)
    fields["installFiles"] = Json(install_paths)
    fields["validation"] = Json::string(validator_note)
    stdout_outcome(Json::object(fields).stringify(indent=2) + "\n")
  } else {
    let mut text = "[package] linux app=" + display_name + " (format=deb)\n"
    text += "  output: " + deb_path + "\n"
    text += "  manifest: " + manifest_path + "\n"
    text += "  " + validator_note + "\n"
    stdout_outcome(text)
  }
}

///|
fn debian_dry_run_outcome(
  display_name : String,
  bundle_name : String,
  package_name : String,
  version : String,
  architecture : String,
  deb_path : String,
  manifest_path : String,
  install_paths : Array[String],
  control : String,
  json : Bool,
) -> CliOutcome {
  if json {
    let fields : Map[String, Json] = Map([])
    fields["schemaVersion"] = Json::number(1.0)
    fields["ok"] = Json::boolean(true)
    fields["command"] = Json::string("package")
    fields["platform"] = Json::string("linux")
    fields["format"] = Json::string("deb")
    fields["dryRun"] = Json::boolean(true)
    fields["app"] = Json::string(display_name)
    fields["bundleName"] = Json::string(bundle_name)
    fields["output"] = Json::string(deb_path)
    fields["manifest"] = Json::string(manifest_path)
    fields["files"] = Json(([deb_path, manifest_path] : Array[String]))
    fields["archiveMembers"] = Json(
      (["debian-binary", "control.tar.gz", "data.tar.gz"] : Array[String]),
    )
    fields["installFiles"] = Json(install_paths)
    fields["control"] = Json::string(control)
    stdout_outcome(Json::object(fields).stringify(indent=2) + "\n")
  } else {
    let mut text = "[package] linux app=" +
      display_name +
      " (dry-run, format=deb)\n"
    text += "  output: " + deb_path + "\n"
    text += "  manifest: " + manifest_path + "\n"
    text += "  archive: debian-binary, control.tar.gz, data.tar.gz\n"
    text += "  control: Package=" +
      package_name +
      ", Version=" +
      version +
      ", Architecture=" +
      architecture +
      ", Section=utils, Priority=optional, Installed-Size=computed from staged files\n"
    text += "  install: " + install_paths.join(", ") + "\n"
    stdout_outcome(text)
  }
}

///|
fn package_linux_deb(
  flow : DesktopFlow,
  options : PackageBuildOptions,
  name : String,
  dist_root : String,
  artifact : String,
  json : Bool,
) -> CliOutcome {
  let package_name = debian_package_name(name)
  match debian_version_error(options.version) {
    Some(message) => return failed_outcome(message, json, package_build_usage())
    None => ()
  }
  let architecture = match debian_host_architecture() {
    Ok(value) => value
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let archive_name = package_name +
    "_" +
    options.version +
    "_" +
    architecture +
    ".deb"
  let deb_path = join_path(dist_root, archive_name)
  let sidecar_name = archive_name + ".moui-package.json"
  let manifest_path = join_path(dist_root, sidecar_name)
  let install_paths = [
    "/usr/bin/" + package_name,
    "/usr/share/applications/" + package_name + ".desktop",
    "/usr/share/doc/" + package_name + "/moui-package.json",
  ]
  if options.dry_run {
    let control = debian_control_contents(
      package_name,
      options.version,
      architecture,
      name,
      0L,
    )
    return debian_dry_run_outcome(
      name,
      package_name,
      package_name,
      options.version,
      architecture,
      deb_path,
      manifest_path,
      install_paths,
      control,
      json,
    )
  }
  if !path_is_file(artifact) {
    return failed_outcome(
      "build artifact not found: " + artifact,
      json,
      package_build_usage(),
    )
  }
  let artifact_bytes = @fs.read_file_to_bytes(artifact) catch {
    _ =>
      return failed_outcome(
        "could not read the build artifact for Debian packaging: " + artifact,
        json,
        package_build_usage(),
      )
  }
  let manifest = debian_manifest(
    flow, options, name, package_name, archive_name, sidecar_name,
  )
  let archive = match
    debian_archive_bytes(
      artifact_bytes,
      package_name,
      name,
      options.version,
      architecture,
      manifest,
    ) {
    Ok(value) => value
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  match mkdir_p(dist_root) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  remove_tree(deb_path)
  remove_tree(manifest_path)
  @fs.write_bytes_to_file(deb_path, archive) catch {
    _ =>
      return failed_outcome(
        "could not write Debian package: " + deb_path,
        json,
        package_build_usage(),
      )
  }
  @fs.write_bytes_to_file(manifest_path, @utf8.encode(manifest[:], bom=false)) catch {
    _ => {
      remove_tree(deb_path)
      return failed_outcome(
        "could not write the Debian package manifest: " + manifest_path,
        json,
        package_build_usage(),
      )
    }
  }
  let note = validate_package_manifest(manifest_path, "linux", flow.build_base)
  if manifest_validation_failed(note) {
    remove_tree(deb_path)
    remove_tree(manifest_path)
    return failed_outcome(note, json, package_build_usage())
  }
  debian_deb_outcome(
    name, package_name, deb_path, manifest_path, install_paths, note, json,
  )
}
