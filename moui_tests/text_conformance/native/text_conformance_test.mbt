///|
/// Fail closed when the real Skia provider is not linked, instead of
/// returning early and letting the test pass without asserting anything.
/// The generic check profiles run against the
/// `MOUI_SKIA_DISABLE_PREBUILD_SKIA=1` stub, so Skia-backed conformance
/// assertions only count in a real-Skia run
/// (`scripts/run-real-skia-tests.mjs`, the Skia test matrix, or the
/// workspace test sweep on a host with the provider fetched).
fn require_conformance_skia_available() -> Unit raise {
  if !@skia_renderer.skia_available() {
    fail(
      "Skia provider is unavailable: this conformance test requires the real Skia build, not the MOUI_SKIA_DISABLE_PREBUILD_SKIA stub. Run it through scripts/run-real-skia-tests.mjs or the Skia test matrix.",
    )
  }
}

///|
fn diagnostic_native_carets_are_monotonic(carets : Array[Double]) -> Bool {
  if carets.length() <= 1 {
    return true
  }
  for index in 1..<carets.length() {
    if carets[index] < carets[index - 1] {
      return false
    }
  }
  true
}

///|
fn assert_diagnostic_native_text_layout(
  system : @core.TextSystem,
  text : String,
) -> Unit raise {
  let font = diagnostic_native_text_font()
  let measured = system.measure_text(@core.TextLayoutInput::new(text~, font~))
  inspect(measured.size.width > 0.0, content="true")
  inspect(measured.size.height > 0.0, content="true")
  inspect(measured.baseline > 0.0, content="true")
  inspect(
    measured.caret_positions.length(),
    content="\{text.to_array().length() + 1}",
  )
  inspect(
    diagnostic_native_carets_are_monotonic(measured.caret_positions),
    content="true",
  )
  let clamped = system.measure_text(
    @core.TextLayoutInput::new(text~, font~, max_width=36.0),
  )
  inspect(clamped.size.width <= 36.0, content="true")
  inspect(
    clamped.caret_positions.length(),
    content="\{text.to_array().length() + 1}",
  )
  inspect(
    diagnostic_native_carets_are_monotonic(clamped.caret_positions),
    content="true",
  )
  for caret in clamped.caret_positions {
    inspect(caret <= 36.0, content="true")
  }
}

///|
fn diagnostic_native_text_font() -> @core.FontSpec {
  @core.FontSpec::new(size=18.0, weight=500)
}

///|
fn assert_diagnostic_native_skia_maturity_status(signal : String) -> Unit raise {
  let description = @skia_renderer.backend_info().description
  assert_true(
    description.contains("text maturity audit ready") ||
    description.contains("text maturity audit pending"),
  )
  assert_true(
    description.contains("readiness checks pending") ||
    description.contains("readiness checks resolved"),
  )
  assert_true(description.contains(signal))
}

///|
fn assert_diagnostic_native_skia_maturity_ready(signal : String) -> Unit raise {
  let description = @skia_renderer.backend_info().description
  assert_true(
    description.contains("text maturity audit ready") ||
    description.contains("text maturity audit pending"),
  )
  assert_true(description.contains(signal))
}

///|
fn assert_diagnostic_native_cluster_carets(
  system : @core.TextSystem,
  text : String,
  start : Int32,
  end : Int32,
) -> Unit raise {
  let layout = system.measure_text(
    @core.TextLayoutInput::new(text~, font=diagnostic_native_text_font()),
  )
  inspect(
    layout.caret_positions.length(),
    content="\{text.to_array().length() + 1}",
  )
  assert_true(diagnostic_native_carets_are_monotonic(layout.caret_positions))
  assert_true(start >= 0)
  assert_true(end > start + 1)
  assert_true(end < layout.caret_positions.length())
  let anchor = layout.caret_positions[start]
  for index in (start + 1)..<end {
    assert_true(layout.caret_positions[index] == anchor)
  }
  assert_true(layout.caret_positions[end] > anchor)
}

