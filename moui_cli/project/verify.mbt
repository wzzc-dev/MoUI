// `moui verify` command — verify embedded-runtime app evidence.
// It generates the canonical `verify-manifest.json`.

///|
pub(all) struct ParsedVerify {
  help : Bool
  json : Bool
  platform : String
  options : VerifyOptions?
}

///|
pub(all) struct VerifyOptions {
  device : String?
  build_dir : String?
  output_path : String?
  require_passed : Bool
}

///|
/// Canonical producer of `verify-manifest.json`.
let verify_manifest_generated_by_canonical : String = "moui_cli"

///|
pub fn verify_usage() -> String {
  (
    #|Usage: moui verify <platform> <app> [options]
    #|
    #|Verify app runtime evidence for the embedded-runtime path.
    #|Build artifacts must exist under artifacts/<platform>/<app>.<ext> and the
    #|device must be connected. The command writes `verify-manifest.json`.
    #|This command covers embedded-runtime platforms only. Desktop and web
    #|projects stop at `moui agent inspect`, `moui agent drive`,
    #|`moui agent validate`, and packaged artifacts; no desktop/web runtime
    #|verifier is implied here.
    #|iOS simulator UDIDs use `simctl`; physical iPhone/iPad UDIDs use the
    #|machine-readable `devicectl` path. An offline/unavailable physical device
    #|produces a blocked, failed observation set; simulator evidence never
    #|satisfies the physical-device boundary.
    #|
    #|Arguments:
    #|  platform     Target platform: android, ios, or harmonyos.
    #|  app          Application id (matches moui.mobile.json `id`).
    #|
    #|Options:
    #|  --device ID             Target device id. Defaults to the first online
    #|                          physical device, else the first online simulator
    #|                          or emulator.
    #|  --build-dir PATH        Build artifact directory. Defaults to
    #|                          `artifacts/<platform>`.
    #|  --output PATH           Manifest output path. Defaults to
    #|                          `artifacts/<platform>/<app>/verify-manifest.json`.
    #|  --require-passed        Exit non-zero when any observation fails.
    #|  --json                  Emit machine-readable output.
    #|  -h, --help              Show this help.
  )
}

///|
pub fn parse_verify_args(
  args : Array[String],
  cwd : String,
  host : @plan.HostPlatform,
) -> Result[ParsedVerify, String] {
  let _ = cwd
  let _ = host
  let help = Ref(false)
  let json = Ref(false)
  let positional : Array[String] = []
  let device : Ref[String?] = Ref(None)
  let build_dir : Ref[String?] = Ref(None)
  let output_path : Ref[String?] = Ref(None)
  let require_passed = Ref(false)
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    let (name, inline) = option_parts(argument)
    match name {
      "--json" =>
        match flag_without_value(inline, name) {
          Ok(_) => json.val = true
          Err(message) => return Err(message)
        }
      "-h" | "--help" =>
        match flag_without_value(inline, name) {
          Ok(_) => help.val = true
          Err(message) => return Err(message)
        }
      "--require-passed" =>
        match flag_without_value(inline, name) {
          Ok(_) => require_passed.val = true
          Err(message) => return Err(message)
        }
      "--device" | "--build-dir" | "--output" =>
        match option_value(args, index, inline, name) {
          Ok((value, next)) => {
            match name {
              "--device" => device.val = Some(value)
              "--build-dir" => build_dir.val = Some(value)
              "--output" => output_path.val = Some(value)
              _ => ()
            }
            index = next
            continue
          }
          Err(message) => return Err(message)
        }
      _ if argument.has_prefix("-") =>
        return Err("unknown option for moui verify: " + name)
      _ => positional.push(argument)
    }
    index += 1
  }
  if help.val {
    return Ok({ help: true, json: json.val, platform: "", options: None, })
  }
  if positional.length() != 2 {
    return Err("usage: moui verify <platform> <app> [options]")
  }
  let platform = positional[0]
  match platform {
    "android" | "ios" | "harmonyos" => ()
    "linux" | "macos" | "windows" | "web" =>
      return Err(
        "moui verify does not cover desktop/web runtime verification for '" +
        platform +
        "'; desktop/web acceptance stops at `moui agent inspect`, " +
        "`moui agent drive`, `moui agent validate`, and packaged artifacts",
      )
    _ => return Err("unsupported platform for moui verify: " + platform)
  }
  Ok({
    help: false,
    json: json.val,
    platform,
    options: Some({
      device: device.val,
      build_dir: build_dir.val,
      output_path: output_path.val,
      require_passed: require_passed.val,
    }),
  })
}

