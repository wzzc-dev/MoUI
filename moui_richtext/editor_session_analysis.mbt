// Derived document views: outline, word and line counts, dirty range, and reveal selection, split 2026-12-16.

///|
/// Outline for an incremental apply: heading items before the re-parse
/// region are unchanged; items after it only shift by the character
/// delta; the region itself is rescanned. Blocks outside the window keep
/// their content, so their heading items survive untouched.
fn markdown_document_outline_after_edit(
  editor_blocks : Array[MarkdownEditorBlock],
  previous : MarkdownDocumentSession,
  window : MarkdownDocumentReindexWindow,
) -> Array[MarkdownEditorOutlineItem] {
  let items = previous.outline
  // Fast path: the re-parsed window contains no heading, the block count
  // did not change, and no previous item originated inside the replaced
  // region — the heading set is identical, so the previous array is
  // reused as-is with its offsets shifted in place (same shared-mutable
  // contract as the block ranges). The rebuild path below re-created
  // every item per keystroke on heading-heavy documents.
  let mut window_has_heading = false
  for index in window.prefix_count..<window.suffix_new_start {
    if editor_blocks[index].block.kind is Heading(_) {
      window_has_heading = true
      break
    }
  }
  // Items are sorted by source_start; binary-search the first item whose
  // heading could touch the replaced region.
  let mut low = 0
  let mut high = items.length() - 1
  let mut first_inside = items.length()
  while low <= high {
    let mid = (low + high) / 2
    if items[mid].source_start >= window.old_region_start {
      first_inside = mid
      high = mid - 1
    } else {
      low = mid + 1
    }
  }
  let item_inside_region = first_inside < items.length() &&
    items[first_inside].source_start < window.old_region_end
  if !window_has_heading && window.suffix_shift == 0 && !item_inside_region {
    if window.char_delta != 0 {
      for index = first_inside; index < items.length(); index = index + 1 {
        items[index].source_start = items[index].source_start +
          window.char_delta
      }
    }
    return items
  }
  let rebuilt : Array[MarkdownEditorOutlineItem] = []
  for item in items {
    if item.source_start < window.old_region_start {
      rebuilt.push(item)
    }
  }
  for index in window.prefix_count..<window.suffix_new_start {
    let editor_block = editor_blocks[index]
    match editor_block.block.kind {
      Heading(level) =>
        rebuilt.push({
          level,
          title: editor_block.block.text,
          source_start: editor_block.content_range.start,
        })
      _ => ()
    }
  }
  for item in items {
    if item.source_start >= window.old_region_end {
      rebuilt.push({
        level: item.level,
        title: item.title,
        source_start: item.source_start + window.char_delta,
      })
    }
  }
  rebuilt
}

///|
/// Word-start count inside `text`, given whether the character before it
/// is whitespace. Returns the count and whether the span ends in (or
/// starts in, if empty) whitespace — enough to stitch neighbouring spans.
fn markdown_document_word_starts_in(
  text : String,
  after_whitespace~ : Bool,
) -> (Int32, Bool) {
  let mut count = 0
  let mut whitespace = after_whitespace
  for ch in text {
    if ch.is_ascii_whitespace() {
      whitespace = true
    } else {
      if whitespace {
        count = count + 1
      }
      whitespace = false
    }
  }
  (count, whitespace)
}