///|
fn assert_diagnostic_native_text_matrix(
  system : @core.TextSystem,
) -> Unit raise {
  assert_diagnostic_native_text_layout(system, "abc")
  assert_diagnostic_native_text_layout(system, "你好")
  assert_diagnostic_native_text_layout(system, "🙂")
  assert_diagnostic_native_text_layout(system, "☕")
  assert_diagnostic_native_text_layout(system, "☕️")
  assert_diagnostic_native_text_layout(system, "👩‍💻")
  assert_diagnostic_native_text_layout(system, "a你🙂b")
  assert_diagnostic_native_text_layout(system, "text 👩‍💻 🙂")
  assert_diagnostic_native_text_layout(system, "abc אבג def")
  assert_diagnostic_native_text_layout(system, "กิ")
  assert_diagnostic_native_text_layout(system, "ກິ")
  assert_diagnostic_native_text_layout(system, "කා")
  assert_diagnostic_native_text_layout(system, "កា")
  assert_diagnostic_native_text_layout(system, "ក្រ")
  assert_diagnostic_native_text_layout(system, "က်")
  assert_diagnostic_native_text_layout(system, "က္ခ")
}

///|
fn diagnostic_native_text_field_view(value : String) -> @core.View[String] {
  let black = @core.Color::black()
  let white_brush = @core.Brush::solid(@core.Color::white())
  let state_style = @views.new_control_state_style(
    foreground=black,
    background=white_brush,
    radius=4.0,
    bottom_border_only=false,
  )
  let field_style : @views.TextFieldStyle = @views.TextFieldStyle::new(
    normal=state_style,
    focused=state_style,
    disabled=state_style,
    placeholder_color=@core.Color::gray(),
    cursor_color=@core.Color::blue(),
    font=@core.FontSpec::new(size=18.0, weight=500),
  )
  @views.text_field(
    value,
    on_input=next => next,
    placeholder="Input",
    style=field_style,
    width=180.0,
    height=40.0,
  )
}

///|
fn diagnostic_native_text_field_runtime() -> @runtime.AppRuntime {
  @runtime.AppRuntime::new_program(
    program=@core.Program::simple(init="", update=(_model, next) => next, view=value => {
      diagnostic_native_text_field_view(value)
    }),
    size=@core.Size::new(width=220.0, height=80.0),
  )
}

///|
fn focus_diagnostic_native_text_field(runtime : @runtime.AppRuntime) -> Unit {
  runtime.dispatch_event(
    Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=10.0, y=10.0),
        phase=Down,
      ),
    ),
  )
}

///|
test "diagnostic native core fallback engine matrix conforms" {
  assert_diagnostic_native_text_matrix(@core.TextSystem::fallback())
}

///|
test "diagnostic native cosmic engine matrix conforms" {
  assert_diagnostic_native_text_matrix(
    @native_text.native_text_system_with_engine(
      @cosmic_text.cosmic_text_engine(),
    ),
  )
}

///|
test "diagnostic native skia text system matrix conforms" {
  require_conformance_skia_available()
  assert_diagnostic_native_text_matrix(@skia_renderer.skia_text_system())
}

///|
test "diagnostic native skia bidi sample keeps logical carets and marks reordering ready" {
  require_conformance_skia_available()
  let system = @skia_renderer.skia_text_system()
  let sample = "abc אבג def"
  assert_diagnostic_native_text_layout(system, sample)
  let layout = system.measure_text(
    @core.TextLayoutInput::new(text=sample, font=diagnostic_native_text_font()),
  )
  inspect(
    layout.caret_positions.length(),
    content="\{sample.to_array().length() + 1}",
  )
  assert_true(diagnostic_native_carets_are_monotonic(layout.caret_positions))
  assert_true(
    layout.caret_positions[layout.caret_positions.length() - 1] ==
    layout.size.width,
  )
  assert_diagnostic_native_skia_maturity_ready(
    "bidi and paragraph line breaking ready",
  )
}

///|
/// The paragraph contract every text system owes the text widgets, whether or not
/// a native shaper produced it. Sun's internal `sun_metal` backend (and the wgpu
/// route beside it) build their system with `TextSystem::new(id, measure, register_font_data)`
/// and no `paragraph_layout` hook, so `moui/core/text_layout.mbt:155` gives them
/// the shared per-line fallback — and every `Text`, `TextArea` and `TextField` on
/// those routes wraps, paints carets and answers hit-tests through *this* path.
/// Before it was asserted with a real measuring engine behind it, only Skia's own
/// native paragraph had ever been held to it.