///|
/// Locate the build artifact for the given platform/app. Mirrors the
/// `find_build_artifact` layout used by `moui run`.
pub fn find_verify_artifact(
  platform : String,
  build_dir : String,
  app_id : String,
) -> String {
  match platform {
    "android" => join_path(build_dir, app_id + ".apk")
    "ios" => join_path(build_dir, app_id + ".app")
    "harmonyos" => join_path(build_dir, app_id + ".hap")
    _ => ""
  }
}

///|
/// Read the mobile build provenance written next to the artifact. A missing
/// or unreadable manifest is reported as unknown; callers must not turn that
/// into `fallbackSkia=false`.
pub fn read_build_provenance(
  build_dir : String,
  app_id : String,
) -> (Bool?, String) {
  let path = join_path(join_path(build_dir, app_id), "build-manifest.json")
  if !path_is_file(path) {
    return (None, "unknown")
  }
  let text = @fs.read_file_to_string(path) catch {
    _ => return (None, "unknown")
  }
  let parsed = @json.parse(text) catch { _ => return (None, "unknown") }
  let fields = match parsed {
    Object(fields) => fields
    _ => return (None, "unknown")
  }
  let fallback = match fields.get("fallbackSkia") {
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => None
  }
  (fallback, "build-manifest")
}

