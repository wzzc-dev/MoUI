// Layout cache, window range, clip lines, block heights, and scroll geometry, split 2026-12-16.

///|
pub fn MarkdownDocumentSession::replace_source(
  self : MarkdownDocumentSession,
  source : String,
  reason~ : MarkdownEditReason = ReplaceEdit,
) -> MarkdownDocumentSession {
  ignore(reason)
  if source == self.source() {
    return self
  }
  // A whole-source replacement (document open, undo/redo, source import)
  // is a fresh document: build it with the shell parse instead of
  // re-parsing every block eagerly. Shell blocks materialize on demand
  // exactly like a freshly opened document.
  hot_path_full_parse_count.val = hot_path_full_parse_count.val + 1
  markdown_document_line_index_invalidate()
  let session = markdown_document_session_from_blocks(
    source,
    parse_markdown_editor_blocks_shell(source),
    previous=None,
    revision=self.revision + 1,
    parse_count=self.parse_count + 1,
    dirty_range=None,
  )
  markdown_document_session_seed_definitions(
    source,
    source_length=session.source_length,
    source_digest=session.source_digest,
  )
  { ..session, rich_text_palette: self.rich_text_palette, }
}

///|
/// Attach the presentation palette used when projecting this document into
/// rich text. The palette is not part of the document model: edits keep it
/// (the incremental/full apply paths inherit it from `previous`), and a
/// theme switch replaces it without changing the text, identity, or layout
/// cache. The next rich-text projection reuses or rebuilds blocks through a
/// cache key that includes the palette digest.
pub fn MarkdownDocumentSession::with_rich_text_palette(
  self : MarkdownDocumentSession,
  palette : MarkdownRichTextPalette?,
) -> MarkdownDocumentSession {
  { ..self, rich_text_palette: palette, }
}

///|
/// Turn wiki link syntax on: `[[target]]` parses into a `Link` inline tagged
/// `wiki` with `target` left raw, and the host `scheme` is applied only where a
/// target leaves the library (link clicks, `target_at`). Edits keep the setting
/// like the palette does.
pub fn MarkdownDocumentSession::with_wiki_links(
  self : MarkdownDocumentSession,
  options : MarkdownWikiLinkOptions?,
) -> MarkdownDocumentSession {
  { ..self, wiki_links: options, }
}

///|
pub fn MarkdownDocumentSession::with_layout_cache(
  self : MarkdownDocumentSession,
  document : RichTextDocument,
  base : @core.FontSpec,
  width~ : Double,
  scroll_y~ : Double,
  viewport_height~ : Double,
  overscan~ : Double = 320.0,
  text_system~ : @core.TextSystem = @core.TextSystem::fallback(),
) -> MarkdownDocumentSession {
  {
    ..self,
    layout_cache: Some(
      MarkdownDocumentLayoutCache::new(
        self,
        document,
        base,
        text_system~,
        width~,
        scroll_y~,
        viewport_height~,
        overscan~,
      ),
    ),
  }
}

///|
fn MarkdownDocumentLayoutCache::new(
  session : MarkdownDocumentSession,
  document : RichTextDocument,
  base : @core.FontSpec,
  width~ : Double,
  scroll_y~ : Double,
  viewport_height~ : Double,
  overscan~ : Double = 320.0,
  text_system~ : @core.TextSystem = @core.TextSystem::fallback(),
) -> MarkdownDocumentLayoutCache {
  let layout_blocks : Array[MarkdownDocumentLayoutBlock] = []
  let mut top = 0.0
  let visible_min = scroll_y - overscan
  let visible_max = scroll_y + viewport_height + overscan
  let mut visible_start = -1
  let mut visible_end = -1
  for index, block in document.blocks {
    let height = rich_text_block_total_height(
      block,
      base,
      text_system,
      block_width=width,
    )
    let bottom = top + height
    let session_block = if index < session.blocks.length() {
      session.blocks[index]
    } else {
      {
        id: index,
        revision: 0,
        source_range: { start: 0, end: 0, },
        content_range: { start: 0, end: 0, },
        kind: Paragraph,
        text: "",
        fingerprint: 0UL,
        inline_count: 0,
      }
    }
    if bottom >= visible_min && top <= visible_max {
      if visible_start < 0 {
        visible_start = index
      }
      visible_end = index
    }
    layout_blocks.push({
      block_id: session_block.id,
      block_index: index,
      revision: session_block.revision,
      top,
      height,
      source_range: session_block.source_range,
    })
    top = bottom
  }
  {
    revision: session.revision,
    width,
    scroll_y,
    viewport_height,
    overscan,
    content_height: top,
    visible_start,
    visible_end,
    blocks: layout_blocks,
  }
}

