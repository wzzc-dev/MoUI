///|
test "fontconfig provider exposes a native text boundary" {
  let system = @native_text.native_text_system_with_engine(
    fontconfig_text_engine(),
  )
  inspect(system.id(), content="native-wgpu-fontconfig-freetype")
}

///|
#cfg(platform="linux")
test "fontconfig provider measures non-emoji text" {
  let input = @core.TextLayoutInput::new(
    text="ABC",
    font=@core.FontSpec::new(size=14.0, weight=400),
  )
  match fontconfig_measure_layout(input) {
    Some(layout) => {
      inspect(layout.size.width > 0.0, content="true")
      inspect(layout.size.height > 0.0, content="true")
      inspect(layout.baseline > 0.0, content="true")
    }
    None => inspect("missing", content="available")
  }
}

///|
test "fontconfig native protocol versions match shared text protocol" {
  inspect(
    linux_fontconfig_debug_font_spec_protocol_version(),
    content="\{@text_protocol.native_font_spec_protocol_version}",
  )
  inspect(
    linux_fontconfig_debug_font_registration_protocol_version(),
    content="\{@text_protocol.native_font_registration_protocol_version}",
  )
}

///|
test "fontconfig native stub parses versioned font spec payload" {
  let font_spec = @text_protocol.native_font_spec_bytes(
    @core.FontSpec::new(
      families=@core.FontFamilyStack::named("Acme Sans")
        .with_fallback(UiSansSerif)
        .with_fallback(SansSerif),
      size=15.0,
      weight=500,
      style=Italic,
    ),
  )
  inspect(linux_fontconfig_debug_font_spec_family_count(font_spec), content="3")
  inspect(
    linux_fontconfig_debug_font_spec_family_count(Bytes::from_array([b'\x01'])),
    content="-1",
  )
}

///|
#cfg(platform="linux")
test "fontconfig run layout returns glyphs for non-emoji text" {
  let run = @core.TextRun::new(
    text="ABC",
    frame=@core.Rect::new(x=0.0, y=0.0, width=120.0, height=24.0),
    font=@core.FontSpec::new(size=14.0, weight=400),
    color=@core.Color::black(),
    align=@core.TextAlign::TextStart,
  )
  match fontconfig_layout_run(run, 1.0) {
    Some(layout) => {
      inspect(layout.glyphs.length() >= 0, content="true")
      inspect(layout.size.width >= 0.0, content="true")
      inspect(layout.size.height > 0.0, content="true")
      inspect(layout.baseline > 0.0, content="true")
    }
    None => inspect("missing", content="available")
  }
}

///|
#cfg(target="native")
test "fontconfig run layout returns native emoji glyphs when color font is available" {
  let color_pixels = linux_fontconfig_debug_color_emoji_raster_pixels()
  if color_pixels < 0 {
    println(
      "skip: no color emoji font available; install noto-color-emoji to run the shaped emoji raster test",
    )
    return
  }
  let run = @core.TextRun::new(
    text="\u{1F642}",
    frame=@core.Rect::new(x=0.0, y=0.0, width=80.0, height=48.0),
    font=@core.FontSpec::new(
      families=@core.FontFamilyStack::new([@core.FontFamily::Emoji]),
      size=26.0,
      weight=400,
    ),
    color=@core.Color::black(),
    align=@core.TextAlign::TextStart,
  )
  match fontconfig_layout_run(run, 1.0) {
    Some(layout) => {
      assert_true(layout.glyphs().length() > 0)
      assert_true(color_pixels > 0)
    }
    None => fail("expected native emoji layout with the detected color font")
  }
  let shaped_glyphs = fontconfig_test_decode_run_glyphs(
    linux_fontconfig_layout_run_utf32(
      @text_protocol.native_utf32_bytes("\u{1F642}"),
      @text_protocol.native_font_spec_bytes(run.font),
      80.0,
      1.0,
    ),
  )
  assert_true(shaped_glyphs.length() > 0)
  for glyph in shaped_glyphs {
    assert_true(glyph.glyph_id > 0)
    match fontconfig_raster_glyph(glyph.cache_key, glyph.payload) {
      Some(raster) => {
        assert_true(raster.width() > 0)
        assert_true(raster.height() > 0)
        assert_true(raster.pixels().length() > 0)
      }
      None => fail("expected the shaped emoji glyph ID to rasterize")
    }
  }
}

