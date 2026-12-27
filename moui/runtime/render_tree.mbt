///|
/// Legacy command-only consumers historically received one flat stream with
/// layout placement already folded into command geometry. Keep that contract
/// separate from `DrawFrame`: renderers need the node-local commands and their
/// transform scopes, while tests, preview code, and command-only adapters
/// observe screen-space geometry.
///
/// Only layout translations are folded here. Paint-level transforms remain
/// explicit commands, exactly as they did before content-local scrolling.
fn RenderNode::collect_legacy_draw_commands(
  self : RenderNode,
  commands : Array[DrawCommand],
) -> Unit {
  self.collect_legacy_draw_commands_at(Point::new(x=0.0, y=0.0), commands)
}

///|
fn RenderNode::collect_legacy_draw_commands_at(
  self : RenderNode,
  origin : Point,
  commands : Array[DrawCommand],
) -> Unit {
  let overlays : Array[DrawCommand] = []
  let deferred : Array[RenderNode] = []
  self.collect_legacy_draw_commands_with_overlays(
    origin, commands, overlays, deferred,
  )
  RenderNode::drain_deferred_legacy(deferred, commands, overlays)
  for command in overlays {
    commands.push(command)
  }
}

///|
fn RenderNode::drain_deferred_legacy(
  deferred : Array[RenderNode],
  commands : Array[DrawCommand],
  overlays : Array[DrawCommand],
) -> Unit {
  let mut head = 0
  while head < deferred.length() {
    let node = deferred[head]
    node.collect_legacy_draw_commands_with_overlays(
      node.frame.origin,
      commands,
      overlays,
      deferred,
    )
    head = head + 1
  }
}

///|
fn RenderNode::collect_legacy_draw_commands_with_overlays(
  self : RenderNode,
  offset : Point,
  commands : Array[DrawCommand],
  overlays : Array[DrawCommand],
  deferred : Array[RenderNode],
) -> Unit {
  let fade = match self.render_opacity {
    Some(opacity) => opacity < 1.0
    None => false
  }
  if fade {
    commands.push(
      PushOpacity(
        match self.render_opacity {
          Some(opacity) => opacity
          None => 1.0
        },
      ),
    )
  }
  let transition_transform = match self.render_transition {
    Some(style) =>
      overlay_transition_transform(
        style,
        center=Point::new(
          x=offset.x + self.frame.size.width / 2.0,
          y=offset.y + self.frame.size.height / 2.0,
        ),
      )
    None => None
  }
  match transition_transform {
    Some(transform) => RenderNode::push_transform(commands, transform)
    None => ()
  }
  RenderNode::append_translated_commands(commands, self.paint_commands, offset)
  for child in self.children {
    if child.is_overlay_child {
      deferred.push(child)
    } else if child.is_paint_layer {
      child.collect_legacy_draw_commands_with_overlays(
        offset, commands, overlays, deferred,
      )
    } else {
      let transformed_origin = runtime_transform_point(
        self.child_transform,
        child.frame.origin,
      )
      let child_offset = Point::new(
        x=offset.x + transformed_origin.x,
        y=offset.y + transformed_origin.y,
      )
      child.collect_legacy_draw_commands_with_overlays(
        child_offset, commands, overlays, deferred,
      )
    }
  }
  RenderNode::append_translated_commands(
    commands,
    self.post_paint_commands,
    offset,
  )
  RenderNode::append_translated_commands(
    overlays,
    self.overlay_paint_commands,
    offset,
  )
  match transition_transform {
    Some(transform) => RenderNode::pop_transform(commands, transform)
    None => ()
  }
}

///|
fn RenderNode::append_translated_commands(
  output : Array[DrawCommand],
  source : Array[DrawCommand],
  offset : Point,
) -> Unit {
  if offset.x == 0.0 && offset.y == 0.0 {
    output.append(source)
  } else {
    for command in source {
      output.push(translate_draw_command(command, offset))
    }
  }
}

