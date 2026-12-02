///|
/// Minimal PNG decoder for screenshot baselines.
///
/// The encoder in `png_encode.mbt` writes 8-bit RGBA, non-interlaced PNGs with
/// filter 0 rows. The decoder accepts that shape and also undoes the standard
/// PNG filters (Sub, Up, Average, Paeth), so a baseline captured by another
/// RGBA PNG writer still compares correctly. Palette, grayscale, RGB, 16-bit,
/// and interlaced PNGs are rejected with a stable message instead of being
/// guessed.

///|
pub(all) struct PngImage {
  width : Int32
  height : Int32
  pixels : Bytes
}

///|
pub fn png_read_u32_be(data : Bytes, offset : Int32) -> Int32 {
  (data[offset].to_int() << 24) |
  (data[offset + 1].to_int() << 16) |
  (data[offset + 2].to_int() << 8) |
  data[offset + 3].to_int()
}

///|
pub fn png_chunk_matches(data : Bytes, offset : Int32, kind : Bytes) -> Bool {
  let mut index = 0
  while index < 4 {
    if data[offset + 4 + index] != kind[index] {
      return false
    }
    index += 1
  }
  true
}

///|
pub fn png_paeth(left : Int32, up : Int32, up_left : Int32) -> Int32 {
  let p = left + up - up_left
  let pa = if p > left { p - left } else { left - p }
  let pb = if p > up { p - up } else { up - p }
  let pc = if p > up_left { p - up_left } else { up_left - p }
  if pa <= pb && pa <= pc {
    left
  } else if pb <= pc {
    up
  } else {
    up_left
  }
}

///|
pub fn png_unfilter_scanlines(
  width : Int32,
  height : Int32,
  raw : Bytes,
) -> Result[Bytes, String] {
  let row_bytes = width * 4
  let stride = row_bytes + 1
  let out = Array::make(row_bytes * height, b'\x00')
  for y in 0..<height {
    let source = y * stride
    let destination = y * row_bytes
    let filter = raw[source].to_int()
    if filter < 0 || filter > 4 {
      return Err("PNG uses unsupported scanline filter " + filter.to_string())
    }
    let mut x = 0
    while x < row_bytes {
      let encoded = raw[source + 1 + x].to_int()
      let left = if x >= 4 { out[destination + x - 4].to_int() } else { 0 }
      let up = if y > 0 { out[destination - row_bytes + x].to_int() } else { 0 }
      let up_left = if y > 0 && x >= 4 {
        out[destination - row_bytes + x - 4].to_int()
      } else {
        0
      }
      let value = match filter {
        0 => encoded
        1 => encoded + left
        2 => encoded + up
        3 => encoded + (left + up) / 2
        _ => encoded + png_paeth(left, up, up_left)
      }
      out[destination + x] = (value & 0xFF).to_byte()
      x += 1
    }
  }
  Ok(Bytes::from_array(out[:]))
}

///|
pub fn png_decode_rgba(data : Bytes) -> Result[PngImage, String] {
  if data.length() < 8 ||
    data[0] != b'\x89' ||
    data[1] != b'P' ||
    data[2] != b'N' ||
    data[3] != b'G' ||
    data[4] != b'\r' ||
    data[5] != b'\n' ||
    data[6] != b'\x1a' ||
    data[7] != b'\n' {
    return Err("not a PNG file")
  }
  let mut offset = 8
  let mut width = 0
  let mut height = 0
  let mut saw_header = false
  let mut saw_end = false
  let compressed = @buffer.Buffer()
  while offset + 12 <= data.length() && !saw_end {
    let length = png_read_u32_be(data, offset)
    if length < 0 || length > data.length() - offset - 12 {
      return Err("PNG chunk length is invalid")
    }
    if png_chunk_matches(data, offset, b"IHDR") {
      if length != 13 || saw_header {
        return Err("PNG has an invalid IHDR chunk")
      }
      width = png_read_u32_be(data, offset + 8)
      height = png_read_u32_be(data, offset + 12)
      let bit_depth = data[offset + 16].to_int()
      let color_type = data[offset + 17].to_int()
      let compression = data[offset + 18].to_int()
      let filter = data[offset + 19].to_int()
      let interlace = data[offset + 20].to_int()
      if width <= 0 || height <= 0 {
        return Err("PNG has no pixels")
      }
      if width > 100000 ||
        height > 100000 ||
        width.to_int64() * height.to_int64() > 100000000 {
        return Err("PNG dimensions are too large")
      }
      if bit_depth != 8 {
        return Err("PNG bit depth must be 8")
      }
      if color_type != 6 {
        return Err("PNG color type must be 8-bit RGBA")
      }
      if compression != 0 || filter != 0 || interlace != 0 {
        return Err("PNG uses unsupported compression, filters, or interlacing")
      }
      saw_header = true
    } else if png_chunk_matches(data, offset, b"IDAT") {
      if !saw_header {
        return Err("PNG IDAT appears before IHDR")
      }
      compressed.write_bytesview(data[offset + 8:offset + 8 + length])
    } else if png_chunk_matches(data, offset, b"IEND") {
      saw_end = true
    }
    offset = offset + 12 + length
  }
  if !saw_header {
    return Err("PNG has no IHDR chunk")
  }
  if compressed.to_bytes().length() == 0 {
    return Err("PNG has no IDAT data")
  }
  if !saw_end {
    return Err("PNG is missing IEND")
  }
  let raw = try @zlib.decompress(compressed.to_bytes()[:]) catch {
    _ => return Err("PNG zlib stream could not be decompressed")
  } noraise {
    value => value
  }
  let stride = width * 4 + 1
  let expected = stride.to_int64() * height.to_int64()
  if raw.length().to_int64() != expected {
    return Err(
      "PNG scanline data has " +
      raw.length().to_string() +
      " bytes; expected " +
      expected.to_string(),
    )
  }
  match png_unfilter_scanlines(width, height, raw) {
    Ok(pixels) => Ok({ width, height, pixels, })
    Err(message) => Err(message)
  }
}
