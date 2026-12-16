///|
test "timer toggle and tick update the model" {
  let model = @platform.Model::new()
  let (running, _) = @platform.update(model, ToggleTimer)
  inspect(running.timer_running, content="true")
  let (ticked, _) = @platform.update(running, TimerTick)
  inspect(ticked.ticks, content="1")
}

///|
test "window resize records logical size" {
  let (model, _) = @platform.update(
    @platform.Model::new(),
    WindowResized(640.0, 480.0),
  )
  inspect(model.window_width, content="640")
  inspect(model.window_height, content="480")
}

///|
test "route open preserves timer state" {
  let (running, _) = @platform.update(@platform.Model::new(), ToggleTimer)
  let opened = running.open("canvas")
  inspect(opened.route(), content="canvas")
  inspect(opened.timer_running, content="true")
  let probe = opened.open("mobile-service-probe")
  inspect(probe.route(), content="mobile-service-probe")
  inspect(probe.timer_running, content="true")
}

///|
test "normalize platform route aliases" {
  inspect(
    @platform.normalize_platform_route("overview"),
    content="host-services",
  )
  inspect(@platform.normalize_platform_route("timer"), content="host-services")
  inspect(
    @platform.normalize_platform_route("mobile-service-probe"),
    content="mobile-service-probe",
  )
}

///|
test "subscriptions stay empty without host adapters" {
  let model = @platform.Model::new()
  let plan = @runtime.subscription_plan_summary(@platform.subscriptions(model))
  inspect(plan.source_count(), content="0")
}

///|
test "timer source is declared while running on another route" {
  let source = @services.TimerSource::new(start=(_interval, _dispatch) => None)
  let model = @platform.Model::new(
    timer_running=true,
    route="mobile-service-probe",
  )
  let plan = @runtime.subscription_plan_summary(
    @platform.subscriptions(model, timer_source=Some(source)),
  )
  assert_true(plan.source_count() >= 1)
}

///|
test "clipboard write uses a typed service task" {
  let fake = @services.FakeAppServices::new()
  let (_, effect) = @platform.update(
    @platform.Model::new(),
    WriteClipboard,
    services=fake.services(),
  )
  let summary = @runtime.effect_plan_summary(effect)
  inspect(summary.task_count(), content="1")
}

///|
test "action command map exposes a keyboard shortcut" {
  let commands = @platform.program_commands()
  inspect(commands.length(), content="1")
  inspect(commands[0].command().label, content="Platform tick")
  assert_true(commands[0].command().shortcut is Some(_))
  assert_true(commands[0].message() is ShortcutTick)
}

///|
test "stale service completion cannot overwrite the active operation" {
  let fake = @services.FakeAppServices::new()
  let (writing, _) = @platform.update(
    @platform.Model::new(),
    WriteClipboard,
    services=fake.services(),
  )
  let (reading, _) = @platform.update(
    writing,
    ReadClipboard,
    services=fake.services(),
  )
  let (stale, _) = @platform.update(
    reading,
    ClipboardWriteCompleted(1, Success(())),
  )
  assert_eq(stale.pending_service, Some(2))
  inspect(stale.last_event, content="Reading clipboard...")
}

///|
test "notification actions use typed service tasks" {
  let fake = @services.FakeAppServices::new()
  let (_, notify_effect) = @platform.update(
    @platform.Model::new(),
    Notify,
    services=fake.services(),
  )
  inspect(@runtime.effect_plan_summary(notify_effect).task_count(), content="1")
  let (_, permission_effect) = @platform.update(
    @platform.Model::new(),
    RequestNotificationPermission,
    services=fake.services(),
  )
  inspect(
    @runtime.effect_plan_summary(permission_effect).task_count(),
    content="1",
  )
}