///|
fn translate_draw_command(command : DrawCommand, offset : Point) -> DrawCommand {
  match command {
    Clear(color) => Clear(color)
    FillRect(rect, color) => FillRect(translate_rect(rect, offset), color)
    StrokeRect(rect, color, width) =>
      StrokeRect(translate_rect(rect, offset), color, width)
    FillRoundedRect(rounded, color) =>
      FillRoundedRect(translate_rounded(rounded, offset), color)
    StrokeRoundedRect(rounded, color, width) =>
      StrokeRoundedRect(translate_rounded(rounded, offset), color, width)
    FillRoundedRectBrush(rounded, brush) =>
      FillRoundedRectBrush(
        translate_rounded(rounded, offset),
        translate_brush(brush, offset),
      )
    StrokeRoundedRectBrush(rounded, brush, width) =>
      StrokeRoundedRectBrush(
        translate_rounded(rounded, offset),
        translate_brush(brush, offset),
        width,
      )
    DrawShadow(shadow) =>
      DrawShadow({ ..shadow, rect: translate_rounded(shadow.rect, offset), })
    DrawText(run) =>
      DrawText({ ..run, frame: translate_rect(run.frame, offset), })
    DrawImage(run) =>
      DrawImage({ ..run, frame: translate_rect(run.frame, offset), })
    PushClip(rect) => PushClip(translate_rect(rect, offset))
    PopClip => PopClip
    PushRoundedClip(rounded) =>
      PushRoundedClip(translate_rounded(rounded, offset))
    PopRoundedClip => PopRoundedClip
    PushPathClip(path) => PushPathClip(translate_path(path, offset))
    PopPathClip => PopPathClip
    PushTransform(transform) => PushTransform(transform)
    PopTransform => PopTransform
    PushOpacity(opacity) => PushOpacity(opacity)
    PopOpacity => PopOpacity
    PushLayer(layer) =>
      PushLayer({ ..layer, mask: translate_layer_mask(layer.mask, offset), })
    PopLayer => PopLayer
    BeginRetainedLayer(spec) =>
      BeginRetainedLayer({ ..spec, frame: translate_rect(spec.frame, offset), })
    EndRetainedLayer(key) => EndRetainedLayer(key)
    PushFilter(effect) => PushFilter(effect)
    PopFilter => PopFilter
    DrawPath(path) => DrawPath(translate_path(path, offset))
    DrawShaderEffect(spec) =>
      DrawShaderEffect({ ..spec, frame: translate_rect(spec.frame, offset), })
  }
}

///|
fn translate_rect(rect : Rect, offset : Point) -> Rect {
  {
    ..rect,
    origin: Point::new(x=rect.origin.x + offset.x, y=rect.origin.y + offset.y),
  }
}

///|
fn translate_rounded(
  rounded : @core.RoundedRect,
  offset : Point,
) -> @core.RoundedRect {
  { ..rounded, rect: translate_rect(rounded.rect, offset), }
}

///|
fn translate_brush(brush : @core.Brush, offset : Point) -> @core.Brush {
  match brush {
    Solid(color) => Solid(color)
    LinearGradient(gradient) =>
      LinearGradient({
        ..gradient,
        start: translate_point(gradient.start, offset),
        end: translate_point(gradient.end, offset),
      })
    RadialGradient(gradient) =>
      RadialGradient({
        ..gradient,
        center: translate_point(gradient.center, offset),
      })
    StopsGradient(spec) =>
      StopsGradient({
        ..spec,
        axis: match spec.axis {
          @core.LinearAxis(start, end) =>
            @core.LinearAxis(
              translate_point(start, offset),
              translate_point(end, offset),
            )
          @core.RadialAxis(center, radius) =>
            @core.RadialAxis(translate_point(center, offset), radius)
          @core.ConicAxis(center, angle) =>
            @core.ConicAxis(translate_point(center, offset), angle)
        },
      })
  }
}

///|
fn translate_layer_mask(
  mask : @core.LayerMask,
  offset : Point,
) -> @core.LayerMask {
  match mask {
    NoMask => NoMask
    RectMask(rect) => RectMask(translate_rect(rect, offset))
    RoundedMask(rounded) => RoundedMask(translate_rounded(rounded, offset))
  }
}

