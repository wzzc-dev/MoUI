///|
/// Responsive grid surface. The legacy fixed-column `grid` stays in
/// `views.mbt`; this additive facade keeps the typed template API available
/// without growing the already-budgeted facade file.
pub using @layout {
  type GridItem,
  type GridTemplate,
  type GridTrack,
  grid_template,
}
