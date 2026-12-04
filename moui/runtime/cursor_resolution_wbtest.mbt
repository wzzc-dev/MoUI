///|
fn cursor_wb_pointer(
  phase : @core.PointerPhase,
  x : Double,
  y : Double,
) -> @core.AppEvent {
  Pointer(@core.PointerEvent::new(position=@core.Point::new(x~, y~), phase~))
}

///|
fn cursor_wb_hand() -> @core.CursorStyle {
  @core.CursorStyle::Icon(@core.CursorIcon::CursorPointer)
}

///|
/// Regression for the macOS Manage dropdown freeze: cursor resolution runs on
/// every presented frame, so a popup must not make it re-walk every non-overlay
/// subtree in the page. The old implementation scanned each node's descendants
/// for overlays, making one resolution quadratic in the page size. Pinning the
/// prepass and visit counters keeps this deterministic on slow CI runners.
test "cursor resolution skips overlay prepass over large non-overlay bases" {
  let rows : Array[@core.View[Unit]] = []
  for index in 0..<2000 {
    rows.push(
      @views.row(
        [
          @views.text("row \{index} a").frame(width=80.0, height=8.0),
          @views.text("row \{index} b").frame(width=80.0, height=8.0),
          @views.text("row \{index} c").frame(width=80.0, height=8.0),
          @views.text("row \{index} d").frame(width=80.0, height=8.0),
        ],
        spacing=0.0,
      ),
    )
  }
  let root = @views.popup_host(@views.column(rows, spacing=0.0), [
    @views.PresentationSpec::new(
      id="menu",
      kind=Popover,
      anchor=HostBase,
      content=@views.frame(@views.text("Item"), width=40.0, height=20.0),
    ),
  ])
  let runtime = AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=400.0, height=1200.0),
  )
  ignore(runtime.layout())
  ignore(runtime.dispatch_event(cursor_wb_pointer(Move, 2.0, 2.0)))
  let visits_before = runtime.state.stats.cursor_resolve_visit_count
  let scans_before = runtime.state.stats.cursor_overlay_scan_count
  for _ in 0..<5 {
    ignore(runtime.pointer_cursor())
  }
  let visits = runtime.state.stats.cursor_resolve_visit_count - visits_before
  let scans = runtime.state.stats.cursor_overlay_scan_count - scans_before
  // The hit chain still reaches the base leaf under the pointer.
  assert_true(visits >= 5)
  // Only the hoisted popup is an overlay candidate; the non-overlay base must
  // never be scanned for overlays.
  assert_true(scans <= 5 * 2)
}

///|
/// Regression for the Showcase picker freeze: an outside-tap barrier covers the
/// viewport, so every ancestor of the popup host reports a hit overlay
/// descendant. Once the overlay subtree returns no declaration, the old in-flow
/// pass re-entered that same ancestor and recursed again, doubling the walk per
/// level (2^depth). The pointer sits on the trigger, not the popup surface, so
/// the overlay path alone finds nothing and the duplicate only shows up in the
/// fallback walk.
test "cursor resolution does not re-enter overlay-bearing ancestors" {
  let base = @views.frame(@views.text("Trigger"), width=300.0, height=40.0)
  let popup = @views.PresentationSpec::new(
    id="picker",
    kind=Popover,
    anchor=HostBase,
    dismiss=@views.PresentationDismissPolicy::new(outside_tap=true),
    content=@views.frame(@views.text("Item"), width=80.0, height=20.0),
  )
  let mut root : @core.View[Unit] = @views.popup_host(base, [popup])
  for _ in 0..<21 {
    root = @views.column([root], spacing=0.0)
  }
  let root = root.cursor(cursor_wb_hand())
  let runtime = AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=400.0, height=1200.0),
  )
  ignore(runtime.layout())
  // The pointer is over the trigger base, under the viewport-covering barrier.
  ignore(runtime.dispatch_event(cursor_wb_pointer(Move, 2.0, 2.0)))
  let visits_before = runtime.state.stats.cursor_resolve_visit_count
  let scans_before = runtime.state.stats.cursor_overlay_scan_count
  for _ in 0..<3 {
    ignore(runtime.pointer_cursor())
  }
  let visits = runtime.state.stats.cursor_resolve_visit_count - visits_before
  let scans = runtime.state.stats.cursor_overlay_scan_count - scans_before
  assert_eq(runtime.pointer_cursor(), cursor_wb_hand())
  // 21 wrappers, the popup host, and its small subtrees stay a linear walk. The
  // old fallback re-entry doubled the visit count per wrapper.
  assert_true(visits < 3 * 100)
  assert_true(scans < 3 * 100)
}
