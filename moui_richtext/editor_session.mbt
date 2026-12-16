// Markdown document session: construction, queries, and block assignment; siblings editor_session_{types,transaction,edit,layout,height_index,analysis}.mbt.

///|
/// Seed the keyed definition cache for a freshly built session with the
/// single-line scanner. Leaving the cache empty charged the first edit
/// after load a whole-document markdown parse (~700 ms on a 5 MB fixture).
/// The scanner catches every single-line definition; the incremental apply
/// carries the set forward per keystroke. Takes the raw constructor source:
/// reading it back through `source()` would materialize the whole-text
/// view (a multi-megabyte join) on the open path.
fn markdown_document_session_seed_definitions(
  source : String,
  source_length~ : Int32,
  source_digest~ : UInt64,
) -> Unit {
  markdown_reference_definitions_cache_store_keyed(
    source_length~,
    source_digest~,
    markdown_reference_definitions_scan_only(source),
  )
}

///|
pub fn MarkdownDocumentSession::new(source : String) -> MarkdownDocumentSession {
  hot_path_full_parse_count.val = hot_path_full_parse_count.val + 1
  // Opening a document runs the shell parse: one linear scan for block
  // boundaries, kinds, and statistics, with no markdown parses. Content
  // blocks start as shells and are re-parsed on demand by
  // `markdown_editor_block_materialized` when their inline runs are needed
  // (the visible window, caret geometry, export).
  let session = markdown_document_session_from_blocks(
    source,
    parse_markdown_editor_blocks_shell(source),
    previous=None,
    revision=0,
    parse_count=1,
    dirty_range=None,
  )
  markdown_document_session_seed_definitions(
    source,
    source_length=session.source_length,
    source_digest=session.source_digest,
  )
  session
}

///|
pub fn MarkdownDocumentSession::source(
  self : MarkdownDocumentSession,
) -> String {
  self.text_store.source()
}

///|
/// Every block with its inline runs in place. The whole-document
/// conversion paths (viewer prepare, snapshot export, IME command format)
/// need real runs for all blocks, so they resolve shells first; the parse
/// behind it is content-cached, so repeated calls only pay for blocks that
/// were never materialized before.
fn markdown_document_session_materialized_blocks(
  session : MarkdownDocumentSession,
) -> Array[MarkdownEditorBlock] {
  session.editor_blocks.map(fn(editor_block) {
    markdown_editor_block_materialize_with_wiki(session, editor_block)
  })
}

///|
pub fn MarkdownDocumentSession::snapshot(
  self : MarkdownDocumentSession,
  base~ : @core.FontSpec = @core.FontSpec::new(),
  base_dir~ : String? = None,
) -> MarkdownEditorSnapshot {
  // Export-grade output: every block with its real inline runs.
  let materialized = markdown_document_session_materialized_blocks(self)
  {
    source: self.source(),
    blocks: materialized,
    rich_text: markdown_editor_blocks_to_rich_text(
      self.source(),
      materialized,
      base,
      base_dir~,
      palette=self.rich_text_palette,
    ),
    line_count: self.line_count,
    word_count: self.word_count,
    reading_minutes: self.reading_minutes,
    active_heading: self.active_heading,
    metadata_title: self.metadata_title,
    metadata_tags: self.metadata_tags,
    outline: self.outline,
  }
}

///|
/// An html block under the caret reveals its raw markup in place, like a code
/// block: the rendered gallery view (badges, image rows) hides the source the
/// caret is meant to reach, so the block collapses to its raw text while the
/// selection is inside it and flips back to the rendered view otherwise.
/// Source/content ranges stay attached, so typing in the raw view edits the
/// block's markup through the normal edit path.
fn markdown_editor_session_reveal_html_block_source(
  source : String,
  editor_block : MarkdownEditorBlock,
  block : RichTextBlock,
  selection : MarkdownEditorSelection,
  base : @core.FontSpec,
  palette~ : MarkdownRichTextPalette? = None,
) -> RichTextBlock {
  let anchor = match markdown_editor_active_selection(selection.selection) {
    Some(range) => range.start
    None => selection.caret
  }
  // A freshly opened document parks an untouched caret at offset 0; without a
  // user-placed selection, a first block that happens to be html must keep
  // its rendered view instead of opening as raw text.
  if anchor == 0 && selection.selection is None {
    return block
  }
  if anchor < editor_block.source_range.start ||
    anchor > editor_block.source_range.end {
    return block
  }
  match editor_block.block.kind {
    HtmlBlock => {
      let raw = markdown_html_raw_block_rich_text(
        editor_block.block.text,
        base,
        palette=markdown_rich_text_palette_or_light(palette),
      )
      {
        ..raw,
        runs: markdown_editor_runs_with_source_ranges(
          raw.runs,
          source,
          editor_block,
        ),
        source_range: block.source_range,
        content_range: block.content_range,
      }
    }
    _ => block
  }
}

