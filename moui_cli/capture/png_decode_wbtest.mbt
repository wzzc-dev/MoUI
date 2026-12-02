///|
pub fn png_test_png(width : Int32, height : Int32, raw : Bytes) -> Bytes {
  let ihdr = @buffer.Buffer()
  ihdr.write_int_be(width)
  ihdr.write_int_be(height)
  ihdr.write_byte(b'\x08')
  ihdr.write_byte(b'\x06')
  ihdr.write_byte(b'\x00')
  ihdr.write_byte(b'\x00')
  ihdr.write_byte(b'\x00')
  let idat = @zlib.compress(raw[:])
  let out = @buffer.Buffer()
  png_write_signature(out)
  png_write_chunk(out, b"IHDR", ihdr.to_bytes())
  png_write_chunk(out, b"IDAT", idat)
  png_write_chunk(out, b"IEND", b"")
  out.to_bytes()
}

///|
pub fn png_test_encode(
  width : Int32,
  height : Int32,
  row_bytes : Int32,
  pixels : Bytes,
) -> Bytes? {
  try png_encode_rgba(width, height, row_bytes, pixels) catch {
    _ => None
  } noraise {
    value => Some(value)
  }
}

///|
test "png decode roundtrips RGBA rows with padding" {
  let pixels = Bytes::from_array([
    b'\x0A', b'\x14', b'\x1E', b'\xFF', b'\x32', b'\x3C', b'\x46', b'\xFF', b'\x50',
    b'\x5A', b'\x64', b'\x80', b'\x70', b'\x7A', b'\x84', b'\x40',
  ])
  let encoded = match png_test_encode(2, 2, 8, pixels) {
    Some(value) => value
    None => fail("could not encode the test PNG")
  }
  let image = match png_decode_rgba(encoded) {
    Ok(value) => value
    Err(message) => fail("PNG roundtrip decode failed: " + message)
  }
  inspect(image.width, content="2")
  inspect(image.height, content="2")
  assert_true(image.pixels == pixels)
}

///|
test "png decode undoes the Sub filter" {
  let raw = Bytes::from_array([
    b'\x01', b'\x0A', b'\x14', b'\x1E', b'\xFF', b'\x28', b'\x28', b'\x28', b'\x00',
  ])
  let encoded = png_test_png(2, 1, raw)
  let image = match png_decode_rgba(encoded) {
    Ok(value) => value
    Err(message) => fail("filtered PNG decode failed: " + message)
  }
  assert_true(
    image.pixels ==
    Bytes::from_array([
      b'\x0A', b'\x14', b'\x1E', b'\xFF', b'\x32', b'\x3C', b'\x46', b'\xFF',
    ]),
  )
}

///|
test "png decode rejects non-PNG and non-RGBA input" {
  match png_decode_rgba(b"not a png") {
    Err(message) => inspect(message, content="not a PNG file")
    Ok(_) => fail("expected non-PNG input to be rejected")
  }
  let ihdr = @buffer.Buffer()
  ihdr.write_int_be(1)
  ihdr.write_int_be(1)
  ihdr.write_byte(b'\x08')
  ihdr.write_byte(b'\x02')
  ihdr.write_byte(b'\x00')
  ihdr.write_byte(b'\x00')
  ihdr.write_byte(b'\x00')
  let out = @buffer.Buffer()
  png_write_signature(out)
  png_write_chunk(out, b"IHDR", ihdr.to_bytes())
  png_write_chunk(out, b"IEND", b"")
  match png_decode_rgba(out.to_bytes()) {
    Err(message) =>
      inspect(message, content="PNG color type must be 8-bit RGBA")
    Ok(_) => fail("expected an RGB PNG to be rejected")
  }
}

///|
test "screenshot diff reports changed pixels and writes a diff PNG" {
  let current : PngImage = {
    width: 2,
    height: 1,
    pixels: Bytes::from_array([
      b'\x0A', b'\x14', b'\x1E', b'\xFF', b'\x32', b'\x3C', b'\x46', b'\xFF',
    ]),
  }
  let baseline : PngImage = {
    width: 2,
    height: 1,
    pixels: Bytes::from_array([
      b'\x0A', b'\x14', b'\x1E', b'\xFF', b'\x32', b'\x3C', b'\x47', b'\xFF',
    ]),
  }
  let outcome = screenshot_diff_from_images(current, baseline, 0)
  inspect(outcome.diff.matched, content="false")
  inspect(outcome.diff.changed_pixels.unwrap_or(-1), content="1")
  inspect(outcome.diff.total_pixels.unwrap_or(-1), content="2")
  assert_true(outcome.diff_png is Some(_))
  match outcome.diff_png {
    Some(png) => {
      let decoded = match png_decode_rgba(png) {
        Ok(value) => value
        Err(message) => fail("diff PNG decode failed: " + message)
      }
      inspect(decoded.width, content="2")
      inspect(decoded.height, content="1")
      inspect(decoded.pixels[4].to_int(), content="255")
      inspect(decoded.pixels[5].to_int(), content="0")
    }
    None => fail("expected a diff PNG")
  }
  let tolerated = screenshot_diff_from_images(current, baseline, 1)
  inspect(tolerated.diff.matched, content="true")
}

///|
test "screenshot diff handles equal and differently sized images" {
  let image : PngImage = {
    width: 1,
    height: 1,
    pixels: Bytes::from_array([b'\x10', b'\x20', b'\x30', b'\xFF']),
  }
  let equal = screenshot_diff_from_images(image, image, 0)
  inspect(equal.diff.matched, content="true")
  inspect(equal.diff.changed_pixels.unwrap_or(-1), content="0")
  assert_true(equal.diff_png is None)
  let wider : PngImage = {
    width: 2,
    height: 1,
    pixels: Bytes::from_array([
      b'\x10', b'\x20', b'\x30', b'\xFF', b'\x00', b'\x00', b'\x00', b'\xFF',
    ]),
  }
  let different = screenshot_diff_from_images(image, wider, 100)
  inspect(different.diff.dimensions_match, content="false")
  inspect(different.diff.matched, content="false")
  assert_true(different.diff.changed_pixels is None)
  assert_true(different.diff_png is None)
}