///|
/// Word count after an incremental edit. A word starts at each
/// non-whitespace char preceded by whitespace (or at the document start),
/// and an edit only changes the start predicate inside the edited span
/// and at the first character after it — so the delta is exact: subtract
/// the starts counted for the deleted span (with the same left context),
/// add the ones for the replacement, and reconcile the boundary char that
/// follows.
fn markdown_document_word_count_after_edit(
  previous : MarkdownDocumentSession,
  window : MarkdownDocumentReindexWindow,
) -> Int32 {
  // The shared store already carries the post-edit text by the time the
  // bookkeeping runs: the left probe sits before the edit start (its char
  // is untouched by the splice) and the right probe is taken after the
  // replacement instead of after the deleted span.
  let before = previous.text_store.char_at(window.edit_start - 1)
  let before_whitespace = match before {
    None => true
    Some(ch) => ch.is_ascii_whitespace()
  }
  let (old_starts, old_ends_whitespace) = markdown_document_word_starts_in(
    window.deleted,
    after_whitespace=before_whitespace,
  )
  let (new_starts, new_ends_whitespace) = markdown_document_word_starts_in(
    window.replacement,
    after_whitespace=before_whitespace,
  )
  let replacement_length = markdown_editor_text_length(window.replacement)
  let after = previous.text_store.char_at(
    window.edit_start + replacement_length,
  )
  let boundary = match after {
    Some(ch) if !ch.is_ascii_whitespace() =>
      (
        if old_ends_whitespace {
          1
        } else {
          0
        },
        if new_ends_whitespace {
          1
        } else {
          0
        },
      )
    Some(_) | None => (0, 0)
  }
  previous.word_count - old_starts - boundary.0 + new_starts + boundary.1
}

///|
/// Line count after an incremental edit: lines equal newline count plus
/// one (zero for the empty document), and the newline count only changes
/// by what the edit deleted and inserted.
fn markdown_document_line_count_after_edit(
  previous : MarkdownDocumentSession,
  source : String,
  window : MarkdownDocumentReindexWindow,
) -> Int32 {
  let previous_newlines = if previous.line_count == 0 {
    0
  } else {
    previous.line_count - 1
  }
  if source == "" {
    0
  } else {
    previous_newlines -
    markdown_document_newline_count(window.deleted) +
    markdown_document_newline_count(window.replacement) +
    1
  }
}

///|
fn markdown_document_dirty_range(
  transaction : MarkdownEditTransaction,
  blocks : Array[MarkdownEditorBlock],
) -> MarkdownDocumentDirtyRange? {
  if blocks.length() == 0 {
    return None
  }
  let source_start = transaction.edit_range.start
  let inserted_length = markdown_editor_text_length(transaction.replacement)
  let source_end = source_start + inserted_length
  let context_all = markdown_document_transaction_needs_global_context(
    transaction,
  )
  if context_all {
    return Some({
      start_block: 0,
      end_block: blocks.length() - 1,
      source_start: 0,
      source_end: markdown_editor_text_length(transaction.source),
    })
  }
  let mut start_block = -1
  let mut end_block = -1
  // Blocks tile the source in ascending order, so the blocks touching the
  // edited range form a contiguous run: binary-search the first block
  // whose end reaches the edit start (any touching block must satisfy
  // that), then walk forward only while the touch holds.
  let mut low = 0
  let mut high = blocks.length() - 1
  let mut first = blocks.length()
  while low <= high {
    let mid = (low + high) / 2
    if blocks[mid].source_range.end >= source_start {
      first = mid
      high = mid - 1
    } else {
      low = mid + 1
    }
  }
  let mut index = first
  while index < blocks.length() {
    let block = blocks[index]
    if !markdown_document_ranges_touch(
        block.source_range.start,
        block.source_range.end,
        source_start,
        source_end,
      ) {
      break
    }
    if start_block < 0 {
      start_block = index
    }
    end_block = index
    index = index + 1
  }
  if start_block < 0 {
    start_block = markdown_document_block_index_after_source(
      blocks, source_start,
    )
    end_block = start_block
  }
  start_block = markdown_editor_clamp_int(
    start_block - 1,
    0,
    blocks.length() - 1,
  )
  end_block = markdown_editor_clamp_int(
    end_block + 1,
    start_block,
    blocks.length() - 1,
  )
  Some({ start_block, end_block, source_start, source_end, })
}

