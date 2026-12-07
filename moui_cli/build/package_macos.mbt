///|
pub fn package_macos_bundle(
  flow : DesktopFlow,
  options : PackageBuildOptions,
  name : String,
  dist_root : String,
  artifact : String,
  json : Bool,
) -> CliOutcome {
  let project_manifest = match read_project_manifest(flow.app_root) {
    Ok(value) => Some(value)
    Err(_) => None
  }
  let bundle_id = match options.bundle_id {
    Some(value) => value
    None =>
      match project_manifest {
        Some(manifest) =>
          match manifest.bundle_id {
            Some(value) => value
            None => "dev.wzzc.moui.app"
          }
        None => "dev.wzzc.moui.app"
      }
  }
  let bundle_dir = join_path(dist_root, name + ".app")
  let macos_dir = join_path(bundle_dir, "Contents/MacOS")
  let resources_dir = join_path(bundle_dir, "Contents/Resources")
  let executable = base_name(artifact)
  let executable = if executable.has_suffix(".exe") {
    executable[:executable.length() - 4].to_owned()
  } else {
    executable
  }
  let manifest_path = join_path(resources_dir, "moui-package.json")
  if options.dry_run {
    let mut text = "[package] macos app=" + name + " (dry-run)\n"
    text += "  output: " + bundle_dir + "\n"
    text += "  files: Contents/MacOS/" +
      executable +
      ", Contents/Resources/moui-package.json\n"
    match options.signing_identity {
      Some(identity) =>
        text += "  signing: identity=" +
          identity +
          ", codesign --options runtime --timestamp, verify --deep --strict, display\n"
      None => text += "  signing: unsigned\n"
    }
    if options.notarize {
      text += "  notarization: profile=" +
        options.notary_profile.unwrap_or("") +
        ", xcrun notarytool submit --wait, stapler staple + validate\n"
    } else {
      text += "  notarization: not-requested\n"
    }
    return stdout_outcome(text)
  }
  if !path_is_file(artifact) {
    return failed_outcome(
      "build artifact not found: " + artifact,
      json,
      package_build_usage(),
    )
  }
  match macos_package_signing_preflight(options) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  remove_tree(bundle_dir)
  match mkdir_p(macos_dir) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  match mkdir_p(resources_dir) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let icon_name = match options.icon {
    Some(path) =>
      if path_is_file(path) {
        let file_name = base_name(path)
        match copy_file(path, join_path(resources_dir, file_name)) {
          Ok(_) => Some(file_name)
          Err(message) =>
            return failed_outcome(message, json, package_build_usage())
        }
      } else {
        return failed_outcome(
          "macOS icon not found: " + path,
          json,
          package_build_usage(),
        )
      }
    None => None
  }
  let binary_path = join_path(macos_dir, executable)
  match copy_file(artifact, binary_path) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  match make_executable(binary_path) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, json, package_build_usage())
  }
  let icon_entry = match icon_name {
    Some(value) =>
      "  <key>CFBundleIconFile</key>\n  <string>" +
      @plan.macos_plist_xml_escape(value) +
      "</string>\n"
    None => ""
  }
  let association_plist = match project_manifest {
    Some(manifest) =>
      @plan.macos_plist_document_types(manifest) +
      @plan.macos_plist_url_types(manifest)
    None => ""
  }
  let executable_plist = @plan.macos_plist_xml_escape(executable)
  let bundle_id_plist = @plan.macos_plist_xml_escape(bundle_id)
  let name_plist = @plan.macos_plist_xml_escape(name)
  let version_plist = @plan.macos_plist_xml_escape(options.version)
  let build_number_plist = @plan.macos_plist_xml_escape(options.build_number)
  let plist = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
    "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n" +
    "<plist version=\"1.0\">\n<dict>\n" +
    "  <key>CFBundleExecutable</key>\n  <string>" +
    executable_plist +
    "</string>\n" +
    "  <key>CFBundleIdentifier</key>\n  <string>" +
    bundle_id_plist +
    "</string>\n" +
    "  <key>CFBundleName</key>\n  <string>" +
    name_plist +
    "</string>\n" +
    "  <key>CFBundlePackageType</key>\n  <string>APPL</string>\n" +
    icon_entry +
    "  <key>CFBundleShortVersionString</key>\n  <string>" +
    version_plist +
    "</string>\n" +
    "  <key>CFBundleVersion</key>\n  <string>" +
    build_number_plist +
    "</string>\n" +
    "  <key>LSMinimumSystemVersion</key>\n  <string>12.0</string>\n" +
    "  <key>NSHighResolutionCapable</key>\n  <true/>\n" +
    association_plist +
    "</dict>\n</plist>\n"
  @fs.write_bytes_to_file(
    join_path(bundle_dir, "Contents/Info.plist"),
    @utf8.encode(plist[:], bom=false),
  ) catch {
    _ =>
      return failed_outcome(
        "could not write Info.plist",
        json,
        package_build_usage(),
      )
  }
  @fs.write_bytes_to_file(
    join_path(bundle_dir, "Contents/PkgInfo"),
    @utf8.encode("APPL????", bom=false),
  ) catch {
    _ =>
      return failed_outcome(
        "could not write PkgInfo",
        json,
        package_build_usage(),
      )
  }
  let runtime_files = ["PkgInfo"]
  match icon_name {
    Some(value) => runtime_files.push(value)
    None => ()
  }
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["platform"] = Json::string("macos")
  fields["outputKind"] = Json::string("app-bundle")
  fields["appName"] = Json::string(name)
  fields["moonPackage"] = Json::string(flow.package_path)
  fields["bundleIdentifier"] = Json::string(bundle_id)
  fields["version"] = Json::string(options.version)
  fields["buildNumber"] = Json::string(options.build_number)
  fields["executable"] = Json::string(executable)
  fields["bundleName"] = Json::string(name + ".app")
  fields["runtimeFiles"] = Json(runtime_files)
  fields["signing"] = macos_signing_manifest_state(options)
  fields["notarization"] = macos_notarization_manifest_state(options)
  let manifest = Json::object(fields).stringify(indent=2) + "\n"
  @fs.write_bytes_to_file(manifest_path, @utf8.encode(manifest[:], bom=false)) catch {
    _ =>
      return failed_outcome(
        "could not write moui-package.json",
        json,
        package_build_usage(),
      )
  }
  let note = validate_package_manifest(manifest_path, "macos", flow.build_base)
  let hardened = options.signing_identity is Some(_) || options.notarize
  if hardened && note.has_prefix("manifest validation failed") {
    remove_tree(bundle_dir)
    return failed_outcome(
      "signed/notarized macOS package manifest was invalid: " + note,
      json,
      package_build_usage(),
    )
  }
  // codesign seals the manifest into the app bundle. To keep the final bundle
  // truthful after notarization, its terminal state is written before signing;
  // every signing, verification, submission, or stapling failure deletes the
  // whole bundle so the CLI can never report success for an incomplete state.
  match options.signing_identity {
    Some(identity) =>
      match macos_sign_and_verify_app(bundle_dir, identity) {
        Ok(_) => ()
        Err(message) => {
          remove_tree(bundle_dir)
          return failed_outcome(message, json, package_build_usage())
        }
      }
    None => ()
  }
  let submission_id = if options.notarize {
    let profile = options.notary_profile.unwrap_or("")
    let archive = join_path(dist_root, name + ".notary.zip")
    match macos_notarize_and_staple(bundle_dir, archive, profile) {
      Ok(value) => Some(value)
      Err(message) => {
        remove_tree(bundle_dir)
        return failed_outcome(
          "macOS notarization failed closed: " +
          message +
          "; the package was not reported as notarized and was removed",
          json,
          package_build_usage(),
        )
      }
    }
  } else {
    None
  }
  let signing_status = if options.signing_identity is Some(_) {
    "signed"
  } else {
    "unsigned"
  }
  let notarization_status = if options.notarize {
    "notarized"
  } else {
    "not-requested"
  }
  package_build_outcome(
    "macos",
    name,
    bundle_dir,
    note,
    json,
    signing=signing_status,
    notarization=notarization_status,
    notarization_submission_id=submission_id,
  )
}