///|
/// Render the canonical window-hosted verify manifest as JSON.
pub fn verify_manifest_to_json(
  platform : String,
  app_id : String,
  artifact : String,
  status : String,
  probe : ProbeResult,
  fallback_skia : Bool?,
  provenance : String,
  device? : Device,
) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["schemaVersion"] = Json::number(1.0)
  fields["mode"] = Json::string("window-hosted-runtime-verify")
  fields["generatedBy"] = Json::string(verify_manifest_generated_by_canonical)
  fields["platform"] = Json::string(platform)
  fields["app"] = Json::string(app_id)
  fields["status"] = Json::string(status)
  let build_fields : Map[String, Json] = Map([])
  build_fields["provenance"] = Json::string(provenance)
  build_fields["fallbackSkia"] = match fallback_skia {
    Some(value) => Json::boolean(value)
    None => Json::null()
  }
  build_fields["artifact"] = Json::string(artifact)
  build_fields["command"] = Json::string(
    "moui_cli verify " + platform + " " + app_id,
  )
  fields["build"] = Json::object(build_fields)
  let device_fields : Map[String, Json] = Map([])
  let device_kind = match device {
    Some(value) => value.kind
    None => "unknown"
  }
  let device_id = match device {
    Some(value) => value.id
    None => "unknown"
  }
  let device_name = match device {
    Some(value) => value.name
    None => "unknown"
  }
  let device_state = match device {
    Some(value) => value.state
    None => "unknown"
  }
  let device_os = match device {
    Some(value) => value.os_version
    None => "unknown"
  }
  let device_model = match device {
    Some(value) => value.model
    None => "unknown"
  }
  let device_serial = match device {
    Some(value) => value.serial
    None => "unknown"
  }
  let device_transport = match device {
    Some(value) => value.transport
    None => "unknown"
  }
  let device_discovery = match device {
    Some(value) => value.discovery
    None => "unknown"
  }
  device_fields["id"] = Json::string(device_id)
  device_fields["name"] = Json::string(device_name)
  device_fields["state"] = Json::string(device_state)
  device_fields["kind"] = Json::string(device_kind)
  device_fields["osVersion"] = Json::string(device_os)
  device_fields["model"] = Json::string(device_model)
  device_fields["serial"] = Json::string(device_serial)
  device_fields["transport"] = Json::string(device_transport)
  device_fields["discovery"] = Json::string(device_discovery)
  fields["device"] = Json::object(device_fields)
  // Observations map directly from the probe result.
  let observations : Array[Json] = []
  for obs in probe.observations {
    let obs_fields : Map[String, Json] = Map([])
    obs_fields["kind"] = Json::string(obs.kind)
    obs_fields["name"] = Json::string(obs.name)
    obs_fields["value"] = Json::string(obs.value)
    obs_fields["passed"] = Json::boolean(obs.passed)
    observations.push(Json::object(obs_fields))
  }
  fields["observations"] = Json::array(observations)
  let first_frame_markers : Array[Json] = []
  let mut first_frame_passed = false
  for obs in probe.observations {
    if probe.ok &&
      obs.kind == "stability" &&
      obs.name == "first_frame" &&
      obs.passed {
      first_frame_markers.push(
        Json::string("stability:first_frame=" + obs.value),
      )
      first_frame_passed = true
    }
  }
  let physical_status = match device {
    Some(value) =>
      if value.kind == "physical" {
        if !device_is_online(value) {
          "blocked"
        } else {
          // The runtime probe can observe first-frame markers, but it does not
          // assert the presenter or surface route. Keep the physical-device
          // evidence boundary unverified so a first-frame-only probe is never
          // promoted into a full physical-device pass.
          "unverified"
        }
      } else {
        "unverified"
      }
    None => "unverified"
  }
  let runtime_probe_status = if probe.ok { "passed" } else { "failed" }
  let physical_first_frame_runtime_observed = match device {
    Some(value) =>
      value.kind == "physical" &&
      device_is_online(value) &&
      probe.ok &&
      first_frame_passed
    None => false
  }
  let physical_reason = match device {
    Some(value) =>
      if value.kind != "physical" {
        "selected device kind=" +
        value.kind +
        "; simulator/emulator evidence does not satisfy physical-device evidence"
      } else if !device_is_online(value) {
        "selected physical device state=" +
        value.state +
        "; the transport is not online, so no runtime claim is made"
      } else if probe.ok && first_frame_passed {
        "physical-device runtime probe observed a passed first-frame marker; presenter/surface routes are not asserted by this manifest, so physical-device evidence remains unverified"
      } else if probe.ok {
        "physical-device probe reported success but no passed first-frame marker; no runtime claim is made"
      } else {
        "physical device is online but the probe did not pass; no runtime claim is made"
      }
    None => "no device was selected; physical-device evidence is unverified"
  }
  let physical_fields : Map[String, Json] = Map([])
  physical_fields["status"] = Json::string(physical_status)
  physical_fields["runtimeProbeStatus"] = Json::string(runtime_probe_status)
  physical_fields["deviceKind"] = Json::string(device_kind)
  physical_fields["deviceIdentity"] = match device {
    Some(value) =>
      Json::object({
        "id": Json::string(value.id),
        "name": Json::string(value.name),
        "model": Json::string(value.model),
        "serial": Json::string(value.serial),
        "state": Json::string(value.state),
      })
    None => Json::null()
  }
  physical_fields["os"] = Json::string(device_os)
  physical_fields["transport"] = Json::string(device_transport)
  physical_fields["firstFrameMarkers"] = Json::array(first_frame_markers)
  physical_fields["reason"] = Json::string(physical_reason)
  physical_fields["presenterRoute"] = Json::string("unverified")
  physical_fields["surfaceRoute"] = Json::string("unverified")
  physical_fields["artifact"] = Json::string(artifact)
  physical_fields["runProvenance"] = Json::string(provenance)
  let probe_command = match device {
    Some(value) =>
      if platform == "ios" && value.kind == "physical" {
        "xcrun devicectl device process launch --device " +
        value.id +
        " --terminate-existing --console --timeout 30 " +
        app_id
      } else if platform == "ios" {
        "xcrun simctl launch " +
        value.id +
        " " +
        app_id +
        "; log show --last 30s --predicate 'process == \"" +
        app_id +
        "\"' --info --debug"
      } else if platform == "android" {
        "adb -s " +
        value.id +
        " shell am start -W -n " +
        app_id +
        "/" +
        android_window_hosted_activity +
        "; adb -s " +
        value.id +
        " logcat -d -v brief MoUI:V *:S"
      } else if platform == "harmonyos" {
        "hdc -t " +
        value.id +
        " shell aa start -a EntryAbility -b " +
        app_id +
        " -m " +
        app_id +
        "; hdc -t " +
        value.id +
        " hilog"
      } else {
        "device inventory only; no runtime probe command for platform " +
        platform
      }
    None => "no device selected; runtime probe command not executed"
  }
  physical_fields["command"] = Json::string(probe_command)
  fields["physicalDevice"] = Json::object(physical_fields)
  let evidence_boundary = match fallback_skia {
    Some(false) =>
      "non-fallback matching-host smoke evidence; fallback builds are packaging only"
    Some(true) =>
      "fallback-Skia build; packaging-only evidence, not a runtime support claim"
    None =>
      "build provenance unknown; fallback status is not claimed; rerun `moui build` or `moui run` to record it"
  }
  let scope_boundary = if physical_status == "passed" {
    "matching physical-device runtime probe; presenter/surface route evidence remains unverified in this manifest"
  } else if physical_status == "blocked" {
    "physical-device evidence blocked; runtime claim withheld"
  } else if physical_first_frame_runtime_observed {
    "physical first-frame runtime probe observed; presenter/surface evidence remains unverified"
  } else {
    "runtime probe scope is not a passed physical-device observation"
  }
  fields["evidenceBoundary"] = Json::string(
    scope_boundary + "; " + evidence_boundary,
  )
  Json::object(fields)
}

