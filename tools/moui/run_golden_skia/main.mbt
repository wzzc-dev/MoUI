///|
fn usage() -> String {
  "Usage: tools/moui/run_golden_skia [--repo-root PATH]\n\nRuns `moon test moui_tests/golden --target native` with inherited stdio\nagainst the real Skia raster provider. MOUI_GOLDEN_HOST is pinned to this\nhost's checked-in baseline key, and the generic stub overrides are removed\nfrom the child environment.\n"
}

///|
fn host_key_for_platform(platform : String) -> String? {
  match platform {
    "darwin" | "macos" => Some("macos")
    "linux" => Some("linux")
    _ => None
  }
}

///|
fn runtime_platform_name() -> String {
  match @async.platform {
    @types.Platform::Linux => "linux"
    @types.Platform::MacOS => "darwin"
    @types.Platform::Windows => "win32"
    @types.Platform::.. => "unknown"
  }
}

///|
fn golden_test_args() -> Array[String] {
  ["test", "moui_tests/golden", "--target", "native"]
}

///|
fn golden_child_env(
  inherited : Map[String, String],
  host_key : String,
) -> Map[String, String] {
  let env : Map[String, String] = Map([])
  for name, value in inherited {
    if name != "MOUI_SKIA_DISABLE_PREBUILD_SKIA" &&
      name != "MOUI_SKIA_STUB_LIB" &&
      name != "MOUI_SKIA_STUB_MODE" {
      env[name] = value
    }
  }
  env["MOUI_GOLDEN_HOST"] = host_key
  env
}

///|
async fn run(repo_root : String) -> Int32 {
  let platform = runtime_platform_name()
  let host_key = match host_key_for_platform(platform) {
    Some(value) => value
    None => {
      eprintln(
        "golden Skia run does not support this host (" +
        platform +
        "); expected macOS or Linux",
      )
      return 2
    }
  }
  let env = golden_child_env(@env.get_env_vars(), host_key)
  let result = @process.run(
    "moon",
    golden_test_args(),
    extra_env=env,
    inherit_env=false,
    cwd=repo_root,
  ) catch {
    err => {
      eprintln(err.to_string())
      return 1
    }
  }
  result.exit_code
}

///|
fn main {
  let exit_code = Ref(0)
  @async.run_async_main(() => {
    let args = @tools.args_without_program(@env.args())
    let (repo_root, help) = match @support.parse_repo_root_result(args) {
      Ok(value) => value
      Err(message) => {
        eprintln(message)
        eprintln(usage())
        exit_code.val = 2
        return
      }
    }
    if help {
      println(usage())
      return
    }
    exit_code.val = run(repo_root)
  })
  if exit_code.val != 0 {
    @sys.exit(exit_code.val)
  }
}
