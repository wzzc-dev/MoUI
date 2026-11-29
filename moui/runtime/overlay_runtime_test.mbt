///|
test "overlay host modal barrier blocks base and dismisses outside" {
  let received : Array[String] = []
  let base = @views.button("Base", on_click="base")
  let root = @views.overlay_host(base, [
    @views.PresentationSpec::new(
      id="dialog",
      kind=Dialog,
      content=@views.text("Dialog", width=40.0, height=20.0),
      modality=Modal,
      dismiss=@views.PresentationDismissPolicy::new(
        outside_tap=true,
        message=Some("dismiss"),
      ),
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=100.0),
    on_message=Some(message => received.push(message)),
  )
  ignore(runtime.layout())
  ignore(
    runtime.dispatch_pointer_input(
      @core.PointerEvent::new(
        position=@core.Point::new(x=2.0, y=2.0),
        phase=Down,
      ),
    ),
  )
  assert_true(received == ["dismiss"])
  ignore(
    runtime.dispatch_pointer_input(
      @core.PointerEvent::new(position=@core.Point::new(x=2.0, y=2.0), phase=Up),
    ),
  )
  assert_true(!received.contains("base"))
}

///|
test "overlay host escape dismisses the top-most presentation" {
  let received : Array[String] = []
  let root = @views.overlay_host(@views.text("Base"), [
    @views.PresentationSpec::new(
      id="first",
      kind=Dialog,
      content=@views.text("First"),
      dismiss=@views.PresentationDismissPolicy::new(message=Some("first")),
    ),
    @views.PresentationSpec::new(
      id="second",
      kind=Dialog,
      content=@views.text("Second"),
      dismiss=@views.PresentationDismissPolicy::new(message=Some("second")),
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=100.0),
    on_message=Some(message => received.push(message)),
  )
  ignore(runtime.layout())
  assert_true(runtime.dispatch_presentation_escape())
  assert_true(received == ["second"])
}

///|
test "overlay host back and host close use independent policies" {
  let received : Array[String] = []
  let root = @views.overlay_host(@views.text("Base"), [
    @views.PresentationSpec::new(
      id="back",
      kind=Sheet,
      content=@views.text("Back"),
      dismiss=@views.PresentationDismissPolicy::new(
        escape=false,
        system_back=true,
        host_close=false,
        message=Some("back"),
      ),
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=120.0, height=80.0),
    on_message=Some(message => received.push(message)),
  )
  ignore(runtime.layout())
  assert_true(!runtime.dispatch_presentation_escape())
  assert_true(received.is_empty())
  assert_true(runtime.dispatch_presentation_back())
  assert_true(received == ["back"])
}

///|
test "overlay host resolves stable anchors after base layout" {
  let anchor : @core.View[Unit] = @views.frame(
    @views.text("Anchor"),
    width=32.0,
    height=18.0,
  ).key("menu-anchor")
  let base = @views.padding_edges(anchor, top=12.0, left=24.0)
  let root = @views.overlay_host(base, [
    @views.PresentationSpec::new(
      id="menu",
      kind=Popover,
      anchor=@views.PresentationAnchor::stable_key("menu-anchor"),
      placement=Some(
        @views.PresentationPlacement::new(
          candidates=[BelowStart],
          viewport_insets=@core.Insets::all(4.0),
        ),
      ),
      content=@views.frame(@views.text("Menu"), width=40.0, height=20.0),
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=100.0),
  )
  let layout = runtime.layout()
  let anchor_frame = match runtime.anchor_frame("menu-anchor") {
    Some(frame) => frame
    None => fail("missing anchor")
  }
  assert_true(anchor_frame.origin.x == 24.0)
  assert_true(anchor_frame.origin.y == 12.0)
  assert_true(layout.children.length() == 2)
  let presentation_frame = layout.children[1].frame
  assert_true(presentation_frame.origin.x == anchor_frame.origin.x)
  assert_true(presentation_frame.origin.y >= anchor_frame.max_y())
}

///|
test "overlay host placement settles in a single layout pass" {
  let anchor : @core.View[Unit] = @views.frame(
    @views.text("Anchor"),
    width=32.0,
    height=18.0,
  ).key("menu-anchor")
  let base = @views.padding_edges(anchor, top=12.0, left=24.0)
  let root = @views.overlay_host(base, [
    @views.PresentationSpec::new(
      id="menu",
      kind=Popover,
      anchor=@views.PresentationAnchor::stable_key("menu-anchor"),
      content=@views.frame(@views.text("Menu"), width=40.0, height=20.0),
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=100.0),
  )
  // First frame: the presentation is already at its resolved position. The
  // former anchor-in-layout design fell back to the viewport center and only
  // converged on a second full-tree pass.
  let layout = runtime.layout()
  assert_true(layout.children.length() == 2)
  let presentation_frame = layout.children[1].frame
  assert_true(presentation_frame.origin.x == 24.0)
  assert_true(presentation_frame.origin.y >= 30.0)
  assert_true(runtime.inspector_snapshot().runtime().layout_pass_count() == 1)
  // An undispatched frame performs no extra layout work.
  ignore(runtime.layout())
  assert_true(runtime.inspector_snapshot().runtime().layout_pass_count() == 1)
}

///|
test "anchored relayout adds exactly one layout pass" {
  let anchor : @core.View[Unit] = @views.frame(
    @views.text("Anchor"),
    width=32.0,
    height=18.0,
  ).key("menu-anchor")
  let base = @views.padding_edges(anchor, top=12.0, left=24.0)
  let root = @views.overlay_host(base, [
    @views.PresentationSpec::new(
      id="menu",
      kind=Popover,
      anchor=@views.PresentationAnchor::stable_key("menu-anchor"),
      content=@views.frame(@views.text("Menu"), width=40.0, height=20.0),
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=100.0),
  )
  ignore(runtime.layout())
  let passes_before = runtime.inspector_snapshot().runtime().layout_pass_count()
  // A relayout request with an open presentation must not re-enter layout for
  // anchor resolution: exactly one pass, and the placement stays resolved.
  runtime.set_text_system(@core.TextSystem::fallback())
  let layout = runtime.layout()
  let passes_after = runtime.inspector_snapshot().runtime().layout_pass_count()
  assert_true(passes_after == passes_before + 1)
  assert_true(layout.children[1].frame.origin.x == 24.0)
  assert_true(layout.children[1].frame.origin.y >= 30.0)
}

///|
test "popup host sizes to base and places popup below it" {
  let root = @views.popup_host(
    @views.frame(
      @views.button("Open", on_click="open"),
      width=80.0,
      height=32.0,
    ),
    [
      @views.PresentationSpec::new(
        id="menu",
        kind=Popover,
        anchor=HostBase,
        placement=Some(
          @views.PresentationPlacement::new(
            viewport_insets=@core.Insets::all(0.0),
          ),
        ),
        content=@views.frame(@views.text("Item"), width=60.0, height=24.0),
      ),
    ],
  )
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=100.0),
  )
  let layout = runtime.layout()
  // The base child keeps its own size and the popup anchors to it, even
  // though a parent-assigned frame may be larger than the control.
  assert_true(layout.children.length() == 2)
  let base_frame = layout.children[0].frame
  assert_true(base_frame.size.width == 80.0)
  assert_true(base_frame.size.height == 32.0)
  // The popup is placed below the base child's frame (BelowStart default).
  let popup_frame = layout.children[1].frame
  assert_true(popup_frame.origin.x == 0.0)
  assert_true(popup_frame.origin.y == 32.0)
  assert_true(runtime.inspector_snapshot().runtime().layout_pass_count() == 1)
}

///|
test "nested overlay hosts dismiss top-most first" {
  // A dialog (outer host) whose content contains a popover (inner host):
  // Escape must reach the inner popover before the dialog, matching visual
  // top-most order.
  let received : Array[String] = []
  let inner_popover : @core.View[String] = @views.popup_host(
    @views.frame(@views.text("Anchor"), width=40.0, height=12.0),
    [
      @views.PresentationSpec::new(
        id="inner",
        kind=Popover,
        anchor=HostBase,
        content=@views.frame(@views.text("Inner"), width=40.0, height=20.0),
        dismiss=@views.PresentationDismissPolicy::new(
          message=Some("close-inner"),
        ),
      ),
    ],
  )
  let root = @views.overlay_host(@views.text("Base"), [
    @views.PresentationSpec::new(
      id="dialog",
      kind=Dialog,
      content=@views.frame(inner_popover, width=100.0, height=40.0),
      modality=Modal,
      dismiss=@views.PresentationDismissPolicy::new(
        message=Some("close-dialog"),
      ),
    ),
  ])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=100.0),
    on_message=Some(message => received.push(message)),
  )
  ignore(runtime.layout())
  ignore(runtime.dispatch_presentation_escape())
  if received != ["close-inner"] {
    fail("expected the inner popover to dismiss before the dialog")
  }
}

///|
fn ghost_picker_click(
  runtime : @runtime.AppRuntime,
  x : Double,
  y : Double,
) -> Unit {
  ignore(
    runtime.dispatch_event(
      Pointer(
        @core.PointerEvent::new(position=@core.Point::new(x~, y~), phase=Down),
      ),
    ),
  )
  ignore(
    runtime.dispatch_event(
      Pointer(
        @core.PointerEvent::new(position=@core.Point::new(x~, y~), phase=Up),
      ),
    ),
  )
}

///|

///|
enum GhostPickerMsg {
  GhostPickerOpen(Bool)
  GhostPickerSelect(String)
}

///|
struct GhostPickerModel {
  open : Bool
  selected : String
}

///|
fn ghost_picker_runtime(
  environment~ : @core.Environment = @core.Environment::neutral(),
  padding~ : (Double, Double)? = None,
) -> @runtime.AppRuntime {
  @runtime.AppRuntime::new_program(
    program=@core.Program::simple(
      init=({ open: false, selected: "one", } : GhostPickerModel),
      update=(model, message) => {
        match message {
          GhostPickerOpen(open) => { ..model, open, }
          GhostPickerSelect(id) => { selected: id, open: false, }
        }
      },
      view=model => {
        let body = @views.column(
          [
            @views.frame(
              @views.picker(
                [
                  @views.picker_item("one", "One"),
                  @views.picker_item("two", "Two"),
                  @views.picker_item("three", "Three"),
                ],
                selected=model.selected,
                on_select=id => GhostPickerSelect(id),
                expanded=model.open,
                on_expanded_change=open => GhostPickerOpen(open),
                placeholder="Pick",
                max_height=160.0,
              ),
              width=200.0,
              height=40.0,
            ),
          ],
          spacing=0.0,
        )
        match padding {
          Some((top, left)) => @views.padding_edges(body, top~, left~)
          None => body
        }
      },
    ),
    size=@core.Size::new(width=200.0, height=160.0),
    environment~,
  )
}

///|
test "closing a picker popup retains a fading ghost then prunes it" {
  let runtime = ghost_picker_runtime()
  ignore(runtime.draw_frame())
  ghost_picker_click(runtime, 12.0, 12.0)
  ignore(runtime.draw_frame())
  let has_fade = () => {
    runtime
    .draw_commands()
    .any(command => {
      match command {
        PushOpacity(_) => true
        _ => false
      }
    })
  }
  // Selecting an item closes the popup: the removed subtree replays as a
  // fading ghost until the transition duration elapses.
  for phase in [@core.PointerPhase::Down, @core.PointerPhase::Up] {
    ignore(
      runtime.dispatch_event(
        Pointer(
          @core.PointerEvent::new(
            position=@core.Point::new(x=12.0, y=84.0),
            phase~,
          ),
        ),
      ),
    )
  }
  ignore(runtime.draw_frame())
  assert_true(has_fade())
  runtime.advance_time(400.0)
  ignore(runtime.draw_frame())
  assert_true(!has_fade())
}

///|
test "overlay exit ghost follows the theme motion duration" {
  let runtime = ghost_picker_runtime()
  ignore(runtime.draw_frame())
  ghost_picker_click(runtime, 12.0, 12.0)
  ignore(runtime.draw_frame())
  let has_fade = () => {
    runtime
    .draw_commands()
    .any(command => {
      match command {
        PushOpacity(_) => true
        _ => false
      }
    })
  }
  for phase in [@core.PointerPhase::Down, @core.PointerPhase::Up] {
    ignore(
      runtime.dispatch_event(
        Pointer(
          @core.PointerEvent::new(
            position=@core.Point::new(x=12.0, y=84.0),
            phase~,
          ),
        ),
      ),
    )
  }
  ignore(runtime.draw_frame())
  assert_true(has_fade())
  // The neutral theme's normal motion tier is 180ms: the ghost must still be
  // fading past the former hardcoded 160ms default, proving the duration is
  // theme-sourced.
  runtime.advance_time(170.0)
  ignore(runtime.draw_frame())
  assert_true(has_fade())
  runtime.advance_time(200.0)
  ignore(runtime.draw_frame())
  assert_true(!has_fade())
}

///|
fn overlay_text_frame(
  commands : Array[@core.DrawCommand],
  text : String,
) -> @core.Rect? {
  for command in commands {
    match command {
      @core.DrawText(run) => if run.text == text { return Some(run.frame) }
      _ => ()
    }
  }
  None
}

///|
test "overlay exit ghost keeps its screen placement" {
  let runtime = ghost_picker_runtime(padding=Some((80.0, 120.0)))
  ignore(runtime.draw_frame())
  ghost_picker_click(runtime, 132.0, 92.0)
  ignore(runtime.draw_frame())
  let item = match overlay_text_frame(runtime.draw_commands(), "Two") {
    Some(frame) => frame
    None => abort("popup item was not painted")
  }
  let third = match overlay_text_frame(runtime.draw_commands(), "Three") {
    Some(frame) => frame
    None => abort("popup third item was not painted")
  }
  ignore(
    runtime.dispatch_event(
      Pointer(
        @core.PointerEvent::new(
          position=@core.Point::new(
            x=third.origin.x + third.size.width / 2.0,
            y=third.origin.y + third.size.height / 2.0,
          ),
          phase=Up,
        ),
      ),
    ),
  )
  ignore(runtime.draw_frame())
  // The trigger now reads "Three", so the only "Two" left is the exit ghost.
  let ghost = match overlay_text_frame(runtime.draw_commands(), "Two") {
    Some(frame) => frame
    None => abort("overlay exit ghost was not painted")
  }
  assert_eq(ghost, item)
}

///|
test "picker popup dismisses on outside tap and escape" {
  let runtime = ghost_picker_runtime()
  let is_open = () => {
    overlay_text_frame(runtime.draw_commands(), "Two") is Some(_)
  }
  ignore(runtime.draw_frame())
  ghost_picker_click(runtime, 12.0, 12.0)
  ignore(runtime.draw_frame())
  assert_true(is_open())
  // Outside tap: the non-modal presentation barrier owns the press and sends
  // the dismissal message.
  runtime.dispatch_event(
    Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=150.0, y=150.0),
        phase=Down,
      ),
    ),
  )
  runtime.dispatch_event(
    Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=150.0, y=150.0),
        phase=Up,
      ),
    ),
  )
  ignore(runtime.draw_frame())
  runtime.advance_time(400.0)
  ignore(runtime.draw_frame())
  assert_false(is_open())
  // Escape: the overlay host's top-most dismissal layer.
  ghost_picker_click(runtime, 12.0, 12.0)
  ignore(runtime.draw_frame())
  assert_true(is_open())
  ignore(runtime.draw_frame())
  ignore(runtime.dispatch_presentation_escape())
  runtime.advance_time(800.0)
  ignore(runtime.draw_frame())
  runtime.advance_time(1600.0)
  ignore(runtime.draw_frame())
  assert_false(is_open())
}

