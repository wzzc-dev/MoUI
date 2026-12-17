///|
test "lucide subset is complete and every path parses" {
  let names = lucide_icon_names()
  assert_true(names.length() >= 100)
  assert_true(lucide_has("search"))
  assert_true(lucide_has("house"))
  assert_false(lucide_has("definitely-not-a-lucide-icon"))
  let seen : Map[String, Unit] = Map([])
  for name in names {
    assert_false(seen.contains(name))
    seen.set(name, ())
    match lucide_icon_path_data(name) {
      Some(path) => {
        let parsed = svg_icon_parse(
          "<svg viewBox=\"0 0 24 24\"><path d=\"" + path + "\"/></svg>",
        )
        assert_true(parsed.0.length() > 0)
      }
      None => abort("missing path data for " + name)
    }
  }
}

///|
fn assert_lucide_point_in_view_box(name : String, point : @core.Point) -> Unit {
  if point.x < 0.0 || point.x > 24.0 || point.y < 0.0 || point.y > 24.0 {
    abort("lucide icon " + name + " has a path point outside the 24x24 viewBox")
  }
}

///|
fn assert_lucide_path_in_view_box(name : String) -> Unit {
  let path = match lucide_icon_path_data(name) {
    Some(path) => path
    None => abort("missing path data for " + name)
  }
  let (verbs, _) = svg_icon_parse(
    "<svg viewBox=\"0 0 24 24\"><path d=\"" + path + "\"/></svg>",
  )
  for verb in verbs {
    match verb {
      MoveTo(point) | LineTo(point) =>
        assert_lucide_point_in_view_box(name, point)
      QuadTo(control, point) => {
        assert_lucide_point_in_view_box(name, control)
        assert_lucide_point_in_view_box(name, point)
      }
      CubicTo(first, second, point) => {
        assert_lucide_point_in_view_box(name, first)
        assert_lucide_point_in_view_box(name, second)
        assert_lucide_point_in_view_box(name, point)
      }
      Close => ()
    }
  }
}

///|
test "lucide flattened paths have no relative movetos" {
  for name in lucide_icon_names() {
    match lucide_icon_path_data(name) {
      Some(path) => assert_false(path.contains("m"))
      None => abort("missing path data for " + name)
    }
  }
}

///|
test "lucide multi-shape icons stay inside the 24x24 viewBox" {
  for name in ["upload", "download", "arrow-right", "x", "move"] {
    assert_lucide_path_in_view_box(name)
  }
}

///|
test "lucide icons stay inside the 24x24 viewBox" {
  for name in lucide_icon_names() {
    assert_lucide_path_in_view_box(name)
  }
}

///|
test "lucide icon draws and unknown names paint nothing" {
  let view : @core.View[Unit] = lucide_icon("search", size=24.0)
  let layout = view.layout(svg_icon_test_layout_context())
  assert_eq(layout.size.width, 24.0)
  assert_eq(layout.size.height, 24.0)
  let plan = view.paint(
    svg_icon_test_paint_context(
      @core.Rect::new(x=0.0, y=0.0, width=24.0, height=24.0),
    ),
  )
  match plan.commands[0] {
    @core.DrawPath(spec) => assert_true(spec.verbs.length() > 0)
    _ => abort("expected DrawPath")
  }
  let unknown : @core.View[Unit] = lucide_icon("definitely-not-a-lucide-icon")
  let unknown_plan = unknown.paint(
    svg_icon_test_paint_context(
      @core.Rect::new(x=0.0, y=0.0, width=20.0, height=20.0),
    ),
  )
  match unknown_plan.commands[0] {
    @core.DrawPath(spec) => assert_eq(spec.verbs.length(), 0)
    _ => abort("expected DrawPath")
  }
}

///|
test "sf symbol adapter targets exist in the vendored set" {
  let mappings = sf_symbol_lucide_mappings()
  assert_true(mappings.length() >= 100)
  for pair in mappings {
    let sf_name = pair.0
    let lucide_name = pair.1
    assert_true(lucide_has(lucide_name))
    assert_eq(sf_symbol_lucide_name(sf_name), Some(lucide_name))
  }
  assert_eq(sf_symbol_lucide_name("magnifyingglass"), Some("search"))
  assert_eq(sf_symbol_lucide_name("house.fill"), Some("house"))
  assert_eq(sf_symbol_lucide_name("no.such.symbol"), None)
}

///|
test "sf symbol icon renders through the lucide adapter" {
  let view : @core.View[Unit] = sf_symbol_icon("magnifyingglass", size=18.0)
  let layout = view.layout(svg_icon_test_layout_context())
  assert_eq(layout.size.width, 18.0)
  let plan = view.paint(
    svg_icon_test_paint_context(
      @core.Rect::new(x=0.0, y=0.0, width=18.0, height=18.0),
    ),
  )
  match plan.commands[0] {
    @core.DrawPath(spec) => assert_true(spec.verbs.length() > 0)
    _ => abort("expected DrawPath")
  }
}