///|
priv struct MarkdownDocumentWindowRange {
  visible_start : Int32
  visible_end : Int32
  // Height of everything above the first rendered line. It folds in the
  // visual lines clipped from the top of `visible_start`'s block, so
  // `content_rect` already places the window correctly and no consumer needs
  // a separate offset.
  top_padding : Double
  content_height : Double
}

///|
fn markdown_document_window_range(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  source_mode~ : Bool,
  scroll_y~ : Double,
  viewport_height~ : Double,
  overscan~ : Double,
  content_width~ : Double,
) -> MarkdownDocumentWindowRange {
  if !source_mode {
    match markdown_document_block_geometry(session, base, content_width~) {
      Some(geometry) =>
        return markdown_document_window_range_for_geometry(
          geometry,
          scroll_y~,
          viewport_height~,
          overscan~,
        )
      None => ()
    }
  }
  let index = session.height_index
  if index.blocks.length() == 0 {
    return {
      visible_start: -1,
      visible_end: -1,
      top_padding: 0.0,
      content_height: 0.0,
    }
  }
  let content_units = markdown_document_height_index_content_units(
    index,
    source_mode~,
  )
  let content_height = content_units * base.size
  if viewport_height <= 0.0 {
    return {
      visible_start: 0,
      visible_end: index.blocks.length() - 1,
      top_padding: 0.0,
      content_height,
    }
  }
  let visible_min_units = max_double(0.0, (scroll_y - overscan) / base.size)
  let visible_max_units = min_double(
    content_units,
    (scroll_y + viewport_height + overscan) / base.size,
  )
  let visible_start = markdown_document_height_index_block_at_units(
    index,
    visible_min_units,
    source_mode~,
  )
  let visible_end = markdown_document_height_index_block_at_units(
    index,
    visible_max_units,
    source_mode~,
  )
  let top_padding = markdown_document_height_metric_top_units(
      index.blocks[visible_start],
      source_mode~,
    ) *
    base.size
  { visible_start, visible_end, top_padding, content_height, }
}

///|
/// A block has to be this many viewports tall before the line window engages.
/// Below it the block-granular range already keeps the window small, and the
/// ordinary path stays bit-for-bit what it was.
const MARKDOWN_EDITOR_LINE_WINDOW_THRESHOLD : Double = 4.0

///|
/// Whether a block is tall enough that the block-granular range cannot bound
/// it. Only soft-wrapped paragraph bodies qualify: their lines are uniform,
/// which is what makes a line count and a line step meaningful.
fn markdown_document_block_needs_line_window(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  index : Int32,
  viewport_height : Double,
) -> Bool {
  if index < 0 || index >= session.editor_blocks.length() {
    return false
  }
  if !(session.editor_blocks[index].block.kind is Paragraph) {
    return false
  }
  match session.height_index.blocks.get(index) {
    Some(metric) =>
      metric.visual_height_units * base.size >
      MARKDOWN_EDITOR_LINE_WINDOW_THRESHOLD * viewport_height
    None => false
  }
}

