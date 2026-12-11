///|
pub fn[Msg] padding_layout(
  child~ : @core.View[Msg],
  insets~ : @core.Insets,
  kind~ : String = "Padding",
  key~ : String? = None,
) -> @core.View[Msg] {
  @core.View::from_node(PaddingLayout::{ insets, kind, key, }, children=_node => {
    [child]
  })
}

///|
priv struct PaddingLayout {
  insets : @core.Insets
  kind : String
  key : String?
}

///|
impl @core.ViewNode for PaddingLayout with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl @core.ViewNode for PaddingLayout with fn child_constraints(
  self,
  constraints,
) {
  constraints.deflate(self.insets)
}

///|
impl @core.ViewNode for PaddingLayout with fn layout(self, ctx) {
  // Padding is authored as leading/trailing, so under RTL the child starts at
  // the trailing inset. The available extent is unchanged either way.
  let insets = self.insets.mirrored(ctx.environment.layout_direction)
  let child_size = first_child_size(ctx.child_sizes)
  let size = ctx.constraints.constrain(child_size.inflate(insets))
  // Clamp the child frame to the deflated available area so a greedy child
  // (e.g. web_view reporting max constraints) cannot overflow this node's
  // own frame in the place pass.
  let available = ctx.constraints.deflate(insets)
  @core.ViewLayoutResult::new(size~, child_frames=[
    @core.Rect::new(
      x=insets.left,
      y=insets.top,
      width=@common.view_min_double(
        @common.view_max_double(0.0, available.max.width),
        child_size.width,
      ),
      height=@common.view_min_double(
        @common.view_max_double(0.0, available.max.height),
        child_size.height,
      ),
    ),
  ])
}

///|
impl @core.ViewNode for PaddingLayout with fn semantics(_self) {
  @core.ViewSemanticsInfo::transparent()
}

///|
pub fn[Msg] frame_layout(
  child~ : @core.View[Msg],
  width~ : Double?,
  height~ : Double?,
  min_width~ : Double?,
  min_height~ : Double?,
  max_width~ : Double?,
  max_height~ : Double?,
  kind~ : String = "Frame",
  key~ : String? = None,
) -> @core.View[Msg] {
  @core.View::from_node(
    FrameLayout::{
      width,
      height,
      min_width,
      min_height,
      max_width,
      max_height,
      kind,
      key,
    },
    children=_node => [child],
  )
}

///|
priv struct FrameLayout {
  width : Double?
  height : Double?
  min_width : Double?
  min_height : Double?
  max_width : Double?
  max_height : Double?
  kind : String
  key : String?
}

///|
impl @core.ViewNode for FrameLayout with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl @core.ViewNode for FrameLayout with fn child_constraints(self, constraints) {
  frame_constraints_for_measure(
    constraints,
    width=self.width,
    height=self.height,
  )
}

///|
impl @core.ViewNode for FrameLayout with fn layout(self, ctx) {
  let size = ctx.constraints.constrain(
    resolve_frame_size(
      first_child_size(ctx.child_sizes),
      width=self.width,
      height=self.height,
      min_width=self.min_width,
      min_height=self.min_height,
      max_width=self.max_width,
      max_height=self.max_height,
    ),
  )
  @core.ViewLayoutResult::new(size~, child_frames=[
    @core.Rect::new(x=0.0, y=0.0, width=size.width, height=size.height),
  ])
}

///|
impl @core.ViewNode for FrameLayout with fn semantics(_self) {
  @core.ViewSemanticsInfo::transparent()
}

///|
pub fn[Msg] container_box(
  child~ : @core.View[Msg]? = None,
  size~ : @core.Size? = None,
  background~ : @core.Brush? = None,
  border~ : @core.BorderStyle? = None,
  corner_radius~ : Double = 0.0,
  shadow~ : @core.ShadowStyle? = None,
  ambient~ : @style.ContainerVariant? = None,
  fill~ : Bool = false,
  kind~ : String = "Container",
  key~ : String? = None,
) -> @core.View[Msg] {
  @core.View::from_node(
    ContainerBox::{
      size,
      background,
      border,
      corner_radius,
      shadow,
      ambient,
      fill,
      kind,
      key,
    },
    children=_node => {
      match child {
        Some(value) => [value]
        None => []
      }
    },
  )
}

///|
priv struct ContainerBox {
  size : @core.Size?
  background : @core.Brush?
  border : @core.BorderStyle?
  corner_radius : Double
  shadow : @core.ShadowStyle?
  ambient : @style.ContainerVariant?
  fill : Bool
  kind : String
  key : String?
}

