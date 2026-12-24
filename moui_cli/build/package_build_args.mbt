///|
/// Command-line parser, options, usage, and route decision for positional
/// `moui package <platform> <app>` invocation.
pub(all) struct ParsedPackageBuild {
  help : Bool
  json : Bool
  platform : String
  app : String
  options : PackageBuildOptions
}

///|
pub(all) struct PackageBuildOptions {
  output_dir : String?
  name : String?
  version : String
  build_number : String
  bundle_id : String?
  icon : String?
  signing_identity : String?
  notary_profile : String?
  notarize : Bool
  renderer : String
  release : Bool
  allow_cross : Bool
  no_build : Bool
  dry_run : Bool
  linux_format : String
}

///|
pub fn package_build_usage() -> String {
  (
    #|Usage: moui package <platform> <app> [options]
    #|
    #|Produce a distributable artifact for a desktop or web target:
    #|windows -> portable folder with run.cmd, macos -> .app bundle,
    #|linux -> native bundle with run.sh and .desktop (or a .deb archive),
    #|web -> static web bundle.
    #|
    #|Arguments:
    #|  platform     Target platform: macos, windows, linux, or web.
    #|  app          Project directory holding the entrypoint packages (or
    #|               the entrypoint package itself).
    #|
    #|Options:
    #|  --output DIR        Distribution root. Defaults to dist/<platform>.
    #|  --name NAME         App display/bundle name. Defaults to
    #|                      moui.project.json.title, then id.
    #|  --version VERSION   Version recorded in the manifest. Defaults to 0.1.0.
    #|  --build-number N    Build number recorded in the manifest. Defaults to 1.
    #|  --bundle-id ID      macOS bundle identifier. Defaults to the project
    #|                      bundle id, then dev.wzzc.moui.app.
    #|  --icon PATH         macOS .icns icon copied into Contents/Resources.
    #|  --signing-identity ID
    #|                      Sign the macOS .app with this codesign identity and
    #|                      verify the hardened-runtime, timestamped signature.
    #|  --notarize          Submit the signed macOS .app to the Apple notary
    #|                      service and wait for an accepted result.
    #|  --notary-profile NAME
    #|                      Keychain profile for `xcrun notarytool`; required
    #|                      with --notarize.
    #|  --renderer NAME     Desktop/web renderer: auto / skia / wgpu
    #|                      diagnostic / sun opt-in. Resolution:
    #|                      --renderer > MOUI_RENDERER >
    #|                      moui.project.json.renderer > auto.
    #|  --release           Build a release artifact (default).
    #|  --debug             Build a debug artifact for package inspection.
    #|  --allow-cross       Skip the host/target guard (advanced).
    #|  --no-build          Package the existing build output without rebuilding.
    #|  --linux-format FORMAT
    #|                      Linux output: bundle (default) or deb. The deb
    #|                      archive is written to
    #|                      dist/linux/<name>_<version>_<arch>.deb with a
    #|                      moui-package.json sidecar; only the selected
    #|                      format is written.
    #|  --dry-run           Print the planned layout and manifest without writing.
    #|  --json              Emit machine-readable output.
    #|  -h, --help          Show this help.
    #|
    #|Legacy planner mode (without <platform> <app>):
    #|  moui package [options] plans artifacts from moui.project.json.
    #|  Use --project-root/--platform/--manifest/--output/--build to plan.
  )
}

///|
/// Route to the real packager when the first positional argument names a
/// supported platform; otherwise the legacy release planner runs.
pub fn package_build_requested(args : Array[String]) -> Bool {
  if args.contains("-h") || args.contains("--help") {
    return true
  }
  match args.get(0) {
    Some(first) =>
      !first.has_prefix("-") &&
      (
        desktop_platform_supported(first) ||
        first == "android" ||
        first == "ios" ||
        first == "harmonyos"
      )
    None => false
  }
}