///|
fn translate_point(point : Point, offset : Point) -> Point {
  Point::new(x=point.x + offset.x, y=point.y + offset.y)
}

///|
fn translate_path(path : @core.PathSpec, offset : Point) -> @core.PathSpec {
  let verbs : Array[@core.PathVerb] = []
  for verb in path.verbs {
    verbs.push(
      match verb {
        MoveTo(point) => MoveTo(translate_point(point, offset))
        LineTo(point) => LineTo(translate_point(point, offset))
        QuadTo(control, point) =>
          QuadTo(
            translate_point(control, offset),
            translate_point(point, offset),
          )
        CubicTo(first, second, point) =>
          CubicTo(
            translate_point(first, offset),
            translate_point(second, offset),
            translate_point(point, offset),
          )
        Close => Close
      },
    )
  }
  { ..path, verbs, }
}

///|
fn RenderNode::drain_deferred_frame(
  deferred : Array[RenderNode],
  commands : Array[DrawCommand],
  overlays : Array[DrawCommand],
) -> Unit {
  let mut head = 0
  while head < deferred.length() {
    let node = deferred[head]
    let screen_space = Transform2D::translation(
      dx=node.frame.origin.x,
      dy=node.frame.origin.y,
    )
    RenderNode::push_transform(commands, screen_space)
    deferred[head].collect_frame_commands_with_overlays(
      screen_space, commands, overlays, deferred,
    )
    RenderNode::pop_transform(commands, screen_space)
    head = head + 1
  }
}

///|
/// Return the union of view-level overlay paint bounds. Native platform views
/// may use this to expose the already-rendered overlay pixels above their own
/// surface without introducing a second renderer.
fn RenderNode::overlay_bounds(self : RenderNode) -> @core.Rect? {
  self.overlay_bounds_in_screen(Transform2D::identity())
}

///|
fn RenderNode::overlay_bounds_in_screen(
  self : RenderNode,
  node_to_screen : Transform2D,
) -> @core.Rect? {
  let mut bounds : @core.Rect? = None
  for command in self.overlay_paint_commands {
    match command.bounds() {
      Some(rect) =>
        bounds = @core.optional_rect_union(
          bounds,
          Some(runtime_transform_rect(node_to_screen, rect)),
        )
      None => ()
    }
  }
  let child_content_to_screen = runtime_transform_compose(
    node_to_screen,
    self.child_transform,
  )
  for child in self.children {
    let child_bounds = if child.is_paint_layer {
      child.overlay_bounds_in_screen(node_to_screen)
    } else if child.is_overlay_child {
      child.overlay_bounds_in_screen(
        Transform2D::translation(
          dx=child.frame.origin.x,
          dy=child.frame.origin.y,
        ),
      )
    } else {
      child.overlay_bounds_in_screen(
        runtime_transform_compose(
          child_content_to_screen,
          Transform2D::translation(
            dx=child.frame.origin.x,
            dy=child.frame.origin.y,
          ),
        ),
      )
    }
    bounds = @core.optional_rect_union(bounds, child_bounds)
  }
  bounds
}

///|
fn RenderNode::child_to_screen(
  self : RenderNode,
  node_to_screen : Transform2D,
  child : RenderNode,
) -> Transform2D {
  if child.is_paint_layer {
    node_to_screen
  } else if child.is_overlay_child {
    runtime_overlay_to_screen(child.frame)
  } else {
    runtime_child_to_screen(node_to_screen, self.child_transform, child.frame)
  }
}

///|
fn RenderNode::screen_frame(
  self : RenderNode,
  node_to_screen : Transform2D,
) -> Rect {
  runtime_screen_frame(node_to_screen, self.frame)
}