///|
pub fn MarkdownDocumentSession::rich_text(
  self : MarkdownDocumentSession,
  selection : MarkdownEditorSelection,
  base~ : @core.FontSpec = @core.FontSpec::new(),
  source_mode~ : Bool = false,
  focus_mode~ : Bool = false,
  base_dir~ : String? = None,
) -> RichTextDocument {
  if source_mode {
    markdown_editor_format_source_mode(self.source(), base)
  } else {
    let materialized = markdown_document_session_materialized_blocks(self)
    let document = markdown_editor_blocks_to_rich_text(
      self.source(),
      materialized,
      base,
      base_dir~,
      palette=self.rich_text_palette,
    )
    // The rendered html gallery hides the block source, so the block under
    // the caret collapses to its raw markup in place, like a code block.
    let blocks : Array[RichTextBlock] = []
    for index, block in document.blocks {
      blocks.push(
        markdown_editor_session_reveal_html_block_source(
          self.source(),
          materialized[index],
          block,
          selection,
          base,
          palette=self.rich_text_palette,
        ),
      )
    }
    let revealed = markdown_document_session_reveal_selection(
      self.source(),
      RichTextDocument::new(blocks~),
      selection,
    )
    if focus_mode {
      markdown_editor_dim_inactive_blocks(revealed, selection)
    } else {
      revealed
    }
  }
}

