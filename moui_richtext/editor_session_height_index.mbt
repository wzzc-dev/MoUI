// Prefix-sum height and line index plus block height estimates, split 2026-12-16.

///|
fn markdown_document_height_index_content_units(
  index : MarkdownDocumentHeightIndex,
  source_mode~ : Bool,
) -> Double {
  if source_mode {
    index.source_content_units
  } else {
    index.visual_content_units
  }
}

///|
fn markdown_document_height_index(
  source : String,
  editor_blocks : Array[MarkdownEditorBlock],
  blocks : Array[MarkdownDocumentBlock],
  previous~ : MarkdownDocumentSession? = None,
  reuse~ : MarkdownDocumentReindexWindow? = None,
  // Whether the previous height index can be updated in place. Callers
  // must capture this before the in-place block assignment runs: the
  // apply mutates `previous.blocks` to the new count first, so a length
  // comparison here would always miss.
  reuse_ok~ : Bool = false,
  // Precomputed per-block newline counts from the open path's merged
  // scan; when present the full height index skips its own source scan.
  full_line_counts~ : Array[Int32]? = None,
  // The apply's dirty block window; its ±1 revision edge decides whether
  // the in-place reuse path can skip the suffix top re-accumulation.
  dirty_range~ : MarkdownDocumentDirtyRange? = None,
  // The live store advanced by the incremental apply, when present: the
  // window decode reads through it (bounded by the window) instead of
  // scanning the whole source for char offsets.
  text_store~ : MarkdownDocumentTextStore? = None,
  // The edit provably kept every block boundary and line count (a pure
  // insertion strictly inside one line), so the window's heights equal the
  // previous metrics and the window decode can be skipped entirely — the
  // per-keystroke cost on a document that is one huge block.
  structure_preserving~ : Bool = false,
) -> MarkdownDocumentHeightIndex {
  match (previous, reuse) {
    (Some(prev), Some(window)) if reuse_ok =>
      markdown_document_height_index_reuse(
        source,
        editor_blocks,
        blocks,
        prev,
        window,
        dirty_range~,
        text_store~,
        structure_preserving~,
      )
    _ =>
      markdown_document_height_index_full(
        source,
        editor_blocks,
        blocks,
        line_counts=full_line_counts,
      )
  }
}

///|
/// Full height index: decodes the whole source and measures every block —
/// the session-creation and full-parse cost. `line_counts` skips the
/// per-block newline scan when the caller already produced them.
fn markdown_document_height_index_full(
  source : String,
  editor_blocks : Array[MarkdownEditorBlock],
  blocks : Array[MarkdownDocumentBlock],
  line_counts~ : Array[Int32]? = None,
) -> MarkdownDocumentHeightIndex {
  let counts = match line_counts {
    Some(counts) => counts
    None => markdown_document_block_source_line_counts(source, editor_blocks)
  }
  let metrics : Array[MarkdownDocumentBlockHeightMetric] = []
  let mut visual_top_units = 0.0
  let mut source_top_units = 0.0
  for index, editor_block in editor_blocks {
    let session_block = blocks[index]
    let visual_height_units = markdown_document_estimated_editor_block_height_units(
      editor_block,
    )
    let source_height_units = counts[index].to_double() * 1.42
    metrics.push({
      block_id: session_block.id,
      block_index: index,
      revision: session_block.revision,
      source_range: editor_block.source_range,
      visual_top_units,
      visual_height_units,
      source_top_units,
      source_height_units,
    })
    visual_top_units = visual_top_units + visual_height_units
    source_top_units = source_top_units + source_height_units
  }
  {
    visual_content_units: visual_top_units,
    source_content_units: source_top_units,
    blocks: metrics,
  }
}

