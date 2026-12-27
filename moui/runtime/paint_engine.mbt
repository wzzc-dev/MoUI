///|
using @core {optional_rect_union}

///|
fn ElementNode::render_with_environment(
  self : ElementNode,
  placed : PlacedNode,
  focused : ElementId?,
  environment : RenderEnvironment,
  overlay_enter~ : Array[OverlayEnterTransition] = [],
) -> RenderNode {
  let bounds = placed.frame
  // An in-flight enter transition changes the subtree's opacity and transform
  // every frame; the render cache is keyed on frame/focused only, so a
  // transitioning node must bypass it (read and write) or the first sampled
  // frame is served forever.
  let enter_transition = overlay_enter_transition_sample(
    overlay_enter,
    self.id,
    environment.now_ms,
    reduced_motion=environment.reduced_motion,
  )
  let enter_animating = enter_transition is Some(_)
  let focused_here = focused == Some(self.id)
  let cache_key : RenderCacheKey = {
    frame: bounds,
    focused: focused_here,
    environment_id: environment.environment_id,
    style: environment.style,
    font: environment.font,
    foreground: environment.foreground,
    corner_radius: environment.corner_radius,
    text_system_id: environment.text_system.id(),
    state_revision: self.control.state_revision,
    text_revision: self.control.text_revision,
    place_revision: self.layout_cache.place_revision,
  }
  let cache_key_matches = self.render_cache.cached_key == Some(cache_key)
  let cached_render_is_static = match self.render_cache.cached_render {
    Some(render) => !render.animating
    None => false
  }
  if !enter_animating &&
    cache_key_matches &&
    cached_render_is_static &&
    !self.has_dirty_paint() &&
    !self.has_dirty_layout() {
    match self.render_cache.cached_render {
      Some(render) => {
        self.render_cache.hit_count = self.render_cache.hit_count + 1
        return render
      }
      None => ()
    }
  }
  self.render_cache.miss_count = self.render_cache.miss_count + 1
  let children : Array[RenderNode] = []
  let commands : Array[DrawCommand] = []
  let post_commands : Array[DrawCommand] = []
  let overlay_commands : Array[DrawCommand] = []
  let cached_plan_is_static = match self.render_cache.cached_plan {
    Some(plan) => !plan.animating
    None => false
  }
  let plan = if !enter_animating &&
    cache_key_matches &&
    cached_plan_is_static &&
    !self.dirty.needs_paint {
    match self.render_cache.cached_plan {
      Some(plan) => plan
      None =>
        self.view_node.paint(
          self.paint_context(bounds, placed, focused_here, environment),
        )
    }
  } else {
    self.view_node.paint(
      self.paint_context(bounds, placed, focused_here, environment),
    )
  }
  commands.append(plan.commands)
  for layer in plan.child_layers {
    children.push(view_paint_layer_render_node(self.id, layer))
  }
  post_commands.append(plan.post_commands)
  overlay_commands.append(plan.overlay_commands)
  // Child hit regions come from the placed tree (frame ∩ accumulated clip);
  // hoisted overlay children escape ancestor clips entirely, so no paint-time
  // clip trimming is needed here.
  let child_environment_value = self.view_node.child_environment(
    environment.environment,
  )
  let child_environment_id = self.child_environment_identity(
    child_environment_value,
    environment.environment,
    environment.environment_id,
  )
  let child_environment = environment.with_child_context(
    child_environment_value,
    self.view_node.child_style(environment.style),
    child_environment_id,
  )
  for index, child in self.children {
    if index < placed.children.length() {
      let rendered = child.render_with_environment(
        placed.children[index],
        focused,
        child_environment,
        overlay_enter~,
      )
      let rendered = {
        ..rendered,
        is_overlay_child: placed.overlay_child_indices.contains(index),
      }
      children.push(rendered)
    }
  }
  self.dirty.needs_paint = false
  self.refresh_descendant_dirty_flags()
  // Every paint pass is a new sample; the structural revision advances only
  // when the retained payload a repaint boundary would cache actually
  // changes. `with_repaint_boundary_cache` recomputes the flattened payload
  // below and records the comparison; here the sample counter always moves.
  self.render_cache.sample_revision = self.render_cache.sample_revision + 1
  // Extract this node's own scope pairs before folding bounds: a sample
  // transform moves the node's own paint, so the paint bounds must fold
  // it or damage would under-cover the moved content.
  let (sample_opacity, sample_transform, _, _) = extract_boundary_samples(
    commands, post_commands,
  )
  let paint_bounds = render_node_paint_bounds_with_sample(
    Rect::new(x=0.0, y=0.0, width=bounds.size.width, height=bounds.size.height),
    placed.child_transform,
    commands,
    children,
    post_commands,
    overlay_commands,
    sample_transform,
  )
  // A subtree is animating if this node's own paint reported a mid-animation
  // sample or any rendered child did. Folded up so the runtime only needs to
  // check the root to keep redraws ticking.
  let child_animating = children.iter().any(child => child.animating)
  let animating = plan.animating || child_animating || enter_animating
  let render = {
    element_id: self.id,
    frame: bounds,
    child_transform: placed.child_transform,
    clips_children: placed.clips_children,
    children,
    is_overlay_child: false,
    is_paint_layer: false,
    paint_bounds,
    render_opacity: match enter_transition {
      Some((style, _)) =>
        if style.opacity < 1.0 {
          Some(style.opacity)
        } else {
          None
        }
      None => None
    },
    render_transition: match enter_transition {
      Some((style, _)) => Some(style)
      None => None
    },
    content_revision: self.render_cache.content_revision,
    sample_opacity,
    sample_transform,
    is_repaint_boundary: false,
    layer_cache_key: None,
    paint_commands: commands,
    post_paint_commands: post_commands,
    overlay_paint_commands: overlay_commands,
    cached_draw_commands: None,
    cached_overlay_draw_commands: None,
    animating,
    paint_animating: plan.animating || enter_animating,
    has_overlay_descendant: children
    .iter()
    .any(child => child.is_overlay_child || child.has_overlay_descendant),
  }
  let render = if plan.repaint_boundary {
    if render.contains_overlay_subtree() {
      { ..render, is_repaint_boundary: true, }
    } else {
      let cached = render.with_repaint_boundary_cache()
      // Structural revision: advance only when the flattened payload the
      // boundary caches actually changed. A paint-only sample (opacity via
      // the declaration delta, or a color-only change a view reports as
      // `animating`) leaves the payload byte-identical, so the revision —
      // and every renderer cache keyed on it — stays put.
      let payload_changed = match
        (
          self.render_cache.cached_payload,
          cached.cached_draw_commands,
          cached.cached_overlay_draw_commands,
        ) {
        (Some(previous), Some(current), Some(current_overlay)) =>
          previous.0 != current || previous.1 != current_overlay
        _ => true
      }
      if payload_changed {
        self.render_cache.content_revision = self.render_cache.content_revision +
          1
        self.render_cache.cached_payload = match
          (cached.cached_draw_commands, cached.cached_overlay_draw_commands) {
          (Some(current), Some(current_overlay)) =>
            Some((current.copy(), current_overlay.copy()))
          _ => None
        }
      }
      { ..cached, content_revision: self.render_cache.content_revision, }
    }
  } else {
    render
  }
  // A fading node must not persist into the cache: its opacity changes every
  // frame while its frame/key stays identical.
  if !enter_animating && !plan.animating {
    self.render_cache.cached_key = Some(cache_key)
    self.render_cache.cached_plan = Some(plan)
  } else {
    self.render_cache.cached_key = None
    self.render_cache.cached_plan = None
  }
  if !enter_animating && !animating {
    self.render_cache.cached_render = Some(render)
  } else {
    self.render_cache.cached_render = None
  }
  render
}