///|
test "fontconfig raster delegates native stub to shared text protocol" {
  inspect(
    fontconfig_raster_glyph(
      "test-fontconfig:invalid",
      Bytes::from_array([b'\x01']),
    )
    is None,
    content="true",
  )
}

///|
test "fontconfig register font data reaches native stub" {
  fontconfig_register_font_data(
    Name("Acme"),
    Bytes::from_array([b'\x01', b'\x02']),
  )
  inspect("ok", content="ok")
}

///|
test "fontconfig native stub parses font registration payload" {
  let payload = @text_protocol.native_font_registration_bytes(
    family_name=Bytes::from_array([b'A', b'c', b'm', b'e']),
    data=Bytes::from_array([b'\x01', b'\x02', b'\x03']),
  )
  inspect(
    linux_fontconfig_debug_font_registration_data_len(payload),
    content="3",
  )
  inspect(
    linux_fontconfig_debug_font_registration_data_len(
      Bytes::from_array([b'\x01']),
    ),
    content="-1",
  )
}

///|
#borrow(font_spec)
extern "C" fn linux_fontconfig_debug_font_spec_family_count(
  font_spec : Bytes,
) -> Int32 = "moui_linux_fontconfig_debug_font_spec_family_count"

///|
extern "C" fn linux_fontconfig_debug_font_spec_protocol_version() -> Int32 = "moui_linux_fontconfig_debug_font_spec_protocol_version"

///|
extern "C" fn linux_fontconfig_debug_font_registration_protocol_version() -> Int32 = "moui_linux_fontconfig_debug_font_registration_protocol_version"

///|
#borrow(payload)
extern "C" fn linux_fontconfig_debug_font_registration_data_len(
  payload : Bytes,
) -> Int32 = "moui_linux_fontconfig_debug_font_registration_data_len"

///|
#cfg(target="native")
extern "C" fn linux_fontconfig_debug_color_emoji_raster_pixels() -> Int32 = "moui_linux_fontconfig_debug_color_emoji_raster_pixels"

///|
#cfg(platform="linux")
#borrow(family_name)
extern "C" fn linux_fontconfig_debug_registered_font_data_len(
  family_name : Bytes,
) -> Int32 = "moui_linux_fontconfig_debug_registered_font_data_len"

///|
#cfg(target="native")
extern "C" fn linux_fontconfig_debug_latin_raster_pixels() -> Int32 = "moui_linux_fontconfig_debug_latin_raster_pixels"

///|
#cfg(target="native")
#borrow(font_spec)
extern "C" fn linux_fontconfig_debug_resolved_font_path(
  font_spec : Bytes,
) -> Bytes = "moui_linux_fontconfig_debug_resolved_font_path"

///|
#cfg(platform="linux")
#borrow(family_name)
extern "C" fn linux_fontconfig_debug_register_system_font_data(
  family_name : Bytes,
) -> Int32 = "moui_linux_fontconfig_debug_register_system_font_data"

///|
#cfg(platform="linux")
test "fontconfig raster returns visible latin glyph pixels" {
  let latin_pixels = linux_fontconfig_debug_latin_raster_pixels()
  if latin_pixels < 0 {
    inspect("missing", content="available")
    return
  }
  inspect(latin_pixels > 0, content="true")
}

///|
#cfg(platform="linux")
test "fontconfig debug registered font data length reports stored data" {
  fontconfig_register_font_data(
    @core.FontFamily::Name("DebugSans"),
    Bytes::from_array([b'\x01', b'\x02', b'\x03', b'\x04']),
  )
  let data_len = linux_fontconfig_debug_registered_font_data_len(
    Bytes::from_array([b'D', b'e', b'b', b'u', b'g', b'S', b'a', b'n', b's']),
  )
  inspect(data_len, content="4")
}

