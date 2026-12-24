///|
fn root_usage() -> String {
  (
    #|MoUI command-line tools
    #|
    #|Usage:
    #|  moui new <target> [options]
    #|  moui add platform <platform> [options]
    #|  moui doctor [options]
    #|  moui package [options]
    #|  moui dev [package] [options]
    #|  moui test [package] [options]
    #|  moui inspect [options]
    #|  moui agent <command> [options]
    #|  moui build <platform> <app> [options]
    #|  moui run <platform> <app> [options]
    #|  moui screenshot [project] [options]
    #|  moui devices [options]
    #|  moui verify <platform> <app> [options]
    #|  moui config <action> [args]
    #|  moui --version
    #|
    #|Commands:
    #|  new             Create an independent MoUI project.
    #|  add platform    Add platforms to an existing project.
    #|  doctor          Check the selected platform toolchains.
    #|  package         Package a desktop/web app as a distributable artifact,
    #|                  or plan a unified release manifest (legacy mode).
    #|  dev             Build, watch, and restart a MoUI project.
    #|  test            Run a project's MoonBit tests (defaults to the app
    #|                  package).
    #|  inspect         Read the latest DevTools document published by
    #|                  `moui dev --inspect`.
    #|  agent           Stable agent-facing commands: inspect, validate,
    #|                  screenshot, and init under one JSON envelope.
    #|  build           Build an app artifact for any platform (desktop in
    #|                  place, mobile APK / .app / .hap).
    #|  run             Run an app: desktop builds and launches in place,
    #|                  web serves through the dev runner, mobile builds,
    #|                  installs, and launches on a device or emulator.
    #|  screenshot      Render an app to a PNG with an offscreen renderer
    #|                  (no window or display required).
    #|  devices         List connected mobile devices, emulators, and the
    #|                  desktop host.
    #|  verify          Verify embedded-runtime evidence.
    #|  config          Get/set MoUI CLI configuration values (XDG-backed).
    #|
    #|Options:
    #|  -h, --help      Show help.
    #|  --version       Show the CLI version and default MoUI dependency version.
  )
}

///|
fn version_output(json : Bool) -> CliOutcome {
  if json {
    let value : Json = {
      "schemaVersion": 1,
      "ok": true,
      "command": "version",
      "version": cli_version(),
      "defaultMouiDependencyVersion": @plan.default_moui_dependency_version,
      "note": "CLI version and default wzzc-dev/moui dependency version are independent.",
    }
    stdout_outcome(value.stringify(indent=2) + "\n")
  } else {
    stdout_outcome(
      "moui " +
      cli_version() +
      "\ndefault moui dependency: wzzc-dev/moui@" +
      @plan.default_moui_dependency_version +
      "\n(CLI version and dependency version are independent)\n",
    )
  }
}

///|
pub fn run_cli(
  args : Array[String],
  cwd : String,
  executable~ : String = "moui",
) -> CliOutcome {
  if args.is_empty() {
    return stdout_outcome(root_usage())
  }
  match args[0] {
    "-h" | "--help" => stdout_outcome(root_usage())
    "--version" =>
      if args.length() == 1 {
        version_output(false)
      } else if args.length() == 2 && args[1] == "--json" {
        version_output(true)
      } else {
        failed_outcome(
          "--version only accepts the optional --json flag",
          json_requested(args),
          root_usage(),
        )
      }
    "new" => run_new(args[1:].to_owned(), cwd)
    "build" =>
      match parse_build_args(args[1:].to_owned(), cwd, detect_host_platform()) {
        Ok(parsed) => run_build(parsed, detect_host_platform())
        Err(message) =>
          failed_outcome(message, json_requested(args), build_usage())
      }
    "add" =>
      if args.length() == 1 ||
        (args.length() == 2 && (args[1] == "-h" || args[1] == "--help")) {
        stdout_outcome(add_usage())
      } else if args[1] == "platform" {
        run_add_platform(args[2:].to_owned(), cwd)
      } else {
        failed_outcome(
          "unknown moui add command: " + args[1],
          json_requested(args),
          add_usage(),
        )
      }
    "doctor" => run_doctor_command(args[1:].to_owned(), cwd, executable~)
    "package" => {
      let rest = args[1:].to_owned()
      if package_build_requested(rest) {
        run_package_build(rest, cwd)
      } else {
        run_package_command(rest, cwd)
      }
    }
    "dev" =>
      match parse_dev_args(args[1:].to_owned(), cwd) {
        Ok(parsed) => run_dev(parsed)
        Err(message) =>
          failed_outcome(message, json_requested(args), dev_usage())
      }
    "inspect" => run_inspect(args[1:].to_owned(), cwd)
    "agent" => run_agent_command(args[1:].to_owned(), cwd, executable~)
    "test" => run_test(args[1:].to_owned(), cwd)
    "screenshot" => run_screenshot(args[1:].to_owned(), cwd)
    "run" =>
      match parse_run_args(args[1:].to_owned(), cwd, detect_host_platform()) {
        Ok(parsed) => run_run(parsed, cwd, detect_host_platform())
        Err(message) =>
          failed_outcome(message, json_requested(args), run_usage())
      }
    "devices" =>
      match parse_devices_args(args[1:].to_owned()) {
        Ok(parsed) => run_devices(parsed, detect_host_platform())
        Err(message) =>
          failed_outcome(message, json_requested(args), devices_usage())
      }
    "verify" =>
      match
        parse_verify_args(args[1:].to_owned(), cwd, detect_host_platform()) {
        Ok(parsed) => run_verify(parsed, detect_host_platform())
        Err(message) =>
          failed_outcome(message, json_requested(args), verify_usage())
      }
    "config" =>
      match parse_config_args(args[1:].to_owned()) {
        Ok(parsed) => run_config(parsed, detect_host_platform())
        Err(message) =>
          failed_outcome(message, json_requested(args), config_usage())
      }
    command =>
      failed_outcome(
        "unknown moui command: " + command,
        json_requested(args),
        root_usage(),
      )
  }
}