///|
fn RenderNode::screen_child_frames(
  self : RenderNode,
  node_to_screen : Transform2D,
) -> Array[Rect] {
  let frames : Array[Rect] = []
  for child in self.children {
    let child_to_screen = self.child_to_screen(node_to_screen, child)
    frames.push(runtime_screen_frame(child_to_screen, child.frame))
  }
  frames
}

///|
fn RenderNode::collect_frame_commands(
  self : RenderNode,
  commands : Array[DrawCommand],
) -> Unit {
  let overlays : Array[DrawCommand] = []
  let deferred : Array[RenderNode] = []
  self.collect_frame_commands_with_overlays(
    Transform2D::identity(),
    commands,
    overlays,
    deferred,
  )
  RenderNode::drain_deferred_frame(deferred, commands, overlays)
  for command in overlays {
    commands.push(command)
  }
}

///|
fn RenderNode::collect_frame_commands_with_overlays(
  self : RenderNode,
  node_to_screen : Transform2D,
  commands : Array[DrawCommand],
  overlays : Array[DrawCommand],
  deferred : Array[RenderNode],
) -> Unit {
  let fade = match self.render_opacity {
    Some(opacity) => opacity < 1.0
    None => false
  }
  if fade {
    commands.push(
      PushOpacity(
        match self.render_opacity {
          Some(opacity) => opacity
          None => 1.0
        },
      ),
    )
  }
  let transition_transform = match self.render_transition {
    Some(style) =>
      overlay_transition_transform(
        style,
        center=Point::new(
          x=self.frame.size.width / 2.0,
          y=self.frame.size.height / 2.0,
        ),
      )
    None => None
  }
  match transition_transform {
    Some(transform) => RenderNode::push_transform(commands, transform)
    None => ()
  }
  if self.is_repaint_boundary {
    match self.cached_layer_spec() {
      Some(spec) => {
        commands.push(BeginRetainedLayer(spec))
        self.append_retained_frame_commands(
          node_to_screen, commands, overlays, deferred,
        )
        commands.push(EndRetainedLayer(spec.key))
      }
      None =>
        self.collect_uncached_frame_commands_with_overlays(
          node_to_screen, commands, overlays, deferred,
        )
    }
  } else {
    self.collect_uncached_frame_commands_with_overlays(
      node_to_screen, commands, overlays, deferred,
    )
  }
  match transition_transform {
    Some(transform) => RenderNode::pop_transform(commands, transform)
    None => ()
  }
}

///|
/// Affine transform for a sampled overlay transition. Scale is centered on
/// the surface; offset is applied after scaling so slide and scale compose in
/// the same order as the view-level transition modifiers.
fn overlay_transition_transform(
  style : TransitionStyle,
  center~ : Point,
) -> Transform2D? {
  let scale = Transform2D::scale(sx=style.scale.x, sy=style.scale.y)
  let centered = runtime_transform_compose(
    Transform2D::translation(dx=center.x, dy=center.y),
    runtime_transform_compose(
      scale,
      Transform2D::translation(dx=-center.x, dy=-center.y),
    ),
  )
  let transform = runtime_transform_compose(
    Transform2D::translation(dx=style.offset.x, dy=style.offset.y),
    centered,
  )
  if runtime_transform_is_identity(transform) {
    None
  } else {
    Some(transform)
  }
}

///|
/// P16 puts the complete payload on the wire every frame, so the copy is not
/// optional — but re-deriving it by walking the subtree is. The payload was
/// already flattened when the layer was painted; replaying it emits the same
/// commands without composing a transform per descendant per frame.
///
/// Commands are node-local and carry their own transform scopes, so the
/// flattened payload is independent of where the layer lands on screen.
/// Overlay commands are the exception: they escape the layer's transform and
/// are re-wrapped under the live one here.
fn RenderNode::append_retained_frame_commands(
  self : RenderNode,
  node_to_screen : Transform2D,
  commands : Array[DrawCommand],
  overlays : Array[DrawCommand],
  deferred : Array[RenderNode],
) -> Unit {
  match self.cached_draw_commands {
    Some(payload) => {
      // Nested retained layers were stored sample-normalized so an inner
      // sample-only change does not bump this layer's structural revision;
      // restore each nested layer's live sample from the current tree.
      let live : Map[String, RetainedLayerSpec] = Map([])
      self.collect_live_retained_specs(live)
      commands.append(rewrite_live_retained_specs(payload, live))
      match self.cached_overlay_draw_commands {
        Some(cached_overlays) =>
          RenderNode::append_overlay_commands(
            overlays, cached_overlays, node_to_screen,
          )
        None => ()
      }
    }
    None =>
      self.collect_uncached_frame_commands_with_overlays(
        node_to_screen, commands, overlays, deferred,
      )
  }
}