///|
/// Newline count per block source range, in one forward pass over the
/// source (line count = newlines + 1, matching
/// `markdown_document_source_range_line_count`). The old path materialized
/// the whole document as a char array just to count newlines per range.
/// Block ranges tile the source in parse order; zero-width blank blocks
/// own no characters and keep the base count of 1.
fn markdown_document_block_source_line_counts(
  source : String,
  editor_blocks : Array[MarkdownEditorBlock],
) -> Array[Int32] {
  let counts : Array[Int32] = []
  for _ in editor_blocks {
    counts.push(1)
  }
  if markdown_editor_text_length(source) == 0 {
    return counts
  }
  let mut block_index = 0
  let mut char_index = 0
  for ch in source {
    while block_index < editor_blocks.length() &&
          char_index >= editor_blocks[block_index].source_range.end {
      block_index = block_index + 1
    }
    if block_index >= editor_blocks.length() {
      break
    }
    if ch == '\n' && char_index >= editor_blocks[block_index].source_range.start {
      counts[block_index] = counts[block_index] + 1
    }
    char_index = char_index + 1
  }
  counts
}

///|
/// One forward scan over the source producing BOTH the whole-source
/// content digest and the per-block newline counts — the document-open
/// path used to pay two separate full-source scans for these. The digest
/// is bit-identical to `rich_text_digest_string(seed, source)`.
fn markdown_document_source_digest_and_line_counts(
  source : String,
  editor_blocks : Array[MarkdownEditorBlock],
) -> (UInt64, Array[Int32]) {
  let counts : Array[Int32] = []
  for _ in editor_blocks {
    counts.push(1)
  }
  let digest = match markdown_editor_line_scan_cached_digest(source) {
    Some(digest) => digest
    None =>
      rich_text_digest_string(
        rich_text_digest_mix(0xcbf29ce484222325UL, source.length().to_uint64()),
        source,
      )
  }
  // Per-block newline counts from line structure: every line but the last
  // terminates in a '\n' at `line.end`, and shell-parse blocks are
  // line-aligned, so a two-pointer walk over (newline positions x block
  // ranges) reproduces the merged char-scan's `start <= p < end` counts
  // without touching the source again.
  let block_count = editor_blocks.length()
  if block_count > 0 {
    let lines = markdown_editor_line_scan_cached_lines(source)
    let mut block_index = 0
    let last_newline_index = lines.length() - 1
    for line_index in 0..<last_newline_index {
      let position = lines[line_index].end
      while block_index < block_count &&
            position >= editor_blocks[block_index].source_range.end {
        block_index = block_index + 1
      }
      if block_index < block_count &&
        position >= editor_blocks[block_index].source_range.start {
        counts[block_index] = counts[block_index] + 1
      }
    }
  }
  (digest, counts)
}