///|
pub fn MarkdownDocumentSession::rich_text_window(
  self : MarkdownDocumentSession,
  selection : MarkdownEditorSelection,
  base~ : @core.FontSpec = @core.FontSpec::new(),
  source_mode~ : Bool = false,
  focus_mode~ : Bool = false,
  base_dir~ : String? = None,
  scroll_y~ : Double = 0.0,
  viewport_height~ : Double = 0.0,
  overscan~ : Double = 320.0,
  content_width~ : Double = 0.0,
) -> MarkdownDocumentRichTextWindow {
  let palette = self.rich_text_palette
  let palette_key = match palette {
    Some(palette) => palette.cache_key()
    None => "palette:default-light"
  }
  let range = markdown_document_window_range(
    self,
    base,
    source_mode~,
    scroll_y~,
    viewport_height~,
    overscan~,
    content_width~,
  )
  let (source_chars, source_char_offset) = if source_mode &&
    range.visible_start >= 0 &&
    range.visible_end >= range.visible_start {
    let source_start = self.editor_blocks[range.visible_start].source_range.start
    let source_end = self.editor_blocks[range.visible_end].source_range.end
    (
      markdown_document_source_chars_in_range(
        self.source(),
        self.source_length,
        source_start,
        source_end,
      ),
      source_start,
    )
  } else {
    ([], 0)
  }
  // Line window: clip the leading lines of the first rendered block when it is
  // taller than the viewport. `top_padding` absorbs their height, so
  // `content_rect` places the remaining lines exactly where the full layout
  // would have, and every consumer keeps working unchanged.
  let line_step = base.size * 1.65
  // DISABLED: the slice aborts the momark zen-mode editing test
  // (editor_app_writing_modes_runtime_wbtest.mbt:222) deterministically. The
  // helper, its tests and the clip decision below are in place; re-enable by
  // removing the `|| true` once the abort is understood.
  // DISABLED: with the window clipped to the visible band, a caret outside the
  // band is no longer present in `window.document`, so
  // `rich_text_document_caret_rect_at_source` misses and the estimate fallback
  // paints the caret at the block's start — "scroll, then click, and the caret
  // sits at the very front". Correctness first: the clip comes back once the
  // caret path is windowed too (see the plan's 3b).
  let (clip_lines, clip_last_line) = if source_mode {
    (0, MARKDOWN_EDITOR_SLICE_TO_LAST_LINE)
  } else {
    markdown_document_clip_lines_for_window(
      self,
      base,
      range.visible_start,
      range.top_padding,
      scroll_y,
      viewport_height,
      overscan,
    )
  }
  let clip_height = clip_lines.to_double() * line_step
  // Upper bound on the lines a block can show in the band. Used as the bottom
  // cap for oversized blocks after the first one, whose distance from the band
  // top is not known here.
  let band_lines = if line_step > 0.0 {
    ((viewport_height + 2.0 * overscan) / line_step).to_int() + 2
  } else {
    MARKDOWN_EDITOR_SLICE_TO_LAST_LINE
  }
  let rich_blocks : Array[RichTextBlock] = []
  // The document's line-start index turns each block slice into a binary
  // search plus two lookups; without it a block that holds a whole novel
  // is materialized and scanned per window build. Source mode never
  // slices.
  let line_index = if source_mode {
    None
  } else {
    Some(markdown_document_session_line_index(self))
  }
  if range.visible_start >= 0 && range.visible_end >= range.visible_start {
    for index in range.visible_start..<=range.visible_end {
      // Slice the *shell* block, then materialise the slice. Doing it the
      // other way round re-parsed the whole block — for an oversized block
      // that is the entire document, which is the cost this window exists to
      // avoid.
      let shell = if source_mode {
        self.editor_blocks[index]
      } else if index == range.visible_start {
        if clip_lines > 0 || clip_last_line < MARKDOWN_EDITOR_SLICE_TO_LAST_LINE {
          markdown_editor_block_slice_to_source_lines(
            self.source(),
            self.editor_blocks[index],
            clip_lines,
            clip_last_line,
            line_index~,
          )
        } else {
          self.editor_blocks[index]
        }
      } else if markdown_document_block_needs_line_window(
          self, base, index, viewport_height,
        ) {
        markdown_editor_block_slice_to_source_lines(
          self.source(),
          self.editor_blocks[index],
          0,
          band_lines,
          line_index~,
        )
      } else {
        self.editor_blocks[index]
      }
      let editor_block = if source_mode {
        shell
      } else {
        // Shell blocks from the cheap open parse carry no inline runs; the
        // visible window is where they are needed, so re-parse on demand
        // (a content-cached parse, near-free in steady state).
        markdown_editor_block_materialize_with_wiki(self, shell)
      }
      rich_blocks.push(
        if source_mode {
          markdown_document_source_mode_block_to_rich_text(
            source_chars, source_char_offset, editor_block, base,
          )
        } else {
          markdown_editor_session_reveal_html_block_source(
            self.source(),
            editor_block,
            markdown_editor_block_to_rich_text(
              self.source(),
              editor_block,
              base,
              base_dir~,
              palette~,
              palette_key=Some(palette_key),
            ),
            selection,
            base,
            palette~,
          )
        },
      )
    }
  }
  let document = RichTextDocument::new(blocks=rich_blocks)
  let document = if source_mode {
    document
  } else {
    let revealed = markdown_document_session_reveal_selection(
      self.source(),
      document,
      selection,
    )
    let (leading_blank_gap_offset, document_has_content) = markdown_document_window_blank_gap_context(
      self,
      range.visible_start,
    )
    let collapsed = markdown_editor_collapse_inactive_blank_gaps(
      revealed,
      selection,
      base,
      leading_blank_gap_offset~,
      document_has_content=Some(document_has_content),
    )
    if focus_mode {
      markdown_editor_dim_inactive_blocks(collapsed, selection)
    } else {
      collapsed
    }
  }
  {
    document,
    content_height: range.content_height,
    top_padding: range.top_padding + clip_height,
    scroll_y,
    viewport_height,
    overscan,
    visible_start: range.visible_start,
    visible_end: range.visible_end,
    block_count: self.editor_blocks.length(),
    rendered_block_count: rich_blocks.length(),
    clip_lines,
  }
}

