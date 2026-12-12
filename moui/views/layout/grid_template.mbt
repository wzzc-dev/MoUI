///|
/// A typed responsive grid track.
///
/// `Fixed` is an absolute point width. `Fr` distributes the remaining bounded
/// width by weight, so `[Fixed(160.0), Fr(1.0), Fr(2.0)]` gives the two
/// fractional tracks one third and two thirds of the width left after the
/// fixed track and the gaps. Non-positive fixed widths and weights contribute
/// nothing.
pub enum GridTrack {
  Fixed(Double)
  Fr(Double)
}

///|
pub fn GridTrack::fixed(width : Double) -> GridTrack {
  Fixed(width)
}

///|
pub fn GridTrack::fr(weight : Double) -> GridTrack {
  Fr(weight)
}

///|
/// Immutable grid template: the column tracks and the row/column gaps.
///
/// Rows are always auto-sized from their contents and item constraints. A
/// template with no columns behaves like one `Fr(1.0)` track.
pub struct GridTemplate {
  columns : Array[GridTrack]
  column_gap : Double
  row_gap : Double
}

///|
pub fn GridTemplate::new(
  columns~ : Array[GridTrack],
  column_gap~ : Double = 0.0,
  row_gap~ : Double = 0.0,
) -> GridTemplate {
  { columns, column_gap, row_gap, }
}

///|
/// Per-child grid placement and size constraints.
///
/// Items auto-place row-major in child order. A spanning item occupies the
/// first free rectangle that fits it; it never overlaps an earlier item.
/// `min_*`/`max_*` clamp the final frame inside the occupied track area, so a
/// minimum larger than the area intentionally overflows and a maximum smaller
/// than the area leaves the remaining space empty.
pub struct GridItem {
  column_span : Int32
  row_span : Int32
  min_width : Double?
  max_width : Double?
  min_height : Double?
  max_height : Double?
}

///|
pub fn GridItem::new(
  column_span~ : Int32 = 1,
  row_span~ : Int32 = 1,
  min_width~ : Double? = None,
  max_width~ : Double? = None,
  min_height~ : Double? = None,
  max_height~ : Double? = None,
) -> GridItem {
  {
    column_span,
    row_span,
    min_width,
    max_width,
    min_height,
    max_height,
  }
}

///|
/// Builds a responsive grid from a typed template and optional per-child
/// placement specs.
///
/// The legacy `grid` / `grid_layout` constructors keep their content-sized
/// fixed-column behavior. This constructor is additive: `items` is padded to
/// the child count with default 1x1 items, and extra specs are ignored.
pub fn[Msg] grid_template(
  children~ : Array[@core.View[Msg]],
  template~ : GridTemplate,
  items~ : Array[GridItem] = [],
  kind~ : String = "Grid",
  key~ : String? = None,
) -> @core.View[Msg] {
  let normalized_template = grid_normalize_template(template)
  let normalized_items = grid_normalize_items(items, children.length())
  @core.View::from_node(
    GridTemplateLayout::{
      template: normalized_template,
      items: normalized_items,
      kind,
      key,
    },
    children=_node => children,
  )
}

///|
priv struct GridTemplateLayout {
  template : GridTemplate
  items : Array[GridItem]
  kind : String
  key : String?
}

///|
impl @core.ViewNode for GridTemplateLayout with fn identity(self) {
  @core.ViewIdentity::new(kind=self.kind, key=self.key)
}

///|
impl @core.ViewNode for GridTemplateLayout with fn child_constraints(
  self,
  constraints,
) {
  // Every child receives one shared measure bound. The runtime protocol has no
  // per-child constraint hook, so use the widest column track rather than the
  // whole grid: fixed-column children then wrap near their own column instead
  // of at the full row width.
  let widths = grid_column_widths(
    self.template,
    grid_bounded_width(constraints),
    [],
    [],
  )
  let mut max_width = 0.0
  for width in widths {
    max_width = max_double(max_width, width)
  }
  if max_width > 0.0 {
    constraints.tighten(width=max_width).loosen()
  } else {
    constraints.loosen()
  }
}

