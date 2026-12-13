///|
test "directwrite provider is exposed through the native text engine" {
  let system = @native_text.native_text_system_with_engine(
    directwrite_text_engine(),
  )
  inspect(system.id(), content="native-wgpu-directwrite-planned")
}

///|
#cfg(not(platform="windows"))
test "directwrite provider delegates empty stub to shared text protocol" {
  let input = @core.TextLayoutInput::new(
    text="fallback",
    font=@core.FontSpec::new(size=14.0, weight=400),
  )
  inspect(directwrite_measure_layout(input) is None, content="true")
}

///|
#cfg(platform="windows")
test "directwrite provider measures shaped text on windows" {
  let input = @core.TextLayoutInput::new(
    text="abc",
    font=@core.FontSpec::new(size=18.0, weight=400),
  )
  guard directwrite_measure_layout(input) is Some(layout) else {
    fail("expected DirectWrite measurement on Windows")
  }
  inspect(layout.size().width > 0.0, content="true")
  inspect(layout.size().height > 0.0, content="true")
  inspect(layout.baseline() > 0.0, content="true")
  inspect(layout.caret_positions().length(), content="4")
  inspect(
    layout.caret_positions()[layout.caret_positions().length() - 1] ==
    layout.size().width,
    content="true",
  )
}

///|
#cfg(platform="windows")
test "directwrite provider returns empty for a missing family" {
  let input = @core.TextLayoutInput::new(
    text="abc",
    font=@core.FontSpec::new(
      size=18.0,
      weight=400,
      families=@core.FontFamilyStack::named("MoUI Missing Font Fixture"),
    ),
  )
  inspect(directwrite_measure_layout(input) is None, content="true")
}

///|
test "directwrite native protocol versions match shared text protocol" {
  inspect(
    windows_directwrite_debug_font_spec_protocol_version(),
    content="\{@text_protocol.native_font_spec_protocol_version}",
  )
  inspect(
    windows_directwrite_debug_font_registration_protocol_version(),
    content="\{@text_protocol.native_font_registration_protocol_version}",
  )
}

///|
test "directwrite native stub parses versioned font spec payload" {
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
  inspect(
    windows_directwrite_debug_font_spec_family_count(font_spec),
    content="3",
  )
  inspect(
    windows_directwrite_debug_font_spec_family_count(
      Bytes::from_array([b'\x01']),
    ),
    content="-1",
  )
}

///|
#cfg(not(platform="windows"))
test "directwrite run layout delegates native stub to shared text protocol" {
  let run = @core.TextRun::new(
    text="fallback",
    frame=@core.Rect::new(x=0.0, y=0.0, width=120.0, height=24.0),
    font=@core.FontSpec::new(size=14.0, weight=400),
    color=@core.Color::black(),
    align=TextStart,
  )
  inspect(directwrite_layout_run(run, 1.0) is None, content="true")
}

///|
#cfg(platform="windows")
test "directwrite run layout returns positioned glyph payloads on windows" {
  let font = @core.FontSpec::new(size=18.0, weight=400)
  let raw = windows_directwrite_layout_run_utf32(
    @text_protocol.native_utf32_bytes("abc"),
    @text_protocol.native_font_spec_bytes(font),
    200.0,
    1.0,
  )
  guard raw.length() > 32 else { fail("expected a run layout envelope") }
  inspect(read_i32_le(raw, 0), content="1")
  let glyph_count = read_i32_le(raw, 4)
  inspect(glyph_count > 0, content="true")
  guard @text_protocol.native_run_layout_from_bytes(raw) is Some(layout) else {
    fail("expected a valid run layout envelope")
  }
  inspect(layout.size().width > 0.0, content="true")
  inspect(layout.size().height > 0.0, content="true")
  inspect(layout.baseline() > 0.0, content="true")
  inspect(layout.glyphs().length() == glyph_count, content="true")
  inspect(layout.glyphs()[0].key().cache_key().length() > 0, content="true")
  guard directwrite_measure_layout(
      @core.TextLayoutInput::new(text="abc", font~),
    )
    is Some(measured) else {
    fail("expected DirectWrite measurement for the same run")
  }
  inspect(
    (layout.size().width - measured.size().width).abs() < 0.05,
    content="true",
  )

  let mut offset : Int32 = 32
  let mut last_x = -1.0
  let mut first_payload : Bytes? = None
  for index in 0..<glyph_count {
    guard offset + 24 <= raw.length() else { fail("truncated glyph record") }
    let x = read_double_le(raw, offset)
    let cache_key_len = read_i32_le(raw, offset + 16)
    let payload_len = read_i32_le(raw, offset + 20)
    guard cache_key_len > 0 && payload_len > 0 else {
      fail("expected non-empty cache key and glyph payload")
    }
    guard offset + 24 + cache_key_len + payload_len <= raw.length() else {
      fail("glyph record exceeds run envelope")
    }
    inspect(index == 0 || x >= last_x, content="true")
    last_x = x
    if first_payload is None {
      first_payload = Some(
        bytes_slice(raw, offset + 24 + cache_key_len, payload_len),
      )
    }
    offset = offset + 24 + cache_key_len + payload_len
  }
  inspect(offset == raw.length(), content="true")

  guard first_payload is Some(payload) else { fail("expected a glyph payload") }
  guard directwrite_raster_glyph("directwrite:test", payload) is Some(raster) else {
    fail("expected DirectWrite alpha raster for the first placement")
  }
  match raster.format() {
    AlphaMask => ()
    ColorRgba => fail("expected an alpha mask, not a color glyph")
  }
  inspect(raster.width() > 0, content="true")
  inspect(raster.height() > 0, content="true")
  inspect(
    raster.pixels().length() == raster.width() * raster.height(),
    content="true",
  )
  let mut visible = 0
  for index in 0..<raster.pixels().length() {
    if raster.pixels()[index] != b'\x00' {
      visible = visible + 1
    }
  }
  inspect(visible > 0, content="true")
}