///|
fn RenderNode::collect_uncached_frame_commands_with_overlays(
  self : RenderNode,
  node_to_screen : Transform2D,
  commands : Array[DrawCommand],
  overlays : Array[DrawCommand],
  deferred : Array[RenderNode],
) -> Unit {
  for command in self.paint_commands {
    commands.push(command)
  }
  let child_content_to_screen = runtime_transform_compose(
    node_to_screen,
    self.child_transform,
  )
  for child in self.children {
    if child.is_overlay_child {
      deferred.push(child)
    } else if child.is_paint_layer {
      child.collect_frame_commands_with_overlays(
        node_to_screen, commands, overlays, deferred,
      )
    } else {
      let child_space = runtime_transform_compose(
        self.child_transform,
        Transform2D::translation(
          dx=child.frame.origin.x,
          dy=child.frame.origin.y,
        ),
      )
      let child_to_screen = runtime_transform_compose(
        child_content_to_screen,
        Transform2D::translation(
          dx=child.frame.origin.x,
          dy=child.frame.origin.y,
        ),
      )
      RenderNode::push_transform(commands, child_space)
      child.collect_frame_commands_with_overlays(
        child_to_screen, commands, overlays, deferred,
      )
      RenderNode::pop_transform(commands, child_space)
    }
  }
  for command in self.post_paint_commands {
    commands.push(command)
  }
  RenderNode::append_overlay_commands(
    overlays,
    self.overlay_paint_commands,
    node_to_screen,
  )
}

///|
fn RenderNode::push_transform(
  commands : Array[DrawCommand],
  transform : Transform2D,
) -> Unit {
  if !runtime_transform_is_identity(transform) {
    commands.push(PushTransform(transform))
  }
}

///|
fn RenderNode::pop_transform(
  commands : Array[DrawCommand],
  transform : Transform2D,
) -> Unit {
  if !runtime_transform_is_identity(transform) {
    commands.push(PopTransform)
  }
}

///|
fn RenderNode::append_overlay_commands(
  overlays : Array[DrawCommand],
  source : Array[DrawCommand],
  node_to_screen : Transform2D,
) -> Unit {
  if source.is_empty() {
    return
  }
  let transformed = !runtime_transform_is_identity(node_to_screen)
  if transformed {
    overlays.push(PushTransform(node_to_screen))
  }
  for command in source {
    overlays.push(command)
  }
  if transformed {
    overlays.push(PopTransform)
  }
}

///|
/// Flatten the layer once, at paint time, using the same traversal the frame
/// builder would run. The result is the payload `append_retained_frame_commands`
/// replays, so a cache hit costs a copy rather than a subtree walk.
/// The boundary node's own scope pairs, when its own paint wrapped its
/// content in `PushOpacity` and/or `PushTransform`. A pair is a per-frame
/// sample (opacity/transform animations), not structure: stripping it from
/// the flattened payload keeps the payload stable across samples so the
/// structural revision does not advance, and the values ride on the
/// retained-layer declaration (`sample_opacity`, `sample_transform`) where
/// renderers apply them at draw time. Only the node's own pairs are
/// stripped — identified by matching the front of `paint_commands` with
/// the back of `post_paint_commands`, in nesting order — so a child's
/// scope pair can never be mistaken for the boundary's own.
fn extract_boundary_samples(
  paint_commands : Array[DrawCommand],
  post_commands : Array[DrawCommand],
) -> (Double, Transform2D, Int32, Int32) {
  let mut opacity = 1.0
  let mut transform = Transform2D::identity()
  let mut front = 0
  let mut back = post_commands.length() - 1
  while front < paint_commands.length() && back >= 0 {
    match (paint_commands[front], post_commands[back]) {
      (PushOpacity(value), PopOpacity) => {
        opacity = value
        front = front + 1
        back = back - 1
      }
      (PushTransform(value), PopTransform) => {
        transform = value
        front = front + 1
        back = back - 1
      }
      _ => return (opacity, transform, front, post_commands.length() - 1 - back)
    }
  }
  (opacity, transform, front, post_commands.length() - 1 - back)
}