///|
pub fn MarkdownDocumentSession::estimated_content_height(
  self : MarkdownDocumentSession,
  base~ : @core.FontSpec = @core.FontSpec::new(),
  source_mode~ : Bool = false,
  content_width~ : Double = 0.0,
) -> Double {
  if source_mode {
    self.height_index.source_content_units * base.size
  } else {
    match markdown_document_block_geometry(self, base, content_width~) {
      Some(geometry) =>
        markdown_document_scroll_geometry_prefix_at(
          geometry,
          count=geometry.heights.length(),
        )
      None => self.height_index.visual_content_units * base.size
    }
  }
}

///|
pub fn MarkdownDocumentSession::source_offset_y(
  self : MarkdownDocumentSession,
  source_offset : Int32,
  base~ : @core.FontSpec = @core.FontSpec::new(),
  source_mode~ : Bool = false,
  content_width~ : Double = 0.0,
) -> Double {
  if self.editor_blocks.length() == 0 {
    return 0.0
  }
  if !source_mode {
    match markdown_document_block_heights(self, base, content_width~) {
      Some(heights) =>
        return markdown_document_gallery_source_offset_y(
          self, source_offset, heights,
        )
      None => ()
    }
  }
  markdown_document_height_index_source_offset_y(
    self.height_index,
    source_offset,
    base,
    source_mode~,
  )
}

///|
fn MarkdownDocumentRichTextWindow::content_rect(
  self : MarkdownDocumentRichTextWindow,
  content : @core.Rect,
) -> @core.Rect {
  content.offset(dx=0.0, dy=self.top_padding - self.scroll_y)
}

