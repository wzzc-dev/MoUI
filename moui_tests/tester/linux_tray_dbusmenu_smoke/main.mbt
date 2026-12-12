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
fn tray_result(
  label : String,
  result : @services.ServiceTaskResult[Unit],
) -> Unit {
  match result {
    @services.Success(_) => println("MOUI_TRAY_DBUSMENU_\{label}_OK")
    @services.Failure(error) =>
      println(
        "MOUI_TRAY_DBUSMENU_\{label}_FAILURE code=\{error.code} message=\{error.message}",
      )
    @services.Cancelled => println("MOUI_TRAY_DBUSMENU_\{label}_CANCELLED")
  }
}

///|
async fn main {
  let tray_events = @services.TrayEventSource::new()
  let action_seen = Ref(false)
  let subscription = tray_events.subscription(
    key="linux-tray-dbusmenu-smoke",
    label="Linux dbusmenu smoke events",
    map=event => {
      let action = match event.action_id {
        Some(value) => value
        None => "-"
      }
      println(
        "MOUI_TRAY_DBUSMENU_EVENT id=\{event.id} kind=\{tray_event_kind_key(event.kind)} action=\{action}",
      )
      if event.kind == @services.TrayEventKind::Action &&
        event.action_id == Some("open") {
        action_seen.val = true
      }
    },
  )
  ignore(subscription.runtime_sources()[0].start(_ => ()))

  let environment = @linux_backend.app_environment(
    tray_events=Some(tray_events),
  )
  let trays = environment.services().platform().tray()
  ignore(
    trays
    .set(
      @services.TrayItem::new(
        id="moui-dbusmenu-smoke",
        label="MoUI dbusmenu smoke",
        tooltip="Linux tray dbusmenu smoke",
        actions=[
          @services.TrayAction::new(id="open", label="Open"),
          @services.TrayAction::new(id="quit", label="Quit"),
        ],
      ),
    )
    .start(result => tray_result("SET", result)),
  )
  println("MOUI_TRAY_DBUSMENU_READY id=moui-dbusmenu-smoke")

  let removed = Ref(false)
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, async fn() {
      while !removed.val {
        @async.sleep(50)
        if action_seen.val && !removed.val {
          removed.val = true
          ignore(
            trays
            .remove("moui-dbusmenu-smoke")
            .start(result => tray_result("REMOVE", result)),
          )
          println("MOUI_TRAY_DBUSMENU_REMOVE_REQUESTED id=moui-dbusmenu-smoke")
        }
      }
    })
    @apphost.run_app(
      "MoUI Linux Tray Dbusmenu Smoke",
      @fixture.runtime(width=420.0, height=160.0),
    )
    .render_all(@render_skia.from_env(platform=Linux))
    .backend(
      @linux_backend.entry(
        smoke_options=@linux_backend.LinuxHostSmokeOptions::new(
          accessibility_probe_exit_ms=20000,
        ),
      ),
    )
    .run_async_pump(frame_interval_ms=8)
    group.return_immediately(())
  })
}