///|
/// Drop the `prefix` leading and `suffix` trailing entries of a flattened
/// payload — the boundary node's own scope pairs, which
/// `extract_boundary_samples` identified. The flattened order is paint
/// commands, then children, then post commands, so the counts map
/// directly onto the flattened array.
fn strip_boundary_sample_wrappers(
  commands : Array[DrawCommand],
  prefix : Int32,
  suffix : Int32,
) -> Array[DrawCommand] {
  let stripped : Array[DrawCommand] = []
  let mut index = prefix
  while index < commands.length() - suffix {
    stripped.push(commands[index])
    index = index + 1
  }
  stripped
}

///|
/// Rewrite a flattened payload so nested retained layers carry no sample
/// delta: their `BeginRetainedLayer` specs are normalized to
/// `sample_opacity=1.0` and an identity `sample_transform`, and their
/// `content_revision` is left as the nested node's structural revision
/// (which the outer payload's structural comparison already sees). The
/// live sample is re-applied when the frame is assembled by
/// `rewrite_live_retained_specs`; storing it in the outer payload would
/// make an inner sample-only change look like an outer structural change.
fn normalize_nested_retained_specs(
  commands : Array[DrawCommand],
) -> Array[DrawCommand] {
  let normalized : Array[DrawCommand] = []
  for command in commands {
    match command {
      BeginRetainedLayer(spec) =>
        normalized.push(
          BeginRetainedLayer({
            ..spec,
            sample_opacity: 1.0,
            sample_transform: Transform2D::identity(),
          }),
        )
      _ => normalized.push(command)
    }
  }
  normalized
}

///|
/// Restore live sample deltas on nested retained layers in a replayed
/// payload. `live` maps layer cache key to the nested node's current
/// `cached_layer_spec` (the same spec the live traversal would emit).
/// Structural `content_revision` is not rewritten: a structural change
/// repaints and re-flattens the outer payload instead.
fn rewrite_live_retained_specs(
  commands : Array[DrawCommand],
  live : Map[String, RetainedLayerSpec],
) -> Array[DrawCommand] {
  let rewritten : Array[DrawCommand] = []
  for command in commands {
    match command {
      BeginRetainedLayer(spec) =>
        match live.get(spec.key) {
          Some(current) =>
            rewritten.push(
              BeginRetainedLayer({
                ..spec,
                sample_opacity: current.sample_opacity,
                sample_transform: current.sample_transform,
              }),
            )
          None => rewritten.push(command)
        }
      _ => rewritten.push(command)
    }
  }
  rewritten
}

///|
/// Collect the live retained-layer specs for every retained boundary in
/// this subtree, keyed by layer cache key. Used by
/// `append_retained_frame_commands` to restore nested samples when
/// replaying a flattened outer payload.
fn RenderNode::collect_live_retained_specs(
  self : RenderNode,
  live : Map[String, RetainedLayerSpec],
) -> Unit {
  if self.is_repaint_boundary {
    match self.cached_layer_spec() {
      Some(spec) => live[spec.key] = spec
      None => ()
    }
  }
  for child in self.children {
    child.collect_live_retained_specs(live)
  }
}