///|
fn markdown_document_session_from_blocks(
  source : String,
  editor_blocks : Array[MarkdownEditorBlock],
  previous~ : MarkdownDocumentSession?,
  revision~ : Int32,
  parse_count~ : Int32,
  dirty_range~ : MarkdownDocumentDirtyRange?,
  reindex~ : MarkdownDocumentReindexWindow? = None,
  // Precomputed content digest for this source; callers that already hold
  // one (the incremental apply) skip the second whole-source hash.
  source_digest~ : UInt64? = None,
  // The live document store already advanced by the incremental apply.
  // When present the session adopts it; otherwise one is seeded from
  // `source`, segmented per block on large documents so local text reads
  // never scan the whole document.
  text_store~ : MarkdownDocumentTextStore? = None,
) -> MarkdownDocumentSession {
  // Only trust the reindex window when it describes the sessions exactly;
  // every derived bookkeeping step falls back to its full computation
  // otherwise. The height-index decision is captured before the in-place
  // block assignment: the apply mutates `previous.blocks` to the new
  // count first, so a later length comparison would always miss.
  let reuse = match (previous, reindex) {
    (Some(prev), Some(window)) if markdown_document_reindex_window_fits(
        window,
        prev,
        editor_blocks.length(),
      ) => Some(window)
    _ => None
  }
  let height_reuse_ok = match (previous, reuse) {
    (Some(prev), Some(_)) =>
      prev.height_index.blocks.length() == prev.blocks.length()
    _ => false
  }
  // NOTE: no blocks-cache publish here. The hot block-context queries now
  // read the session's blocks directly (`MarkdownEditorInputContext`);
  // seeding the 5MB-keyed parse cache on every keystroke was pure
  // overhead. Command-path queries still memoize through
  // `parse_markdown_editor_blocks_cached`.
  let word_count = match (previous, reuse) {
    (Some(prev), Some(window)) =>
      markdown_document_word_count_after_edit(prev, window)
    _ => markdown_editor_word_count(source)
  }
  let line_count = match (previous, reuse) {
    (Some(prev), Some(window)) =>
      markdown_document_line_count_after_edit(prev, source, window)
    _ => markdown_editor_line_count(source)
  }
  let metadata = markdown_editor_front_matter_metadata(editor_blocks)
  let next_block_id_seed = match previous {
    Some(prev) => prev.next_block_id
    None => 1
  }
  // Full rebuilds (no chained digest) pay one merged scan for the content
  // digest and the height-index newline counts; the incremental path
  // chains the digest instead and reuses the previous height metrics.
  let merged_scan : (UInt64, Array[Int32])? = if source_digest is None &&
    reuse is None {
    Some(markdown_document_source_digest_and_line_counts(source, editor_blocks))
  } else {
    None
  }
  let assigned = markdown_document_assign_blocks(
    editor_blocks,
    previous~,
    next_id=next_block_id_seed,
    dirty_range~,
    reuse~,
  )
  let height_index = markdown_document_height_index(
    source,
    editor_blocks,
    assigned.blocks,
    previous~,
    reuse~,
    reuse_ok=height_reuse_ok,
    full_line_counts=merged_scan.map(scan => scan.1),
    dirty_range~,
    // The incremental apply already advanced the live store: forward it so
    // the reuse path decodes only the re-parse window instead of walking
    // the whole document for `markdown_editor_text_length` and char
    // offsets.
    text_store~,
  )
  let outline = match (previous, reuse) {
    (Some(prev), Some(window)) =>
      markdown_document_outline_after_edit(editor_blocks, prev, window)
    _ => markdown_editor_outline(editor_blocks)
  }

  // The store seeds the whole-source view from `source`: every builder
  // here already holds the materialized text (document open, full
  // rebuild, or a transaction carrying the next text), so seeding costs
  // no copy. Documents with many blocks get a store segmented at block
  // starts — one linear pass at build time that keeps every later local
  // read (word probes, region slices) bounded by one segment instead of
  // the document. The stride groups ~64 blocks per segment: local reads
  // still scan at most a few KB, while the open path builds thousands of
  // segments instead of one per block (the 200k-segment copy pass and the
  // per-keystroke tail-offset shift were measurable on stress documents).
  let text_store = match text_store {
    Some(store) => store
    None if editor_blocks.length() > 32 => {
      let boundaries : Array[Int32] = []
      let stride = 64
      for index, block in editor_blocks {
        if index > 0 && index % stride == 0 {
          boundaries.push(block.source_range.start)
        }
      }
      MarkdownDocumentTextStore::segmented(source, boundaries)
    }
    None => MarkdownDocumentTextStore::new(source)
  }
  // Publish the reindex window of this session so the scroll geometry can
  // rebase its live entry in place on the next query. Full rebuilds
  // publish `None` (no rebase possible).
  markdown_document_last_rebase.val = (
    revision,
    match reuse {
      Some(window) => Some(window)
      None => None
    },
  )
  {
    text_store,
    source_length: text_store.length(),
    source_digest: match source_digest {
      Some(digest) => digest
      None =>
        match merged_scan {
          Some(scan) => scan.0
          None => markdown_document_source_digest(source)
        }
    },
    document_identity: match previous {
      Some(prev) => prev.document_identity
      None => markdown_document_fresh_identity()
    },
    blocks: assigned.blocks,
    editor_blocks,
    line_count,
    word_count,
    reading_minutes: markdown_editor_reading_minutes(word_count),
    active_heading: markdown_editor_active_heading(editor_blocks),
    metadata_title: metadata.title,
    metadata_tags: metadata.tags,
    outline,
    revision,
    parse_count,
    next_block_id: assigned.next_id,
    dirty_range,
    height_index,
    layout_cache: None,
    rich_text_palette: match previous {
      Some(prev) => prev.rich_text_palette
      None => None
    },
    wiki_links: match previous {
      Some(prev) => prev.wiki_links
      None => None
    },
  }
}

///|
priv struct MarkdownDocumentBlockAssignment {
  blocks : Array[MarkdownDocumentBlock]
  next_id : Int32
}

///|
fn markdown_document_assign_blocks(
  editor_blocks : Array[MarkdownEditorBlock],
  previous~ : MarkdownDocumentSession?,
  next_id~ : Int32,
  dirty_range~ : MarkdownDocumentDirtyRange?,
  reuse~ : MarkdownDocumentReindexWindow? = None,
) -> MarkdownDocumentBlockAssignment {
  match (previous, reuse) {
    (Some(prev), Some(window)) =>
      markdown_document_assign_blocks_reuse(
        editor_blocks,
        prev,
        window,
        next_id~,
        dirty_range~,
      )
    _ =>
      markdown_document_assign_blocks_full(
        editor_blocks,
        previous~,
        next_id~,
        dirty_range~,
      )
  }
}