///|
test "action notification preserves public action metadata" {
  let fake = @services.FakeAppServices::new()
  let (sent, _) = @platform.update(
    @platform.Model::new(),
    NotifyWithActions,
    services=fake.services(),
  )
  match fake.notification(sent.notification_id) {
    Some(request) => {
      inspect(request.actions.length(), content="2")
      inspect(request.actions[0].id, content="open")
      inspect(request.actions[1].id, content="archive")
    }
    None => fail("expected action notification request")
  }
}

///|
test "notification event subscription updates visible counters" {
  let source = @services.NotificationEventSource::new()
  let model = @platform.Model::new()
  let plan = @runtime.subscription_plan_summary(
    @platform.subscriptions(model, notification_events=Some(source)),
  )
  inspect(plan.source_count(), content="1")
  let (opened, _) = @platform.update(
    model,
    NotificationEventReceived(
      @services.NotificationEvent::new(
        id="showcase-notification-1",
        kind=@services.NotificationEventKind::Opened,
      ),
    ),
  )
  inspect(opened.notification_opened_count, content="1")
  let (dismissed, _) = @platform.update(
    opened,
    NotificationEventReceived(
      @services.NotificationEvent::new(
        id="showcase-notification-1",
        kind=@services.NotificationEventKind::Dismissed,
      ),
    ),
  )
  inspect(dismissed.notification_dismissed_count, content="1")
  let (acted, _) = @platform.update(
    dismissed,
    NotificationEventReceived(
      @services.NotificationEvent::new(
        id="showcase-notification-1",
        kind=@services.NotificationEventKind::Action,
        action_id=Some("open"),
      ),
    ),
  )
  inspect(acted.notification_action_count, content="1")
  inspect(acted.notification_last_action, content="open")
  inspect(
    acted.last_event,
    content="Notification event: action id=showcase-notification-1 action=open",
  )
}

///|
test "notification completion advances count and cancel clears the id" {
  let (sent, _) = @platform.update(@platform.Model::new(), Notify)
  assert_true(sent.notification_id != "")
  let (completed, _) = @platform.update(
    sent,
    NotificationCompleted(1, Success(())),
  )
  inspect(completed.notification_count, content="1")
  assert_eq(completed.pending_service, None)
  let (cancelling, _) = @platform.update(completed, CancelNotification)
  assert_eq(cancelling.pending_service, Some(2))
  let (cancelled, _) = @platform.update(
    cancelling,
    NotificationCancelCompleted(2, Success(())),
  )
  inspect(cancelled.notification_id, content="")
  inspect(cancelled.last_event, content="Notification cancelled")
}

///|
test "notification failure clears the active id" {
  let (sent, _) = @platform.update(@platform.Model::new(), Notify)
  assert_true(sent.notification_id != "")
  let (failed, _) = @platform.update(
    sent,
    NotificationCompleted(
      1,
      Failure(@services.ServiceError::unavailable("notifications")),
    ),
  )
  inspect(failed.notification_id, content="")
  inspect(failed.notification_count, content="0")
  assert_true(failed.last_event.contains("Notification unavailable"))
}

///|
test "permission completion records the host status" {
  let (requested, _) = @platform.update(
    @platform.Model::new(),
    RequestNotificationPermission,
  )
  assert_eq(requested.pending_service, Some(1))
  let (granted, _) = @platform.update(
    requested,
    PermissionCompleted(1, Success(@services.PermissionStatus::Granted)),
  )
  inspect(granted.notification_permission, content="granted")
  let (denied, _) = @platform.update(
    requested,
    PermissionCompleted(1, Success(@services.PermissionStatus::Denied)),
  )
  inspect(denied.notification_permission, content="denied")
}

///|
test "probe actions update counters" {
  let model = @platform.Model::new(route="mobile-service-probe")
  let (acted, _) = @platform.update(model, ProbeAction)
  inspect(acted.probe_action_count, content="1")
  let (submitted, _) = @platform.update(acted, ProbeSubmit)
  inspect(submitted.probe_submit_count, content="1")
}