///|
/// Height index for an incremental apply: block heights depend only on
/// block content, so the unchanged prefix and suffix keep their previous
/// per-block height units and only the re-parse window is measured (its
/// source is decoded as a slice instead of the whole document). Operates
/// in place on `previous.height_index.blocks` (shared by reference): the
/// suffix records move only when the region size changed, their ranges
/// re-read from the already-shifted editor blocks, and the tops are
/// re-accumulated from the prefix base in one double-addition pass, so
/// the result is numerically identical to a full rebuild without
/// allocating a metric per block.
fn markdown_document_height_index_reuse(
  source : String,
  editor_blocks : Array[MarkdownEditorBlock],
  blocks : Array[MarkdownDocumentBlock],
  previous : MarkdownDocumentSession,
  window : MarkdownDocumentReindexWindow,
  dirty_range~ : MarkdownDocumentDirtyRange? = None,
  text_store~ : MarkdownDocumentTextStore? = None,
  structure_preserving~ : Bool = false,
) -> MarkdownDocumentHeightIndex {
  let metrics = previous.height_index.blocks
  let window_open = window.suffix_new_start > window.prefix_count
  // A structure-preserving edit keeps every line count, so the single
  // window block's heights are the previous metric's. The window decode
  // (a store read of the whole block span plus a newline walk) is what
  // made every keystroke inside a novel-shaped document O(document).
  let reuse_window_heights = structure_preserving &&
    window.suffix_shift == 0 &&
    window_open &&
    window.suffix_new_start - window.prefix_count == 1 &&
    window.prefix_count < metrics.length()
  let span_start = if window_open {
    editor_blocks[window.prefix_count].source_range.start
  } else {
    0
  }
  let span_end = if window_open {
    editor_blocks[window.suffix_new_start - 1].source_range.end
  } else {
    0
  }
  let window_chars : Array[Char] = if reuse_window_heights {
    []
  } else {
    match text_store {
      Some(store) =>
        // Bounded window read through the store: the full-source
        // char-offset walk (`offset_of_nth_char`) costs O(document) twice.
        store.text_of(span_start, span_end).to_array()
      None =>
        markdown_document_source_chars_in_range(
          source,
          markdown_editor_text_length(source),
          span_start,
          span_end,
        )
    }
  }
  // Window metrics first: fresh records (window-sized) carrying the
  // recomputed heights; tops are filled by the running pass below.
  let window_records : Array[MarkdownDocumentBlockHeightMetric] = []
  // Typing inside existing lines leaves every height identical and the
  // block count untouched, so the O(suffix) top re-accumulation below can
  // be skipped entirely — the dominant keystroke case on large documents.
  let mut heights_changed = false
  for index = window.prefix_count
      index < window.suffix_new_start
      index = index + 1 {
    let editor_block = editor_blocks[index]
    hot_path_height_metrics_recomputed.val = hot_path_height_metrics_recomputed.val +
      1
    let session_block = blocks[index]
    let previous_metric = if index < metrics.length() {
      Some(metrics[index])
    } else {
      // The edit grew the block table past the previous height index; the
      // new records count as changed.
      None
    }
    let (visual_height_units, source_height_units) = if reuse_window_heights {
      let metric = previous_metric.unwrap()
      (metric.visual_height_units, metric.source_height_units)
    } else {
      let source_height_units = markdown_document_source_range_line_count(
          window_chars,
          {
            start: editor_block.source_range.start - span_start,
            end: editor_block.source_range.end - span_start,
          },
        ).to_double() *
        1.42
      let visual_height_units = markdown_document_estimated_editor_block_height_units(
        editor_block,
      )
      (visual_height_units, source_height_units)
    }
    if !heights_changed &&
      (
        previous_metric is None ||
        ({
          let metric = previous_metric.unwrap()
          metric.source_height_units != source_height_units ||
          metric.visual_height_units != visual_height_units ||
          metric.block_id != session_block.id
        })
      ) {
      heights_changed = true
    }
    window_records.push({
      block_id: session_block.id,
      block_index: index,
      revision: session_block.revision,
      source_range: editor_block.source_range,
      visual_top_units: 0.0,
      visual_height_units,
      source_top_units: 0.0,
      source_height_units,
    })
  }
  // Move the suffix metrics into place, then refresh their identity and
  // offsets while re-accumulating the tops from the unchanged prefix base.
  markdown_document_shift_tail(
    metrics,
    window.suffix_new_start + window.suffix_shift,
    window.suffix_shift,
  )
  for offset, record in window_records {
    metrics[window.prefix_count + offset] = record
  }

  if !heights_changed && window.suffix_shift == 0 {
    // Heights inside the window are unchanged and the block count did not
    // move, so the suffix keeps its accumulated tops. The fresh window
    // records still need their tops filled from the prefix base — an
    // O(window) walk instead of the O(suffix) re-accumulation.
    let prefix_base = if window.prefix_count > 0 {
      let last = metrics[window.prefix_count - 1]
      (
        last.visual_top_units + last.visual_height_units,
        last.source_top_units + last.source_height_units,
      )
    } else {
      (0.0, 0.0)
    }
    let mut visual_top_units = prefix_base.0
    let mut source_top_units = prefix_base.1
    for index = window.prefix_count
        index < window.suffix_new_start
        index = index + 1 {
      let metric = metrics[index]
      metric.visual_top_units = visual_top_units
      metric.source_top_units = source_top_units
      visual_top_units = visual_top_units + metric.visual_height_units
      source_top_units = source_top_units + metric.source_height_units
    }
    // Refresh only the suffix metrics whose blocks the dirty ±1 edge
    // re-stamped (at most one block on each window edge).
    let dirty_start = match dirty_range {
      Some(range) => range.start_block
      None => metrics.length()
    }
    let dirty_end = match dirty_range {
      Some(range) => range.end_block
      None => -1
    }
    let refresh_start = if dirty_start > window.suffix_new_start {
      dirty_start
    } else {
      window.suffix_new_start
    }
    let refresh_end = if dirty_end < metrics.length() - 1 {
      dirty_end
    } else {
      metrics.length() - 1
    }
    for index = refresh_start; index <= refresh_end; index = index + 1 {
      metrics[index].revision = blocks[index].revision
    }
    let last = metrics[metrics.length() - 1]
    {
      visual_content_units: last.visual_top_units + last.visual_height_units,
      source_content_units: last.source_top_units + last.source_height_units,
      blocks: metrics,
    }
  } else {
    let prefix_base = if window.prefix_count > 0 {
      let last = metrics[window.prefix_count - 1]
      (
        last.visual_top_units + last.visual_height_units,
        last.source_top_units + last.source_height_units,
      )
    } else {
      (0.0, 0.0)
    }
    let mut visual_top_units = prefix_base.0
    let mut source_top_units = prefix_base.1
    for index = window.prefix_count; index < metrics.length(); index = index + 1 {
      let metric = metrics[index]
      metric.block_index = index
      metric.block_id = blocks[index].id
      metric.revision = blocks[index].revision
      metric.source_range = editor_blocks[index].source_range
      metric.visual_top_units = visual_top_units
      metric.source_top_units = source_top_units
      visual_top_units = visual_top_units + metric.visual_height_units
      source_top_units = source_top_units + metric.source_height_units
    }
    {
      visual_content_units: visual_top_units,
      source_content_units: source_top_units,
      blocks: metrics,
    }
  }
}

