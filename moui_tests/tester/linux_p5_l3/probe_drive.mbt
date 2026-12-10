///|
fn drive_window_management(
  state : ProbeState,
  controls : @services.WindowControlSource,
) -> Unit {
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        println(
          "MOUI_P5_WINDOW_CAPS minimize=\{controls.capabilities().minimize} maximize=\{controls.capabilities().maximize} fullscreen=\{controls.capabilities().fullscreen} decorations=\{controls.capabilities().decorations}",
        )
        controls.maximize()
        println("MOUI_P5_WINDOW_MAXIMIZE_REQUEST")
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 2500) {
        println(
          "MOUI_P5_WINDOW_MAXIMIZE_OBSERVED observed_maximized=\{controls.maximized()}",
        )
        controls.restore()
        println("MOUI_P5_WINDOW_RESTORE_REQUEST")
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 2000) {
        println(
          "MOUI_P5_WINDOW_RESTORE_OBSERVED observed_maximized=\{controls.maximized()}",
        )
        controls.set_fullscreen(true)
        println("MOUI_P5_WINDOW_FULLSCREEN_ENTER_REQUEST")
        enter_stage(state, 3)
      }
    3 =>
      if wait_for(state, 3000) {
        println(
          "MOUI_P5_WINDOW_FULLSCREEN_ENTER_OBSERVED observed_fullscreen=\{controls.fullscreen()}",
        )
        controls.set_fullscreen(false)
        println("MOUI_P5_WINDOW_FULLSCREEN_EXIT_REQUEST")
        enter_stage(state, 4)
      }
    4 =>
      if wait_for(state, 2500) {
        println(
          "MOUI_P5_WINDOW_FULLSCREEN_EXIT_OBSERVED observed_fullscreen=\{controls.fullscreen()}",
        )
        controls.minimize()
        println("MOUI_P5_WINDOW_MINIMIZE_REQUEST")
        enter_stage(state, 5)
      }
    5 =>
      if wait_for(state, 1500) {
        println("MOUI_P5_WINDOW_MANAGEMENT_DONE")
        enter_stage(state, 6)
      }
    _ => ()
  }
}

///|
fn drive_clipboard(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  let clipboard = environment.services().clipboard()
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        let token = "MOUI_P5_CLIPBOARD_\{@env.now()}"
        state.clipboard_token = token
        ignore(
          clipboard
          .write_text(token)
          .start(result => {
            match result {
              @services.Success(_) =>
                println("MOUI_P5_CLIPBOARD_WRITE_TEXT_OK text=\{token}")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_CLIPBOARD_WRITE_TEXT_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_CLIPBOARD_WRITE_TEXT_CANCELLED")
            }
          }),
        )
        let image : @services.ClipboardImage = {
          mime_type: "image/png",
          bytes: b"MOUI_P5_CLIPBOARD_IMAGE",
        }
        ignore(
          clipboard
          .write_image(image)
          .start(result => {
            match result {
              @services.Success(_) =>
                println("MOUI_P5_CLIPBOARD_WRITE_IMAGE_OK")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_CLIPBOARD_WRITE_IMAGE_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_CLIPBOARD_WRITE_IMAGE_CANCELLED")
            }
          }),
        )
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 600) {
        ignore(
          clipboard
          .read_text()
          .start(result => {
            match result {
              @services.Success(text) =>
                println(
                  "MOUI_P5_CLIPBOARD_READ_TEXT_OK match=\{text == state.clipboard_token} text=\{text}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_CLIPBOARD_READ_TEXT_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_CLIPBOARD_READ_TEXT_CANCELLED")
            }
          }),
        )
        ignore(
          clipboard
          .read_image()
          .start(result => {
            match result {
              @services.Success(image) =>
                println(
                  "MOUI_P5_CLIPBOARD_READ_IMAGE_OK mime=\{image.mime_type} bytes=\{image.bytes.length()}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_CLIPBOARD_READ_IMAGE_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_CLIPBOARD_READ_IMAGE_CANCELLED")
            }
          }),
        )
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 8000) {
        println("MOUI_P5_CLIPBOARD_HOLD_DONE")
        enter_stage(state, 3)
      }
    3 =>
      if wait_for(state, 500) {
        println("MOUI_P5_CLIPBOARD_DONE")
        enter_stage(state, 4)
      }
    _ => ()
  }
}

///|
fn file_dialog_result(
  label : String,
  result : @services.ServiceTaskResult[String],
) -> Unit {
  match result {
    @services.Success(path) =>
      println("MOUI_P5_FILE_DIALOG_\{label}_OK path=\{path}")
    @services.Failure(error) =>
      println(
        "MOUI_P5_FILE_DIALOG_\{label}_FAILURE code=\{error.code} message=\{error.message}",
      )
    @services.Cancelled => println("MOUI_P5_FILE_DIALOG_\{label}_CANCELLED")
  }
}

///|
fn drive_file_dialog(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        let default_name = @env.get_env_var("MOUI_P5_FILE")
        println("MOUI_P5_FILE_DIALOG_OPEN_BEGIN")
        ignore(
          environment
          .services()
          .files()
          .open_file(
            options=@services.FileDialogOptions::new(
              title="MoUI P5 Open",
              default_name~,
            ),
          )
          .start(result => file_dialog_result("OPEN", result)),
        )
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 1500) {
        println("MOUI_P5_FILE_DIALOG_DONE")
        enter_stage(state, 2)
      }
    _ => ()
  }
}