///|
test "reduced motion completes overlay exits immediately" {
  let runtime = ghost_picker_runtime(
    environment=@core.Environment::neutral().with_reduced_motion(true),
  )
  ignore(runtime.draw_frame())
  ghost_picker_click(runtime, 12.0, 12.0)
  ignore(runtime.draw_frame())
  let has_fade = () => {
    runtime
    .draw_commands()
    .any(command => {
      match command {
        PushOpacity(_) => true
        _ => false
      }
    })
  }
  for phase in [@core.PointerPhase::Down, @core.PointerPhase::Up] {
    ignore(
      runtime.dispatch_event(
        Pointer(
          @core.PointerEvent::new(
            position=@core.Point::new(x=12.0, y=84.0),
            phase~,
          ),
        ),
      ),
    )
  }
  ignore(runtime.draw_frame())
  // Zero transition duration: the removed popup is pruned in the same frame
  // it is captured instead of replaying a fading ghost.
  assert_true(!has_fade())
}

///|
test "portal popup covering a text field blocks focus until dismissed" {
  let received : Array[String] = []
  let program : @core.Program[Bool, String] = @core.Program::simple(
    init=true,
    update=fn(model, msg) {
      received.push(msg)
      match msg {
        "close-menu" => false
        "open" => true
        _ => model
      }
    },
    view=fn(presented) {
      @views.column(
        [
          @views.popup_host(
            @views.frame(
              @views.button("Open", on_click="open"),
              width=80.0,
              height=32.0,
            ),
            [
              @views.PresentationSpec::new(
                id="menu",
                kind=Popover,
                anchor=HostBase,
                content=@views.frame(
                  @views.text("Item"),
                  width=200.0,
                  height=120.0,
                ),
                presented~,
                dismiss=@views.PresentationDismissPolicy::new(
                  message=Some("close-menu"),
                ),
              ),
            ],
          ),
          @views.frame(
            @views.text_field(
              "",
              on_input=_ => "field",
              width=200.0,
              height=120.0,
            ),
            width=200.0,
            height=120.0,
          ),
        ],
        spacing=0.0,
      )
    },
  )
  let runtime = @runtime.AppRuntime::new_program(
    program~,
    size=@core.Size::new(width=200.0, height=160.0),
  )
  ignore(runtime.draw_frame())
  // The popup surface anchors below the 32px base and overlaps the top of
  // the text field. A press on the covered field must not move focus into
  // it: the popup owns pointer pickup, and its non-focusable content must
  // not let the event fall through to in-flow content.
  runtime.dispatch_event(
    Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=100.0, y=45.0),
        phase=Down,
      ),
    ),
  )
  runtime.dispatch_event(
    Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=100.0, y=45.0),
        phase=Up,
      ),
    ),
  )
  ignore(runtime.draw_frame())
  assert_true(!runtime.focused_text_input().focused)
  // Escape dismisses the top-most dismissal layer; the app model drops the
  // presentation.
  ignore(runtime.dispatch_presentation_escape())
  if !received.contains("close-menu") {
    fail("expected the portal popup to dismiss on escape")
  }
  ignore(runtime.draw_frame())
  // With the popup gone the field is reachable again.
  runtime.dispatch_event(
    Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=100.0, y=45.0),
        phase=Down,
      ),
    ),
  )
  runtime.dispatch_event(
    Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=100.0, y=45.0),
        phase=Up,
      ),
    ),
  )
  ignore(runtime.draw_frame())
  assert_true(runtime.focused_text_input().focused)
}

