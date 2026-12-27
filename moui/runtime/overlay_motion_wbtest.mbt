///|
test "overlay transition duration resolves reduced motion and theme tiers" {
  let root : @core.View[Unit] = @views.frame(
    @views.text("anchor"),
    width=80.0,
    height=32.0,
  )
  let runtime = AppRuntime::new_view(
    root~,
    size=@core.Size::new(width=200.0, height=100.0),
  )
  assert_eq(runtime.state.overlay_transition_duration_ms(), 180.0)
  runtime.state.environment = @core.Environment::neutral().with_reduced_motion(
    true,
  )
  assert_eq(runtime.state.overlay_transition_duration_ms(), 0.0)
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
  runtime.state.environment = custom
  assert_eq(runtime.state.overlay_transition_duration_ms(), 50.0)
}

///|
test "overlay enter transition samples easing and completes at zero duration" {
  let zero = [
    {
      element_id: ElementId::new(7),
      spec: @core.TransitionSpec::new(duration_ms=0.0),
      started_ms: 100.0,
    },
  ]
  inspect(
    overlay_enter_transition_sample(
      zero,
      ElementId::new(7),
      100.0,
      reduced_motion=false,
    )
    is None,
    content="true",
  )
  let fade = [
    {
      element_id: ElementId::new(7),
      spec: @core.TransitionSpec::fade(duration_ms=180.0),
      started_ms: 100.0,
    },
  ]
  let mid = overlay_enter_transition_sample(
    fade,
    ElementId::new(7),
    190.0,
    reduced_motion=false,
  )
  match mid {
    Some((style, progress)) => {
      assert_true(style.opacity > 0.0 && style.opacity < 1.0)
      assert_true(progress > 0.0 && progress < 1.0)
    }
    None => fail("expected an in-flight transition")
  }
  inspect(
    overlay_enter_transition_sample(
      fade,
      ElementId::new(7),
      500.0,
      reduced_motion=false,
    )
    is None,
    content="true",
  )
  inspect(
    overlay_enter_transition_sample(
      fade,
      ElementId::new(9),
      190.0,
      reduced_motion=false,
    )
    is None,
    content="true",
  )
}

///|
test "overlay exit transition reverses from an interrupted enter" {
  let spec = @core.TransitionSpec::fade()
  let from = @core.TransitionStyle::identity().with_opacity(0.4)
  let early = spec.sample_exit(from_style=from, progress=0.0)
  inspect(early.opacity, content="0.4")
  let late = spec.sample_exit(from_style=from, progress=1.0)
  inspect(late.opacity, content="0")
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
  assert_true(runtime.state.overlay_enter_transitions.is_empty())
}

///|
fn overlay_has_scale_transform(commands : Array[@core.DrawCommand]) -> Bool {
  commands.any(command => {
    match command {
      @core.PushTransform(transform) => transform.a != 1.0 || transform.d != 1.0
      _ => false
    }
  })
}

///|
fn overlay_has_opacity_push(commands : Array[@core.DrawCommand]) -> Bool {
  commands.any(command => command is @core.PushOpacity(_))
}

///|
test "presentation scale transition animates opacity and centered scale" {
  let runtime = AppRuntime::new_view(
    root=@views.popup_host(
      @views.frame(
        @views.button("Open", on_click="open"),
        width=80.0,
        height=32.0,
      ),
      [
        @views.PresentationSpec::new(
          id="scale-menu",
          kind=Popover,
          anchor=HostBase,
          content=@views.frame(
            @views.text("Scaled item"),
            width=120.0,
            height=24.0,
          ),
          transition=@views.PresentationTransition::Scale,
        ),
      ],
    ),
    size=@core.Size::new(width=200.0, height=100.0),
  )
  ignore(runtime.draw_frame())
  let entering = runtime.draw_frame().commands
  assert_true(overlay_has_opacity_push(entering))
  assert_true(overlay_has_scale_transform(entering))
  runtime.advance_time(500.0)
  ignore(runtime.draw_frame())
  let settled = runtime.draw_frame().commands
  assert_false(overlay_has_opacity_push(settled))
  assert_false(overlay_has_scale_transform(settled))
}

///|
test "presentation exit reverses from the visible enter frame" {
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
              id="scale-menu",
              kind=Popover,
              anchor=HostBase,
              content=@views.frame(
                @views.text("Scaled item"),
                width=120.0,
                height=24.0,
              ),
              transition=@views.PresentationTransition::Scale,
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
  runtime.advance_time(90.0)
  ignore(runtime.draw_frame())
  ignore(runtime.dispatch_presentation_escape())
  ignore(runtime.draw_frame())
  assert_eq(runtime.state.exiting_overlays.length(), 1)
  let ghost = runtime.state.exiting_overlays[0]
  assert_true(ghost.from_style.opacity > 0.0 && ghost.from_style.opacity < 1.0)
  let exiting = runtime.draw_frame().commands
  assert_true(overlay_has_opacity_push(exiting))
  runtime.advance_time(500.0)
  ignore(runtime.draw_frame())
  assert_true(runtime.state.exiting_overlays.is_empty())
}

///|
test "presentation transition respects reduced motion on enter and exit" {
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
              id="reduced-menu",
              kind=Popover,
              anchor=HostBase,
              content=@views.frame(
                @views.text("Reduced item"),
                width=120.0,
                height=24.0,
              ),
              transition=@views.PresentationTransition::Scale,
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
    environment=@core.Environment::neutral().with_reduced_motion(true),
  )
  ignore(runtime.draw_frame())
  assert_true(runtime.state.overlay_enter_transitions.is_empty())
  let entering = runtime.draw_frame().commands
  assert_false(overlay_has_opacity_push(entering))
  assert_false(overlay_has_scale_transform(entering))
  ignore(runtime.dispatch_presentation_escape())
  ignore(runtime.draw_frame())
  assert_true(runtime.state.exiting_overlays.is_empty())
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
  assert_true(runtime.state.overlay_enter_transitions.is_empty())
  ignore(runtime.dispatch_presentation_escape())
  ignore(runtime.draw_frame())
  assert_false(
    overlay_has_command_text(runtime.draw_commands(), "Instant item"),
  )
  assert_true(runtime.state.exiting_overlays.is_empty())
}
