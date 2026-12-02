///|
using @rt {
  cli_version,
  detect_host_platform,
  failed_outcome,
  json_requested,
  stdout_outcome,
  type CliOutcome,
}

///|
using @project {
  add_usage,
  devices_usage,
  parse_devices_args,
  parse_verify_args,
  run_add_platform,
  run_devices,
  run_doctor_command,
  run_new,
  run_package_command,
  run_verify,
  verify_usage,
}

///|
using @build {
  build_usage,
  package_build_requested,
  parse_build_args,
  run_build,
  run_package_build,
}

///|
using @run {
  config_usage,
  dev_usage,
  parse_config_args,
  parse_dev_args,
  parse_run_args,
  run_config,
  run_dev,
  run_inspect,
  run_run,
  run_test,
  run_usage,
}

///|
using @capture {run_screenshot}

///|
using @agent {run_agent_command}