///|
/// How many visual lines to clip off the top of the first rendered block.
///
/// The block-granular range can never cull a block taller than the viewport,
/// and a document with no blank lines is exactly that: one paragraph holding
/// every line. Without this the "visible blocks" window is the whole document
/// and every per-line stage runs over all of it.
///
/// Only the height index is available before the band is measured, so the line
/// step is estimated from the font — the same `size * 1.65` convention
/// `markdown_document_block_geometry` falls back to — and a screenful of lines
/// is left unclipped above the band to absorb the estimate. The measured
/// heights feed back through the existing geometry path, so the estimate only
/// has to be good enough for one frame.
fn markdown_document_clip_lines_for_window(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  visible_start : Int32,
  block_top : Double,
  scroll_y : Double,
  viewport_height : Double,
  overscan : Double,
) -> (Int32, Int32) {
  let whole = (0, MARKDOWN_EDITOR_SLICE_TO_LAST_LINE)
  if visible_start < 0 ||
    visible_start >= session.editor_blocks.length() ||
    viewport_height <= 0.0 {
    return whole
  }
  // Only soft-wrapped paragraph bodies: their lines are uniform, which is what
  // makes a line count and a line step meaningful. Tables, code blocks and
  // galleries keep the whole-block path.
  if !(session.editor_blocks[visible_start].block.kind is Paragraph) {
    return whole
  }
  if !markdown_document_block_needs_line_window(
      session, base, visible_start, viewport_height,
    ) {
    return whole
  }
  let line_step = base.size * 1.65
  if line_step <= 0.0 {
    return whole
  }
  // A screenful of lines is left unclipped on each side so a wrong estimate
  // cannot expose a gap above or below the band. The measured heights feed
  // back through the geometry path, so the estimate only has to hold for one
  // frame.
  let slack = (viewport_height / line_step).to_int() + 1
  let above = ((scroll_y - overscan - block_top) / line_step).to_int()
  let first_line = if above <= slack { 0 } else { above - slack }
  let last_line = first_line + (2.0 * overscan / line_step).to_int() + slack * 2
  (first_line, last_line)
}

///|
/// The height index is intentionally source-only for cheap scrolling. A
/// responsive HTML gallery is the narrow exception: its height depends on the
/// current content width, so calculate just those blocks from the rich-text
/// model and retain indexed estimates for every other block.
fn markdown_document_gallery_block_heights(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  content_width : Double,
) -> Array[Double]? {
  if content_width <= 0.0 {
    return None
  }
  let heights : Array[Double] = []
  let mut found_gallery = false
  for index, editor_block in session.editor_blocks {
    let estimated = if index < session.height_index.blocks.length() {
      session.height_index.blocks[index].visual_height_units * base.size
    } else {
      base.size * 1.65
    }
    if editor_block.block.kind is HtmlBlock &&
      markdown_block_view_project(editor_block.block, base, base_dir=None)
      is Some(_) {
      let rich_block = markdown_block_to_rich_text(
        editor_block.block,
        base,
        base_dir=None,
      )
      heights.push(
        rich_text_block_total_height(
          rich_block,
          base,
          @core.TextSystem::fallback(),
          block_width=content_width,
        ),
      )
      found_gallery = true
    } else {
      heights.push(estimated)
    }
  }
  if found_gallery {
    Some(heights)
  } else {
    None
  }
}

///|
/// Per-block pixel heights for scroll geometry. Prefers measured paint
/// geometry (recorded by the session editor once a block has been
/// rendered at this width and font), falls back to the gallery
/// rich-text computation, then to the parse-time estimate. Returns None
/// only when no block carries geometry better than the unit estimates,
/// which keeps the pure unit-index path for unrendered documents.
fn markdown_document_block_heights(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  content_width~ : Double,
) -> Array[Double]? {
  match markdown_document_block_geometry(session, base, content_width~) {
    Some(geometry) => Some(geometry.heights)
    None => None
  }
}

