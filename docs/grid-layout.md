# Responsive Grid Layout

`grid_template` is the typed, responsive grid constructor. It is additive: the
existing `grid` / `grid_layout` constructors keep their fixed-column behavior
and remain the compatibility path for older app code.

## Template Syntax

A template is an ordered list of column tracks plus the gaps between tracks:

```moonbit
let template = @views.GridTemplate::new(
  columns=[
    @views.GridTrack::fixed(160.0),
    @views.GridTrack::fr(1.0),
    @views.GridTrack::fr(2.0),
  ],
  column_gap=12.0,
  row_gap=8.0,
)
```

- `GridTrack::fixed(points)` reserves an absolute width.
- `GridTrack::fr(weight)` divides the width left after fixed tracks and column
  gaps by weight. With the template above at 484 points, the fractional tracks
  get 100 and 200 points respectively.
- Gaps are non-negative. Negative fixed widths and weights are normalized to
  zero and contribute no width.
- An empty `columns` list behaves like one `fr(1.0)` track.

Rows are always auto-sized; there is no row template. Under a bounded width,
`fr` tracks divide the available width. Under an unbounded/intrinsic measure,
each `fr` track falls back to the largest content contribution that covers it,
so the grid stays content-sized instead of reporting an infinite width.

## Items, Spans, And Constraints

`GridItem` describes one child. Missing specs are padded with default `1x1`
items, and specs beyond the child count are ignored:

```moonbit
let items = [
  @views.GridItem::new(
    column_span=2,
    row_span=1,
    min_width=Some(180.0),
    max_width=Some(320.0),
    min_height=Some(48.0),
  ),
  @views.GridItem::new(row_span=2),
]
```

Children auto-place row-major in child order. A spanning item takes the first
free rectangle that fits it; it never overlaps an earlier item. A column span
larger than the template is clamped to the column count, while a row span
extends the grid with as many auto rows as needed.

`min_width`, `max_width`, `min_height`, and `max_height` clamp the final child
frame to the occupied track area:

- A minimum larger than the track area intentionally overflows that area. Later
  items still start at their track origins, so overlapping frames are possible.
- A maximum smaller than the area leaves the remaining space empty inside the
  cell.
- `column_span` / `row_span` include the internal gaps in the measured extent.
- Rows grow from the row's content and constraints. A single-row item raises
  its row to its clamped content height. Larger row spans distribute only the
  remaining deficit across the rows they cover, shortest spans first; internal
  row gaps are included. Row height is therefore not just a coarse maximum of
  every child in the row.

## Layout Protocol And Caching

The grid node has no per-child constraint hook in the runtime protocol. It
measures children under one shared bound equal to the widest column track, then
returns `child_frames_tight=true`; the runtime re-measures a child under its
final frame when the frame differs. This makes fixed/fractional children settle
on their actual column width without adding a renderer or runtime protocol.

Normalized template and item specs are stored on the node, and their exact
declaration key covers tracks, gaps, spans, and min/max values. The runtime's
existing measure cache keys on constraints, environment identity, and style;
placement keys additionally cover the frame and state revision. No separate
layout-cache revision was introduced for this grid.

RTL mirrors each child frame inside the grid container using the shared
`Rect::mirrored_x` formula. Row origins and heights are unchanged.

## Out Of Scope

Full baseline propagation and the complete intrinsic-size chain (including
intrinsic contribution negotiation for wrapping text) are not part of this
layout PR. The current implementation exposes content-derived intrinsic widths
for `fr` tracks and relies on the existing tight-frame re-measure for final
placement. A future baseline/intrinsic chain needs its own protocol and tests.

## Legacy Compatibility

`grid(children, columns=...)` and `grid_layout(...)` are unchanged:

- equal fixed columns;
- each cell is as wide as the widest child;
- each row is as tall as the tallest child;
- a child frame keeps the child's own size.

New code should use `grid_template` when it needs fractional tracks, gaps,
spans, or min/max constraints. Existing grid call sites do not need migration.
