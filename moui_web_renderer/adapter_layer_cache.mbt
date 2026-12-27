///|
fn WebGpuLayerCommandCache::new() -> WebGpuLayerCommandCache {
  { entries: [], tick: 0, }
}

///|
fn WebGpuLayerCommandCache::expand_frame_commands(
  self : WebGpuLayerCommandCache,
  commands : Array[@core.DrawCommand],
) -> WebGpuLayerCommandExpansion {
  self.tick = self.tick + 1
  let output : Array[@core.DrawCommand] = []
  let captures : Array[WebGpuLayerCommandCapture] = []
  let mut hits = 0
  let mut misses = 0
  let mut updates = 0
  let mut index = 0
  while index < commands.length() {
    match commands[index] {
      BeginRetainedLayer(spec) =>
        match
          webgpu_find_retained_layer_end(commands, start=index + 1, spec.key) {
          Some(layer_end) =>
            match self.lookup(spec) {
              Some(cached) => {
                hits = hits + 1
                // Sample deltas wrap the replayed payload so the cached
                // commands stay sample-free; the structural match above
                // already ignores `sample_opacity` and `sample_transform`.
                // The transform is emitted in the layer's local
                // coordinates, before the origin offset, exactly as the
                // runtime stripped it from the flatten.
                let has_transform = !webgpu_transform_is_identity(
                  spec.sample_transform,
                )
                let has_opacity = spec.sample_opacity < 1.0
                if has_transform {
                  // Output only: the delta must not enter an enclosing
                  // capture, whose stored payload stays sample-free.
                  output.push(PushTransform(spec.sample_transform))
                }
                if has_opacity {
                  output.push(PushOpacity(spec.sample_opacity))
                }
                let origin = spec.frame.origin
                for cached_command in cached {
                  append_webgpu_layer_cache_command(
                    output,
                    captures,
                    webgpu_offset_draw_command(
                      cached_command,
                      dx=origin.x,
                      dy=origin.y,
                    ),
                  )
                }
                if has_opacity {
                  output.push(PopOpacity)
                }
                if has_transform {
                  output.push(PopTransform)
                }
                index = layer_end + 1
              }
              None => {
                misses = misses + 1
                let layer = @core.DrawCommand::PushLayer(
                  @core.LayerSpec::new(
                    mask=RectMask(spec.frame),
                    offscreen=true,
                  ),
                )
                append_webgpu_layer_cache_command(output, captures, layer)
                // The sample deltas wrap the capture in the output stream
                // only; the capture itself (created below) stays sample-free
                // so the stored payload stays reusable across samples.
                if !webgpu_transform_is_identity(spec.sample_transform) {
                  output.push(PushTransform(spec.sample_transform))
                }
                if spec.sample_opacity < 1.0 {
                  output.push(PushOpacity(spec.sample_opacity))
                }
                captures.push({ spec, commands: [layer], })
                index = index + 1
              }
            }
          None => {
            append_webgpu_layer_cache_command(
              output,
              captures,
              BeginRetainedLayer(spec),
            )
            index = index + 1
          }
        }
      EndRetainedLayer(key) => {
        // Close sample deltas opened at capture time (output only),
        // in reverse of their opening order (transform outermost).
        match captures.last() {
          Some(capture) =>
            if capture.spec.key == key {
              if capture.spec.sample_opacity < 1.0 {
                output.push(PopOpacity)
              }
              if !webgpu_transform_is_identity(capture.spec.sample_transform) {
                output.push(PopTransform)
              }
            }
          None => ()
        }
        append_webgpu_layer_cache_command(output, captures, PopLayer)
        match captures.pop() {
          Some(capture) =>
            if capture.spec.key == key {
              // Store in local coordinates relative to the capture frame so a
              // later retained declaration can re-place the same content at a
              // new origin without replaying stale absolute frames.
              let origin = capture.spec.frame.origin
              let local_commands = capture.commands.map(command => {
                webgpu_offset_draw_command(command, dx=-origin.x, dy=-origin.y)
              })
              self.store(capture.spec, local_commands)
              updates = updates + 1
            }
          None => ()
        }
        index = index + 1
      }
      command => {
        append_webgpu_layer_cache_command(output, captures, command)
        index = index + 1
      }
    }
  }
  {
    commands: output,
    cache_hit_count: hits,
    cache_miss_count: misses,
    cache_update_count: updates,
  }
}