///|
/// Persisted scroll geometry for the session at a laid out content width.
/// The live entry is shared and mutable: an exact identity match performs
/// no block walk at all; an incremental edit rebases the entry in place
/// (window splice + point updates or one O(n) Fenwick rebuild); only a
/// cold or unrebasable miss walks every block once. Measured heights
/// landing afterwards are applied through the O(log n) point update, so
/// scrolling stays walk-free. Zero content width never has measured or
/// gallery geometry, so it skips the walk entirely and lets callers fall
/// back to the parse-time index.
fn markdown_document_block_geometry(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  content_width~ : Double,
) -> MarkdownDocumentScrollGeometry? {
  if content_width <= 0.0 {
    return None
  }
  match markdown_document_scroll_geometry_get(base, width=content_width) {
    Some(geometry) => {
      if geometry.source_digest == session.source_digest &&
        geometry.source_length == session.source_length {
        hot_path_scroll_geometry_cache_hits.val = hot_path_scroll_geometry_cache_hits.val +
          1
        // An empty entry is only a negative cache while no measured height
        // exists. The first paint records measured blocks after this query;
        // let that next query build the real geometry instead of returning
        // None forever and publishing the same compensation on every frame.
        if geometry.heights.is_empty() && rich_text_block_heights_count.val == 0 {
          return None
        }
        if !geometry.heights.is_empty() {
          return Some(geometry)
        }
      }
      if markdown_document_scroll_geometry_rebase(
          geometry,
          session,
          base,
          content_width~,
        ) {
        hot_path_scroll_geometry_rebase_hits.val = hot_path_scroll_geometry_rebase_hits.val +
          1
        return Some(geometry)
      }
    }
    None => ()
  }
  let gallery = markdown_document_gallery_block_heights(
    session, base, content_width,
  )
  let height_seed = rich_text_block_height_digest_seed(
    base,
    width=content_width,
    source_digest=Some(session.document_identity.to_uint64()),
  )
  let heights : Array[Double] = []
  let mut has_measured = false
  for index, _editor_block in session.editor_blocks {
    hot_path_block_height_walk_blocks.val = hot_path_block_height_walk_blocks.val +
      1
    // The measured-height table keys on block identity (id, revision),
    // which the session's block assignment keeps in lockstep with content.
    // session.blocks is parallel to session.editor_blocks.
    let identity = session.blocks.get(index)
    match
      rich_text_block_measured_height(
        base,
        width=content_width,
        seed=height_seed,
        block_id=match identity {
          Some(session_block) => session_block.id
          None => index
        },
        block_revision=match identity {
          Some(session_block) => session_block.revision
          None => 0
        },
        source_digest=Some(session.document_identity.to_uint64()),
      ) {
      Some(height) => {
        has_measured = true
        heights.push(height)
      }
      None =>
        match gallery {
          Some(gallery) => heights.push(gallery[index])
          None =>
            heights.push(
              session.height_index.blocks
              .get(index)
              .map(metric => metric.visual_height_units * base.size)
              .unwrap_or(base.size * 1.65),
            )
        }
    }
  }
  let epoch = rich_text_block_heights_epoch.val
  if !has_measured && gallery is None {
    // Cache the “no measured geometry yet” verdict too, so wheels before
    // the first measured paint stay O(1) until a height actually lands.
    markdown_document_scroll_geometry_put(
      base,
      markdown_document_scroll_geometry_from_heights(
        [],
        epoch~,
        source_digest=session.source_digest,
        source_length=session.source_length,
      ),
      width=content_width,
    )
    return None
  }
  let geometry = markdown_document_scroll_geometry_from_heights(
    heights,
    epoch~,
    source_digest=session.source_digest,
    source_length=session.source_length,
  )
  markdown_document_scroll_geometry_put(base, geometry, width=content_width)
  Some(geometry)
}