///|
fn markdown_document_height_index_block_at_units(
  index : MarkdownDocumentHeightIndex,
  y_units : Double,
  source_mode~ : Bool,
) -> Int32 {
  let count = index.blocks.length()
  if count == 0 {
    return -1
  }
  if y_units <= 0.0 {
    return 0
  }
  let mut low = 0
  let mut high = count - 1
  let mut answer = count - 1
  while low <= high {
    let mid = (low + high) / 2
    let metric = index.blocks[mid]
    let bottom = markdown_document_height_metric_top_units(metric, source_mode~) +
      markdown_document_height_metric_height_units(metric, source_mode~)
    if bottom >= y_units {
      answer = mid
      high = mid - 1
    } else {
      low = mid + 1
    }
  }
  answer
}

///|
fn markdown_document_height_index_source_offset_y(
  index : MarkdownDocumentHeightIndex,
  source_offset : Int32,
  base : @core.FontSpec,
  source_mode~ : Bool,
) -> Double {
  let count = index.blocks.length()
  if count == 0 {
    return 0.0
  }
  let mut low = 0
  let mut high = count - 1
  let mut answer = count
  while low <= high {
    let mid = (low + high) / 2
    let range = index.blocks[mid].source_range
    if source_offset <= range.end {
      answer = mid
      high = mid - 1
    } else {
      low = mid + 1
    }
  }
  if answer >= count {
    markdown_document_height_index_content_units(index, source_mode~) *
    base.size
  } else {
    markdown_document_height_metric_top_units(
      index.blocks[answer],
      source_mode~,
    ) *
    base.size
  }
}

///|
fn markdown_document_height_metric_top_units(
  metric : MarkdownDocumentBlockHeightMetric,
  source_mode~ : Bool,
) -> Double {
  if source_mode {
    metric.source_top_units
  } else {
    metric.visual_top_units
  }
}