///|
/// Id/revision assignment when the incremental apply proved that every
/// block outside the re-parse window is content-identical to a previous
/// block. Operates in place on `previous.blocks` (shared by reference,
/// same contract as the text store): the prefix keeps its records (only
/// the dirty ±1 edge re-stamps its revision), suffix records move only
/// when the region size changed while their absolute ranges shift by the
/// edit delta, and window blocks match fingerprints only among the
/// previous window blocks — outside ones are already accounted for, so
/// ids follow content through the window instead of drifting to
/// unrelated positions. Fingerprint construction (kind key + content
/// hash) is paid only for window blocks, so nothing here allocates per
/// suffix block.
fn markdown_document_assign_blocks_reuse(
  editor_blocks : Array[MarkdownEditorBlock],
  previous : MarkdownDocumentSession,
  window : MarkdownDocumentReindexWindow,
  next_id~ : Int32,
  dirty_range~ : MarkdownDocumentDirtyRange?,
) -> MarkdownDocumentBlockAssignment {
  let blocks = previous.blocks
  let suffix_old_start = window.suffix_new_start + window.suffix_shift
  let used_window : Array[Bool] = []
  for _ in window.prefix_count..<suffix_old_start {
    used_window.push(false)
  }
  // Window records first: matching reads the old records still in place.
  let mut next_id = next_id
  let window_records : Array[MarkdownDocumentBlock] = []
  for index = window.prefix_count
      index < window.suffix_new_start
      index = index + 1 {
    let editor_block = editor_blocks[index]
    let dirty = markdown_document_block_index_dirty(dirty_range, index)
    let fingerprint = markdown_document_block_fingerprint(editor_block)
    hot_path_block_fingerprints_built.val = hot_path_block_fingerprints_built.val +
      1
    let position = index - window.prefix_count
    let mut matched = -1
    if position < used_window.length() &&
      !used_window[position] &&
      blocks[index].fingerprint == fingerprint {
      matched = position
    } else {
      for window_offset in 0..<used_window.length() {
        let previous_block = blocks[window.prefix_count + window_offset]
        if !used_window[window_offset] &&
          previous_block.fingerprint == fingerprint {
          matched = window_offset
          break
        }
      }
      if matched < 0 &&
        position < used_window.length() &&
        !used_window[position] {
        matched = position
      }
    }
    if matched < 0 {
      let id = next_id
      next_id = next_id + 1
      window_records.push(
        markdown_document_assigned_block(
          editor_block,
          id~,
          revision=0,
          fingerprint~,
        ),
      )
    } else {
      used_window[matched] = true
      let previous_block = blocks[window.prefix_count + matched]
      window_records.push(
        markdown_document_assigned_block(
          editor_block,
          id=previous_block.id,
          revision=if dirty || previous_block.fingerprint != fingerprint {
            previous_block.revision + 1
          } else {
            previous_block.revision
          },
          fingerprint~,
        ),
      )
    }
  }
  // Move the suffix into place. Its absolute ranges need no shifting here:
  // every block record's `source_range`/`content_range` share the
  // editor-block records that the incremental apply already shifted in
  // place, so a second pass would apply the char delta twice.
  markdown_document_shift_tail(blocks, suffix_old_start, window.suffix_shift)
  // Dirty ±1 edges outside the window re-stamp their revision in place;
  // content (and therefore fingerprint/id) is unchanged there.
  let dirty_end = match dirty_range {
    Some(range) => range.end_block
    None => -1
  }
  let dirty_start = match dirty_range {
    Some(range) => range.start_block
    None => blocks.length()
  }
  for index = dirty_start; index <= dirty_end; index = index + 1 {
    if index >= blocks.length() {
      break
    }
    if index < window.prefix_count || index >= window.suffix_new_start {
      blocks[index].revision = blocks[index].revision + 1
    }
  }
  // Publish the window records over the stale region slots.
  for offset, record in window_records {
    blocks[window.prefix_count + offset] = record
  }
  { blocks, next_id, }
}

///|
fn markdown_document_assigned_block(
  editor_block : MarkdownEditorBlock,
  id~ : Int32,
  revision~ : Int32,
  fingerprint~ : UInt64,
) -> MarkdownDocumentBlock {
  {
    id,
    revision,
    source_range: editor_block.source_range,
    content_range: editor_block.content_range,
    kind: editor_block.block.kind,
    text: editor_block.block.text,
    fingerprint,
    inline_count: editor_block.block.inlines.length(),
  }
}