///|
fn webgpu_find_retained_layer_end(
  commands : Array[@core.DrawCommand],
  start~ : Int32,
  key : String,
) -> Int32? {
  let mut depth = 0
  for index in start..<commands.length() {
    match commands[index] {
      BeginRetainedLayer(_) => depth = depth + 1
      EndRetainedLayer(end_key) =>
        if depth == 0 {
          if end_key == key {
            return Some(index)
          }
          return None
        } else {
          depth = depth - 1
        }
      _ => ()
    }
  }
  None
}

///|
fn append_webgpu_layer_cache_command(
  output : Array[@core.DrawCommand],
  captures : Array[WebGpuLayerCommandCapture],
  command : @core.DrawCommand,
) -> Unit {
  output.push(command)
  for capture in captures {
    capture.commands.push(command)
  }
}

///|
fn WebGpuLayerCommandCache::lookup(
  self : WebGpuLayerCommandCache,
  spec : @core.RetainedLayerSpec,
) -> Array[@core.DrawCommand]? {
  for entry in self.entries {
    if webgpu_retained_layer_specs_match(entry.spec, spec) {
      return Some(entry.commands)
    }
  }
  None
}

///|
fn WebGpuLayerCommandCache::store(
  self : WebGpuLayerCommandCache,
  spec : @core.RetainedLayerSpec,
  commands : Array[@core.DrawCommand],
) -> Unit {
  for entry in self.entries {
    if entry.spec.key == spec.key {
      entry.spec = spec
      entry.commands.clear()
      entry.commands.append(commands)
      return ()
    }
  }
  self.entries.push({ spec, commands, })
}

///|
fn webgpu_transform_is_identity(transform : @core.Transform2D) -> Bool {
  transform.a == 1.0 &&
  transform.b == 0.0 &&
  transform.c == 0.0 &&
  transform.d == 1.0 &&
  transform.tx == 0.0 &&
  transform.ty == 0.0
}

///|
fn webgpu_retained_layer_specs_match(
  cached : @core.RetainedLayerSpec,
  current : @core.RetainedLayerSpec,
) -> Bool {
  cached.key == current.key &&
  cached.content_revision == current.content_revision &&
  cached.scale_factor == current.scale_factor &&
  cached.frame.size == current.frame.size
}

///|
/// Translate absolute draw geometry by `(dx, dy)`. Used to convert a cached
/// layer into local coordinates for storage and back into paint coordinates
/// when replaying at a new frame origin.
fn webgpu_offset_draw_command(
  command : @core.DrawCommand,
  dx~ : Double,
  dy~ : Double,
) -> @core.DrawCommand {
  if dx == 0.0 && dy == 0.0 {
    return command
  }
  match command {
    Clear(_)
    | PopClip
    | PopPathClip
    | PopRoundedClip
    | PopTransform
    | PopOpacity
    | PopLayer
    | EndRetainedLayer(_)
    | PopFilter
    | PushOpacity(_)
    | PushFilter(_) => command
    FillRect(rect, color) => FillRect(webgpu_offset_rect(rect, dx~, dy~), color)
    StrokeRect(rect, color, width) =>
      StrokeRect(webgpu_offset_rect(rect, dx~, dy~), color, width)
    FillRoundedRect(rect, color) =>
      FillRoundedRect(webgpu_offset_rounded_rect(rect, dx~, dy~), color)
    StrokeRoundedRect(rect, color, width) =>
      StrokeRoundedRect(
        webgpu_offset_rounded_rect(rect, dx~, dy~),
        color,
        width,
      )
    FillRoundedRectBrush(rect, brush) =>
      FillRoundedRectBrush(
        webgpu_offset_rounded_rect(rect, dx~, dy~),
        webgpu_offset_brush(brush, dx~, dy~),
      )
    StrokeRoundedRectBrush(rect, brush, width) =>
      StrokeRoundedRectBrush(
        webgpu_offset_rounded_rect(rect, dx~, dy~),
        webgpu_offset_brush(brush, dx~, dy~),
        width,
      )
    DrawShadow(shadow) =>
      DrawShadow({
        ..shadow,
        rect: webgpu_offset_rounded_rect(shadow.rect, dx~, dy~),
      })
    DrawText(run) =>
      DrawText({ ..run, frame: webgpu_offset_rect(run.frame, dx~, dy~), })
    DrawImage(run) =>
      DrawImage({ ..run, frame: webgpu_offset_rect(run.frame, dx~, dy~), })
    PushClip(rect) => PushClip(webgpu_offset_rect(rect, dx~, dy~))
    PushPathClip(spec) =>
      PushClip(webgpu_offset_rect(webgpu_path_clip_bounds(spec), dx~, dy~))
    PushRoundedClip(rect) =>
      PushRoundedClip(webgpu_offset_rounded_rect(rect, dx~, dy~))
    PushTransform(transform) =>
      PushTransform({
        ..transform,
        tx: transform.tx + dx,
        ty: transform.ty + dy,
      })
    PushLayer(layer) =>
      PushLayer({
        ..layer,
        mask: webgpu_offset_layer_mask(layer.mask, dx~, dy~),
      })
    BeginRetainedLayer(spec) =>
      BeginRetainedLayer({
        ..spec,
        frame: webgpu_offset_rect(spec.frame, dx~, dy~),
      })
    DrawPath(path) =>
      DrawPath({
        ..path,
        verbs: path.verbs.map(verb => webgpu_offset_path_verb(verb, dx~, dy~)),
        fill: webgpu_offset_optional_brush(path.fill, dx~, dy~),
        stroke: webgpu_offset_optional_brush(path.stroke, dx~, dy~),
      })
    DrawShaderEffect(spec) =>
      DrawShaderEffect({
        ..spec,
        frame: webgpu_offset_rect(spec.frame, dx~, dy~),
        fallback: webgpu_offset_brush(spec.fallback, dx~, dy~),
      })
  }
}