///|
fn assert_diagnostic_native_paragraph_contract(
  system : @core.TextSystem,
) -> @core.TextParagraphLayoutResult raise {
  let sample = "alpha beta gamma delta epsilon"
  let font = diagnostic_native_text_font()
  let max_width = 72.0
  let unbounded = system.measure_text(
    @core.TextLayoutInput::new(text=sample, font~),
  )
  let clamped = system.measure_text(
    @core.TextLayoutInput::new(text=sample, font~, max_width~),
  )
  assert_true(unbounded.size.width > max_width)
  assert_true(clamped.size.width <= max_width)
  inspect(
    clamped.caret_positions.length(),
    content="\{sample.to_array().length() + 1}",
  )
  assert_true(diagnostic_native_carets_are_monotonic(clamped.caret_positions))
  for caret in clamped.caret_positions {
    assert_true(caret <= max_width)
  }
  let paragraph = system.layout_paragraph(
    @core.TextLayoutInput::new(text=sample, font~, max_width~),
  )
  assert_true(paragraph.metadata.paragraph_layout_available)
  assert_true(paragraph.metadata.line_metrics_available)
  assert_true(paragraph.metadata.selection_rects_available)
  assert_true(paragraph.metadata.hit_test_available)
  assert_true(paragraph.line_count() >= 2)
  assert_true(paragraph.size.height > clamped.size.height)
  inspect(
    paragraph.caret_rects.length(),
    content="\{sample.to_array().length() + 1}",
  )
  for line in paragraph.lines {
    assert_true(line.size.height > 0.0)
    assert_true(line.baseline > line.origin.y)
    assert_true(line.size.width <= max_width + 0.01)
  }
  let selection_rects = paragraph.selection_rects(
    @core.TextRange::new(start=0, end=sample.to_array().length()),
  )
  assert_true(selection_rects.length() >= 2)
  let second_line_y = paragraph.lines[1].origin.y + 1.0
  let hit = paragraph.hit_test(
    @core.Point::new(x=max_width + 100.0, y=second_line_y),
  )
  inspect(hit.line_index, content="1")
  assert_true(hit.offset >= paragraph.lines[1].text_range.start)
  assert_true(hit.offset <= paragraph.lines[1].text_range.end)
  paragraph
}

///|
test "diagnostic native engine-backed paragraph layout keeps the shared contract" {
  // The system the Metal and wgpu routes actually install: a provider doing the
  // measuring, `moui/core` doing the line breaking. `native_paragraph_ready` and
  // `bidi_visual_order_ready` must stay false here — claiming them would let a
  // widget trust line breaks the font never produced.
  let system = @native_text.native_text_system_with_engine(
    @cosmic_text.cosmic_text_engine(),
  )
  let paragraph = assert_diagnostic_native_paragraph_contract(system)
  assert_false(paragraph.metadata.native_paragraph_ready)
  assert_false(paragraph.metadata.bidi_visual_order_ready)
  assert_true(paragraph.metadata.text_system_id.contains("cosmic"))
}

///|
test "diagnostic native skia paragraph layout exposes line metrics and gates readiness" {
  require_conformance_skia_available()
  let system = @skia_renderer.skia_text_system()
  let sample = "alpha beta gamma delta epsilon"
  let font = diagnostic_native_text_font()
  let max_width = 72.0
  let unbounded = system.measure_text(
    @core.TextLayoutInput::new(text=sample, font~),
  )
  let clamped = system.measure_text(
    @core.TextLayoutInput::new(text=sample, font~, max_width~),
  )
  assert_true(clamped.size.height == unbounded.size.height)
  assert_true(clamped.baseline == unbounded.baseline)
  let paragraph = assert_diagnostic_native_paragraph_contract(system)
  assert_true(
    clamped.caret_positions[clamped.caret_positions.length() - 1] == max_width,
  )
  if @skia_native.skia_paragraph_available() {
    assert_true(paragraph.metadata.native_paragraph_ready)
  } else {
    assert_false(paragraph.metadata.native_paragraph_ready)
    assert_false(paragraph.metadata.bidi_visual_order_ready)
  }
  if !@skia_native.skia_paragraph_available() {
    assert_diagnostic_native_skia_maturity_ready(
      "bidi and paragraph line breaking ready",
    )
  }
}

