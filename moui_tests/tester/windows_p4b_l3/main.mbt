///|
using @views {card, center, column, text}

///|
priv enum ProbeMode {
  SystemInfo
  WindowStateWrite
  WindowStateReadRemove
  WindowManagement
  Associations
  Autostart
  Shortcuts
  Notifications
  Tray
  Share
  Print
  DeepLink
}

///|
priv struct ProbeState {
  mode : ProbeMode
  mut stage : Int32
  mut started : Bool
  mut armed : Bool
  mut deadline_ms : UInt64
}

///|
fn probe_mode() -> ProbeMode {
  match @env.get_env_var("MOUI_P4B_MODE") {
    Some("window_state_write") => WindowStateWrite
    Some("window_state_read_remove") => WindowStateReadRemove
    Some("window_management") => WindowManagement
    Some("associations") => Associations
    Some("autostart") => Autostart
    Some("shortcuts") => Shortcuts
    Some("notifications") => Notifications
    Some("tray") => Tray
    Some("share") => Share
    Some("print") => Print
    Some("deep_link") => DeepLink
    _ => SystemInfo
  }
}

///|
fn probe_program() -> @moui.Program[Int32, Unit] {
  @moui.Program::simple(init=0, update=(model, _msg) => model, view=_model => {
    center(card(column([text("MoUI Windows P4b L3 Probe")])))
  })
}

///|
async fn main {
  let mode = probe_mode()
  let identity = @services.AppIdentity::new(
    logical_id="dev.wzzc.moui.p4b",
    windows_aumid=Some("dev.wzzc.moui.p4b"),
  )
  let routes = @services.RouteSource::new()
  let route_subscription = routes.subscription(
    key="p4b-route-probe",
    label="P4b route probe",
    map=event => {
      println("MOUI_P4B_ROUTE source=\{event.source} target=\{event.route()}")
      Some(event)
    },
  )
  ignore(route_subscription.runtime_sources()[0].start(_ => ()))
  let shortcut_events = @services.GlobalShortcutEventSource::new()
  let shortcut_subscription = shortcut_events.subscription(
    key="p4b-shortcut-probe",
    label="P4b shortcut probe",
    map=event => println("MOUI_P4B_SHORTCUT_EVENT id=\{event.id}"),
  )
  ignore(shortcut_subscription.runtime_sources()[0].start(_ => ()))
  let tray_events = @services.TrayEventSource::new()
  let tray_subscription = tray_events.subscription(
    key="p4b-tray-probe",
    label="P4b tray probe",
    map=event => {
      let action = match event.action_id {
        Some(id) => id
        None => ""
      }
      println(
        "MOUI_P4B_TRAY_EVENT id=\{event.id} kind=\{tray_event_kind_key(event.kind)} action=\{action}",
      )
    },
  )
  ignore(tray_subscription.runtime_sources()[0].start(_ => ()))
  let environment = @windows_backend.app_environment(
    routes=Some(routes),
    tray_events=Some(tray_events),
    global_shortcut_events=Some(shortcut_events),
    identity=Some(identity),
  )
  let window_controls = @services.WindowControlSource::new()
  let state = ProbeState::{
    mode,
    stage: 0,
    started: false,
    armed: false,
    deadline_ms: 0,
  }
  let pump_tick : async () -> Bool = fn() -> Bool {
    drive_probe(state, environment, window_controls)
  }
  let runtime = @runtime.new_program_with_dimensions(
    program=probe_program(),
    width=960.0,
    height=640.0,
  )
  @apphost.run_app("MoUI Windows P4b L3 Probe", runtime)
  .render_all(@render_skia.from_env(platform=Windows))
  .backend(
    @windows_backend.entry(
      options=@windows_backend.WindowsHostAppOptions::new(
        pump_tick=Some(pump_tick),
        window_controls=Some(window_controls),
        routes=Some(routes),
        single_instance=@services.SingleInstanceOptions::enabled(
          key="dev.wzzc.moui.p4b",
        ),
      ),
    ),
  )
  .run_async_pump(frame_interval_ms=8)
}

///|
fn wait_for(state : ProbeState, millis : UInt64) -> Bool {
  if !state.armed {
    state.deadline_ms = @env.now() + millis
    state.armed = true
    return false
  }
  @env.now() >= state.deadline_ms
}