///|
fn webgpu_offset_rect(
  rect : @core.Rect,
  dx~ : Double,
  dy~ : Double,
) -> @core.Rect {
  rect.offset(dx~, dy~)
}

///|
fn webgpu_offset_point(
  point : @core.Point,
  dx~ : Double,
  dy~ : Double,
) -> @core.Point {
  @core.Point::new(x=point.x + dx, y=point.y + dy)
}

///|
fn webgpu_offset_rounded_rect(
  rect : @core.RoundedRect,
  dx~ : Double,
  dy~ : Double,
) -> @core.RoundedRect {
  { ..rect, rect: webgpu_offset_rect(rect.rect, dx~, dy~), }
}

///|
fn webgpu_offset_layer_mask(
  mask : @core.LayerMask,
  dx~ : Double,
  dy~ : Double,
) -> @core.LayerMask {
  match mask {
    NoMask => mask
    RectMask(rect) => RectMask(webgpu_offset_rect(rect, dx~, dy~))
    RoundedMask(rect) => RoundedMask(webgpu_offset_rounded_rect(rect, dx~, dy~))
  }
}

///|
fn webgpu_offset_path_verb(
  verb : @core.PathVerb,
  dx~ : Double,
  dy~ : Double,
) -> @core.PathVerb {
  match verb {
    Close => verb
    MoveTo(point) => MoveTo(webgpu_offset_point(point, dx~, dy~))
    LineTo(point) => LineTo(webgpu_offset_point(point, dx~, dy~))
    QuadTo(c, point) =>
      QuadTo(
        webgpu_offset_point(c, dx~, dy~),
        webgpu_offset_point(point, dx~, dy~),
      )
    CubicTo(c1, c2, point) =>
      CubicTo(
        webgpu_offset_point(c1, dx~, dy~),
        webgpu_offset_point(c2, dx~, dy~),
        webgpu_offset_point(point, dx~, dy~),
      )
  }
}

///|
fn webgpu_offset_brush(
  brush : @core.Brush,
  dx~ : Double,
  dy~ : Double,
) -> @core.Brush {
  match brush {
    Solid(_) => brush
    LinearGradient(spec) =>
      LinearGradient({
        ..spec,
        start: webgpu_offset_point(spec.start, dx~, dy~),
        end: webgpu_offset_point(spec.end, dx~, dy~),
      })
    RadialGradient(spec) =>
      RadialGradient({
        ..spec,
        center: webgpu_offset_point(spec.center, dx~, dy~),
      })
    StopsGradient(spec) =>
      StopsGradient({
        ..spec,
        axis: match spec.axis {
          @core.LinearAxis(start, end) =>
            @core.LinearAxis(
              webgpu_offset_point(start, dx~, dy~),
              webgpu_offset_point(end, dx~, dy~),
            )
          @core.RadialAxis(center, radius) =>
            @core.RadialAxis(webgpu_offset_point(center, dx~, dy~), radius)
          @core.ConicAxis(center, angle) =>
            @core.ConicAxis(webgpu_offset_point(center, dx~, dy~), angle)
        },
      })
  }
}

///|
fn webgpu_offset_optional_brush(
  brush : @core.Brush?,
  dx~ : Double,
  dy~ : Double,
) -> @core.Brush? {
  match brush {
    Some(value) => Some(webgpu_offset_brush(value, dx~, dy~))
    None => None
  }
}