///|
impl @core.ViewNode for ContainerBox with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl @core.ViewNode for ContainerBox with fn layout(self, ctx) {
  let measured = match self.size {
    Some(value) => value
    None => first_child_size(ctx.child_sizes)
  }
  let measured = ctx.constraints.constrain(measured)
  // `fill` hands the child the box's own placed rect instead of centring it.
  // A container that pins or inherits an extent would otherwise place a
  // narrower child half a leftover inside itself — content inset mid-box
  // rather than on the padding line. The rect is the box's measured extent,
  // which on a hugging axis equals the child's, so fill only moves content
  // where the parent already settled the size. `child_frames_tight` makes the
  // child re-measure into that rect, so its own children wrap to it (ADR 0035).
  let frames = if ctx.child_sizes.length() > 0 {
    let child_size = ctx.child_sizes[0]
    if self.fill {
      [
        @core.Rect::new(
          x=0.0,
          y=0.0,
          width=measured.width,
          height=measured.height,
        ),
      ]
    } else {
      let x = @common.view_max_double(
        0.0,
        (measured.width - child_size.width) / 2.0,
      )
      let y = @common.view_max_double(
        0.0,
        (measured.height - child_size.height) / 2.0,
      )
      [
        @core.Rect::new(
          x~,
          y~,
          width=child_size.width,
          height=child_size.height,
        ),
      ]
    }
  } else {
    []
  }
  @core.ViewLayoutResult::new(
    size=measured,
    child_frames=frames,
    child_frames_tight=self.fill,
  )
}

///|
impl @core.ViewNode for ContainerBox with fn paint(self, ctx) {
  // Ambient containers defer surface chrome to paint time: the brush, border,
  // radius and shadow resolve against `ctx.environment.theme`, matching the
  // button/text contract so a `.theme()` subtree is honored without the
  // caller rebuilding the view tree. Explicitly pinned values always win.
  let (background, border, corner_radius, shadow) = match self.ambient {
    Some(variant) => {
      let style = variant.style(ctx.environment.theme)
      (
        match self.background {
          Some(value) => Some(value)
          None => Some(style.brush)
        },
        match self.border {
          Some(value) => Some(value)
          None => style.border
        },
        if self.corner_radius > 0.0 {
          self.corner_radius
        } else {
          style.radius
        },
        match self.shadow {
          Some(value) => Some(value)
          None => style.shadow
        },
      )
    }
    None => (self.background, self.border, self.corner_radius, self.shadow)
  }
  container_paint(
    ctx.frame,
    background~,
    border~,
    corner_radius~,
    shadow~,
    scheme=ctx.environment.color_scheme(),
  )
}

///|
impl @core.ViewNode for ContainerBox with fn semantics(_self) {
  @core.ViewSemanticsInfo::transparent()
}

///|
pub fn[Msg] grid_layout(
  children~ : Array[@core.View[Msg]],
  columns~ : Int32 = 1,
  row_spacing~ : Double = 0.0,
  column_spacing~ : Double = 0.0,
  kind~ : String = "Grid",
  key~ : String? = None,
) -> @core.View[Msg] {
  @core.View::from_node(
    GridLayout::{ columns, row_spacing, column_spacing, kind, key, },
    children=_node => children,
  )
}

///|
priv struct GridLayout {
  columns : Int32
  row_spacing : Double
  column_spacing : Double
  kind : String
  key : String?
}

///|
impl @core.ViewNode for GridLayout with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl @core.ViewNode for GridLayout with fn layout(self, ctx) {
  let columns = @common.view_max_int(1, self.columns)
  let count = ctx.child_sizes.length()
  let rows = grid_row_count(count, columns)
  let mut cell_width = 0.0
  for size in ctx.child_sizes {
    cell_width = @common.view_max_double(cell_width, size.width)
  }
  let row_heights : Array[Double] = []
  let mut measured_height = 0.0
  for row_index in 0..<rows {
    let start = row_index * columns
    let end = if start + columns < count { start + columns } else { count }
    let mut row_height = 0.0
    for item_index in start..<end {
      row_height = @common.view_max_double(
        row_height,
        ctx.child_sizes[item_index].height,
      )
    }
    row_heights.push(row_height)
    measured_height = measured_height + row_height
    if row_index + 1 < rows {
      measured_height = measured_height + self.row_spacing
    }
  }
  let measured = ctx.constraints.constrain(
    @core.Size::new(
      width=cell_width * columns.to_double() +
        self.column_spacing * @common.view_max_int(0, columns - 1).to_double(),
      height=measured_height,
    ),
  )
  let container = @core.Rect::new(
    x=0.0,
    y=0.0,
    width=measured.width,
    height=measured.height,
  )
  let direction = ctx.environment.layout_direction
  let frames : Array[@core.Rect] = []
  let mut row_origin = 0.0
  for row_index in 0..<rows {
    let start = row_index * columns
    let end = if start + columns < count { start + columns } else { count }
    for item_index in start..<end {
      let column = item_index - start
      let child_size = ctx.child_sizes[item_index]
      frames.push(
        @core.Rect::new(
          x=container.mirrored_x(
            x=column.to_double() * (cell_width + self.column_spacing),
            width=cell_width,
            direction~,
          ),
          y=row_origin,
          width=cell_width,
          height=child_size.height,
        ),
      )
    }
    row_origin = row_origin + row_heights[row_index] + self.row_spacing
  }
  @core.ViewLayoutResult::new(size=measured, child_frames=frames)
}