///|
fn enter_stage(state : ProbeState, stage : Int32) -> Unit {
  state.stage = stage
  state.armed = false
}

///|
fn drive_probe(
  state : ProbeState,
  environment : @services.AppEnvironment,
  controls : @services.WindowControlSource,
) -> Bool {
  if !state.started {
    let mode_name = mode_key(state.mode)
    let args = @env.args()
    println("MOUI_P4B_START mode=\{mode_name} argc=\{args.length()}")
    for index in 0..<args.length() {
      println("MOUI_P4B_ARG index=\{index} value=\{args[index]}")
    }
    state.started = true
  }
  match state.mode {
    SystemInfo =>
      if wait_for(state, 1000) {
        read_system_info(environment)
        return true
      }
    WindowStateWrite =>
      if wait_for(state, 1000) {
        write_window_state(environment)
        return true
      }
    WindowStateReadRemove =>
      if wait_for(state, 1000) {
        read_remove_window_state(environment)
        return true
      }
    Associations =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            register_associations(environment)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 15000) {
            unregister_associations(environment)
            return true
          }
        _ => ()
      }
    Autostart =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            autostart_status(environment, "INITIAL")
            autostart_set(environment, "ENABLE", true)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 2000) {
            autostart_status(environment, "QUERY")
            enter_stage(state, 2)
          }
        2 =>
          if wait_for(state, 500) {
            autostart_set(environment, "ENABLE_AGAIN", true)
            enter_stage(state, 3)
          }
        3 =>
          if wait_for(state, 1500) {
            autostart_status(environment, "IDEMPOTENT_QUERY")
            enter_stage(state, 4)
          }
        4 =>
          if wait_for(state, 500) {
            autostart_set(environment, "DISABLE", false)
            enter_stage(state, 5)
          }
        5 =>
          if wait_for(state, 1500) {
            autostart_status(environment, "FINAL")
            return true
          }
        _ => ()
      }
    Shortcuts =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            register_shortcuts(environment)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 10000) {
            unregister_shortcuts(environment)
            return true
          }
        _ => ()
      }
    Notifications =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            send_notification(environment)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 9000) {
            cancel_notification(environment)
            return true
          }
        _ => ()
      }
    Tray =>
      match state.stage {
        0 =>
          if wait_for(state, 1200) {
            set_tray(environment)
            enter_stage(state, 1)
          }
        1 =>
          if wait_for(state, 12000) {
            remove_tray(environment)
            return true
          }
        _ => ()
      }
    Share =>
      match state.stage {
        0 =>
          if wait_for(state, 1500) {
            open_share(environment)
            enter_stage(state, 1)
          }
        1 => if wait_for(state, 8000) { return true }
        _ => ()
      }
    Print =>
      if wait_for(state, 1500) {
        open_print(environment)
        return true
      }
    DeepLink => if wait_for(state, 25000) { return true }
    WindowManagement => {
      drive_window_management(state, controls)
      if state.stage == 12 {
        return true
      }
    }
  }
  false
}

///|
fn mode_key(mode : ProbeMode) -> String {
  match mode {
    SystemInfo => "system_info"
    WindowStateWrite => "window_state_write"
    WindowStateReadRemove => "window_state_read_remove"
    WindowManagement => "window_management"
    Associations => "associations"
    Autostart => "autostart"
    Shortcuts => "shortcuts"
    Notifications => "notifications"
    Tray => "tray"
    Share => "share"
    Print => "print"
    DeepLink => "deep_link"
  }
}

///|
fn tray_event_kind_key(kind : @services.TrayEventKind) -> String {
  match kind {
    Activated => "activated"
    SecondaryActivated => "secondary_activated"
    MenuOpened => "menu_opened"
    Action => "action"
  }
}

///|
fn read_system_info(environment : @services.AppEnvironment) -> Unit {
  let task = environment.services().platform().system_info().read()
  ignore(
    task.start(result => {
      match result {
        @services.Success(info) =>
          println(
            "MOUI_P4B_SYSTEM_INFO platform=\{info.platform.key()} os_name=\{info.os_name} os_version=\{info.os_version} architecture=\{info.architecture} locale=\{info.locale}",
          )
        @services.Failure(error) =>
          println(
            "MOUI_P4B_SYSTEM_INFO_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_SYSTEM_INFO_CANCELLED")
      }
    }),
  )
}