///|
test "diagnostic native skia zwj and color emoji samples keep caret coverage and maturity signals" {
  require_conformance_skia_available()
  let system = @skia_renderer.skia_text_system()
  assert_diagnostic_native_text_layout(system, "A👩‍💻B")
  assert_diagnostic_native_cluster_carets(system, "A👩‍💻B", 1, 4)
  assert_diagnostic_native_text_layout(system, "A☕️B")
  assert_diagnostic_native_cluster_carets(system, "A☕️B", 1, 3)
  assert_diagnostic_native_text_layout(system, "A🙂B")
  assert_diagnostic_native_skia_maturity_status("color emoji")
  assert_diagnostic_native_skia_maturity_ready(
    "Unicode 17 grapheme boundary contract ready",
  )
}

///|
test "diagnostic native skia text system drives runtime text field geometry" {
  require_conformance_skia_available()
  let runtime = diagnostic_native_text_field_runtime()
  let skia_system = @skia_renderer.skia_text_system()
  runtime.set_text_system(skia_system)
  focus_diagnostic_native_text_field(runtime)
  runtime.dispatch_event(TextInput(CompositionStart))
  runtime.dispatch_event(
    TextInput(
      CompositionUpdate(
        @core.CompositionUpdate::new(
          text="你🙂a",
          cursor=Some(@core.TextRange::new(start=2, end=2)),
        ),
      ),
    ),
  )
  let composing = runtime.focused_text_input()
  guard composing.composition is Some(composition) else {
    fail("expected Skia-backed composition preview")
  }
  inspect(composition, content="你🙂a")
  let font = @core.FontSpec::new(size=18.0, weight=500)
  let layout = skia_system.measure_text(
    @core.TextLayoutInput::new(text="你🙂a", font~, max_width=160.0),
  )
  assert_true(composing.caret_rect.origin.x > 10.0)
  assert_true(composing.caret_rect.origin.x == 10.0 + layout.caret_positions[2])

  runtime.dispatch_event(TextInput(CompositionEnd("你🙂a")))
  runtime.dispatch_event(Keyboard(@core.KeyboardEvent::new(key="End")))
  runtime.dispatch_event(
    Keyboard(
      @core.KeyboardEvent::new(
        key="ArrowLeft",
        modifiers=@core.KeyModifiers::new(shift=true),
      ),
    ),
  )
  let selected = runtime.focused_text_input()
  guard selected.selection is Some(selection) else {
    fail("expected Skia-backed text field selection")
  }
  inspect(selection.normalized().start, content="2")
  inspect(selection.normalized().end, content="3")
  let commands = runtime.draw_commands()
  assert_true(
    commands.any(command => {
      match command {
        FillRect(_, color) => color.a == 0.18
        _ => false
      }
    }),
  )
}

///|
test "diagnostic native directwrite matrix keeps cosmic fallback for open paths" {
  assert_diagnostic_native_text_matrix(
    @native_text.native_text_system_with_engine(
      @native_text.native_platform_text_engine_with_fallback(
        @directwrite.directwrite_text_provider(),
        fallback=@cosmic_text.cosmic_text_engine(),
      ),
    ),
  )
}

///|
#cfg(platform="windows")
fn directwrite_conformance_font() -> @core.FontSpec {
  @core.FontSpec::new(size=18.0, weight=400)
}

///|
#cfg(platform="windows")
fn directwrite_conformance_emoji_font() -> @core.FontSpec {
  @core.FontSpec::new(
    size=18.0,
    weight=400,
    families=@core.FontFamilyStack::new([@core.FontFamily::Emoji]),
  )
}