///|
impl @core.ViewNode for GridTemplateLayout with fn layout(self, ctx) {
  let count = ctx.child_sizes.length()
  if count == 0 {
    return @core.ViewLayoutResult::new(
      size=ctx.constraints.constrain(@core.Size::new(width=0.0, height=0.0)),
    )
  }
  let columns = grid_normalized_columns(self.template)
  let column_gap = max_double(0.0, self.template.column_gap)
  let row_gap = max_double(0.0, self.template.row_gap)
  let placements = grid_place_items(count, columns.length(), self.items)
  let row_count = grid_row_count_from_placements(placements)
  let column_widths = grid_column_widths(
    self.template,
    grid_bounded_width(ctx.constraints),
    ctx.child_sizes,
    placements,
    items=self.items,
  )
  let row_heights = grid_row_heights(
    placements,
    ctx.child_sizes,
    self.items,
    row_count,
    row_gap,
  )
  let column_origins = grid_track_origins(column_widths, column_gap)
  let row_origins = grid_track_origins(row_heights, row_gap)
  let total_width = grid_tracks_extent(column_widths, column_gap)
  let total_height = grid_tracks_extent(row_heights, row_gap)
  let size = ctx.constraints.constrain(
    @core.Size::new(width=total_width, height=total_height),
  )
  let container = @core.Rect::new(
    x=0.0,
    y=0.0,
    width=size.width,
    height=size.height,
  )
  let direction = ctx.environment.layout_direction
  let frames : Array[@core.Rect] = []
  for placement in placements {
    let spec = grid_item_at(self.items, placement.item)
    let span_width = grid_span_extent(
      column_widths, placement.column, placement.column_span, column_gap,
    )
    let span_height = grid_span_extent(
      row_heights, placement.row, placement.row_span, row_gap,
    )
    let frame_width = grid_clamp_extent(
      span_width, spec.min_width, spec.max_width,
    )
    let frame_height = grid_clamp_extent(
      span_height, spec.min_height, spec.max_height,
    )
    let x = container.mirrored_x(
      x=column_origins[placement.column],
      width=frame_width,
      direction~,
    )
    frames.push(
      @core.Rect::new(
        x~,
        y=row_origins[placement.row],
        width=frame_width,
        height=frame_height,
      ),
    )
  }
  @core.ViewLayoutResult::new(
    size~,
    child_frames=frames,
    child_frames_tight=true,
  )
}

///|
impl @core.ViewNode for GridTemplateLayout with fn semantics(_self) {
  @core.ViewSemanticsInfo::transparent()
}

///|
priv struct GridPlacement {
  item : Int32
  row : Int32
  column : Int32
  row_span : Int32
  column_span : Int32
}

///|
fn grid_normalize_template(template : GridTemplate) -> GridTemplate {
  let columns : Array[GridTrack] = []
  for track in template.columns {
    match track {
      Fixed(width) => columns.push(GridTrack::Fixed(max_double(0.0, width)))
      Fr(weight) => columns.push(GridTrack::Fr(max_double(0.0, weight)))
    }
  }
  if columns.is_empty() {
    columns.push(GridTrack::Fr(1.0))
  }
  {
    columns,
    column_gap: max_double(0.0, template.column_gap),
    row_gap: max_double(0.0, template.row_gap),
  }
}

///|
fn grid_normalize_items(
  items : Array[GridItem],
  count : Int32,
) -> Array[GridItem] {
  let normalized : Array[GridItem] = []
  for index in 0..<count {
    let item = match items.get(index) {
      Some(value) => value
      None => GridItem::new()
    }
    normalized.push(grid_normalize_item(item))
  }
  normalized
}

///|
fn grid_normalize_item(item : GridItem) -> GridItem {
  let min_width = item.min_width.map(value => max_double(0.0, value))
  let max_width = item.max_width.map(value => max_double(0.0, value))
  let min_height = item.min_height.map(value => max_double(0.0, value))
  let max_height = item.max_height.map(value => max_double(0.0, value))
  {
    column_span: max_int(1, item.column_span),
    row_span: max_int(1, item.row_span),
    min_width,
    max_width: grid_normalize_max(min_width, max_width),
    min_height,
    max_height: grid_normalize_max(min_height, max_height),
  }
}

