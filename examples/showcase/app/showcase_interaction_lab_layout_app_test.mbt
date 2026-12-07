///|
fn interaction_lab_runtime() -> @runtime.AppRuntime {
  @runtime.new_program_with_dimensions(
    program=@app.ShowcaseModel::new(route="diagnostics/interaction-lab").program(),
    width=1100.0,
    height=680.0,
  )
}

///|
fn interaction_lab_layout_frame(
  snapshot : @runtime.InspectorSnapshot,
  key : String,
) -> @core.Rect {
  let mut found : (@core.Rect, Int32)? = None
  for entry in snapshot.layout().bounds() {
    for view in snapshot.view_tree().nodes() {
      if view.element_id() == entry.element_id() && view.key() == key {
        match found {
          Some((_, depth)) =>
            if entry.depth() < depth {
              found = Some((entry.frame(), entry.depth()))
            }
          None => found = Some((entry.frame(), entry.depth()))
        }
      }
    }
  }
  match found {
    Some((frame, _)) => frame
    None => abort("missing Interaction Lab layout frame: " + key)
  }
}

///|
fn interaction_lab_assert_same_row(
  left : @core.Rect,
  right : @core.Rect,
  label : String,
) -> Unit raise {
  assert_true(
    (left.origin.y - right.origin.y).abs() < 0.5,
    msg=label + " cards must share a top edge",
  )
}

///|
fn interaction_lab_assert_stacked(
  upper : @core.Rect,
  lower : @core.Rect,
  label : String,
) -> Unit raise {
  assert_true(
    upper.max_y() <= lower.origin.y,
    msg=label + " cards must not overlap",
  )
}

///|
fn interaction_lab_text_frame(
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
test "Interaction Lab cards stay natural-sized, aligned, and overlay-free" {
  let runtime = interaction_lab_runtime()
  ignore(runtime.draw_frame())
  let snapshot = runtime.inspector_snapshot()

  let keys = [
    "showcase.interaction-lab.tooltip", "showcase.interaction-lab.file-drop", "showcase.interaction-lab.focus-shortcut",
    "showcase.interaction-lab.gestures", "showcase.interaction-lab.trackpad-gestures",
    "showcase.interaction-lab.text-selection", "showcase.interaction-lab.popover-dropdown",
    "showcase.interaction-lab.variants", "showcase.interaction-lab.image-lifecycle",
    "showcase.interaction-lab.dialog", "showcase.interaction-lab.sheet",
  ]
  for key in keys {
    let frame = interaction_lab_layout_frame(snapshot, key)
    assert_true(
      frame.size.height > 0.0 && frame.size.height < 2000.0,
      msg=key + " must use a measured height, not a fixed or unbounded one",
    )
  }

  let tooltip = interaction_lab_layout_frame(snapshot, keys[0])
  let file_drop = interaction_lab_layout_frame(snapshot, keys[1])
  let focus_shortcut = interaction_lab_layout_frame(snapshot, keys[2])
  let gestures = interaction_lab_layout_frame(snapshot, keys[3])
  let trackpad = interaction_lab_layout_frame(snapshot, keys[4])
  let text_selection = interaction_lab_layout_frame(snapshot, keys[5])
  let popover = interaction_lab_layout_frame(snapshot, keys[6])
  let variants = interaction_lab_layout_frame(snapshot, keys[7])
  let image_lifecycle = interaction_lab_layout_frame(snapshot, keys[8])
  let dialog = interaction_lab_layout_frame(snapshot, keys[9])
  let sheet = interaction_lab_layout_frame(snapshot, keys[10])

  assert_true(
    tooltip.size.height < 140.0,
    msg="the Tooltip card must keep its natural height",
  )
  assert_true(
    tooltip.size.height < file_drop.size.height,
    msg="a short Tooltip card must not be stretched to the File Drop row height",
  )

  interaction_lab_assert_same_row(tooltip, file_drop, "Tooltip / File Drop")
  interaction_lab_assert_same_row(
    focus_shortcut, gestures, "Focus + Shortcut / Gestures",
  )
  interaction_lab_assert_same_row(
    trackpad, text_selection, "Trackpad gestures / Text Selection",
  )
  interaction_lab_assert_same_row(
    popover, variants, "Popover + Dropdown / Variants",
  )
  interaction_lab_assert_same_row(
    image_lifecycle, dialog, "Image Lifecycle / Dialog",
  )

  interaction_lab_assert_stacked(tooltip, focus_shortcut, "left column row 1")
  interaction_lab_assert_stacked(file_drop, gestures, "right column row 1")
  interaction_lab_assert_stacked(focus_shortcut, trackpad, "left column row 2")
  interaction_lab_assert_stacked(gestures, text_selection, "right column row 2")
  interaction_lab_assert_stacked(trackpad, popover, "left column row 3")
  interaction_lab_assert_stacked(text_selection, variants, "right column row 3")
  interaction_lab_assert_stacked(popover, image_lifecycle, "left column row 4")
  interaction_lab_assert_stacked(variants, dialog, "right column row 4")
  interaction_lab_assert_stacked(image_lifecycle, sheet, "left column row 5")
  interaction_lab_assert_stacked(dialog, sheet, "right column row 5")

  let commands = runtime.draw_commands()
  assert_true(
    interaction_lab_text_frame(commands, "Popover content") is None,
    msg="the viewport-anchored popover must not paint above the Showcase header",
  )
  assert_true(
    interaction_lab_text_frame(commands, "Tooltip: Meta+K") is None,
    msg="the Tooltip bubble must stay hidden until its trigger is hovered",
  )
  assert_true(
    interaction_lab_text_frame(commands, "Web") is None,
    msg="the renderer menu must start collapsed",
  )
  assert_true(
    interaction_lab_text_frame(commands, "Tooltip") is Some(_),
    msg="the Tooltip card label must still paint",
  )
}

///|
test "Interaction Lab scroll reaches the bottom sheet inside the panel" {
  let runtime = interaction_lab_runtime()
  ignore(runtime.draw_frame())
  let before = match
    interaction_lab_text_frame(runtime.draw_commands(), "Sheet content") {
    Some(frame) => frame
    None => abort("missing Sheet content before scrolling")
  }
  assert_true(
    runtime.scroll_to_key(
      "showcase.interaction-lab.sheet",
      alignment=@core.ScrollAlignment::Start,
    ),
  )
  ignore(runtime.draw_frame())
  for _ in 0..<8 {
    ignore(
      runtime.dispatch_pointer_input(
        @core.PointerEvent::new(
          position=@core.Point::new(x=600.0, y=520.0),
          phase=Move,
          wheel_delta=@core.Point::new(x=0.0, y=-120.0),
        ),
      ),
    )
    ignore(runtime.draw_frame())
  }
  let after = match
    interaction_lab_text_frame(runtime.draw_commands(), "Sheet content") {
    Some(frame) => frame
    None => abort("missing Sheet content after scrolling")
  }
  assert_true(
    after.origin.y < before.origin.y - 500.0,
    msg="scrolling to the Bottom Sheet must move its content into view",
  )
  assert_true(
    after.origin.y >= 0.0 && after.max_y() <= 680.0 - 12.0,
    msg="Sheet content must be fully visible with bottom clearance after scrolling",
  )
}