///|
fn ElementNode::paint_context(
  self : ElementNode,
  bounds : Rect,
  placed : PlacedNode,
  focused_here : Bool,
  environment : RenderEnvironment,
) -> @core.ViewPaintContext {
  let local_frame = Rect::new(
    x=0.0,
    y=0.0,
    width=bounds.size.width,
    height=bounds.size.height,
  )
  let child_frames : Array[Rect] = []
  for index, child in placed.children {
    let frame = if placed.overlay_child_indices.contains(index) {
      child.frame
    } else {
      runtime_transform_rect(placed.child_transform, child.frame)
    }
    child_frames.push(frame)
  }
  {
    frame: local_frame,
    child_frames,
    focused: focused_here,
    state: self.control.view_context(focused_here),
    text_control: self.control.text_context(),
    environment: render_environment_to_view_environment(environment),
    style: environment.style,
    text_system: environment.text_system,
    now_ms: environment.now_ms,
  }
}

///|
fn view_paint_layer_render_node(
  element_id : ElementId,
  layer : @core.ViewPaintLayer,
) -> RenderNode {
  // Paint-layer commands already use the owning view's coordinates, unlike
  // ordinary child nodes. Seed bounds in that same space so an inset block's
  // retained frame moves with its content. A zero-origin seed pins the bounds
  // while the block crosses zero, reusing pixels at the wrong local offset.
  let paint_bounds = render_node_paint_bounds(
    layer.frame,
    Transform2D::identity(),
    layer.commands,
    [],
    [],
    layer.overlay_commands,
  )
  {
    element_id,
    frame: layer.frame,
    child_transform: Transform2D::identity(),
    clips_children: false,
    children: [],
    is_overlay_child: false,
    is_paint_layer: true,
    paint_bounds,
    render_opacity: None,
    render_transition: None,
    content_revision: layer.content_revision,
    sample_opacity: 1.0,
    sample_transform: Transform2D::identity(),
    is_repaint_boundary: true,
    // An empty cache key opts the layer out of the retained-layer cache: its
    // commands are painted fresh every frame (e.g. a viewport-culled block
    // whose raster would depend on scroll position). Everything else retains
    // under its key.
    layer_cache_key: if layer.cache_key == "" {
      None
    } else {
      Some(layer.cache_key)
    },
    paint_commands: layer.commands,
    post_paint_commands: [],
    overlay_paint_commands: layer.overlay_commands,
    cached_draw_commands: Some(layer.commands),
    cached_overlay_draw_commands: Some(layer.overlay_commands),
    animating: false,
    paint_animating: false,
    has_overlay_descendant: false,
  }
}