///|
fn grid_normalize_max(
  minimum : Double?,
  maximum : Double?,
) -> Double? {
  match (minimum, maximum) {
    (Some(minimum), Some(maximum)) => Some(max_double(minimum, maximum))
    _ => maximum
  }
}

///|
fn grid_normalized_columns(template : GridTemplate) -> Array[GridTrack] {
  if template.columns.is_empty() {
    [GridTrack::Fr(1.0)]
  } else {
    template.columns
  }
}

///|
fn grid_bounded_width(constraints : @core.Constraints) -> Double? {
  let max_width = constraints.max.width
  if max_width >= 1.0e9 {
    None
  } else {
    Some(max_double(0.0, max_width))
  }
}

///|
fn grid_column_widths(
  template : GridTemplate,
  available : Double?,
  sizes : Array[@core.Size],
  placements : Array[GridPlacement],
  items~ : Array[GridItem] = [],
) -> Array[Double] {
  let columns = grid_normalized_columns(template)
  let gap = max_double(0.0, template.column_gap)
  let widths : Array[Double] = []
  for track in columns {
    match track {
      Fixed(width) => widths.push(max_double(0.0, width))
      Fr(_) => widths.push(0.0)
    }
  }
  match available {
    Some(available_width) => {
      let mut fixed_total = 0.0
      let mut fr_total = 0.0
      for track in columns {
        match track {
          Fixed(width) => fixed_total += max_double(0.0, width)
          Fr(weight) => fr_total += max_double(0.0, weight)
        }
      }
      let gap_total = gap * max_int(0, columns.length() - 1).to_double()
      let free = max_double(0.0, available_width - fixed_total - gap_total)
      if fr_total > 0.0 && free > 0.0 {
        for index, track in columns {
          match track {
            Fr(weight) => {
              widths[index] = free *
                max_double(0.0, weight) /
                fr_total
            }
            Fixed(_) => ()
          }
        }
      }
    }
    None => {
      grid_intrinsic_fr_widths(widths, columns, sizes, placements, gap, items~)
    }
  }
  widths
}

///|
/// Intrinsic measurements have no bounded width to divide, so `Fr` tracks fall
/// back to the largest content contribution that covers them. This keeps an
/// intrinsically measured grid content-sized instead of returning `1e9`.
fn grid_intrinsic_fr_widths(
  widths : Array[Double],
  columns : Array[GridTrack],
  sizes : Array[@core.Size],
  placements : Array[GridPlacement],
  gap : Double,
  items~ : Array[GridItem],
) -> Unit {
  for placement in placements {
    if placement.item < sizes.length() {
      let spec = grid_item_at(items, placement.item)
      let content_width = grid_clamp_extent(
        sizes[placement.item].width,
        spec.min_width,
        spec.max_width,
      )
      let mut fixed_covered = 0.0
      let mut fr_weight = 0.0
      for column_index in placement.column..<(
            placement.column + placement.column_span
          ) {
        match columns[column_index] {
          Fixed(width) => fixed_covered += max_double(0.0, width)
          Fr(weight) => fr_weight += max_double(0.0, weight)
        }
      }
      if fr_weight > 0.0 {
        let internal_gaps = gap *
          max_int(0, placement.column_span - 1).to_double()
        let remaining = max_double(
          0.0, content_width - fixed_covered - internal_gaps,
        )
        for column_index in placement.column..<(
              placement.column + placement.column_span
            ) {
          match columns[column_index] {
            Fr(weight) => {
              let share = remaining *
                max_double(0.0, weight) /
                fr_weight
              widths[column_index] = max_double(widths[column_index], share)
            }
            Fixed(_) => ()
          }
        }
      }
    }
  }
}