///|
#cfg(platform="windows")
test "directwrite run layout handles empty text and spaces" {
  let font = @core.FontSpec::new(size=18.0, weight=400)
  let font_spec = @text_protocol.native_font_spec_bytes(font)
  let empty = windows_directwrite_layout_run_utf32(
    @text_protocol.native_utf32_bytes(""),
    font_spec,
    200.0,
    1.0,
  )
  guard @text_protocol.native_run_layout_from_bytes(empty) is Some(layout) else {
    fail("expected a valid empty run layout")
  }
  inspect(layout.glyphs().length(), content="0")
  inspect(layout.size().height > 0.0, content="true")
  inspect(layout.baseline() > 0.0, content="true")

  let with_spaces = windows_directwrite_layout_run_utf32(
    @text_protocol.native_utf32_bytes("a b"),
    font_spec,
    200.0,
    1.0,
  )
  guard with_spaces.length() > 32 else {
    fail("expected a run layout for text containing spaces")
  }
  let glyph_count = read_i32_le(with_spaces, 4)
  inspect(glyph_count > 0, content="true")
  inspect(glyph_count < 3, content="true")
}

///|
#cfg(platform="windows")
test "directwrite run layout handles scale and rejects unsupported input" {
  let font = @core.FontSpec::new(size=18.0, weight=400)
  let font_spec = @text_protocol.native_font_spec_bytes(font)
  let unscaled = windows_directwrite_layout_run_utf32(
    @text_protocol.native_utf32_bytes("abc"),
    font_spec,
    200.0,
    0.0,
  )
  let scaled = windows_directwrite_layout_run_utf32(
    @text_protocol.native_utf32_bytes("abc"),
    font_spec,
    200.0,
    1.0,
  )
  guard @text_protocol.native_run_layout_from_bytes(unscaled) is Some(a) else {
    fail("expected non-positive scale to behave as identity")
  }
  guard @text_protocol.native_run_layout_from_bytes(scaled) is Some(b) else {
    fail("expected a scaled run layout")
  }
  inspect(a.size().width == b.size().width, content="true")
  inspect(a.size().height == b.size().height, content="true")
  inspect(a.baseline() == b.baseline(), content="true")

  inspect(
    windows_directwrite_layout_run_utf32(
      Bytes::from_array([b'\x01']),
      font_spec,
      200.0,
      1.0,
    ).length() ==
    0,
    content="true",
  )
  inspect(
    windows_directwrite_layout_run_utf32(
      @text_protocol.native_utf32_bytes("a\nb"),
      font_spec,
      200.0,
      1.0,
    ).length() ==
    0,
    content="true",
  )
  inspect(
    windows_directwrite_layout_run_utf32(
      @text_protocol.native_utf32_bytes("אבג"),
      font_spec,
      200.0,
      1.0,
    ).length() ==
    0,
    content="true",
  )
}

///|
#cfg(platform="windows")
test "directwrite run layout returns empty for a missing family" {
  let run = @core.TextRun::new(
    text="abc",
    frame=@core.Rect::new(x=0.0, y=0.0, width=120.0, height=24.0),
    font=@core.FontSpec::new(
      size=18.0,
      weight=400,
      families=@core.FontFamilyStack::named("MoUI Missing Font Fixture"),
    ),
    color=@core.Color::black(),
    align=TextStart,
  )
  inspect(directwrite_layout_run(run, 1.0) is None, content="true")
}