///|
fn RenderNode::with_repaint_boundary_cache(self : RenderNode) -> RenderNode {
  let commands : Array[DrawCommand] = []
  let overlays : Array[DrawCommand] = []
  // Cache building inlines hoisted overlay children so the retained layer is
  // self-contained; only the root traversal defers them. Callers guarantee this
  // subtree has none, so `deferred` stays empty in practice.
  let deferred : Array[RenderNode] = []
  self.collect_uncached_frame_commands_with_overlays(
    Transform2D::identity(),
    commands,
    overlays,
    deferred,
  )
  RenderNode::drain_deferred_frame(deferred, commands, overlays)
  let (sample_opacity, sample_transform, prefix, suffix) = extract_boundary_samples(
    self.paint_commands,
    self.post_paint_commands,
  )
  let payload = normalize_nested_retained_specs(
    strip_boundary_sample_wrappers(commands, prefix, suffix),
  )
  {
    ..self,
    is_repaint_boundary: true,
    layer_cache_key: Some(self.repaint_boundary_cache_key()),
    cached_draw_commands: Some(payload),
    cached_overlay_draw_commands: Some(overlays),
    sample_opacity,
    sample_transform,
  }
}

///|
/// A retained command cache is replayed under its owner's accumulated
/// transform. Hoisted overlay children deliberately escape that transform, so
/// a subtree containing one cannot be cached as a self-contained command list.
fn RenderNode::contains_overlay_subtree(self : RenderNode) -> Bool {
  self.has_overlay_descendant
}

///|
fn RenderNode::cached_layer_spec(self : RenderNode) -> RetainedLayerSpec? {
  match self.layer_cache_key {
    Some(key) =>
      Some(
        RetainedLayerSpec::new(
          key~,
          frame=self.paint_bounds,
          content_revision=self.content_revision,
          sample_opacity=self.sample_opacity,
          sample_transform=self.sample_transform,
        ),
      )
    None => None
  }
}

///|
fn RenderNode::repaint_boundary_cache_key(self : RenderNode) -> String {
  "element=\{self.element_id.value()};x=\{self.frame.origin.x};y=\{self.frame.origin.y};w=\{self.frame.size.width};h=\{self.frame.size.height}"
}

///|
/// True when any hoisted overlay subtree under this node (including hoisted
/// children of descendants) covers `point`. Pointer dispatch and focus pickup
/// use this as a global prepass so a popup anywhere in the tree wins over
/// in-flow content painted underneath it.
fn RenderNode::subtree_overlay_contains_in_screen(
  self : RenderNode,
  point : Point,
  node_to_screen : Transform2D,
) -> Bool {
  if !self.has_overlay_descendant {
    return false
  }
  for child in self.children {
    let child_to_screen = if child.is_paint_layer {
      node_to_screen
    } else if child.is_overlay_child {
      runtime_overlay_to_screen(child.frame)
    } else {
      runtime_child_to_screen(node_to_screen, self.child_transform, child.frame)
    }
    if child.is_overlay_child &&
      runtime_screen_frame(child_to_screen, child.frame).contains(point) {
      return true
    }
    if child.subtree_overlay_contains_in_screen(point, child_to_screen) {
      return true
    }
  }
  false
}

///|
/// One-pass per-tree index for damage computation. Built once per frame per
/// previous/current tree in `compute_damage_region`, replacing the previous
/// up-to-two full DFS traversals per dirty id with O(1) lookups and O(depth)
/// parent-chain walks.
priv struct DamageIndexEntry {
  paint_bounds : Rect
  parent_id : Int32?
  is_repaint_boundary : Bool
  render_opacity : Double?
}

///|
priv struct DamageIndex {
  entries : Map[Int32, DamageIndexEntry]
}

///|
fn DamageIndex::build(root : RenderNode) -> DamageIndex {
  let entries : Map[Int32, DamageIndexEntry] = Map([])
  DamageIndex::build_node(root, None, Transform2D::identity(), entries)
  { entries, }
}