///|
fn markdown_document_height_metric_height_units(
  metric : MarkdownDocumentBlockHeightMetric,
  source_mode~ : Bool,
) -> Double {
  if source_mode {
    metric.source_height_units
  } else {
    metric.visual_height_units
  }
}

///|
fn markdown_document_estimated_editor_block_height_units(
  editor_block : MarkdownEditorBlock,
) -> Double {
  // A blank source line renders as the paragraph separator when the caret is
  // not on it (see `markdown_editor_collapse_inactive_blank_gaps`), not as a
  // full text line, so the parse-time estimate uses the separator margin. The
  // alternation that turns every second blank line into a visible empty line
  // is deliberately not modelled here: the estimate only has to keep the
  // scroll geometry close and every blank line positive. A zero estimate
  // would be a real bug — the visible-block window is derived from these
  // units, and a block whose bottom is flush with the block before it can
  // never be selected by that search, so a zero-height block at the end of
  // the document would drop out of the window and take the caret's line with
  // it. Measured paint heights replace the estimate once a block is rendered.
  if markdown_document_editor_block_is_blank(editor_block) {
    return markdown_editor_blank_gap_line_height_scale()
  }
  let line_count = markdown_document_estimated_visual_line_count(editor_block)
  let line_height = markdown_document_estimated_line_height_units(
    editor_block.block.kind,
  )
  let inset_units = markdown_document_estimated_inset_units(
    editor_block.block.kind,
  )
  let mut height_units = line_height * line_count.to_double()
  if editor_block.block.kind is Table {
    height_units = max_double(height_units, 1.9 * line_count.to_double())
  }
  if markdown_document_block_has_image(editor_block.block) {
    height_units = max_double(height_units, 4.5)
  }
  height_units + inset_units.top + inset_units.bottom
}

///|
fn markdown_document_estimated_visual_line_count(
  editor_block : MarkdownEditorBlock,
) -> Int32 {
  let text_lines = markdown_editor_max_int(
    1,
    1 + markdown_document_newline_count(editor_block.block.text),
  )
  match editor_block.block.kind {
    CodeBlock =>
      match editor_block.block.code_language {
        Some(_) => text_lines + 1
        None => text_lines
      }
    _ => text_lines
  }
}

///|
fn markdown_document_estimated_line_height_units(
  kind : MarkdownBlockKind,
) -> Double {
  match kind {
    Heading(level) => markdown_heading_line_height_scale(level)
    CodeBlock => 1.1
    HorizontalRule => 1.0
    Table => 1.35
    FootnoteDefinition(_) => 1.45
    HtmlBlock | FrontMatter => 1.25
    Paragraph
    | UnorderedListItem
    | TaskListItem(_)
    | OrderedListItem(_)
    | Blockquote => 1.65
  }
}

///|
fn markdown_document_estimated_inset_units(
  kind : MarkdownBlockKind,
) -> @core.Insets {
  match kind {
    Heading(_) => { top: 0.6, right: 0.0, bottom: 0.3, left: 0.0, }
    Blockquote => { top: 0.43, right: 0.0, bottom: 0.86, left: 1.0, }
    CodeBlock => { top: 0.86, right: 1.0, bottom: 0.86, left: 1.0, }
    Table => { top: 0.43, right: 0.71, bottom: 0.43, left: 0.71, }
    FootnoteDefinition(_) =>
      { top: 0.14, right: 0.0, bottom: 0.14, left: 0.86, }
    HtmlBlock => { top: 0.29, right: 0.71, bottom: 0.29, left: 0.71, }
    FrontMatter => { top: 0.43, right: 0.71, bottom: 0.43, left: 0.71, }
    Paragraph => { top: 0.0, right: 0.0, bottom: 0.5, left: 0.0, }
    UnorderedListItem | TaskListItem(_) | OrderedListItem(_) | HorizontalRule =>
      @core.Insets::symmetric()
  }
}