///|
/// Check whether a `generatedBy` value is the canonical producer.
pub fn is_accepted_generated_by(value : String) -> Bool {
  value == verify_manifest_generated_by_canonical
}

///|
/// Compute the verify status from the probe result. `"passed"` when all
/// observations pass, `"failed"` otherwise.
pub fn verify_status_from_probe(probe : ProbeResult) -> String {
  if probe.ok {
    "passed"
  } else {
    "failed"
  }
}

///|
/// Write the verify manifest JSON to disk atomically.
pub fn write_verify_manifest(
  path : String,
  manifest : Json,
) -> Result[Unit, String] {
  let dir = parent_dir(path)
  if dir != "" && dir != "." {
    match mkdir_p(dir) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
  }
  let text = manifest.stringify(indent=2) + "\n"
  let bytes = @utf8.encode(text[:], bom=false)
  replace_file_atomic(path, bytes)
}

///|
/// Select the target device from an observed inventory. An explicit id must
/// exist in inventory, including an offline device so the caller can record a
/// blocked result. Automatic selection only considers online devices and
/// prefers an online physical device over a simulator/emulator.
fn select_verify_device(
  options : VerifyOptions,
  platform : String,
  devices : Array[Device],
) -> Result[Device, String] {
  let matching : Array[Device] = []
  for device in devices {
    if device.platform == platform {
      matching.push(device)
    }
  }
  match options.device {
    Some(id) => {
      for device in matching {
        if device.id == id {
          return Ok(device)
        }
      }
      let mut observed = ""
      for device in matching {
        if observed != "" {
          observed += ", "
        }
        observed += device.id + "=" + device.state + "(" + device.kind + ")"
      }
      if observed == "" {
        observed = "none"
      }
      Err(
        "no " +
        platform +
        " device matching `" +
        id +
        "` in the observed inventory (" +
        observed +
        "); run `moui devices --platform " +
        platform +
        " --json` and connect/trust the device",
      )
    }
    None => {
      let online_physical : Array[Device] = []
      let online_other : Array[Device] = []
      let offline : Array[Device] = []
      for device in matching {
        if device_is_online(device) {
          if device.kind == "physical" {
            online_physical.push(device)
          } else {
            online_other.push(device)
          }
        } else {
          offline.push(device)
        }
      }
      if !online_physical.is_empty() {
        return Ok(online_physical[0])
      }
      if !online_other.is_empty() {
        return Ok(online_other[0])
      }
      if offline.is_empty() {
        return Err(
          "no " +
          platform +
          " device found; connect a physical device or start a simulator/emulator",
        )
      }
      let mut states = ""
      for device in offline {
        if states != "" {
          states += ", "
        }
        states += device.id + "=" + device.state + "(" + device.kind + ")"
      }
      Err(
        "no online " +
        platform +
        " device; observed inventory has only " +
        states +
        "; connect/trust a physical device or boot a simulator/emulator",
      )
    }
  }
}