///|
fn grid_place_items(
  count : Int32,
  column_count : Int32,
  items : Array[GridItem],
) -> Array[GridPlacement] {
  let placements : Array[GridPlacement] = []
  if count == 0 || column_count == 0 {
    return placements
  }
  let occupancy : Array[Array[Bool]] = []
  let mut cursor_row = 0
  let mut cursor_column = 0
  for item_index in 0..<count {
    let spec = grid_item_at(items, item_index)
    let column_span = min_int(column_count, max_int(1, spec.column_span))
    let row_span = max_int(1, spec.row_span)
    let mut row = cursor_row
    let mut column = cursor_column
    let mut placed = false
    while !placed {
      if column + column_span > column_count {
        row += 1
        column = 0
      }
      grid_ensure_grid_rows(occupancy, column_count, row + row_span)
      if grid_area_is_free(occupancy, row, column, row_span, column_span) {
        grid_occupy_area(occupancy, row, column, row_span, column_span)
        placements.push({
          item: item_index,
          row,
          column,
          row_span,
          column_span,
        })
        placed = true
        let next_column = column + column_span
        if next_column >= column_count {
          cursor_row = row + 1
          cursor_column = 0
        } else {
          cursor_row = row
          cursor_column = next_column
        }
      } else {
        column += 1
      }
    }
  }
  placements
}

///|
fn grid_ensure_grid_rows(
  occupancy : Array[Array[Bool]],
  column_count : Int32,
  rows : Int32,
) -> Unit {
  while occupancy.length() < rows {
    let row : Array[Bool] = []
    for _ in 0..<column_count {
      row.push(false)
    }
    occupancy.push(row)
  }
}

///|
fn grid_area_is_free(
  occupancy : Array[Array[Bool]],
  row : Int32,
  column : Int32,
  row_span : Int32,
  column_span : Int32,
) -> Bool {
  let mut free = true
  for row_offset in 0..<row_span {
    for column_offset in 0..<column_span {
      if occupancy[row + row_offset][column + column_offset] {
        free = false
      }
    }
  }
  free
}

///|
fn grid_occupy_area(
  occupancy : Array[Array[Bool]],
  row : Int32,
  column : Int32,
  row_span : Int32,
  column_span : Int32,
) -> Unit {
  for row_offset in 0..<row_span {
    for column_offset in 0..<column_span {
      occupancy[row + row_offset][column + column_offset] = true
    }
  }
}

///|
fn grid_row_count_from_placements(
  placements : Array[GridPlacement],
) -> Int32 {
  let mut rows = 0
  for placement in placements {
    let end = placement.row + placement.row_span
    if end > rows {
      rows = end
    }
  }
  rows
}

///|
fn grid_row_heights(
  placements : Array[GridPlacement],
  sizes : Array[@core.Size],
  items : Array[GridItem],
  row_count : Int32,
  row_gap : Double,
) -> Array[Double] {
  let heights : Array[Double] = []
  for _ in 0..<row_count {
    heights.push(0.0)
  }
  for placement in placements {
    if placement.row_span == 1 && placement.row < row_count {
      let spec = grid_item_at(items, placement.item)
      let target = grid_item_target_height(
        spec, grid_child_height(sizes, placement.item),
      )
      heights[placement.row] = max_double(heights[placement.row], target)
    }
  }
  let mut max_span = 1
  for placement in placements {
    max_span = max_int(max_span, placement.row_span)
  }
  // Grow shorter spans first so a later larger span distributes only its real
  // remaining deficit across the rows it covers.
  for span_size in 2..<=max_span {
    for placement in placements {
      if placement.row_span == span_size {
        let spec = grid_item_at(items, placement.item)
        let internal_gaps = row_gap *
          max_int(0, placement.row_span - 1).to_double()
        let target = grid_item_target_height(
          spec, grid_child_height(sizes, placement.item),
        ) + internal_gaps
        let mut current = internal_gaps
        for row_index in placement.row..<(
              placement.row + placement.row_span
            ) {
          current += heights[row_index]
        }
        if target > current {
          let deficit = target - current
          let share = deficit / placement.row_span.to_double()
          let mut assigned = 0.0
          for row_index in placement.row..<(
                placement.row + placement.row_span - 1
              ) {
            heights[row_index] += share
            assigned += share
          }
          let last = placement.row + placement.row_span - 1
          heights[last] += deficit - assigned
        }
      }
    }
  }
  heights
}

