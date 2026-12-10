///|
fn validate_guidance_consistency(
  repo_root : String,
  today : String,
) -> Array[String] {
  let failures : Array[String] = []
  push_moon_work_member_checks(repo_root, failures)
  push_daily_quality_gate_checks(repo_root, failures)
  push_release_readiness_quality_checks(repo_root, failures)
  push_agent_quality_gate_checks(repo_root, failures)
  push_theme_diagnostic_checks(repo_root, failures)
  push_window_dependency_guidance_checks(repo_root, failures)
  push_plan_index_checks(repo_root, failures)
  push_plan_freshness_checks(repo_root, today, failures)
  push_forbidden_guidance_token_checks(repo_root, failures)
  for rule in guidance_include_rules() {
    push_include_check(repo_root, rule.path, rule.token, failures)
  }
  for rule in guidance_absent_rules() {
    push_absent_check(repo_root, rule.path, rule.token, failures)
  }
  for path in guidance_file_exists_rules() {
    push_file_exists_check(repo_root, path, failures)
  }
  for path in guidance_no_workflow_file_rules() {
    push_no_workflow_files_check(repo_root, path, failures)
  }
  for path in guidance_regular_file_rules() {
    push_regular_file_check(repo_root, path, failures)
  }
  failures
}

///|
fn run(args : Array[String]) -> Int32 {
  match parse_cli(args) {
    Ok(options) if options.help => {
      println(usage())
      0
    }
    Ok(options) => {
      let failures = validate_guidance_consistency(
        options.repo_root,
        options.today,
      )
      if failures.is_empty() {
        println("guidance consistency guard: ok")
        0
      } else {
        for failure in failures {
          println(failure)
        }
        1
      }
    }
    Err(message) => {
      println(message)
      println(usage())
      2
    }
  }
}

///|
fn main {
  let code = run(@tools.args_without_program(@env.args()))
  if code != 0 {
    @sys.exit(code)
  }
}