///|

///|
/// Image blocks get a taller estimate. Shell blocks (no inline runs yet)
/// are covered by the raw-text `![` probe; materialized blocks keep the
/// exact inline check. This feeds the parse-time height estimate only —
/// measured heights replace it once a block is rendered.
fn markdown_document_block_has_image(block : MarkdownBlock) -> Bool {
  block.inlines.any(inline => inline.kind is Image) ||
  markdown_text_contains_image_marker(block.text)
}

///|
fn markdown_text_contains_image_marker(text : String) -> Bool {
  text.contains("![")
}

///|
fn markdown_document_newline_count(text : String) -> Int32 {
  let mut count = 0
  for ch in text {
    if ch == '\n' {
      count = count + 1
    }
  }
  count
}

///|
fn markdown_document_source_range_line_count(
  source_chars : Array[Char],
  range : MarkdownSourceRange,
) -> Int32 {
  if source_chars.length() == 0 {
    return 1
  }
  let start = markdown_editor_clamp_int(range.start, 0, source_chars.length())
  let end = markdown_editor_clamp_int(range.end, start, source_chars.length())
  let mut lines = 1
  for index in start..<end {
    if source_chars[index] == '\n' {
      lines = lines + 1
    }
  }
  lines
}

///|
fn markdown_document_source_chars_in_range(
  source : String,
  char_length : Int32,
  start : Int32,
  end : Int32,
) -> Array[Char] {
  let start = markdown_editor_clamp_int(start, 0, char_length)
  let end = markdown_editor_clamp_int(end, start, char_length)
  let source_length = source.length()
  let start_offset = if start == char_length {
    source_length
  } else {
    source.offset_of_nth_char(start).unwrap_or(source_length)
  }
  let end_offset = if end == char_length {
    source_length
  } else {
    source.offset_of_nth_char(end).unwrap_or(source_length)
  }
  source.exact_view(start=start_offset, end=end_offset).to_array()
}

///|
fn markdown_document_source_mode_block_to_rich_text(
  source_chars : Array[Char],
  source_char_offset : Int32,
  editor_block : MarkdownEditorBlock,
  base : @core.FontSpec,
) -> RichTextBlock {
  let source_length = source_chars.length()
  let start = markdown_editor_clamp_int(
    editor_block.source_range.start - source_char_offset,
    0,
    source_length,
  )
  let end = markdown_editor_clamp_int(
    editor_block.source_range.end - source_char_offset,
    start,
    source_length,
  )
  markdown_document_source_mode_block_to_rich_text_with_cache(
    String::from_array(source_chars[start:end]),
    editor_block,
    base,
    build=(editor_block, base) => {
      markdown_document_source_mode_block_to_rich_text_uncached(
        source_chars, source_char_offset, editor_block, base,
      )
    },
  )
}

///|
fn markdown_document_source_mode_block_to_rich_text_uncached(
  source_chars : Array[Char],
  source_char_offset : Int32,
  editor_block : MarkdownEditorBlock,
  base : @core.FontSpec,
) -> RichTextBlock {
  let source_length = source_chars.length()
  let start = markdown_editor_clamp_int(
    editor_block.source_range.start - source_char_offset,
    0,
    source_length,
  )
  let end = markdown_editor_clamp_int(
    editor_block.source_range.end - source_char_offset,
    start,
    source_length,
  )
  let text = String::from_array(source_chars[start:end])
  let range = markdown_core_range(editor_block.source_range)
  let font = {
    ..base,
    families: @core.FontFamilyStack::monospace(),
    size: base.size * 0.92,
  }
  RichTextBlock::new(
    runs=[RichTextRun::new(text~, font=Some(font), source_range=Some(range))],
    font=Some(font),
    source_range=Some(range),
    content_range=Some(range),
    line_height=Some(base.size * 1.42),
  )
}