///|
fn markdown_document_transaction_needs_global_context(
  transaction : MarkdownEditTransaction,
) -> Bool {
  // The transaction already carries the removed text, so this never
  // slices the (potentially multi-megabyte) source per keystroke.
  let text = transaction.replacement + transaction.deleted
  text.contains("```") ||
  text.contains("~~~") ||
  text.contains("]:") ||
  text.has_prefix("---")
}

///|
fn markdown_document_ranges_touch(
  start_a : Int32,
  end_a : Int32,
  start_b : Int32,
  end_b : Int32,
) -> Bool {
  if start_b == end_b {
    start_b >= start_a && start_b <= end_a
  } else {
    start_a <= end_b && end_a >= start_b
  }
}

///|
fn markdown_document_block_index_after_source(
  blocks : Array[MarkdownEditorBlock],
  source_offset : Int32,
) -> Int32 {
  for index, block in blocks {
    if source_offset <= block.source_range.end {
      return index
    }
  }
  blocks.length() - 1
}

///|
/// Slack past a run's visible text that a reveal span can still reach: the
/// closing markers and a link or image target, which the run's source range
/// does not cover.
const MARKDOWN_EDITOR_REVEAL_TARGET_SLACK : Int32 = 4096

///|
/// Whether a run is close enough to the reveal anchor that a marker span could
/// be active on it. A run with no source range cannot be judged, so it is
/// treated as near — that keeps the un-ranged case on the original path.
fn markdown_editor_run_near_reveal_anchor(
  run : RichTextRun,
  anchor : Int32,
) -> Bool {
  match run.source_range {
    Some(range) =>
      anchor >= range.start - 2 &&
      anchor <= range.end + MARKDOWN_EDITOR_REVEAL_TARGET_SLACK
    None => true
  }
}

///|
fn markdown_document_session_reveal_selection(
  source : String,
  document : RichTextDocument,
  selection : MarkdownEditorSelection,
) -> RichTextDocument {
  let blocks : Array[RichTextBlock] = []
  let reveal_anchor = match
    markdown_editor_active_selection(selection.selection) {
    Some(range) => range.start
    None => selection.caret
  }
  for block in document.blocks {
    // The inline marker probes read only around one run, so each touched
    // run gets a block-sized char window instead of a whole-document array.
    let block_source_end = match block.source_range {
      Some(source_range) => source_range.end
      None => 0
    }
    let block_source_start = match block.source_range {
      Some(source_range) => source_range.start
      None => 0
    }
    // Revealing only ever touches the block the anchor sits in: a marker span
    // is revealed because the caret is inside it, and a span cannot leave its
    // block. Every other block passes through untouched, which matters because
    // this pass runs on every window query — a soft-wrapped paragraph carries
    // one run per source line, so walking them all made each query proportional
    // to the document. The one-character slack absorbs a collapsed caret
    // resting against a block edge.
    if reveal_anchor + 1 < block_source_start ||
      reveal_anchor > block_source_end + 1 {
      blocks.push(block)
      continue
    }
    // One decoded window per block, shared by every run: a soft-wrapped
    // paragraph carries one run per source line, and rebuilding the window
    // per run cost the whole block each time.
    let chars = if block.runs.length() > 0 {
      Some(
        markdown_editor_block_source_chars_near(
          source, block_source_start, block_source_end,
        ),
      )
    } else {
      None
    }
    let runs : Array[RichTextRun] = []
    for run in block.runs {
      runs.push(
        match chars {
          Some(chars) =>
            // Only a run the anchor sits in (or beside) can carry an active
            // marker span. This pass runs on every window query, and a
            // soft-wrapped paragraph carries one run per source line, so
            // probing all of them made each frame walk the whole document.
            if markdown_editor_run_near_reveal_anchor(run, reveal_anchor) {
              markdown_editor_reveal_active_inline_run(
                source,
                chars~,
                selection,
                run,
              )
            } else {
              run
            }
          None => run
        },
      )
    }
    blocks.push(
      markdown_editor_reveal_active_block_marker(source, selection, {
        ..block,
        runs,
      }),
    )
  }
  RichTextDocument::new(blocks~)
}