///|
fn write_window_state(environment : @services.AppEnvironment) -> Unit {
  let service = environment.services().platform().window_state()
  ignore(
    service
    .remove("main")
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P4B_WINDOW_STATE_BASELINE_REMOVED")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_WINDOW_STATE_BASELINE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P4B_WINDOW_STATE_BASELINE_CANCELLED")
      }
    }),
  )
  ignore(
    service
    .write("main", "{\"x\":120,\"y\":80,\"width\":800,\"height\":600}")
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_WINDOW_STATE_WRITE_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_WINDOW_STATE_WRITE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_WINDOW_STATE_WRITE_CANCELLED")
      }
    }),
  )
}

///|
fn read_remove_window_state(environment : @services.AppEnvironment) -> Unit {
  let service = environment.services().platform().window_state()
  ignore(
    service
    .read("main")
    .start(result => {
      match result {
        @services.Success(Some(snapshot)) =>
          println("MOUI_P4B_WINDOW_STATE_RESTART_READ value=\{snapshot}")
        @services.Success(None) =>
          println("MOUI_P4B_WINDOW_STATE_RESTART_READ_ABSENT")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_WINDOW_STATE_RESTART_READ_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P4B_WINDOW_STATE_RESTART_READ_CANCELLED")
      }
    }),
  )
  ignore(
    service
    .remove("main")
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_WINDOW_STATE_REMOVE_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_WINDOW_STATE_REMOVE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_WINDOW_STATE_REMOVE_CANCELLED")
      }
    }),
  )
  ignore(
    service
    .remove("main")
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P4B_WINDOW_STATE_REMOVE_IDEMPOTENT_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_WINDOW_STATE_REMOVE_IDEMPOTENT_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P4B_WINDOW_STATE_REMOVE_IDEMPOTENT_CANCELLED")
      }
    }),
  )
  ignore(
    service
    .read("main")
    .start(result => {
      match result {
        @services.Success(Some(snapshot)) =>
          println("MOUI_P4B_WINDOW_STATE_AFTER_REMOVE value=\{snapshot}")
        @services.Success(None) =>
          println("MOUI_P4B_WINDOW_STATE_AFTER_REMOVE_ABSENT")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_WINDOW_STATE_AFTER_REMOVE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P4B_WINDOW_STATE_AFTER_REMOVE_CANCELLED")
      }
    }),
  )
}

///|
fn drive_window_management(
  state : ProbeState,
  controls : @services.WindowControlSource,
) -> Unit {
  match state.stage {
    0 =>
      if wait_for(state, 1000) {
        println(
          "MOUI_P4B_WINDOW_CAPS minimize=\{controls.capabilities().minimize} maximize=\{controls.capabilities().maximize} fullscreen=\{controls.capabilities().fullscreen} decorations=\{controls.capabilities().decorations}",
        )
        controls.minimize()
        println("MOUI_P4B_WINDOW_MINIMIZE_REQUEST")
        enter_stage(state, 1)
      }
    1 =>
      if wait_for(state, 2500) {
        controls.maximize()
        println("MOUI_P4B_WINDOW_MAXIMIZE_REQUEST")
        enter_stage(state, 2)
      }
    2 =>
      if wait_for(state, 3500) {
        println(
          "MOUI_P4B_WINDOW_MAXIMIZE_OBSERVED observed_maximized=\{controls.maximized()}",
        )
        controls.restore()
        println("MOUI_P4B_WINDOW_RESTORE_REQUEST")
        enter_stage(state, 3)
      }
    3 =>
      if wait_for(state, 3500) {
        println(
          "MOUI_P4B_WINDOW_RESTORE_OBSERVED observed_maximized=\{controls.maximized()}",
        )
        println(
          "MOUI_P4B_WINDOW_USER_MAXIMIZE_READY observed_maximized=\{controls.maximized()}",
        )
        enter_stage(state, 4)
      }
    4 =>
      if wait_for(state, 9000) {
        println(
          "MOUI_P4B_WINDOW_USER_MAXIMIZE_OBSERVED observed_maximized=\{controls.maximized()}",
        )
        controls.restore()
        println("MOUI_P4B_WINDOW_RESTORE_AFTER_USER_REQUEST")
        enter_stage(state, 5)
      }
    5 =>
      if wait_for(state, 2000) {
        controls.set_fullscreen(true)
        println("MOUI_P4B_WINDOW_FULLSCREEN_ENTER_REQUEST")
        enter_stage(state, 6)
      }
    6 =>
      if wait_for(state, 5000) {
        println(
          "MOUI_P4B_WINDOW_FULLSCREEN_ENTER_OBSERVED observed_fullscreen=\{controls.fullscreen()}",
        )
        controls.set_fullscreen(false)
        println("MOUI_P4B_WINDOW_FULLSCREEN_EXIT_REQUEST")
        enter_stage(state, 7)
      }
    7 =>
      if wait_for(state, 5000) {
        println(
          "MOUI_P4B_WINDOW_FULLSCREEN_EXIT_OBSERVED observed_fullscreen=\{controls.fullscreen()}",
        )
        controls.set_decorations(false)
        println("MOUI_P4B_WINDOW_DECORATIONS_FALSE_REQUEST")
        enter_stage(state, 8)
      }
    8 =>
      if wait_for(state, 3000) {
        controls.set_decorations(true)
        println("MOUI_P4B_WINDOW_DECORATIONS_TRUE_REQUEST")
        enter_stage(state, 9)
      }
    9 =>
      if wait_for(state, 3000) {
        println("MOUI_P4B_WINDOW_MANAGEMENT_DONE")
        enter_stage(state, 12)
      }
    _ => ()
  }
}