///|
fn grid_child_height(sizes : Array[@core.Size], index : Int32) -> Double {
  if index < sizes.length() {
    sizes[index].height
  } else {
    0.0
  }
}

///|
fn grid_item_target_height(
  spec : GridItem,
  content_height : Double,
) -> Double {
  grid_clamp_extent(content_height, spec.min_height, spec.max_height)
}

///|
fn grid_clamp_extent(
  value : Double,
  minimum : Double?,
  maximum : Double?,
) -> Double {
  let lower = max_double(0.0, minimum.unwrap_or(0.0))
  let upper = max_double(lower, maximum.unwrap_or(1.0e9))
  min_double(max_double(value, lower), upper)
}

///|
fn grid_track_origins(
  tracks : Array[Double],
  gap : Double,
) -> Array[Double] {
  let origins : Array[Double] = []
  let mut offset = 0.0
  for index, track in tracks {
    origins.push(offset)
    offset = offset + track
    if index + 1 < tracks.length() {
      offset = offset + gap
    }
  }
  origins
}

///|
fn grid_span_extent(
  tracks : Array[Double],
  start : Int32,
  span : Int32,
  gap : Double,
) -> Double {
  let span = max_int(1, span)
  let mut extent = 0.0
  for index in start..<(start + span) {
    if index < tracks.length() {
      extent += tracks[index]
    }
    if index + 1 < start + span {
      extent += gap
    }
  }
  extent
}

///|
fn grid_tracks_extent(tracks : Array[Double], gap : Double) -> Double {
  let mut total = 0.0
  for index, track in tracks {
    total += track
    if index + 1 < tracks.length() {
      total += gap
    }
  }
  total
}

///|
fn grid_item_at(items : Array[GridItem], index : Int32) -> GridItem {
  match items.get(index) {
    Some(item) => item
    None => GridItem::new()
  }
}

///|
fn grid_track_key(track : GridTrack) -> @core.DeclarationKey {
  match track {
    Fixed(width) =>
      @common.view_record_key("GridTrack.Fixed", [
        ("width", @core.DeclarationKey::double(width)),
      ])
    Fr(weight) =>
      @common.view_record_key("GridTrack.Fr", [
        ("weight", @core.DeclarationKey::double(weight)),
      ])
  }
}

///|
fn grid_tracks_key(tracks : Array[GridTrack]) -> @core.DeclarationKey {
  let keys : Array[@core.DeclarationKey] = []
  for track in tracks {
    keys.push(grid_track_key(track))
  }
  grid_key_list("GridTracks", keys)
}

///|
fn grid_item_key(item : GridItem) -> @core.DeclarationKey {
  @common.view_record_key("GridItem", [
    ("column_span", @core.DeclarationKey::int(item.column_span)),
    ("row_span", @core.DeclarationKey::int(item.row_span)),
    ("min_width", @common.view_double_option_key(item.min_width)),
    ("max_width", @common.view_double_option_key(item.max_width)),
    ("min_height", @common.view_double_option_key(item.min_height)),
    ("max_height", @common.view_double_option_key(item.max_height)),
  ])
}

///|
fn grid_items_key(items : Array[GridItem]) -> @core.DeclarationKey {
  let keys : Array[@core.DeclarationKey] = []
  for item in items {
    keys.push(grid_item_key(item))
  }
  grid_key_list("GridItems", keys)
}

///|
fn grid_template_key(template : GridTemplate) -> @core.DeclarationKey {
  @common.view_record_key("GridTemplate", [
    ("columns", grid_tracks_key(template.columns)),
    ("column_gap", @core.DeclarationKey::double(template.column_gap)),
    ("row_gap", @core.DeclarationKey::double(template.row_gap)),
  ])
}

///|
fn grid_key_list(
  tag : String,
  keys : Array[@core.DeclarationKey],
) -> @core.DeclarationKey {
  let fields : Array[(String, @core.DeclarationKey)] = []
  for index, key in keys {
    fields.push((index.to_string(), key))
  }
  @common.view_record_key(tag, fields)
}