///|
/// A modal dialog inside a **nested** overlay host (e.g. an app-level modal
/// host wrapped by a control/toast host) must stay clickable.
///
/// Regression: the dispatch prepass enqueued a subtree-overlay owner (the
/// inner host) and the in-flow loop enqueued the same child again — the
/// duplicate delivery pressed the target on the first pass and then ran the
/// stale-hover branch against it on the second, synthesizing an Exit that
/// cancelled the fresh press. Every tap inside such a dialog died silently
/// while the dialog still painted at the right place (settings' close button
/// in the studio app was the reported case).
test "modal dialog inside a nested overlay host receives taps" {
  let received : Array[String] = []
  let chip = @views.container(
    @views.center(
      @views.text("关闭", width=40.0, height=16.0),
      width=60.0,
      height=24.0,
    ),
    width=60.0,
    height=24.0,
    padding=0.0,
  ).on_tap("close-click")
  let content = @views.column(
    [@views.text("Body", width=300.0, height=400.0), chip],
    spacing=8.0,
  )
  let inner = @views.overlay_host(@views.text("Base"), [
    @views.PresentationSpec::new(
      id="dialog",
      kind=Dialog,
      content~,
      modality=Modal,
      dismiss=@views.PresentationDismissPolicy::new(outside_tap=false),
    ),
  ])
  // The outer host wraps the modal host exactly like an app toast layer.
  let root = @views.overlay_host(inner, [])
  let runtime = @runtime.AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=1280.0, height=800.0),
    on_message=Some(message => received.push(message)),
  )
  ignore(runtime.layout())
  // Dialog content (~316x436) centers at (490,184); the chip row sits at
  // y≈592..616 with the chip text starting at x≈500.
  ignore(
    runtime.dispatch_pointer_input(
      @core.PointerEvent::new(
        position=@core.Point::new(x=520.0, y=610.0),
        phase=Down,
      ),
    ),
  )
  ignore(
    runtime.dispatch_pointer_input(
      @core.PointerEvent::new(
        position=@core.Point::new(x=520.0, y=610.0),
        phase=Up,
      ),
    ),
  )
  assert_true(received.contains("close-click"))
  // 恰好一次：重复派发会把第二次变成 Exit 取消（旧缺陷的双派发痕迹）
  let mut count = 0
  for message in received {
    if message == "close-click" {
      count = count + 1
    }
  }
  assert_eq(count, 1)
}
