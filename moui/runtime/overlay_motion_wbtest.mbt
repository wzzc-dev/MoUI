///|
test "overlay fade duration resolves reduced motion and theme tiers" {
  let neutral = RenderEnvironment::from_environment(
    @core.Environment::neutral(),
  )
  assert_eq(overlay_fade_duration_ms(neutral), 180.0)
  let reduced = RenderEnvironment::from_environment(
    @core.Environment::neutral().with_reduced_motion(true),
  )
  assert_eq(overlay_fade_duration_ms(reduced), 0.0)
  let base = @core.Environment::neutral()
  let custom = {
    ..base,
    theme: {
      ..base.theme,
      motion: {
        fast_ms: 10.0,
        normal_ms: 50.0,
        slow_ms: 100.0,
        easing: EaseInOut,
      },
    },
  }
  assert_eq(
    overlay_fade_duration_ms(RenderEnvironment::from_environment(custom)),
    50.0,
  )
}

///|
test "overlay enter opacity completes immediately at zero duration" {
  let enter = [(ElementId::new(7), 100.0)]
  // Zero duration (reduced motion): terminal at any elapsed time.
  assert_eq(overlay_enter_opacity(enter, ElementId::new(7), 100.0, 0.0), None)
  assert_eq(overlay_enter_opacity(enter, ElementId::new(7), 500.0, 0.0), None)
  // Mid-fade progress is elapsed/duration.
  let mid = overlay_enter_opacity(enter, ElementId::new(7), 190.0, 180.0)
  assert_eq(mid.unwrap(), 0.5)
  // A completed fade reports None so the render cache re-engages.
  assert_eq(overlay_enter_opacity(enter, ElementId::new(7), 500.0, 180.0), None)
  // Untracked surfaces render normally.
  assert_eq(overlay_enter_opacity(enter, ElementId::new(9), 190.0, 180.0), None)
}

///|
fn overlay_has_command_text(
  commands : Array[@core.DrawCommand],
  text : String,
) -> Bool {
  commands.any(command => {
    match command {
      @core.DrawText(run) => run.text == text
      _ => false
    }
  })
}

///|
test "presentation transition none skips runtime overlay fade" {
  let runtime = AppRuntime::new_view(
    root=@views.popup_host(
      @views.frame(
        @views.button("Open", on_click="open"),
        width=80.0,
        height=32.0,
      ),
      [
        @views.PresentationSpec::new(
          id="instant-menu",
          kind=Popover,
          anchor=HostBase,
          content=@views.frame(
            @views.text("Instant item"),
            width=120.0,
            height=24.0,
          ),
          transition=@views.PresentationTransition::None,
        ),
      ],
    ),
    size=@core.Size::new(width=200.0, height=100.0),
  )
  ignore(runtime.draw_frame())
  let has_opacity_push = runtime
    .draw_commands()
    .any(command => {
      match command {
        @core.PushOpacity(_) => true
        _ => false
      }
    })
  assert_false(has_opacity_push)
  assert_false(runtime.state.animfocus.active_animations)
  assert_true(runtime.state.overlay_enter_times.is_empty())
}

///|
test "presentation transition none closes without an exit ghost" {
  let runtime = AppRuntime::new_program(
    program=@core.Program::simple(
      init=true,
      update=fn(open, message) {
        match message {
          "close" => false
          _ => open
        }
      },
      view=fn(open) {
        @views.popup_host(
          @views.frame(
            @views.button("Anchor", on_click="noop"),
            width=80.0,
            height=32.0,
          ),
          [
            @views.PresentationSpec::new(
              id="instant-menu",
              kind=Popover,
              anchor=HostBase,
              content=@views.frame(
                @views.text("Instant item"),
                width=120.0,
                height=24.0,
              ),
              transition=@views.PresentationTransition::None,
              presented=open,
              dismiss=@views.PresentationDismissPolicy::new(
                outside_tap=true,
                escape=true,
                message=Some("close"),
              ),
            ),
          ],
        )
      },
    ),
    size=@core.Size::new(width=200.0, height=100.0),
  )
  ignore(runtime.draw_frame())
  assert_true(overlay_has_command_text(runtime.draw_commands(), "Instant item"))
  assert_true(runtime.state.overlay_enter_times.is_empty())
  ignore(runtime.dispatch_presentation_escape())
  ignore(runtime.draw_frame())
  assert_false(
    overlay_has_command_text(runtime.draw_commands(), "Instant item"),
  )
  assert_true(runtime.state.exiting_overlays.is_empty())
}