///|
/// Resolve the target device for verification from the host inventory.
pub fn resolve_verify_device(
  options : VerifyOptions,
  platform : String,
  host : @plan.HostPlatform,
) -> Result[Device, String] {
  select_verify_device(options, platform, list_all_devices(host))
}

///|
pub fn run_verify(
  parsed : ParsedVerify,
  host : @plan.HostPlatform,
) -> CliOutcome {
  if parsed.help {
    return stdout_outcome(verify_usage())
  }
  guard parsed.options is Some(options) else {
    return failed_outcome(
      "verify command options are unavailable",
      parsed.json,
      verify_usage(),
    )
  }
  // 1. Read mobile metadata for the app.
  let app = match read_mobile_app(".") {
    Ok(a) => a
    Err(message) =>
      return failed_outcome(
        "could not read moui.mobile.json: " + message,
        parsed.json,
        verify_usage(),
      )
  }
  // 2. Locate build artifacts.
  let build_dir = match options.build_dir {
    Some(d) => d
    None => join_path("artifacts", parsed.platform)
  }
  let artifact = find_verify_artifact(parsed.platform, build_dir, app.id)
  if !path_is_file(artifact) {
    return failed_outcome(
      "build artifact not found: " + artifact + "; run `moui run` first",
      parsed.json,
      verify_usage(),
    )
  }
  // 3. Resolve device.
  let device = match resolve_verify_device(options, parsed.platform, host) {
    Ok(d) => d
    Err(message) => return failed_outcome(message, parsed.json, verify_usage())
  }
  // 4. Run the probe.
  let android_bundle_id = match app.android {
    Some(android) => android.application_id
    None => app.id
  }
  let probe = match parsed.platform {
    "android" => probe_android(device, app.id, android_bundle_id, host, 30)
    "ios" => probe_ios(device, app.id, host, 30)
    "harmonyos" => probe_harmonyos(device, app.id, app.id, host, 30)
    _ => { ok: false, observations: [], }
  }
  let status = verify_status_from_probe(probe)
  // 5. Write the manifest with the recorded build provenance.
  let (fallback_skia, provenance) = read_build_provenance(build_dir, app.id)
  let manifest = verify_manifest_to_json(
    parsed.platform,
    app.id,
    artifact,
    status,
    probe,
    fallback_skia,
    provenance,
    device~,
  )
  let manifest_path = match options.output_path {
    Some(p) => p
    None =>
      join_path(
        join_path(join_path("artifacts", parsed.platform), app.id),
        "verify-manifest.json",
      )
  }
  match write_verify_manifest(manifest_path, manifest) {
    Ok(_) => ()
    Err(message) => return failed_outcome(message, parsed.json, verify_usage())
  }
  // 6. Exit non-zero when --require-passed and probe failed.
  let exit_code = if options.require_passed && !probe.ok { 1 } else { 0 }
  // 7. Emit output.
  if parsed.json {
    let output : Json = {
      "schemaVersion": 1,
      "ok": probe.ok,
      "platform": Json::string(parsed.platform),
      "app": Json::string(app.id),
      "status": Json::string(status),
      "manifest": Json::string(manifest_path),
      "probe": probe_result_to_json(probe),
    }
    { exit_code, stdout: output.stringify(indent=2) + "\n", stderr: "", }
  } else {
    let mut text = "[verify] " + parsed.platform + " app=" + app.id + "\n"
    text += "  status: " + status + "\n"
    text += "  manifest: " + manifest_path + "\n"
    text += probe_result_to_text(probe)
    { exit_code, stdout: text, stderr: "", }
  }
}