///|
fn render_node_paint_bounds(
  frame : Rect,
  child_transform : Transform2D,
  commands : Array[DrawCommand],
  children : Array[RenderNode],
  post_commands : Array[DrawCommand],
  overlay_commands : Array[DrawCommand],
) -> Rect {
  render_node_paint_bounds_with_sample(
    frame,
    child_transform,
    commands,
    children,
    post_commands,
    overlay_commands,
    Transform2D::identity(),
  )
}

///|
/// Paint bounds folded through the node's own sample transform (identity
/// for static nodes). The transform applies in the node's local
/// coordinates around the local origin, matching how `PushTransform`
/// composes with the node's own commands at draw time.
fn render_node_paint_bounds_with_sample(
  frame : Rect,
  child_transform : Transform2D,
  commands : Array[DrawCommand],
  children : Array[RenderNode],
  post_commands : Array[DrawCommand],
  overlay_commands : Array[DrawCommand],
  sample_transform : Transform2D,
) -> Rect {
  let mut bounds : Rect? = Some(frame)
  for command in commands {
    bounds = optional_rect_union(bounds, command.bounds())
  }
  for child in children {
    if child.is_paint_layer {
      bounds = optional_rect_union(bounds, Some(child.paint_bounds))
    } else if !child.is_overlay_child {
      let child_space = runtime_transform_compose(
        child_transform,
        Transform2D::translation(
          dx=child.frame.origin.x,
          dy=child.frame.origin.y,
        ),
      )
      bounds = optional_rect_union(
        bounds,
        Some(runtime_transform_rect(child_space, child.paint_bounds)),
      )
    }
  }
  for command in post_commands {
    bounds = optional_rect_union(bounds, command.bounds())
  }
  for command in overlay_commands {
    bounds = optional_rect_union(bounds, command.bounds())
  }
  // The sample transform wraps this node's own paint (commands, children,
  // post commands) in local coordinates, so the union must be folded
  // through it — replacing the untransformed union, which would re-admit
  // the pre-transform edges and under-cover the moved content.
  if !runtime_transform_is_identity(sample_transform) {
    bounds = match bounds {
      Some(rect) => Some(runtime_transform_rect(sample_transform, rect))
      None => None
    }
  }
  match bounds {
    Some(rect) => rect
    None => frame
  }
}

///|
/// Sample an active overlay enter transition for `element_id`. Returns the
/// style and normalized progress while the transition is in flight, or `None`
/// once it has settled (and immediately under reduced motion).
fn overlay_enter_transition_sample(
  overlay_enter : Array[OverlayEnterTransition],
  element_id : ElementId,
  now_ms : Double,
  reduced_motion~ : Bool,
) -> (TransitionStyle, Double)? {
  for entry in overlay_enter {
    if entry.element_id == element_id {
      if reduced_motion {
        return None
      }
      let elapsed = now_ms - entry.started_ms
      if elapsed < 0.0 {
        return None
      }
      let sample = entry.spec.sample_elapsed(elapsed, reduced_motion~)
      if sample.progress >= 1.0 {
        return None
      }
      return Some((sample.style, sample.progress))
    }
  }
  None
}
