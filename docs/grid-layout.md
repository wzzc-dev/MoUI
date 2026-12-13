# Responsive Grid Layout

`grid_template` is the additive typed responsive grid. Existing `grid` /
`grid_layout` keep their fixed-column behavior as the compatibility path.

## Template and tracks

A template is ordered column tracks plus non-negative column/row gaps:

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

`fixed(points)` reserves absolute width; `fr(weight)` divides the width left
after fixed tracks and column gaps by weight (484 points above gives 100 and
200). Negative widths/weights normalize to zero; empty `columns` acts like one
`fr(1.0)`. Rows are always auto-sized. Under an unbounded/intrinsic measure,
each `fr` track falls back to its largest content contribution so the grid
stays content-sized instead of infinite.

## Items, spans, and constraints

`GridItem` describes a child; missing specs pad with `1x1` defaults and extras
beyond the child count are ignored. Children auto-place row-major, a spanning
item takes the first free rectangle that fits without overlapping earlier
items, a column span is clamped to the template, and a row span extends the
grid with auto rows.

`min_width`, `max_width`, `min_height`, and `max_height` clamp the final child
frame. A minimum larger than the track area intentionally overflows (later
items still use track origins, so overlap is possible); a smaller maximum
leaves the remaining cell space empty. Spans include internal gaps. Rows grow
from content and constraints: a single-row item raises its row to its clamped
content height, while larger spans distribute only the remaining deficit
across covered rows, shortest spans first.

## Protocol and compatibility

The grid has no per-child constraint hook, so it measures children under one
shared bound equal to the widest column track and returns
`child_frames_tight=true`; the runtime re-measures under the final frame when
it differs. This settles fixed/fractional children without a new protocol.
Normalized template/item specs and their declaration key cover tracks, gaps,
spans, and min/max; existing measure/placement caches need no new revision.
RTL mirrors child frames inside the container with `Rect::mirrored_x`, leaving
row origins/heights unchanged.

Full baseline propagation and the complete intrinsic-size chain (including
wrapping-text negotiation) remain out of scope; `fr` tracks expose
content-derived intrinsic widths and rely on tight-frame re-measure. Legacy
`grid(children, columns=...)` / `grid_layout(...)` keep equal fixed columns,
cell width as the widest child, row height as the tallest child, and child
frames at their own size. New code should use `grid_template` for fractional
tracks, gaps, spans, or constraints.