///|
impl @core.ViewNode for GridLayout with fn semantics(_self) {
  @core.ViewSemanticsInfo::transparent()
}

///|
pub fn[Msg] list_layout(
  children~ : Array[@core.View[Msg]],
  spacing~ : Double = 0.0,
  kind~ : String = "List",
  key~ : String? = None,
) -> @core.View[Msg] {
  let child_views : (ListLayout) -> Array[@core.View[Msg]] = _node => {
    let captured_children = children
    captured_children
  }
  @core.View::from_node(
    ListLayout::{ spacing, kind, key, },
    children=child_views,
  )
}

///|
priv struct ListLayout {
  spacing : Double
  kind : String
  key : String?
}

///|
impl @core.ViewNode for ListLayout with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl @core.ViewNode for ListLayout with fn layout(self, ctx) {
  let mut width = 0.0
  let mut height = 0.0
  let frames : Array[@core.Rect] = []
  for index, size in ctx.child_sizes {
    if index > 0 {
      height = height + self.spacing
    }
    frames.push(
      @core.Rect::new(x=0.0, y=height, width=size.width, height=size.height),
    )
    width = @common.view_max_double(width, size.width)
    height = height + size.height
  }
  @core.ViewLayoutResult::new(
    size=ctx.constraints.constrain(@core.Size::new(width~, height~)),
    child_frames=frames,
  )
}

///|
impl @core.ViewNode for ListLayout with fn semantics(_self) {
  @core.ViewSemanticsInfo::transparent()
}

///|
fn first_child_size(sizes : Array[@core.Size]) -> @core.Size {
  match sizes {
    [size, ..] => size
    [] => @core.Size::new(width=0.0, height=0.0)
  }
}

///|
fn frame_constraints_for_measure(
  constraints : @core.Constraints,
  width~ : Double?,
  height~ : Double?,
) -> @core.Constraints {
  match (width, height) {
    (Some(width), Some(height)) => constraints.tighten(width~, height~).loosen()
    (Some(width), None) => constraints.tighten(width~).loosen()
    (None, Some(height)) => constraints.tighten(height~).loosen()
    (None, None) => constraints.loosen()
  }
}

///|
fn resolve_frame_size(
  child : @core.Size,
  width~ : Double?,
  height~ : Double?,
  min_width~ : Double?,
  min_height~ : Double?,
  max_width~ : Double?,
  max_height~ : Double?,
) -> @core.Size {
  let width = width.unwrap_or(child.width)
  let height = height.unwrap_or(child.height)
  let min_width = min_width.unwrap_or(0.0)
  let min_height = min_height.unwrap_or(0.0)
  let max_width = max_width.unwrap_or(width)
  let max_height = max_height.unwrap_or(height)
  @core.Size::new(width~, height~).clamp({
    min: @core.Size::new(width=min_width, height=min_height),
    max: @core.Size::new(
      width=@common.view_max_double(min_width, max_width),
      height=@common.view_max_double(min_height, max_height),
    ),
  })
}

///|
fn container_paint(
  frame : @core.Rect,
  background~ : @core.Brush?,
  border~ : @core.BorderStyle?,
  corner_radius~ : Double,
  shadow~ : @core.ShadowStyle?,
  scheme~ : @core.ColorScheme,
) -> @core.ViewPaintPlan {
  let commands : Array[@core.DrawCommand] = []
  let rounded = @core.RoundedRect::new(rect=frame, radius=corner_radius)
  @common.emit_elevation_shadow(commands, rounded, shadow, scheme)
  match background {
    Some(brush) => commands.push(FillRoundedRectBrush(rounded, brush))
    None => ()
  }
  match border {
    Some(style) =>
      if style.width > 0.0 {
        commands.push(StrokeRoundedRectBrush(rounded, style.brush, style.width))
      }
    None => ()
  }
  @core.ViewPaintPlan::commands(commands)
}

///|
fn grid_row_count(count : Int32, columns : Int32) -> Int32 {
  if count == 0 {
    0
  } else {
    (count + columns - 1) / columns
  }
}
