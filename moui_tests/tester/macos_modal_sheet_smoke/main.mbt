///|
fn mlog(line : String) -> Unit {
  println("modal-smoke: \{line}")
}

///|
fn modal_smoke_check(label : String, condition : Bool) -> Unit {
  if condition {
    mlog("ok \{label}")
  } else {
    mlog("FAILED \{label}")
    @sys.exit(1)
  }
}

///|
fn modal_smoke_request(
  request_id : Int32,
  generation : Int32,
) -> @backend.HostModalRequest {
  @backend.HostModalRequest::new(
    request_id~,
    presentation_id="macos-host-modal-smoke",
    generation~,
    bounds=@core.Rect::new(x=40.0, y=40.0, width=420.0, height=240.0),
    modality=@backend.HostModalModality::Modal,
  )
}

///|
fn modal_sheet_smoke_run() -> Unit {
  let presenter = @macos.macos_modal_presenter()
  modal_smoke_check(
    "presenter reports native modal capability",
    presenter.capabilities().supports_native_modal(),
  )
  // Let the host finish ordering/showing its primary window and become key.
  @macos.macos_host_modal_drain(1200)
  let initial = @macos.macos_host_modal_snapshot()
  modal_smoke_check("no sheet before first present", !initial.sheet_open())

  // Confirm path: the sheet is ordered on the owning window, the visible
  // Confirm control dismisses it once, and focus returns to the owner.
  let (confirm_session, confirm_events) = presenter.present(
    modal_smoke_request(101, 3),
  )
  modal_smoke_check(
    "confirm session Accepted",
    confirm_session.state() is Accepted,
  )
  modal_smoke_check(
    "confirm events include Pending+Accepted",
    confirm_events.length() == 2,
  )
  @macos.macos_host_modal_drain(300)
  let presented = @macos.macos_host_modal_snapshot()
  modal_smoke_check("sheet is open after present", presented.sheet_open())
  modal_smoke_check(
    "sheet was visibly presented",
    presented.last_sheet_visible(),
  )
  modal_smoke_check(
    "present count is exactly 1",
    presented.present_count() == 1,
  )
  mlog("sheet-open-confirm (screenshot window)")
  @macos.macos_host_modal_drain(1600)

  modal_smoke_check(
    "confirm control click reached",
    @macos.macos_host_modal_click(true),
  )
  @macos.macos_host_modal_drain(1200)
  let confirmed = @macos.macos_host_modal_snapshot()
  modal_smoke_check(
    "confirm closed the sheet once",
    confirmed.completion_count() == 1,
  )
  modal_smoke_check("confirm return code is OK", confirmed.last_response() == 1)
  modal_smoke_check(
    "no sheet remains open after confirm",
    !confirmed.sheet_open(),
  )
  modal_smoke_check(
    "owner regained key after confirm",
    confirmed.last_owner_key(),
  )
  modal_smoke_check(
    "previous first responder restored after confirm",
    confirmed.last_focus_restored(),
  )
  modal_smoke_check(
    "confirm emitted one close request",
    confirmed.close_request_count() == 1,
  )
  modal_smoke_check(
    "native completion settles the neutral session",
    presenter.poll_native_close(confirm_session) is Some(_),
  )
  modal_smoke_check(
    "session is Closed after confirm",
    confirm_session.state() is Closed,
  )

  // Duplicate close and stale-generation close must not reach AppKit again.
  modal_smoke_check(
    "duplicate presenter close is dropped",
    presenter.close(confirm_session) is None,
  )
  let stale_close = confirm_session.close(999, 3)
  modal_smoke_check("stale request close is dropped", stale_close is None)
  let stale_generation = confirm_session.close(101, 99)
  modal_smoke_check(
    "stale generation close is dropped",
    stale_generation is None,
  )
  modal_smoke_check(
    "no stale native click accepted",
    !@macos.macos_host_modal_click(true),
  )
  modal_smoke_check(
    "poll after close emits nothing",
    presenter.poll_native_close(confirm_session) is None,
  )
  @macos.macos_host_modal_drain(400)
  let after_duplicates = @macos.macos_host_modal_snapshot()
  modal_smoke_check(
    "no duplicate completion after close",
    after_duplicates.completion_count() == 1,
  )
  modal_smoke_check(
    "no extra native close after close",
    after_duplicates.close_request_count() == 1,
  )

  // Cancel path: the Cancel control dismisses with the Cancel response and
  // restores the same owner focus state.
  let (cancel_session, cancel_events) = presenter.present(
    modal_smoke_request(102, 7),
  )
  modal_smoke_check(
    "cancel session Accepted",
    cancel_session.state() is Accepted,
  )
  modal_smoke_check(
    "cancel events include Pending+Accepted",
    cancel_events.length() == 2,
  )
  @macos.macos_host_modal_drain(300)
  let second_presented = @macos.macos_host_modal_snapshot()
  modal_smoke_check("sheet is open for cancel", second_presented.sheet_open())
  @macos.macos_host_modal_drain(500)
  modal_smoke_check(
    "cancel control click reached",
    @macos.macos_host_modal_click(false),
  )
  @macos.macos_host_modal_drain(1200)
  let cancelled = @macos.macos_host_modal_snapshot()
  modal_smoke_check(
    "cancel closed the sheet once",
    cancelled.completion_count() == 2,
  )
  modal_smoke_check(
    "cancel return code is Cancel",
    cancelled.last_response() == 0,
  )
  modal_smoke_check(
    "no sheet remains open after cancel",
    !cancelled.sheet_open(),
  )
  modal_smoke_check(
    "owner regained key after cancel",
    cancelled.last_owner_key(),
  )
  modal_smoke_check(
    "previous first responder restored after cancel",
    cancelled.last_focus_restored(),
  )
  modal_smoke_check(
    "cancel emitted one close request",
    cancelled.close_request_count() == 2,
  )
  modal_smoke_check(
    "native cancel completion settles the neutral session",
    presenter.poll_native_close(cancel_session) is Some(_),
  )
  modal_smoke_check(
    "session is Closed after cancel",
    cancel_session.state() is Closed,
  )

  // Programmatic close through the presenter (not a button) also ends the
  // native sheet exactly once.
  let (close_session, _) = presenter.present(modal_smoke_request(103, 11))
  modal_smoke_check(
    "programmatic close session Accepted",
    close_session.state() is Accepted,
  )
  @macos.macos_host_modal_drain(500)
  modal_smoke_check(
    "programmatic close emits Closed",
    presenter.close(close_session) is Some(_),
  )
  @macos.macos_host_modal_drain(1200)
  let closed = @macos.macos_host_modal_snapshot()
  modal_smoke_check(
    "programmatic close completed once",
    closed.completion_count() == 3,
  )
  modal_smoke_check(
    "programmatic close request count",
    closed.close_request_count() == 3,
  )
  modal_smoke_check(
    "programmatic close restored focus",
    closed.last_focus_restored(),
  )
  modal_smoke_check(
    "duplicate programmatic close dropped",
    presenter.close(close_session) is None,
  )
  modal_smoke_check(
    "poll after programmatic close emits nothing",
    presenter.poll_native_close(close_session) is None,
  )
  @macos.macos_host_modal_drain(400)
  let final_snapshot = @macos.macos_host_modal_snapshot()
  modal_smoke_check(
    "final completion count stable",
    final_snapshot.completion_count() == 3,
  )
  mlog("all matching-host modal sheet checks passed")
}

///|
fn main {
  @apphost.run_app("MoUI Native Modal Sheet Probe", @fixture.runtime())
  .render(@render_skia.raster(font_resolution=EmptyTypeface))
  .backend(
    @macos.entry(
      options=@macos.MacosHostAppOptions::new(
        show_after_first_present=false,
        on_ready=Some(() => {
          modal_sheet_smoke_run()
          @sys.exit(0)
        }),
      ),
    ),
  )
  .run()
}