///|
#cfg(platform="windows")
fn assert_directwrite_measure_sample(
  directwrite_system : @core.TextSystem,
  cosmic_system : @core.TextSystem,
  text : String,
  font : @core.FontSpec,
  tolerance~ : Double,
  direction~ : @core.LayoutDirection = LeftToRight,
) -> Unit raise {
  let input = @core.TextLayoutInput::new(text~, font~, direction~)
  let measured = directwrite_system.measure_text(input)
  inspect(measured.size.width > 0.0, content="true")
  inspect(measured.size.height > 0.0, content="true")
  inspect(measured.baseline > 0.0, content="true")
  inspect(
    measured.caret_positions.length(),
    content="\{text.to_array().length() + 1}",
  )
  inspect(
    diagnostic_native_carets_are_monotonic(measured.caret_positions),
    content="true",
  )
  inspect(
    measured.caret_positions[measured.caret_positions.length() - 1] ==
    measured.size.width,
    content="true",
  )
  let cosmic = cosmic_system.measure_text(input)
  let delta = (measured.size.width - cosmic.size.width).abs()
  if delta > tolerance {
    fail(
      "DirectWrite width \{measured.size.width} vs Cosmic \{cosmic.size.width} for \{text}",
    )
  }
}

///|
#cfg(platform="windows")
test "diagnostic native directwrite measurement conforms on windows" {
  let directwrite_system = @native_text.native_text_system_with_engine(
    @directwrite.directwrite_text_engine(),
  )
  let cosmic_system = @native_text.native_text_system_with_engine(
    @cosmic_text.cosmic_text_engine(),
  )
  let font = directwrite_conformance_font()
  let emoji_font = directwrite_conformance_emoji_font()
  assert_directwrite_measure_sample(
    directwrite_system,
    cosmic_system,
    "abc",
    font,
    tolerance=3.0,
  )
  assert_directwrite_measure_sample(
    directwrite_system,
    cosmic_system,
    "你好",
    font,
    tolerance=4.0,
  )
  assert_directwrite_measure_sample(
    directwrite_system,
    cosmic_system,
    "🙂",
    emoji_font,
    tolerance=4.0,
  )
  assert_directwrite_measure_sample(
    directwrite_system,
    cosmic_system,
    "a你🙂b",
    emoji_font,
    tolerance=5.0,
  )
  assert_directwrite_measure_sample(
    directwrite_system,
    cosmic_system,
    "abc אבג def",
    font,
    tolerance=5.0,
  )
  assert_directwrite_measure_sample(
    directwrite_system,
    cosmic_system,
    "AV",
    font,
    tolerance=3.0,
  )
  assert_directwrite_measure_sample(
    directwrite_system,
    cosmic_system,
    "אבג",
    font,
    tolerance=4.0,
    direction=RightToLeft,
  )
  let a = directwrite_system.measure_text(
    @core.TextLayoutInput::new(text="A", font~),
  )
  let v = directwrite_system.measure_text(
    @core.TextLayoutInput::new(text="V", font~),
  )
  let av = directwrite_system.measure_text(
    @core.TextLayoutInput::new(text="AV", font~),
  )
  inspect(av.size.width < a.size.width + v.size.width - 0.05, content="true")
}

///|
#cfg(platform="windows")
test "diagnostic native directwrite run layout rasters alpha glyphs on windows" {
  let run = @core.TextRun::new(
    text="abc",
    frame=@core.Rect::new(x=0.0, y=0.0, width=200.0, height=32.0),
    font=directwrite_conformance_font(),
    color=@core.Color::black(),
    align=@core.TextAlign::TextStart,
  )
  let cache = @native_text.NativeTextCache::new_with_engine(
    @directwrite.directwrite_text_engine(),
  )
  guard cache.layout_run(run, 1.0) is Some(layout) else {
    fail("expected DirectWrite run layout on Windows")
  }
  inspect(layout.size().width > 0.0, content="true")
  inspect(layout.size().height > 0.0, content="true")
  inspect(layout.baseline() > 0.0, content="true")
  let measured = cache.measure(
    @core.TextLayoutInput::new(text="abc", font=directwrite_conformance_font()),
  )
  inspect(
    (layout.size().width - measured.size.width).abs() < 0.05,
    content="true",
  )
  guard layout.glyphs().length() > 0 else {
    fail("expected DirectWrite glyph placements on Windows")
  }
  let mut last_x = -1.0
  for glyph in layout.glyphs() {
    inspect(glyph.x() >= last_x, content="true")
    last_x = glyph.x()
  }
  let key = layout.glyphs()[0].key()
  inspect(key.cache_key().length() > 0, content="true")
  guard cache.raster_glyph(key) is Some(raster) else {
    fail("expected DirectWrite alpha raster on Windows")
  }
  match raster.format() {
    AlphaMask => ()
    ColorRgba => fail("expected DirectWrite alpha mask raster")
  }
  inspect(raster.width() > 0, content="true")
  inspect(raster.height() > 0, content="true")
  let mut visible = 0
  for index in 0..<raster.pixels().length() {
    if raster.pixels()[index] != b'\x00' {
      visible = visible + 1
    }
  }
  inspect(visible > 0, content="true")
}