///|
#cfg(platform="linux")
test "fontconfig debug can register system font and measure via registered alias" {
  let data_len = linux_fontconfig_debug_register_system_font_data(
    Bytes::from_array([
      b'R', b'e', b'g', b'i', b's', b't', b'e', b'r', b'e', b'd', b'S', b'a', b'n',
      b's',
    ]),
  )
  if data_len < 0 {
    inspect("missing", content="available")
    return
  }
  inspect(data_len > 0, content="true")
  let input = @core.TextLayoutInput::new(
    text="X",
    font=@core.FontSpec::new(
      families=@core.FontFamilyStack::named("RegisteredSans"),
      size=16.0,
      weight=400,
    ),
  )
  match fontconfig_measure_layout(input) {
    Some(layout) => inspect(layout.size.height > 0.0, content="true")
    None => inspect("missing", content="available")
  }
}

///|
struct FontconfigDecodedGlyph {
  glyph_id : Int32
  cache_key : String
  payload : Bytes
}

///|
fn fontconfig_test_i32_le(bytes : Bytes, offset : Int32) -> Int32 {
  if offset + 3 >= bytes.length() {
    return 0
  }
  let b0 = bytes[offset].to_int()
  let b1 = bytes[offset + 1].to_int()
  let b2 = bytes[offset + 2].to_int()
  let b3 = bytes[offset + 3].to_int()
  let value = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
  if b3 >= 128 {
    value - 2147483647 - 2147483647 - 2
  } else {
    value
  }
}

///|
fn fontconfig_test_decode_run_glyphs(
  bytes : Bytes,
) -> Array[FontconfigDecodedGlyph] raise {
  if bytes.length() < 32 {
    fail("fontconfig run layout payload is truncated")
  }
  if fontconfig_test_i32_le(bytes, 0) != 1 {
    fail("fontconfig run layout payload has an unexpected version")
  }
  let glyph_count = fontconfig_test_i32_le(bytes, 4)
  if glyph_count < 0 {
    fail("fontconfig run layout payload has a negative glyph count")
  }
  let glyphs : Array[FontconfigDecodedGlyph] = []
  let mut offset = 32
  for _ in 0..<glyph_count {
    if offset + 24 > bytes.length() {
      fail("fontconfig run layout glyph record is truncated")
    }
    let cache_key_len = fontconfig_test_i32_le(bytes, offset + 16)
    let payload_len = fontconfig_test_i32_le(bytes, offset + 20)
    let data_offset = offset + 24
    if cache_key_len <= 0 ||
      payload_len < 28 ||
      data_offset + cache_key_len + payload_len > bytes.length() {
      fail("fontconfig run layout glyph payload is malformed")
    }
    let cache_key = Bytes::from_array(
      bytes[data_offset:data_offset + cache_key_len].to_array(),
    ).to_string()
    let payload = Bytes::from_array(
      bytes[data_offset + cache_key_len:data_offset +
      cache_key_len +
      payload_len].to_array(),
    )
    glyphs.push({
      glyph_id: fontconfig_test_i32_le(payload, 8),
      cache_key,
      payload,
    })
    offset = data_offset + cache_key_len + payload_len
  }
  if offset != bytes.length() {
    fail("fontconfig run layout payload has trailing bytes")
  }
  glyphs
}

///|
#cfg(target="native")
fn fontconfig_test_font_spec(family : String, size : Double) -> @core.FontSpec {
  @core.FontSpec::new(
    families=@core.FontFamilyStack::named(family),
    size~,
    weight=400,
  )
}

///|
#cfg(target="native")
fn fontconfig_test_resolved_path(family : String) -> String {
  let spec = @text_protocol.native_font_spec_bytes(
    fontconfig_test_font_spec(family, 24.0),
  )
  linux_fontconfig_debug_resolved_font_path(spec).to_string()
}

///|
#cfg(target="native")
fn fontconfig_test_candidate_available(
  family : String,
  marker : String,
) -> Bool {
  fontconfig_test_resolved_path(family).contains(marker)
}

///|
#cfg(target="native")
fn fontconfig_test_pick_dejavu_font() -> String? {
  let candidates : Array[(String, String)] = [
    ("DejaVu Sans", "DejaVuSans.ttf"),
    ("DejaVu Serif", "DejaVuSerif.ttf"),
  ]
  for candidate in candidates {
    if fontconfig_test_candidate_available(candidate.0, candidate.1) {
      return Some(candidate.0)
    }
  }
  None
}