///|
fn register_associations(environment : @services.AppEnvironment) -> Unit {
  let associations = environment.services().platform().associations()
  ignore(
    associations
    .register_file(
      @services.FileAssociation::new(
        extension="mouip4b",
        mime_type="text/plain",
        handler="dev.wzzc.moui.p4b",
      ),
    )
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_FILE_ASSOCIATION_REGISTER_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_FILE_ASSOCIATION_REGISTER_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P4B_FILE_ASSOCIATION_REGISTER_CANCELLED")
      }
    }),
  )
  ignore(
    associations
    .register_protocol(
      @services.ProtocolRegistration::new(
        scheme="mouip4b",
        handler="dev.wzzc.moui.p4b",
      ),
    )
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_PROTOCOL_REGISTER_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_PROTOCOL_REGISTER_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_PROTOCOL_REGISTER_CANCELLED")
      }
    }),
  )
}

///|
fn unregister_associations(environment : @services.AppEnvironment) -> Unit {
  let associations = environment.services().platform().associations()
  ignore(
    associations
    .unregister_file("mouip4b")
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P4B_FILE_ASSOCIATION_UNREGISTER_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_FILE_ASSOCIATION_UNREGISTER_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled =>
          println("MOUI_P4B_FILE_ASSOCIATION_UNREGISTER_CANCELLED")
      }
    }),
  )
  ignore(
    associations
    .unregister_protocol("mouip4b")
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_PROTOCOL_UNREGISTER_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_PROTOCOL_UNREGISTER_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_PROTOCOL_UNREGISTER_CANCELLED")
      }
    }),
  )
}

///|
fn autostart_status(
  environment : @services.AppEnvironment,
  label : String,
) -> Unit {
  let autostart = environment.services().platform().autostart()
  ignore(
    autostart
    .status()
    .start(result => {
      match result {
        @services.Success(status) =>
          println("MOUI_P4B_AUTOSTART_\{label} status=\{status.key()}")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_AUTOSTART_\{label}_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_AUTOSTART_\{label}_CANCELLED")
      }
    }),
  )
}

///|
fn autostart_set(
  environment : @services.AppEnvironment,
  label : String,
  enabled : Bool,
) -> Unit {
  let autostart = environment.services().platform().autostart()
  ignore(
    autostart
    .set(enabled)
    .start(result => {
      match result {
        @services.Success(status) =>
          println("MOUI_P4B_AUTOSTART_\{label} status=\{status.key()}")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_AUTOSTART_\{label}_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_AUTOSTART_\{label}_CANCELLED")
      }
    }),
  )
}

///|
fn shortcut(id~ : String) -> @services.GlobalShortcut {
  @services.GlobalShortcut::new(
    id~,
    shortcut=@core.KeyboardShortcut::new(
      key="9",
      modifiers=@core.KeyModifiers::new(control=true, shift=true),
    ),
  )
}