///|
fn DamageIndex::build_node(
  node : RenderNode,
  parent_id : Int32?,
  node_to_screen : Transform2D,
  entries : Map[Int32, DamageIndexEntry],
) -> Unit {
  let child_content_to_screen = runtime_transform_compose(
    node_to_screen,
    node.child_transform,
  )
  for child in node.children {
    let world = if child.is_paint_layer {
      node_to_screen
    } else if child.is_overlay_child {
      Transform2D::translation(dx=child.frame.origin.x, dy=child.frame.origin.y)
    } else {
      runtime_transform_compose(
        child_content_to_screen,
        Transform2D::translation(
          dx=child.frame.origin.x,
          dy=child.frame.origin.y,
        ),
      )
    }
    DamageIndex::build_node(
      child,
      Some(node.element_id.value()),
      world,
      entries,
    )
  }
  entries[node.element_id.value()] = {
    paint_bounds: runtime_transform_rect(node_to_screen, node.paint_bounds),
    parent_id,
    is_repaint_boundary: node.is_repaint_boundary,
    render_opacity: node.render_opacity,
  }
}

///|
/// Element ids whose on-screen placement changed between two frames.
///
/// `paint_bounds` is already screen space, so one comparison catches a node
/// that moved itself, was resized, or was carried along by an ancestor
/// transform (scroll offsets included) — the clean subtrees that layout work
/// moves without ever marking paint-dirty. Overlay fade opacity is compared
/// alongside it because a fade changes pixels without changing bounds,
/// including on the frame where it settles at 1.0.
///
/// Ids present on only one side are reported too: a render node can appear or
/// disappear without an element structure change (paint layers, retained
/// layers, viewport-culled blocks), and the side that still has bounds owns
/// the pixels to paint or to clear.
fn DamageIndex::placement_changes(
  self : DamageIndex,
  previous : DamageIndex,
) -> Array[ElementId] {
  let changed : Array[ElementId] = []
  for id, entry in self.entries {
    match previous.entries.get(id) {
      Some(before) =>
        if before.paint_bounds != entry.paint_bounds ||
          before.render_opacity != entry.render_opacity {
          changed.push(ElementId::new(id))
        }
      None => changed.push(ElementId::new(id))
    }
  }
  for id in previous.entries.keys() {
    if !self.entries.contains(id) {
      changed.push(ElementId::new(id))
    }
  }
  changed
}

///|
/// Nearest self-or-ancestor repaint-boundary `paint_bounds`, falling back to
/// the node's own bounds — same contract as the removed `find_damage_bounds`.
fn DamageIndex::damage_bounds(self : DamageIndex, id : ElementId) -> Rect? {
  match self.entries.get(id.value()) {
    Some(entry) => {
      if entry.is_repaint_boundary {
        return Some(entry.paint_bounds)
      }
      let mut cursor = entry.parent_id
      while cursor is Some(pid) {
        match self.entries.get(pid) {
          Some(parent) => {
            if parent.is_repaint_boundary {
              return Some(parent.paint_bounds)
            }
            cursor = parent.parent_id
          }
          // Unreachable while every entry except the root has a parent in
          // the map; fall back to the node's own bounds like the old DFS.
          None => return Some(entry.paint_bounds)
        }
      }
      Some(entry.paint_bounds)
    }
    None => None
  }
}

///|
fn RenderNode::find_render_node(
  self : RenderNode,
  id : ElementId,
) -> RenderNode? {
  if self.element_id == id {
    Some(self)
  } else {
    for child in self.children {
      match child.find_render_node(id) {
        Some(node) => return Some(node)
        None => ()
      }
    }
    None
  }
}

///|
fn ElementNode::render_focused_with_text_system(
  self : ElementNode,
  placed : PlacedNode,
  focused~ : ElementId?,
  environment~ : Environment = Environment::neutral(),
  text_system~ : TextSystem,
  now_ms~ : Double,
  overlay_enter~ : Array[OverlayEnterTransition] = [],
) -> RenderNode {
  self.render_with_environment(
    placed,
    focused,
    RenderEnvironment::from_environment(environment)
    .with_text_system(text_system)
    .with_now_ms(now_ms),
    overlay_enter~,
  )
}