///|
test "directwrite raster delegates native stub to shared text protocol" {
  inspect(
    directwrite_raster_glyph(
      "test-directwrite:invalid",
      Bytes::from_array([b'\x01']),
    )
    is None,
    content="true",
  )
}

///|
#cfg(platform="windows")
test "directwrite raster rejects malformed glyph payloads" {
  let valid_family = @utf8.encode("Segoe UI"[:], bom=false)
  let malformed = [
    Bytes::from_array([b'\x01']),
    Bytes::from_array(Array::make(28, b'\x00')),
    directwrite_test_glyph_payload(
      version=2,
      glyph_id=1,
      size_key=18 * 64,
      weight=400,
      style=0,
      scale_key=1024,
      family=valid_family,
    ),
    directwrite_test_glyph_payload(
      version=1,
      glyph_id=0,
      size_key=18 * 64,
      weight=400,
      style=0,
      scale_key=1024,
      family=valid_family,
    ),
    directwrite_test_glyph_payload(
      version=1,
      glyph_id=1,
      size_key=18 * 64,
      weight=400,
      style=0,
      scale_key=1024,
      family=Bytes::from_array([]),
    ),
  ]
  for payload in malformed {
    inspect(
      directwrite_raster_glyph("directwrite:malformed", payload) is None,
      content="true",
    )
  }
}

///|
#cfg(platform="windows")
fn directwrite_test_glyph_payload(
  version~ : Int32,
  glyph_id~ : Int32,
  size_key~ : Int32,
  weight~ : Int32,
  style~ : Int32,
  scale_key~ : Int32,
  family~ : Bytes,
) -> Bytes {
  let out : Array[Byte] = []
  push_i32_le(out, version)
  push_i32_le(out, glyph_id)
  push_i32_le(out, size_key)
  push_i32_le(out, weight)
  push_i32_le(out, style)
  push_i32_le(out, scale_key)
  push_i32_le(out, family.length())
  for byte in family {
    out.push(byte)
  }
  Bytes::from_array(out)
}

///|
#cfg(platform="windows")
fn read_i32_le(bytes : Bytes, offset : Int32) -> Int32 {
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
#cfg(platform="windows")
fn read_double_le(bytes : Bytes, offset : Int32) -> Double {
  let mut bits : UInt64 = 0UL
  for index in 0..<8 {
    bits = bits | (bytes[offset + index].to_uint64() << (index * 8))
  }
  bits.reinterpret_as_double()
}

///|
#cfg(platform="windows")
fn bytes_slice(bytes : Bytes, offset : Int32, length : Int32) -> Bytes {
  let out : Array[Byte] = []
  for index in 0..<length {
    out.push(bytes[offset + index])
  }
  Bytes::from_array(out)
}

///|
#cfg(platform="windows")
fn push_i32_le(out : Array[Byte], value : Int32) -> Unit {
  out.push((value & 0xFF).to_byte())
  out.push(((value >> 8) & 0xFF).to_byte())
  out.push(((value >> 16) & 0xFF).to_byte())
  out.push(((value >> 24) & 0xFF).to_byte())
}

///|
test "directwrite register font data reaches native stub" {
  directwrite_register_font_data(
    Name("Acme"),
    Bytes::from_array([b'\x01', b'\x02']),
  )
  inspect("ok", content="ok")
}

///|
test "directwrite native stub parses font registration payload" {
  let payload = @text_protocol.native_font_registration_bytes(
    family_name=Bytes::from_array([b'A', b'c', b'm', b'e']),
    data=Bytes::from_array([b'\x01', b'\x02', b'\x03']),
  )
  inspect(
    windows_directwrite_debug_font_registration_data_len(payload),
    content="3",
  )
  inspect(
    windows_directwrite_debug_font_registration_data_len(
      Bytes::from_array([b'\x01']),
    ),
    content="-1",
  )
}

///|
#borrow(font_spec)
extern "C" fn windows_directwrite_debug_font_spec_family_count(
  font_spec : Bytes,
) -> Int32 = "moui_windows_directwrite_debug_font_spec_family_count"

///|
extern "C" fn windows_directwrite_debug_font_spec_protocol_version() -> Int32 = "moui_windows_directwrite_debug_font_spec_protocol_version"

///|
extern "C" fn windows_directwrite_debug_font_registration_protocol_version() -> Int32 = "moui_windows_directwrite_debug_font_registration_protocol_version"

///|
#borrow(payload)
extern "C" fn windows_directwrite_debug_font_registration_data_len(
  payload : Bytes,
) -> Int32 = "moui_windows_directwrite_debug_font_registration_data_len"