///|
pub fn parse_package_build_args(
  args : Array[String],
  cwd : String,
) -> Result[ParsedPackageBuild, String] {
  let help = Ref(false)
  let json = Ref(false)
  let output_dir : Ref[String?] = Ref(None)
  let name : Ref[String?] = Ref(None)
  let version : Ref[String?] = Ref(None)
  let build_number : Ref[String?] = Ref(None)
  let bundle_id : Ref[String?] = Ref(None)
  let icon : Ref[String?] = Ref(None)
  let signing_identity : Ref[String?] = Ref(None)
  let notary_profile : Ref[String?] = Ref(None)
  let notarize = Ref(false)
  let renderer : Ref[String?] = Ref(None)
  let no_build = Ref(false)
  let dry_run = Ref(false)
  let release = Ref(true)
  let allow_cross = Ref(false)
  let linux_format : Ref[String?] = Ref(None)
  let positional : Array[String] = []
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    let (flag, inline) = option_parts(argument)
    match flag {
      "--json" =>
        match flag_without_value(inline, flag) {
          Ok(_) => json.val = true
          Err(message) => return Err(message)
        }
      "-h" | "--help" =>
        match flag_without_value(inline, flag) {
          Ok(_) => help.val = true
          Err(message) => return Err(message)
        }
      "--no-build" | "--dry-run" =>
        match flag_without_value(inline, flag) {
          Ok(_) =>
            match flag {
              "--no-build" => no_build.val = true
              "--dry-run" => dry_run.val = true
              _ => ()
            }
          Err(message) => return Err(message)
        }
      "--notarize" =>
        match flag_without_value(inline, flag) {
          Ok(_) => notarize.val = true
          Err(message) => return Err(message)
        }
      "--release" | "--debug" =>
        match flag_without_value(inline, flag) {
          Ok(_) =>
            match flag {
              "--release" => release.val = true
              "--debug" => release.val = false
              _ => ()
            }
          Err(message) => return Err(message)
        }
      "--allow-cross" =>
        match flag_without_value(inline, flag) {
          Ok(_) => allow_cross.val = true
          Err(message) => return Err(message)
        }
      "--output"
      | "--name"
      | "--version"
      | "--build-number"
      | "--bundle-id"
      | "--icon"
      | "--signing-identity"
      | "--notary-profile"
      | "--renderer"
      | "--linux-format" =>
        match option_value(args, index, inline, flag) {
          Ok((value, next)) => {
            match flag {
              "--output" => output_dir.val = Some(value)
              "--name" => name.val = Some(value)
              "--version" => version.val = Some(value)
              "--build-number" => build_number.val = Some(value)
              "--bundle-id" => bundle_id.val = Some(value)
              "--icon" => icon.val = Some(make_absolute(value, cwd))
              "--signing-identity" => signing_identity.val = Some(value)
              "--notary-profile" => notary_profile.val = Some(value)
              "--renderer" => renderer.val = Some(value)
              "--linux-format" =>
                match linux_format.val {
                  Some(_) =>
                    return Err("duplicate option for moui package: " + flag)
                  None => {
                    let normalized = value.trim().to_owned()
                    if normalized != "bundle" && normalized != "deb" {
                      return Err(
                        "unsupported --linux-format: " +
                        value +
                        " (expected bundle or deb)",
                      )
                    }
                    linux_format.val = Some(normalized)
                  }
                }
              _ => ()
            }
            index = next
            continue
          }
          Err(message) => return Err(message)
        }
      _ if argument.has_prefix("-") =>
        return Err("unknown option for moui package: " + flag)
      _ => positional.push(argument)
    }
    index += 1
  }
  if help.val {
    return Ok({
      help: true,
      json: json.val,
      platform: "",
      app: "",
      options: {
        output_dir: None,
        name: None,
        version: "0.1.0",
        build_number: "1",
        bundle_id: None,
        icon: None,
        signing_identity: None,
        notary_profile: None,
        notarize: false,
        renderer: "auto",
        release: true,
        allow_cross: false,
        no_build: false,
        dry_run: false,
        linux_format: "bundle",
      },
    })
  }
  if positional.length() < 2 {
    return Err("usage: moui package <platform> <app> [options]")
  }
  if positional.length() > 2 {
    return Err("moui package accepts exactly two positional arguments")
  }
  let platform = positional[0]
  let app = positional[1]
  if platform == "android" || platform == "ios" || platform == "harmonyos" {
    return Err(
      "mobile artifacts are produced by `moui build " +
      platform +
      "` and verified with `moui verify`; moui package supports macos, windows, linux, and web",
    )
  }
  if !desktop_platform_supported(platform) {
    return Err(
      "unsupported platform for moui package: " +
      platform +
      " (expected macos, windows, linux, or web)",
    )
  }
  let signing_identity = match signing_identity.val {
    Some(value) if value.trim().to_owned() != "" => Some(value)
    Some(_) => return Err("--signing-identity must not be empty")
    None => None
  }
  let notary_profile = match notary_profile.val {
    Some(value) if value.trim().to_owned() != "" => Some(value)
    Some(_) => return Err("--notary-profile must not be empty")
    None => None
  }
  if notarize.val && platform != "macos" {
    return Err("--notarize is supported only by moui package macos")
  }
  if linux_format.val is Some(_) && platform != "linux" {
    return Err("--linux-format is supported only by moui package linux")
  }
  if signing_identity is Some(_) && platform != "macos" {
    return Err("--signing-identity is supported only by moui package macos")
  }
  if notarize.val {
    if signing_identity is None {
      return Err("--notarize requires --signing-identity ID")
    }
    if notary_profile is None {
      return Err("--notarize requires --notary-profile NAME")
    }
  } else if notary_profile is Some(_) {
    return Err("--notary-profile requires --notarize")
  }
  let name = match name.val {
    Some(value) =>
      if value.trim().to_owned() != "" {
        Some(value.trim().to_owned())
      } else {
        return Err("--name must not be empty")
      }
    None => None
  }
  Ok({
    help: false,
    json: json.val,
    platform,
    app,
    options: {
      output_dir: output_dir.val,
      name,
      version: version.val.unwrap_or("0.1.0"),
      build_number: build_number.val.unwrap_or("1"),
      bundle_id: bundle_id.val,
      icon: icon.val,
      signing_identity,
      notary_profile,
      notarize: notarize.val,
      renderer: renderer.val.unwrap_or("auto"),
      release: release.val,
      allow_cross: allow_cross.val,
      no_build: no_build.val,
      dry_run: dry_run.val,
      linux_format: linux_format.val.unwrap_or("bundle"),
    },
  })
}