///|
fn drive_autostart_hold(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  let autostart = environment.services().platform().autostart()
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        ignore(
          autostart
          .status()
          .start(result => autostart_label("BASELINE", result)),
        )
        ignore(
          autostart.set(true).start(result => autostart_label("ENABLE", result)),
        )
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 2500) {
        ignore(
          autostart
          .status()
          .start(result => autostart_label("ENABLED_READBACK", result)),
        )
        println("MOUI_P5_AUTOSTART_HOLD_BEGIN")
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 8000) {
        ignore(
          autostart
          .status()
          .start(result => autostart_label("HOLD_READBACK", result)),
        )
        ignore(
          autostart
          .set(false)
          .start(result => autostart_label("DISABLE", result)),
        )
        enter_stage(state, 3)
      }
    3 =>
      if wait_for(state, 1500) {
        ignore(
          autostart
          .status()
          .start(result => autostart_label("DISABLED_READBACK", result)),
        )
        println("MOUI_P5_AUTOSTART_DONE")
        enter_stage(state, 4)
      }
    _ => ()
  }
}

///|
fn drive_window_state_hold(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  let windows = environment.services().platform().window_state()
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        ignore(
          windows
          .remove("p5-main")
          .start(result => outcome("WINDOW_STATE_BASELINE_REMOVE", result)),
        )
        ignore(
          windows
          .write("p5-main", "{\"x\":120,\"y\":80,\"width\":800,\"height\":600}")
          .start(result => outcome("WINDOW_STATE_WRITE", result)),
        )
        ignore(
          windows
          .read("p5-main")
          .start(result => {
            match result {
              @services.Success(Some(snapshot)) =>
                println("MOUI_P5_WINDOW_STATE_READ value=\{snapshot}")
              @services.Success(None) =>
                println("MOUI_P5_WINDOW_STATE_READ_ABSENT")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_WINDOW_STATE_READ_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_WINDOW_STATE_READ_CANCELLED")
            }
          }),
        )
        println("MOUI_P5_WINDOW_STATE_HOLD_BEGIN")
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 6000) {
        ignore(
          windows
          .read("p5-main")
          .start(result => {
            match result {
              @services.Success(Some(snapshot)) =>
                println("MOUI_P5_WINDOW_STATE_HOLD_READ value=\{snapshot}")
              @services.Success(None) =>
                println("MOUI_P5_WINDOW_STATE_HOLD_READ_ABSENT")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_WINDOW_STATE_HOLD_READ_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_WINDOW_STATE_HOLD_READ_CANCELLED")
            }
          }),
        )
        ignore(
          windows
          .remove("p5-main")
          .start(result => outcome("WINDOW_STATE_REMOVE", result)),
        )
        ignore(
          windows
          .remove("p5-main")
          .start(result => outcome("WINDOW_STATE_REMOVE_IDEMPOTENT", result)),
        )
        ignore(
          windows
          .read("p5-main")
          .start(result => {
            match result {
              @services.Success(Some(snapshot)) =>
                println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE value=\{snapshot}")
              @services.Success(None) =>
                println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE_ABSENT")
              @services.Failure(error) =>
                println(
                  "MOUI_P5_WINDOW_STATE_AFTER_REMOVE_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_WINDOW_STATE_AFTER_REMOVE_CANCELLED")
            }
          }),
        )
        println("MOUI_P5_WINDOW_STATE_DONE")
        enter_stage(state, 2)
      }
    _ => ()
  }
}

///|
fn drive_volume_hold(
  state : ProbeState,
  environment : @services.AppEnvironment,
) -> Unit {
  let volume = environment.services().platform().system_volume()
  match state.stage {
    0 =>
      if wait_for(state, 1500) {
        ignore(
          volume
          .get()
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_INITIAL level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_INITIAL_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled => println("MOUI_P5_VOLUME_INITIAL_CANCELLED")
            }
          }),
        )
        ignore(
          volume
          .set_level(37)
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_SET_LEVEL level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_SET_LEVEL_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_VOLUME_SET_LEVEL_CANCELLED")
            }
          }),
        )
        ignore(
          volume
          .set_muted(true)
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_SET_MUTED level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_SET_MUTED_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_VOLUME_SET_MUTED_CANCELLED")
            }
          }),
        )
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 2000) {
        ignore(
          volume
          .get()
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_HOLD_READ level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_HOLD_READ_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled =>
                println("MOUI_P5_VOLUME_HOLD_READ_CANCELLED")
            }
          }),
        )
        println("MOUI_P5_VOLUME_HOLD_BEGIN")
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 8000) {
        ignore(
          volume
          .set_muted(false)
          .start(result => {
            match result {
              @services.Success(value) =>
                println(
                  "MOUI_P5_VOLUME_RESTORE level=\{value.level_percent} muted=\{value.muted}",
                )
              @services.Failure(error) =>
                println(
                  "MOUI_P5_VOLUME_RESTORE_FAILURE code=\{error.code} message=\{error.message}",
                )
              @services.Cancelled => println("MOUI_P5_VOLUME_RESTORE_CANCELLED")
            }
          }),
        )
        println("MOUI_P5_VOLUME_DONE")
        enter_stage(state, 3)
      }
    _ => ()
  }
}

///|
fn drive_frame_probe(
  state : ProbeState,
  environment : @services.AppEnvironment,
  controls : @services.WindowControlSource,
) -> Unit {
  match state.mode {
    WindowManagement => drive_window_management(state, controls)
    Clipboard => drive_clipboard(state, environment)
    FileDialog => drive_file_dialog(state, environment)
    AutostartHold => drive_autostart_hold(state, environment)
    WindowStateHold => drive_window_state_hold(state, environment)
    VolumeHold => drive_volume_hold(state, environment)
    _ => ()
  }
}