///|
fn register_shortcuts(environment : @services.AppEnvironment) -> Unit {
  let shortcuts = environment.services().platform().global_shortcuts()
  ignore(
    shortcuts
    .register(shortcut(id="p4b-toggle"))
    .start(result => {
      match result {
        @services.Success(@services.Registered) =>
          println("MOUI_P4B_SHORTCUT_REGISTER_OK id=p4b-toggle")
        @services.Success(@services.Conflict) =>
          println("MOUI_P4B_SHORTCUT_CONFLICT id=p4b-toggle")
        @services.Success(@services.Rejected(message)) =>
          println("MOUI_P4B_SHORTCUT_REJECTED id=p4b-toggle reason=\{message}")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_SHORTCUT_REGISTER_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_SHORTCUT_REGISTER_CANCELLED")
      }
    }),
  )
  ignore(
    shortcuts
    .register(shortcut(id="p4b-conflict"))
    .start(result => {
      match result {
        @services.Success(@services.Registered) =>
          println("MOUI_P4B_SHORTCUT_CONFLICT_REGISTERED id=p4b-conflict")
        @services.Success(@services.Conflict) =>
          println("MOUI_P4B_SHORTCUT_CONFLICT_OBSERVED id=p4b-conflict")
        @services.Success(@services.Rejected(message)) =>
          println("MOUI_P4B_SHORTCUT_CONFLICT_REJECTED reason=\{message}")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_SHORTCUT_CONFLICT_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_SHORTCUT_CONFLICT_CANCELLED")
      }
    }),
  )
}

///|
fn unregister_shortcuts(environment : @services.AppEnvironment) -> Unit {
  let shortcuts = environment.services().platform().global_shortcuts()
  ignore(
    shortcuts
    .unregister("p4b-toggle")
    .start(result => {
      match result {
        @services.Success(_) =>
          println("MOUI_P4B_SHORTCUT_UNREGISTER_OK id=p4b-toggle")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_SHORTCUT_UNREGISTER_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_SHORTCUT_UNREGISTER_CANCELLED")
      }
    }),
  )
}

///|
fn send_notification(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .notifications()
    .notify(
      @services.NotificationRequest::new(
        id="p4b-toast",
        title="MoUI P4b Toast",
        body="Matching-host Windows L3 notification probe",
      ),
    )
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_NOTIFICATION_SEND_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_NOTIFICATION_SEND_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_NOTIFICATION_SEND_CANCELLED")
      }
    }),
  )
}

///|
fn cancel_notification(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .notifications()
    .cancel("p4b-toast")
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_NOTIFICATION_CANCEL_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_NOTIFICATION_CANCEL_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_NOTIFICATION_CANCEL_CANCELLED")
      }
    }),
  )
}

///|
fn set_tray(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .tray()
    .set(
      @services.TrayItem::new(
        id="p4b-tray",
        label="MoUI P4b",
        tooltip="MoUI P4b L3 tray",
        actions=[
          @services.TrayAction::new(id="open", label="Open"),
          @services.TrayAction::new(id="quit", label="Quit"),
        ],
      ),
    )
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_TRAY_SET_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_TRAY_SET_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_TRAY_SET_CANCELLED")
      }
    }),
  )
}

///|
fn remove_tray(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .tray()
    .remove("p4b-tray")
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_TRAY_REMOVE_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_TRAY_REMOVE_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_TRAY_REMOVE_CANCELLED")
      }
    }),
  )
}

///|
fn open_share(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .sharing()
    .share(
      @services.ShareRequest::new(
        title="MoUI P4b Share",
        text="Native Windows DataTransferManager L3 probe",
        url=Some("https://example.test/moui-p4b"),
      ),
    )
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_SHARE_OPEN_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_SHARE_OPEN_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_SHARE_OPEN_CANCELLED")
      }
    }),
  )
}

///|
fn open_print(environment : @services.AppEnvironment) -> Unit {
  ignore(
    environment
    .services()
    .platform()
    .printing()
    .print(
      @services.PrintRequest::new(
        title="MoUI P4b Print",
        text="MoUI Windows P4b matching-host print probe.\n\nThe dialog below is the real PrintDlgExW path.",
      ),
    )
    .start(result => {
      match result {
        @services.Success(_) => println("MOUI_P4B_PRINT_OK")
        @services.Failure(error) =>
          println(
            "MOUI_P4B_PRINT_FAILURE code=\{error.code} message=\{error.message}",
          )
        @services.Cancelled => println("MOUI_P4B_PRINT_CANCELLED")
      }
    }),
  )
}
