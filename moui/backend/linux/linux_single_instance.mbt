///|
#borrow(key, initial_payload, call_closure)
#owned(callback)
extern "C" fn linux_single_instance_start(
  key : Bytes,
  initial_payload : Bytes,
  call_closure : FuncRef[((Int32, Bytes) -> Unit, Int32, Bytes) -> Unit],
  callback : (Int32, Bytes) -> Unit,
) -> Int32 = "moui_linux_single_instance_start"

///|
extern "C" fn linux_single_instance_stop() -> Unit = "moui_linux_single_instance_stop"

///|
priv enum LinuxSingleInstanceRole {
  Disabled
  Primary
  Secondary
  Unavailable
}

///|
priv struct LinuxRouteLaunch {
  role : LinuxSingleInstanceRole
  intake : @window_services.DesktopRouteIntake?
}

///|
fn linux_prepare_route_launch(
  options : LinuxHostAppOptions,
) -> LinuxRouteLaunch {
  if !options.single_instance.enabled {
    return { role: Disabled, intake: None, }
  }
  let process_args = @window_services.desktop_process_launch_args(@env.args())
  let intake = @window_services.DesktopRouteIntake::new(routes=options.routes)
  if options.routes is None {
    println(
      "single-instance: routes=None; native activation targets will be rejected",
    )
  }
  let code = linux_single_instance_start(
    @utf8.encode(options.single_instance.key[:], bom=false),
    @window_services.encode_desktop_initial_targets(process_args),
    fn(callback, kind, payload) { callback(kind, payload) },
    (kind, payload) => {
      let report = intake.accept_native_event(kind, payload)
      if report.rejected > 0 {
        println("single-instance: native route rejected: \{report.diagnostic}")
      }
    },
  )
  match code {
    1 => {
      let report = intake.submit_initial_args(process_args)
      if report.diagnostic != "" {
        println("single-instance: initial route rejected: \{report.diagnostic}")
      }
      { role: Primary, intake: Some(intake), }
    }
    2 => {
      intake.dispose()
      { role: Secondary, intake: None, }
    }
    -2 => {
      intake.dispose()
      println(
        "single-instance: session-bus name is held but the activation could not be forwarded",
      )
      { role: Secondary, intake: None, }
    }
    _ => {
      intake.dispose()
      println(
        "single-instance: session bus/GDBus setup unavailable; continuing without single-instance guarantees",
      )
      { role: Unavailable, intake: None, }
    }
  }
}

///|
fn linux_finish_route_launch(launch : LinuxRouteLaunch) -> Unit {
  linux_single_instance_stop()
  match launch.intake {
    Some(intake) => intake.dispose()
    None => ()
  }
}