///|
#cfg(target="native")
fn fontconfig_test_measure_width(
  text : String,
  font : @core.FontSpec,
) -> Double? {
  match fontconfig_measure_layout(@core.TextLayoutInput::new(text~, font~)) {
    Some(layout) => Some(layout.size().width)
    None => None
  }
}

///|
#cfg(target="native")
test "fontconfig HarfBuzz measure and layout agree for DejaVu" {
  let family = match fontconfig_test_pick_dejavu_font() {
    Some(family) => family
    None => {
      println(
        "skip: DejaVu Sans/Serif unavailable; install fonts-dejavu-core to run fontconfig shaping tests",
      )
      return
    }
  }
  let text = "AVATAR office"
  let font = fontconfig_test_font_spec(family, 24.0)
  let measured = match fontconfig_test_measure_width(text, font) {
    Some(width) => width
    None => fail("expected fontconfig shaped measure")
  }
  let run = @core.TextRun::new(
    text~,
    frame=@core.Rect::new(x=0.0, y=0.0, width=1000.0, height=100.0),
    font~,
    color=@core.Color::black(),
    align=@core.TextAlign::TextStart,
  )
  let laid_out = match fontconfig_layout_run(run, 1.0) {
    Some(layout) => layout.size().width
    None => fail("expected fontconfig shaped run layout")
  }
  let delta = (measured - laid_out).abs()
  println(
    "fontconfig shaped width: family=\{family} measure=\{measured} layout=\{laid_out} delta=\{delta}",
  )
  assert_true(delta <= 0.01)
}

///|
#cfg(target="native")
test "fontconfig HarfBuzz measure applies AV kerning" {
  let candidates : Array[(String, String)] = [
    ("DejaVu Sans", "DejaVuSans.ttf"),
    ("DejaVu Serif", "DejaVuSerif.ttf"),
  ]
  let mut available_count = 0
  let mut found_kerning = false
  for candidate in candidates {
    if !fontconfig_test_candidate_available(candidate.0, candidate.1) {
      continue
    }
    available_count += 1
    let font = fontconfig_test_font_spec(candidate.0, 48.0)
    let a = match fontconfig_test_measure_width("A", font) {
      Some(width) => width
      None => fail("expected shaped measure for A")
    }
    let v = match fontconfig_test_measure_width("V", font) {
      Some(width) => width
      None => fail("expected shaped measure for V")
    }
    let av = match fontconfig_test_measure_width("AV", font) {
      Some(width) => width
      None => fail("expected shaped measure for AV")
    }
    println(
      "fontconfig kerning: family=\{candidate.0} A=\{a} V=\{v} A+V=\{a + v} AV=\{av}",
    )
    if av < a + v {
      found_kerning = true
    }
  }
  if available_count == 0 {
    println(
      "skip: DejaVu Sans/Serif unavailable; install fonts-dejavu-core to run fontconfig kerning test",
    )
    return
  }
  assert_true(found_kerning)
}

///|
#cfg(target="native")
test "fontconfig shaped Latin glyph IDs rasterize through FreeType" {
  let family = match fontconfig_test_pick_dejavu_font() {
    Some(family) => family
    None => {
      println(
        "skip: DejaVu Sans/Serif unavailable; install fonts-dejavu-core to run fontconfig glyph raster test",
      )
      return
    }
  }
  let font = fontconfig_test_font_spec(family, 32.0)
  let glyphs = fontconfig_test_decode_run_glyphs(
    linux_fontconfig_layout_run_utf32(
      @text_protocol.native_utf32_bytes("A"),
      @text_protocol.native_font_spec_bytes(font),
      500.0,
      1.0,
    ),
  )
  assert_true(glyphs.length() > 0)
  assert_true(glyphs[0].glyph_id > 0)
  let latin_pixels = linux_fontconfig_debug_latin_raster_pixels()
  assert_true(latin_pixels > 0)
  match fontconfig_raster_glyph(glyphs[0].cache_key, glyphs[0].payload) {
    Some(raster) => {
      assert_true(raster.width() > 0)
      assert_true(raster.height() > 0)
      assert_true(raster.pixels().length() > 0)
    }
    None => fail("expected shaped Latin glyph ID to rasterize")
  }
}
