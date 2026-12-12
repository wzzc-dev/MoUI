///|
priv enum ProbeMode {
  Standard
  VolumeHold
  PowerHold
}

///|
fn probe_mode() -> ProbeMode {
  match @env.get_env_var("MOUI_P5_MODE") {
    Some("volume_hold") => VolumeHold
    Some("power_hold") => PowerHold
    _ => Standard
  }
}

///|
fn mode_key(mode : ProbeMode) -> String {
  match mode {
    Standard => "standard"
    VolumeHold => "volume_hold"
    PowerHold => "power_hold"
  }
}

///|
fn[T] take(task : @services.ServiceTask[T]) -> @services.ServiceTaskResult[T] {
  let result : Ref[@services.ServiceTaskResult[T]] = Ref(Cancelled)
  ignore(task.start(value => result.val = value))
  result.val
}

///|
fn print_volume(
  label : String,
  result : @services.ServiceTaskResult[@services.SystemVolumeState],
) -> Unit {
  match result {
    Success(state) =>
      println(
        "MOUI_P5_VOLUME_\{label} level=\{state.level_percent} muted=\{state.muted}",
      )
    Failure(error) =>
      println(
        "MOUI_P5_VOLUME_\{label}_FAILURE code=\{error.code} message=\{error.message}",
      )
    Cancelled => println("MOUI_P5_VOLUME_\{label}_CANCELLED")
  }
}

///|
fn print_displays(
  label : String,
  result : @services.ServiceTaskResult[Array[@services.DisplayInfo]],
) -> Unit {
  match result {
    Success(displays) => {
      println("MOUI_P5_DISPLAY_\{label}_OK count=\{displays.length()}")
      for display in displays {
        println(
          "MOUI_P5_DISPLAY id=\{display.id} name=\{display.name} primary=\{display.is_primary} width=\{display.width} height=\{display.height} scale=\{display.scale_percent} refresh_millihz=\{display.refresh_millihz} work=\{display.work_area.x},\{display.work_area.y},\{display.work_area.width},\{display.work_area.height}",
        )
      }
    }
    Failure(error) =>
      println(
        "MOUI_P5_DISPLAY_FAILURE code=\{error.code} message=\{error.message}",
      )
    Cancelled => println("MOUI_P5_DISPLAY_CANCELLED")
  }
}

///|
fn print_power(
  label : String,
  result : @services.ServiceTaskResult[@services.PowerStatus],
) -> Unit {
  match result {
    Success(status) => {
      let battery = match status.battery_percent {
        Some(value) => value.to_string()
        None => "null"
      }
      println(
        "MOUI_P5_POWER_\{label} on_ac=\{status.on_ac} battery_percent=\{battery} sleep_inhibited=\{status.sleep_inhibited}",
      )
    }
    Failure(error) =>
      println(
        "MOUI_P5_POWER_\{label}_FAILURE code=\{error.code} message=\{error.message}",
      )
    Cancelled => println("MOUI_P5_POWER_\{label}_CANCELLED")
  }
}

///|
fn initial_volume(
  volume : @services.SystemVolumeServices,
) -> @services.SystemVolumeState? {
  match take(volume.get()) {
    Success(state) => Some(state)
    failure => {
      print_volume("INITIAL", failure)
      None
    }
  }
}

///|
pub async fn run() -> Unit {
  let mode = probe_mode()
  println("MOUI_P5_START mode=\{mode_key(mode)}")
  let environment = @window_services.app_environment(
    bridge=@macos_backend.macos_service_bridge(),
  )
  let platform = environment.services().platform()
  let volume = platform.system_volume()
  let display = platform.display_info()
  let power = platform.power()

  let initial = initial_volume(volume)
  print_volume(
    "INITIAL",
    match initial {
      Some(state) => Success(state)
      None => Cancelled
    },
  )

  print_volume("SET_LEVEL", take(volume.set_level(55)))
  print_volume("SET_MUTED_FALSE", take(volume.set_muted(false)))
  print_volume("SET_MUTED_TRUE", take(volume.set_muted(true)))
  if mode is VolumeHold {
    println("MOUI_P5_VOLUME_HOLD_BEGIN")
    @async.sleep(8000)
    print_volume("HOLD_READBACK", take(volume.get()))
  }

  print_displays("LIST", take(display.list()))

  print_power("INITIAL", take(power.status()))
  print_power("INHIBIT_TRUE", take(power.set_sleep_inhibited(true)))
  if mode is PowerHold {
    println("MOUI_P5_POWER_HOLD_BEGIN")
    @async.sleep(8000)
    print_power("HOLD_READBACK", take(power.status()))
  }
  print_power("INHIBIT_FALSE", take(power.set_sleep_inhibited(false)))
  print_power("FINAL", take(power.status()))

  match initial {
    Some(state) => {
      ignore(take(volume.set_level(state.level_percent)))
      print_volume("RESTORE_MUTED", take(volume.set_muted(state.muted)))
    }
    None => ()
  }
  println("MOUI_P5_DONE")
}