///|
/// Rebase the live scroll geometry entry in place from the previous
/// document state to `session`: splice the re-parse window out of/into
/// the height array, recompute only the window heights (identity changed
/// there), and point-update the Fenwick tree — or rebuild it once when
/// the block count changed. Returns false when the transition cannot be
/// described (no reindex window, count mismatch, gallery geometry, stale
/// epoch), leaving the entry untouched for the full walk.
fn markdown_document_scroll_geometry_rebase(
  geometry : MarkdownDocumentScrollGeometry,
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  content_width~ : Double,
) -> Bool {
  let (last_revision, last_window) = markdown_document_last_rebase.val
  if last_revision != session.revision {
    return false
  }
  let window = match last_window {
    Some(window) => window
    None => return false
  }
  if geometry.heights.is_empty() {
    return false
  }
  if geometry.source_digest != window.previous_source_digest ||
    geometry.source_length != window.previous_source_length {
    return false
  }
  let new_count = session.editor_blocks.length()
  if geometry.heights.length() != new_count + window.suffix_shift {
    return false
  }
  // Gallery blocks carry measured image geometry that the window recompute
  // below does not reproduce; take the full walk in that case.
  if markdown_document_session_has_gallery_blocks(session, window) {
    return false
  }
  let suffix_old_start = window.suffix_new_start + window.suffix_shift
  let heights = geometry.heights
  if window.suffix_shift != 0 {
    markdown_document_shift_tail(heights, suffix_old_start, window.suffix_shift)
    geometry.tree = markdown_document_scroll_geometry_build_tree(heights)
  }
  let height_seed = rich_text_block_height_digest_seed(
    base,
    width=content_width,
    source_digest=Some(session.document_identity.to_uint64()),
  )
  for index = window.prefix_count
      index < window.suffix_new_start
      index = index + 1 {
    let identity = session.blocks.get(index)
    let height = match
      rich_text_block_measured_height(
        base,
        width=content_width,
        seed=height_seed,
        block_id=match identity {
          Some(session_block) => session_block.id
          None => index
        },
        block_revision=match identity {
          Some(session_block) => session_block.revision
          None => 0
        },
        source_digest=Some(session.document_identity.to_uint64()),
      ) {
      Some(height) => height
      None =>
        session.height_index.blocks
        .get(index)
        .map(metric => metric.visual_height_units * base.size)
        .unwrap_or(base.size * 1.65)
    }
    // Route every recomputed height through the point update so the Fenwick
    // tree stays in lockstep with `heights`. When the block count changed we
    // rebuilt the tree above from the *shifted* array, whose window slots
    // still hold stale values; writing `heights[index]` directly here would
    // fix the array but leave the tree behind, so `prefix_at` (which feeds
    // `top_padding` and `content_height`) would disagree with the rendered
    // block stack — the scroll misalignment this guards against.
    markdown_document_scroll_geometry_set_height(geometry, index~, height~)
  }
  geometry.source_digest = session.source_digest
  geometry.source_length = session.source_length
  true
}

///|
/// Whether any block inside the re-parse window is an HtmlBlock, whose
/// height may need the gallery pipeline rather than the plain estimate.
/// Conservative: any window HtmlBlock takes the full walk.
fn markdown_document_session_has_gallery_blocks(
  session : MarkdownDocumentSession,
  window : MarkdownDocumentReindexWindow,
) -> Bool {
  for index = window.prefix_count
      index < window.suffix_new_start
      index = index + 1 {
    match session.blocks.get(index) {
      Some(session_block) => if session_block.kind is HtmlBlock { return true }
      None => return true
    }
  }
  false
}

///|
/// Feed one freshly measured block height into the live scroll geometry
/// with an O(log n) Fenwick point update, replacing the previous
/// epoch-invalidate-and-rebuild-everything path. Falls back to dropping
/// the cached entry (so the next query rebuilds once) when the entry is
/// missing, stale against the epoch, or the “no measured geometry yet”
/// verdict.
fn markdown_document_apply_measured_height(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  block_index~ : Int32,
  width~ : Double,
  height~ : Double,
) -> Unit {
  if width <= 0.0 || height <= 0.0 {
    return
  }
  let key = markdown_document_scroll_geometry_key(base, width~)
  match markdown_document_scroll_geometry_cache.get(key) {
    Some(geometry) =>
      if geometry.source_digest == session.source_digest &&
        geometry.source_length == session.source_length &&
        geometry.epoch == rich_text_block_heights_epoch.val &&
        geometry.heights.length() == session.editor_blocks.length() {
        hot_path_scroll_geometry_point_updates.val = hot_path_scroll_geometry_point_updates.val +
          1
        markdown_document_scroll_geometry_set_height(
          geometry,
          index=block_index,
          height~,
        )
      }
    None => ()
  }
}

///|
/// Read the currently committed geometry slot without rebuilding geometry.
fn markdown_document_block_height_at(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  content_width~ : Double,
  index : Int32,
) -> Double {
  match
    markdown_document_scroll_geometry_cache.get(
      markdown_document_scroll_geometry_key(base, width=content_width),
    ) {
    Some(geometry) if geometry.source_digest == session.source_digest &&
      geometry.source_length == session.source_length &&
      geometry.epoch == rich_text_block_heights_epoch.val &&
      index >= 0 &&
      index < geometry.heights.length() => geometry.heights[index]
    _ =>
      session.height_index.blocks
      .get(index)
      .map(metric => metric.visual_height_units * base.size)
      .unwrap_or(base.size * 1.65)
  }
}