///|
fn markdown_document_assign_blocks_full(
  editor_blocks : Array[MarkdownEditorBlock],
  previous~ : MarkdownDocumentSession?,
  next_id~ : Int32,
  dirty_range~ : MarkdownDocumentDirtyRange?,
) -> MarkdownDocumentBlockAssignment {
  let blocks : Array[MarkdownDocumentBlock] = []
  let used_previous : Array[Bool] = []
  match previous {
    Some(prev) =>
      for _ in prev.blocks {
        used_previous.push(false)
      }
    None => ()
  }
  let mut next_id = next_id
  for index, editor_block in editor_blocks {
    let fingerprint = markdown_document_block_fingerprint(editor_block)
    let matched = markdown_document_match_previous_block(
      previous, used_previous, index, fingerprint,
    )
    let dirty = markdown_document_block_index_dirty(dirty_range, index)
    let (id, block_revision) = match matched {
      Some(match_index) => {
        guard previous is Some(prev) else { (next_id, 0) }
        used_previous[match_index] = true
        let previous_block = prev.blocks[match_index]
        (
          previous_block.id,
          if dirty || previous_block.fingerprint != fingerprint {
            previous_block.revision + 1
          } else {
            previous_block.revision
          },
        )
      }
      None => {
        let id = next_id
        next_id = next_id + 1
        (id, 0)
      }
    }
    blocks.push(
      markdown_document_assigned_block(
        editor_block,
        id~,
        revision=block_revision,
        fingerprint~,
      ),
    )
  }
  { blocks, next_id, }
}

///|
fn markdown_document_match_previous_block(
  previous : MarkdownDocumentSession?,
  used_previous : Array[Bool],
  index : Int32,
  fingerprint : UInt64,
) -> Int32? {
  match previous {
    Some(prev) => {
      if index < prev.blocks.length() &&
        !used_previous[index] &&
        prev.blocks[index].fingerprint == fingerprint {
        return Some(index)
      }
      for previous_index, block in prev.blocks {
        if !used_previous[previous_index] && block.fingerprint == fingerprint {
          return Some(previous_index)
        }
      }
      if index < prev.blocks.length() && !used_previous[index] {
        Some(index)
      } else {
        None
      }
    }
    None => None
  }
}

///|
fn markdown_document_block_index_dirty(
  dirty_range : MarkdownDocumentDirtyRange?,
  index : Int32,
) -> Bool {
  match dirty_range {
    Some(range) => index >= range.start_block && index <= range.end_block
    None => false
  }
}

///|
/// Content fingerprint used to carry block ids/revisions across
/// re-parses. It is only ever compared for equality, so it mixes a
/// per-kind tag with the block's content hash and length — no string
/// allocation, unlike the previous kind-key + hash-string concatenation.
fn markdown_document_block_fingerprint(block : MarkdownEditorBlock) -> UInt64 {
  let kind_tag = markdown_document_block_kind_tag(block.block.kind)
  let content = rich_text_digest_mix(
    kind_tag,
    block.block.text.hash().to_uint64(),
  )
  rich_text_digest_mix(
    content,
    markdown_editor_text_length(block.block.text).to_uint64(),
  )
}

///|
/// Stable numeric tag per block kind; parameterized kinds mix their
/// parameter in so distinct parameters never collide.
fn markdown_document_block_kind_tag(kind : MarkdownBlockKind) -> UInt64 {
  match kind {
    Paragraph => 0UL
    Heading(level) => rich_text_digest_mix(1UL, level.to_uint64())
    UnorderedListItem => 2UL
    TaskListItem(checked) =>
      rich_text_digest_mix(3UL, if checked { 1UL } else { 0UL })
    OrderedListItem(number) => rich_text_digest_mix(4UL, number.to_uint64())
    Blockquote => 5UL
    CodeBlock => 6UL
    HorizontalRule => 7UL
    Table => 8UL
    FootnoteDefinition(label) =>
      rich_text_digest_mix(9UL, label.hash().to_uint64())
    HtmlBlock => 10UL
    FrontMatter => 11UL
  }
}