///|
test "diagnostic native fontconfig matrix composes cosmic fallback" {
  assert_diagnostic_native_text_matrix(
    @native_text.native_text_system_with_engine(
      @native_text.native_platform_text_engine_with_fallback(
        @fontconfig.fontconfig_text_provider(),
        fallback=@cosmic_text.cosmic_text_engine(),
      ),
    ),
  )
}

///|
#cfg(not(any(platform="windows", platform="darwin", platform="macos")))
test "diagnostic native fontconfig shaped layout is safe with Skia FreeType linked" {
  // This package links `moui_skia_renderer`/`moui_skia/native`, so the process
  // contains Skia's bundled FreeType. The fontconfig provider must shape with
  // HarfBuzz-owned font data instead of `hb_ft_font_create`, which would
  // dereference mismatched FreeType structs from the system libfreetype.
  let font = @core.FontSpec::new(
    families=@core.FontFamilyStack::named("DejaVu Sans"),
    size=24.0,
    weight=400,
  )
  let text = "AVATAR office"
  let run = @core.TextRun::new(
    text~,
    frame=@core.Rect::new(x=0.0, y=0.0, width=1000.0, height=100.0),
    font~,
    color=@core.Color::black(),
    align=@core.TextAlign::TextStart,
  )
  let cache = @native_text.NativeTextCache::new_with_engine(
    @fontconfig.fontconfig_text_engine(),
  )
  let layout = match cache.layout_run(run, 1.0) {
    Some(layout) => layout
    None =>
      fail(
        "DejaVu Sans unavailable: the fontconfig layout regression requires fonts-dejavu-core on the host. Install fonts-dejavu-core instead of letting this test pass without asserting anything.",
      )
  }
  assert_true(layout.size().width > 0.0)
  assert_true(layout.glyphs().length() > 0)
  let first_glyph = layout.glyphs()[0]
  match cache.raster_glyph(first_glyph.key()) {
    Some(raster) => {
      assert_true(raster.width() > 0)
      assert_true(raster.height() > 0)
      assert_true(raster.pixels().length() > 0)
    }
    None => fail("expected the shaped fontconfig glyph to rasterize")
  }
  let measured = cache.measure(@core.TextLayoutInput::new(text~, font~))
  let delta = (measured.size.width - layout.size().width).abs()
  println(
    "fontconfig Skia-linked layout: measure=\{measured.size.width} layout=\{layout.size().width} delta=\{delta}",
  )
  assert_true(delta <= 0.01)
}

///|
test "diagnostic native composed fallback keeps malformed providers safe" {
  let system = @native_text.native_text_system_with_engine(
    @native_text.native_platform_text_engine_with_fallback(
      @native_text.NativePlatformTextProvider::new(
        id="diagnostic-bad-provider",
        measure=_input => {
          Some(
            @native_text.NativeTextLayout::new(
              size=@core.Size::new(width=50.0, height=20.0),
              baseline=12.0,
              caret_positions=[0.0, 32.0, 16.0],
            ),
          )
        },
        layout_run=(_run, _scale) => None,
        raster_glyph=(_cache_key, _payload) => None,
      ),
      fallback=@cosmic_text.cosmic_text_engine(),
    ),
  )
  assert_diagnostic_native_text_matrix(system)
}