///|
fn markdown_document_anchor_index(
  session : MarkdownDocumentSession,
  base : @core.FontSpec,
  content_width~ : Double,
  offset~ : Double,
) -> Int32 {
  match markdown_document_block_geometry(session, base, content_width~) {
    Some(geometry) => {
      let mut low = 0
      let mut high = geometry.heights.length()
      while low < high {
        let middle = low + (high - low) / 2
        if markdown_document_scroll_geometry_prefix_at(
            geometry,
            count=middle + 1,
          ) <=
          offset {
          low = middle + 1
        } else {
          high = middle
        }
      }
      low.min(geometry.heights.length())
    }
    None => {
      // Before the first measured paint, the cache intentionally contains an
      // empty negative entry. Use the parse-time unit estimates to identify
      // the stable top item; returning zero here would suppress compensation
      // for every measured block above the viewport on the first paint.
      let mut top = 0.0
      for index, metric in session.height_index.blocks {
        let height = metric.visual_height_units * base.size
        if top + height > offset {
          return index
        }
        top = top + height
      }
      session.height_index.blocks.length()
    }
  }
}

///|
/// Window lookup over persisted prefix sums: the total is `prefix[n]` and
/// both edges are binary searches, so a wheel step is O(log n) in blocks.
fn markdown_document_window_range_for_geometry(
  geometry : MarkdownDocumentScrollGeometry,
  scroll_y~ : Double,
  viewport_height~ : Double,
  overscan~ : Double,
) -> MarkdownDocumentWindowRange {
  let count = geometry.heights.length()
  if count == 0 {
    return {
      visible_start: -1,
      visible_end: -1,
      top_padding: 0.0,
      content_height: 0.0,
    }
  }
  let content_height = markdown_document_scroll_geometry_prefix_at(
    geometry,
    count~,
  )
  if viewport_height <= 0.0 {
    return {
      visible_start: 0,
      visible_end: count - 1,
      top_padding: 0.0,
      content_height,
    }
  }
  let visible_min = max_double(0.0, scroll_y - overscan)
  let visible_max = min_double(
    content_height,
    scroll_y + viewport_height + overscan,
  )
  // First block whose bottom edge (prefix at `index + 1`) reaches the
  // visible band; heights are non-negative, so prefix is monotone.
  let mut low = 0
  let mut high = count
  while low < high {
    let mid = low + (high - low) / 2
    let bottom = markdown_document_scroll_geometry_prefix_at(
      geometry,
      count=mid + 1,
    )
    if bottom >= visible_min {
      high = mid
    } else {
      low = mid + 1
    }
  }
  let visible_start = if low >= count { count - 1 } else { low }
  // Last block whose top edge (prefix at `index`) is still inside the band.
  let mut low = 0
  let mut high = count
  while low < high {
    let mid = low + (high - low) / 2
    let top = markdown_document_scroll_geometry_prefix_at(geometry, count=mid)
    if top <= visible_max {
      low = mid + 1
    } else {
      high = mid
    }
  }
  let visible_end = if low - 1 < visible_start {
    visible_start
  } else {
    low - 1
  }
  {
    visible_start,
    visible_end,
    top_padding: markdown_document_scroll_geometry_prefix_at(
      geometry,
      count=visible_start,
    ),
    content_height,
  }
}

///|
fn markdown_document_gallery_source_offset_y(
  session : MarkdownDocumentSession,
  source_offset : Int32,
  heights : Array[Double],
) -> Double {
  let mut top = 0.0
  for index, block in session.editor_blocks {
    if source_offset <= block.source_range.end {
      return top
    }
    match heights.get(index) {
      Some(height) => top = top + height
      None => ()
    }
  }
  top
}

///|
fn rich_text_block_total_height(
  block : RichTextBlock,
  base_font : @core.FontSpec,
  text_system : @core.TextSystem,
  block_width~ : Double = 0.0,
) -> Double {
  rich_text_block_line_height(block, base_font, text_system, block_width~) +
  block.inset.top +
  block.inset.bottom
}
