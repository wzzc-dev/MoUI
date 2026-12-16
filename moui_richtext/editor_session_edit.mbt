// Session edit application: incremental and in-line apply, fence and cluster safety, and the line index, split 2026-12-16.

///|
pub fn MarkdownDocumentSession::apply(
  self : MarkdownDocumentSession,
  transaction : MarkdownEditTransaction,
) -> MarkdownDocumentSession {
  // Splicing `replacement` over `deleted` at one range yields the previous
  // source exactly when the two strings are equal, so the O(doc) whole-source
  // compare only has to run for the (rare) no-op re-commit case.
  if transaction.replacement == transaction.deleted &&
    transaction.source == self.source() {
    return self
  }
  match markdown_document_session_apply_incremental(self, transaction) {
    Some(next) => next
    None => {
      hot_path_full_parse_count.val = hot_path_full_parse_count.val + 1
      markdown_document_line_index_invalidate()
      let blocks = parse_markdown_editor_blocks(transaction.source)
      let dirty = markdown_document_dirty_range(transaction, blocks)
      let session = markdown_document_session_from_blocks(
        transaction.source,
        blocks,
        previous=Some(self),
        revision=self.revision + 1,
        parse_count=self.parse_count + 1,
        dirty_range=dirty,
      )
      // Keep the next keystroke off the definition-cache miss path.
      markdown_document_session_seed_definitions(
        transaction.source,
        source_length=session.source_length,
        source_digest=session.source_digest,
      )
      session
    }
  }
}

///|
/// Structure-preserving incremental apply: an edit (insert, delete,
/// replace) that stays strictly inside one line of a single paragraph
/// block and leaves that line ordinary paragraph text. The line-level
/// check below rejects exactly the edits a re-parse would answer with a
/// different block list (a line turned blank, a setext underline, a fence
/// or marker prefix), so the block list is reproduced by splicing the
/// text and shifting absolute ranges — no region re-parse, no window
/// decode. That is what keeps typing and backspacing responsive on a
/// document whose text collapses into one huge block, where both would
/// walk megabytes per keystroke. Returns None when the edit does not
/// qualify; the caller then re-parses the region as before.
fn markdown_document_session_apply_in_line_edit(
  session : MarkdownDocumentSession,
  transaction : MarkdownEditTransaction,
  cluster : MarkdownDocumentEditCluster,
  delta~ : Int32,
) -> MarkdownDocumentSession? {
  // Upstream newlines_safe already rejected edits touching a newline for
  // non-fence clusters, so the edit provably stays on one line.
  if transaction.replacement.contains("\n") ||
    transaction.deleted.contains("\n") {
    return None
  }
  if cluster.start_index != cluster.end_index {
    return None
  }
  let editor_block = session.editor_blocks[cluster.start_index]
  let table_edit = editor_block.block.kind is Table
  if !(editor_block.block.kind is Paragraph) && !table_edit {
    return None
  }
  // A table's row/column structure is the pipe layout; a cell-text edit that
  // does not add or remove a pipe keeps that structure exactly.
  if table_edit &&
    (transaction.replacement.contains("|") || transaction.deleted.contains("|")) {
    return None
  }
  let edit_start = transaction.edit_range.start
  let edit_end = transaction.edit_range.end
  // The edit must land inside the block's own content.
  if edit_start < editor_block.content_range.start ||
    edit_end > editor_block.content_range.end {
    return None
  }
  // Not at a line start: line starts decide classification (markers,
  // setext underlines), and this path does not re-classify them. An O(1)
  // read — a line start is the document start or the character right
  // after a newline — with no dependence on the line-scan cache, which
  // the region re-parse of a previous keystroke leaves holding a region
  // slice, not this document.
  let before = if edit_start == 0 {
    Some('\n')
  } else {
    session.text_store.char_at(edit_start - 1)
  }
  if before is Some('\n') {
    return None
  }
  // The splice below assumes the block text is the block's own source
  // slice; paragraph blocks are built that way (shell and full parse
  // alike). Anything else falls back to the re-parse.
  if !table_edit &&
    markdown_editor_text_length(editor_block.block.text) !=
    editor_block.content_range.end - editor_block.content_range.start {
    return None
  }
  // The edited line, post-edit, must still classify as ordinary paragraph
  // text under the same cheap rules the parser uses; otherwise the
  // re-parse would split or retag the block and only it may answer.
  let index = markdown_document_session_line_index(session)
  let source_length = session.source_length
  let mut low = 0
  let mut high = index.length() - 1
  let mut line_k = 0
  while low <= high {
    let mid = low + (high - low) / 2
    if index[mid] <= edit_start {
      line_k = mid
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  let line_start = index[line_k]
  let line_end = if line_k + 1 < index.length() {
    index[line_k + 1] - 1
  } else {
    source_length
  }
  let pre_line = session.text_store.text_of(line_start, line_end)
  let in_start = edit_start - line_start
  let in_end = edit_end - line_start
  let post_line = markdown_editor_substring(pre_line, 0, in_start) +
    transaction.replacement +
    markdown_editor_substring(
      pre_line,
      in_end,
      markdown_editor_text_length(pre_line),
    )
  let post_view = post_line.exact_view(start=0, end=post_line.length())
  if !table_edit && markdown_editor_line_text_is_blank(post_view) {
    return None
  }
  if !table_edit &&
    markdown_editor_shell_line_may_open_fence(post_view) &&
    markdown_editor_opening_code_fence_marker(post_view) is Some(_) {
    return None
  }
  if !table_edit && markdown_editor_shell_line_may_open_html(post_view) {
    let probe : Array[MarkdownLine] = [
      { text: post_view, start: line_start, end: line_end, },
    ]
    if markdown_editor_html_block_at(probe, 0) is Some(_) {
      return None
    }
  }
  if !table_edit && markdown_editor_setext_underline_level(post_view) is Some(_) {
    return None
  }
  if !table_edit && !(markdown_editor_shell_structural_kind(post_view) is None) {
    return None
  }
  let old_source_start = editor_block.source_range.start
  let old_source_end = editor_block.source_range.end
  let content_start = editor_block.content_range.start
  let content_end = editor_block.content_range.end
  // A table block stores normalized preview text, not its source slice, so a
  // cell edit cannot splice `block.text`. Re-parse just the table's new source
  // slice before mutating the store; a failed parse falls back cleanly.
  let parsed_table : MarkdownEditorBlock? = if table_edit {
    let table_source = markdown_editor_substring(
      transaction.source,
      old_source_start,
      old_source_end + delta,
    )
    let mut parsed : MarkdownEditorBlock? = None
    for editor in parse_markdown_editor_blocks(table_source) {
      if editor.block.kind is Table {
        parsed = Some(editor)
        break
      }
    }
    match parsed {
      Some(_) => parsed
      None => return None
    }
  } else {
    None
  }
  // Advance the live text store first: every read below (probes, splices)
  // sees the post-edit text, same contract as the region re-parse path.
  session.text_store.edit(transaction.edit_range, transaction.replacement)
  session.text_store.seed(transaction.source)
  // Splice the text into the block and shift its absolute ranges. The
  // block drops its inline runs (shell shape, matching the open path):
  // the visible window re-parses whatever lines it renders.
  session.editor_blocks[cluster.start_index] = if table_edit {
    {
      block: parsed_table.unwrap().block,
      source_range: { start: old_source_start, end: old_source_end + delta, },
      content_range: { start: content_start, end: content_end + delta, },
    }
  } else {
    let offset_in_text = edit_start - content_start
    let edit_end_in_text = edit_end - content_start
    let next_text = markdown_editor_substring(
        editor_block.block.text,
        0,
        offset_in_text,
      ) +
      transaction.replacement +
      markdown_editor_substring(
        editor_block.block.text,
        edit_end_in_text,
        markdown_editor_text_length(editor_block.block.text),
      )
    {
      block: { ..editor_block.block, text: next_text, inlines: [], },
      source_range: { start: old_source_start, end: old_source_end + delta, },
      content_range: { start: content_start, end: content_end + delta, },
    }
  }
  // Maintain the document line index in place: line starts after the edit
  // shift by the delta (the edit cannot add or remove a line, and no line
  // starts at the edit point).
  let cached_index = markdown_document_line_index.val
  if cached_index.0 == session.document_identity && delta != 0 {
    let starts = cached_index.1
    let mut low = 0
    let mut high = starts.length()
    while low < high {
      let mid = low + (high - low) / 2
      if starts[mid] <= edit_start {
        low = mid + 1
      } else {
        high = mid
      }
    }
    for i = low; i < starts.length(); i = i + 1 {
      starts[i] = starts[i] + delta
    }
  }
  // Shift the suffix blocks' shared range objects by the edit delta, in
  // place, exactly like the region re-parse path: editor-block records,
  // block records and height metrics all reference the same range
  // objects, so one in-place shift keeps every view consistent. This must
  // run before the dirty-range computation reads the post-edit tiling.
  if delta != 0 {
    for index = cluster.start_index + 1
        index < session.editor_blocks.length()
        index = index + 1 {
      let suffix_block = session.editor_blocks[index]
      suffix_block.source_range.start = suffix_block.source_range.start + delta
      suffix_block.source_range.end = suffix_block.source_range.end + delta
      suffix_block.content_range.start = suffix_block.content_range.start +
        delta
      suffix_block.content_range.end = suffix_block.content_range.end + delta
    }
  }
  let window : MarkdownDocumentReindexWindow = {
    previous_source_digest: session.source_digest,
    previous_source_length: session.source_length,
    prefix_count: cluster.start_index,
    suffix_new_start: cluster.start_index + 1,
    suffix_shift: 0,
    old_region_start: old_source_start,
    old_region_end: old_source_end,
    edit_start,
    deleted: transaction.deleted,
    replacement: transaction.replacement,
    char_delta: delta,
  }
  let dirty = markdown_document_dirty_range(transaction, session.editor_blocks)
  // Same identity update the region re-parse path performs: the
  // single-block window matches by position (id preserved, revision
  // bumped), and the fingerprint is recomputed so the session keeps
  // ending in exactly the state a from-scratch parse has.
  let assigned = markdown_document_assign_blocks_reuse(
    session.editor_blocks,
    session,
    window,
    next_id=session.next_block_id,
    dirty_range=dirty,
  )
  let word_count = markdown_document_word_count_after_edit(session, window)
  let line_count = markdown_document_line_count_after_edit(
    session,
    transaction.source,
    window,
  )
  let height_reuse_ok = session.height_index.blocks.length() ==
    session.blocks.length()
  let height_index = markdown_document_height_index(
    transaction.source,
    session.editor_blocks,
    assigned.blocks,
    previous=Some(session),
    reuse=Some(window),
    reuse_ok=height_reuse_ok,
    dirty_range=dirty,
    text_store=Some(session.text_store),
    structure_preserving=true,
  )
  let outline = markdown_document_outline_after_edit(
    session.editor_blocks,
    session,
    window,
  )
  let next_source_digest = markdown_document_edit_digest(
    session.source_digest,
    length=session.source_length + delta,
    start=transaction.edit_range.start,
    deleted="",
    replacement=transaction.replacement,
  )
  // The upstream incremental-safety guard already proved this edit cannot
  // change the definition set, so publish the previous set under the new
  // (length, digest) key like the region re-parse path does.
  markdown_reference_definitions_cache_store_keyed(
    source_length=transaction.source.length(),
    source_digest=next_source_digest,
    markdown_reference_definitions_cached_keyed(
      transaction.previous_source,
      source_length=transaction.previous_source.length(),
      source_digest=session.source_digest,
    ),
  )
  let revision = session.revision + 1
  markdown_document_last_rebase.val = (revision, Some(window))
  hot_path_in_line_apply_count.val = hot_path_in_line_apply_count.val + 1
  Some({
    text_store: session.text_store,
    source_length: session.text_store.length(),
    source_digest: next_source_digest,
    document_identity: session.document_identity,
    blocks: assigned.blocks,
    editor_blocks: session.editor_blocks,
    line_count,
    word_count,
    reading_minutes: markdown_editor_reading_minutes(word_count),
    active_heading: session.active_heading,
    metadata_title: session.metadata_title,
    metadata_tags: session.metadata_tags,
    outline,
    revision,
    parse_count: session.parse_count + 1,
    next_block_id: assigned.next_id,
    dirty_range: dirty,
    height_index,
    layout_cache: None,
    rich_text_palette: session.rich_text_palette,
    wiki_links: session.wiki_links,
  })
}

///|
/// Incremental `apply`: re-parse only the blank-line-delimited block
/// cluster containing the edit, rebase the re-parsed region into new
/// source offsets, and shift the untouched suffix blocks by the edit
/// delta. Returns None when the full-document parse is required:
/// structural context markers (fences, `]:`, leading `---`), edits
/// carrying reference-definition characters (the definition set is a
/// whole-source property), and edits inside front matter. Edits that
/// touch newlines also force the full parse (they can merge or split
/// clusters) — with one fence-aware exception: a keystroke that stays
/// strictly inside a fenced code block (never touching its opener or
/// closer line, never typing fence characters) keeps the fence exactly
/// as bounded as it was, newlines included, so typing code re-parses
/// just the one fenced block.
fn markdown_document_session_apply_incremental(
  session : MarkdownDocumentSession,
  transaction : MarkdownEditTransaction,
) -> MarkdownDocumentSession? {
  let deleted = session.text_store.text_of(
    transaction.edit_range.start,
    transaction.edit_range.end,
  )
  let blocks = session.editor_blocks
  let edit_in_front_matter = blocks.length() > 0 &&
    blocks[0].block.kind is FrontMatter &&
    transaction.edit_range.start <= blocks[0].source_range.end
  if blocks.length() == 0 ||
    edit_in_front_matter ||
    !markdown_document_transaction_incremental_safe(transaction, deleted) {
    hot_path_incremental_fallback_count.val = hot_path_incremental_fallback_count.val +
      1
    return None
  }
  match markdown_document_edit_cluster(session.editor_blocks, transaction) {
    Some(cluster) => {
      // The cluster is re-parseable on its own only when its swallowable
      // blocks (currently code fences) are entered strictly from the
      // inside; that single decision also licenses newline edits, which
      // a fence swallows.
      let interior_fence_edit = cluster_interior_fence_edit(
        session.editor_blocks,
        cluster,
        transaction,
        deleted,
      )
      let delta = markdown_editor_text_length(transaction.replacement) -
        markdown_editor_text_length(deleted)
      // Structure-preserving fast path first: a same-line edit inside one
      // paragraph or one table block is provably local, even though a table
      // cluster is otherwise refused by the stitcher below (its rows depend
      // on pipe counts). The helper rejects newlines, line-start edits, and
      // table edits that touch a pipe.
      match
        markdown_document_session_apply_in_line_edit(
          session,
          transaction,
          cluster,
          delta~,
        ) {
        Some(next) => return Some(next)
        None => ()
      }
      guard markdown_document_newlines_safe(
          transaction,
          deleted,
          interior_fence_edit~,
        ) &&
        markdown_document_region_can_stitch(
          session.editor_blocks,
          cluster,
          interior_fence_edit~,
        ) else {
        hot_path_incremental_fallback_count.val = hot_path_incremental_fallback_count.val +
          1
        return None
      }
      let region_end = if cluster.end_index >=
        session.editor_blocks.length() - 1 {
        session.source_length
      } else {
        cluster.end_block_end
      }
      // The session text store is the document's live text: advance it in
      // place once per apply, then adopt the string the control already
      // materialized so the whole text stays a free read. Every read the
      // bookkeeping needs from the old text (`deleted` above) happened
      // before this point.
      session.text_store.edit(transaction.edit_range, transaction.replacement)
      session.text_store.seed(transaction.source)
      let region_slice = session.text_store.text_of(
        cluster.start_block_start,
        markdown_editor_min_int(
          region_end + delta,
          session.source_length + delta,
        ),
      )
      // Definitions keyed by the previous session's (length, digest) pair:
      // no multi-megabyte map-key hashing on the hot path.
      let definitions = markdown_reference_definitions_cached_keyed(
        transaction.previous_source,
        source_length=transaction.previous_source.length(),
        source_digest=session.source_digest,
      )
      // Shell parse for the re-parsed region, matching the open path's
      // session shape: block boundaries are exact, inline runs materialize
      // on demand (the visible window slices and parses its own lines;
      // caret geometry materializes its neighborhood). Parsing the region
      // with inlines made every keystroke inside a document whose text
      // collapses into one block re-parse megabytes of runs — the typing
      // lag on novel-shaped files.
      let reparsed = parse_markdown_editor_blocks_with_definitions(
        region_slice,
        definitions=Some(definitions),
        parse_inlines=false,
      )
      // In-place window splice on the shared editor-block table (same
      // contract as the text store): the prefix keeps its records, the
      // re-parsed region replaces its slice, and the suffix records move
      // only when the region size changed while their absolute offsets
      // shift by `delta`. No per-suffix-block record is allocated.
      let editor_blocks = session.editor_blocks
      let old_region_count = cluster.end_index - cluster.start_index + 1
      let index_shift = reparsed.length() - old_region_count
      markdown_document_shift_tail(
        editor_blocks,
        cluster.end_index + 1,
        -index_shift,
      )
      for offset, block in reparsed {
        editor_blocks[cluster.start_index + offset] = {
          block: block.block,
          source_range: {
            start: block.source_range.start + cluster.start_block_start,
            end: block.source_range.end + cluster.start_block_start,
          },
          content_range: {
            start: block.content_range.start + cluster.start_block_start,
            end: block.content_range.end + cluster.start_block_start,
          },
        }
      }
      if delta != 0 {
        let suffix_start = cluster.start_index + reparsed.length()
        for i = suffix_start; i < editor_blocks.length(); i = i + 1 {
          let editor_block = editor_blocks[i]
          // In-place int writes: this loop runs once per keystroke over the
          // blocks after the edit, so a fresh range record per block here
          // meant ~100k allocations per keystroke on the stress fixture.
          editor_block.source_range.start = editor_block.source_range.start +
            delta
          editor_block.source_range.end = editor_block.source_range.end + delta
          editor_block.content_range.start = editor_block.content_range.start +
            delta
          editor_block.content_range.end = editor_block.content_range.end +
            delta
        }
      }
      let stitched = editor_blocks
      // The region re-parse can merge, split or retag lines; the line
      // index must be rebuilt from the next source on demand.
      markdown_document_line_index_invalidate()
      hot_path_region_reparse_count.val = hot_path_region_reparse_count.val + 1
      // The guard above proved this edit cannot change the whole-source
      // definition set, so publish the previous set under the edited
      // source's (length, digest) key; the next keystroke's lookup then
      // hits instead of re-running the whole-document definition parse.
      // The edited source's digest is computed once here and reused by the
      // session construction below.
      let next_source_digest = markdown_document_edit_digest(
        session.source_digest,
        length=session.source_length + delta,
        start=transaction.edit_range.start,
        deleted~,
        replacement=transaction.replacement,
      )
      markdown_reference_definitions_cache_store_keyed(
        source_length=transaction.source.length(),
        source_digest=next_source_digest,
        definitions,
      )
      let dirty = markdown_document_dirty_range(transaction, stitched)
      let reindex : MarkdownDocumentReindexWindow = {
        previous_source_digest: session.source_digest,
        previous_source_length: session.source_length,
        prefix_count: cluster.start_index,
        suffix_new_start: cluster.start_index + reparsed.length(),
        suffix_shift: cluster.end_index +
        1 -
        (cluster.start_index + reparsed.length()),
        old_region_start: cluster.start_block_start,
        old_region_end: region_end,
        edit_start: transaction.edit_range.start,
        deleted,
        replacement: transaction.replacement,
        char_delta: delta,
      }
      markdown_document_session_from_blocks(
        transaction.source,
        stitched,
        previous=Some(session),
        revision=session.revision + 1,
        parse_count=session.parse_count + 1,
        dirty_range=dirty,
        reindex=Some(reindex),
        source_digest=Some(next_source_digest),
        text_store=Some(session.text_store),
      )
      |> Some
    }
    None => {
      hot_path_incremental_fallback_count.val = hot_path_incremental_fallback_count.val +
        1
      None
    }
  }
}

///|
/// True when a transaction can be handled incrementally: no structural
/// context markers and no reference-definition characters (`[`, `]`, `:`)
/// that could change the whole-source definition set or a link span
/// inside a block. Newline safety is decided once the edit cluster is
/// known (`markdown_document_newlines_safe`), because a newline inside a
/// fenced block is structurally inert.
fn markdown_document_transaction_incremental_safe(
  transaction : MarkdownEditTransaction,
  deleted : String,
) -> Bool {
  !markdown_document_transaction_needs_global_context(transaction) &&
  !markdown_document_text_may_touch_reference_definition(
    transaction.replacement,
  ) &&
  !markdown_document_text_may_touch_reference_definition(deleted)
}

///|
/// The fence edit keeps the block's span iff it (a) types or deletes no
/// fence character, (b) starts strictly after the opener line — a change
/// on the opener can stop it opening a fence — and (c) stays strictly
/// before the closer line — typing on the closer stops it closing, which
/// would make the fence swallow the rest of the document. An unclosed
/// fence running to the end of the source has no closer line to protect,
/// so its last (interior) line is editable.
fn markdown_document_fence_edit_is_interior(
  editor_block : MarkdownEditorBlock,
  transaction : MarkdownEditTransaction,
  deleted : String,
) -> Bool {
  editor_block.block.kind is CodeBlock &&
  !markdown_document_edit_text_has_fence_char(transaction.replacement) &&
  !markdown_document_edit_text_has_fence_char(deleted) &&
  markdown_document_fence_interior_bounds(editor_block, transaction)
}

///|
/// One forward pass over the fence block's source: remember the end of
/// the opener line (first newline at or after the block start) and the
/// start of the last line together with whether that last line is
/// fence-character-only. The edit range must live in
/// `[opener_end, closer_start)`; an unclosed fence that runs to the end
/// of the source (and whose last line is not fence-only) has no closer
/// line, so its bound is the block end itself.
fn markdown_document_fence_interior_bounds(
  editor_block : MarkdownEditorBlock,
  transaction : MarkdownEditTransaction,
) -> Bool {
  let previous = transaction.previous_source
  let previous_length = markdown_editor_text_length(previous)
  let range = editor_block.source_range
  let iterator = previous.iter()
  let mut index = 0
  let mut opener_end = -1
  let mut last_line_start = range.start
  let mut last_line_fence_only = true
  let mut scanning = true
  while scanning {
    match iterator.next() {
      Some(ch) => {
        // A trailing newline may or may not belong to the block range;
        // treat it as line terminator, never as line content, so the
        // closer-line logic works for either parser convention.
        if index == range.end - 1 && ch == '\n' {

        } else if ch == '\n' {
          if index >= range.start && opener_end < 0 {
            opener_end = index + 1
          }
          if index >= range.start && index < range.end {
            last_line_start = index + 1
            last_line_fence_only = true
          }
        } else if index >= range.start &&
          index < range.end &&
          !(ch == ' ' || ch == '\t' || ch == '`' || ch == '~') {
          last_line_fence_only = false
        }
        index = index + 1
        if index >= range.end && opener_end >= 0 {
          scanning = false
        }
      }
      None => scanning = false
    }
  }
  if opener_end < 0 {
    opener_end = range.end
  }
  let closed_fence = range.end < previous_length || last_line_fence_only
  let closer_start = if closed_fence { last_line_start } else { range.end }
  let end_ok = if closed_fence {
    transaction.edit_range.end < closer_start
  } else {
    // Unclosed fence: the document tail is still interior code, so an
    // edit ending exactly at the block end is fine too.
    transaction.edit_range.end <= closer_start
  }
  transaction.edit_range.start >= opener_end && end_ok
}

///|
fn markdown_document_edit_text_has_fence_char(text : String) -> Bool {
  text.contains("`") || text.contains("~")
}

///|
/// Edits touching newlines can merge or split blank-line clusters and
/// are only safe inside a fenced code block, which swallows them.
fn markdown_document_newlines_safe(
  transaction : MarkdownEditTransaction,
  deleted : String,
  interior_fence_edit~ : Bool,
) -> Bool {
  interior_fence_edit ||
  !(transaction.replacement.contains("\n") || deleted.contains("\n"))
}

///|
/// True when every swallowable block in the cluster (fences, HTML,
/// tables, footnote definitions) keeps its span across the edit: re-
/// parsing the cluster then reproduces the suffix boundary exactly. Only
/// code fences admit this, and only for strictly-interior edits (already
/// decided once as `interior_fence_edit`); HTML blocks, tables, and
/// footnote definitions always force the full-parse fallback.
fn markdown_document_region_can_stitch(
  blocks : Array[MarkdownEditorBlock],
  cluster : MarkdownDocumentEditCluster,
  interior_fence_edit~ : Bool,
) -> Bool {
  for index in cluster.start_index..<=cluster.end_index {
    match blocks[index].block.kind {
      CodeBlock if interior_fence_edit => ()
      CodeBlock | HtmlBlock | Table | FootnoteDefinition(_) => return false
      _ => ()
    }
  }
  true
}

///|
/// True when the whole cluster is a single code fence and the edit stays
/// strictly in its interior (never on the opener or closer line, no
/// fence characters typed or deleted). The fence then keeps exactly the
/// span it had, newlines included.
fn cluster_interior_fence_edit(
  blocks : Array[MarkdownEditorBlock],
  cluster : MarkdownDocumentEditCluster,
  transaction : MarkdownEditTransaction,
  deleted : String,
) -> Bool {
  cluster.start_index == cluster.end_index &&
  markdown_document_fence_edit_is_interior(
    blocks[cluster.start_index],
    transaction,
    deleted,
  )
}

///|
fn markdown_document_text_may_touch_reference_definition(text : String) -> Bool {
  text.contains("[") || text.contains("]") || text.contains(":")
}

///|
priv struct MarkdownDocumentEditCluster {
  start_index : Int32
  end_index : Int32
  start_block_start : Int32
  end_block_end : Int32
}

///|
/// The exact block reindexing an incremental apply produced: new blocks
/// `[0, prefix_count)` are content-identical to the previous blocks at the
/// same index, new blocks `[suffix_new_start, n)` are content-identical to
/// previous blocks at `index + suffix_shift`, and the window between them
/// is the re-parsed region (previous-source coordinates
/// `[old_region_start, old_region_end)`). Derived bookkeeping — block
/// fingerprints, height metrics, outline, word/line counts — may reuse the
/// previous session's results outside the window and recompute only inside
/// it. `edit_start`/`deleted`/`replacement`/`char_delta` describe the
/// character edit itself, which the count deltas need.
priv struct MarkdownDocumentReindexWindow {
  previous_source_digest : UInt64
  previous_source_length : Int32
  prefix_count : Int32
  suffix_new_start : Int32
  suffix_shift : Int32
  old_region_start : Int32
  old_region_end : Int32
  edit_start : Int32
  deleted : String
  replacement : String
  char_delta : Int32
}

///|
/// Validate a reindex window against the sessions it claims to describe.
/// Bookkeeping reuse falls back to full computation whenever this fails.
fn markdown_document_reindex_window_fits(
  window : MarkdownDocumentReindexWindow,
  previous : MarkdownDocumentSession,
  new_block_count : Int32,
) -> Bool {
  let suffix_old_start = window.suffix_new_start + window.suffix_shift
  let old_window_count = suffix_old_start - window.prefix_count
  window.prefix_count >= 0 &&
  window.prefix_count <= window.suffix_new_start &&
  window.suffix_new_start <= new_block_count &&
  old_window_count >= 1 &&
  suffix_old_start <= previous.blocks.length() &&
  suffix_old_start + (new_block_count - window.suffix_new_start) ==
  previous.blocks.length() &&
  previous.height_index.blocks.length() == previous.blocks.length() &&
  window.old_region_start <= window.old_region_end
}

///|
/// In-place tail move shared by the incremental-apply tables: every
/// element at index >= `from` moves to `index - shift`, so the live
/// length becomes `length - shift`. Only references move — records are
/// neither copied nor reallocated, which is what keeps a keystroke on a
/// 100k-block document from allocating a fresh table per pass.
fn[T] markdown_document_shift_tail(
  array : Array[T],
  from : Int32,
  shift : Int32,
) -> Unit {
  let length = array.length()
  if shift == 0 {
    return
  }
  if shift > 0 {
    // Shrinking: move left (destination is always behind the source), then
    // drop the tail.
    for i = from; i < length; i = i + 1 {
      array[i - shift] = array[i]
    }
    for _ in 0..<shift {
      ignore(array.pop())
    }
  } else {
    // Growing: extend with shared placeholders, then move right, back to
    // front so nothing is clobbered.
    let grow = -shift
    for _ in 0..<grow {
      array.push(array[0])
    }
    for i = length - 1; i >= from; i = i - 1 {
      array[i - shift] = array[i]
    }
  }
}

///|
/// The reindex window of the most recent session construction, keyed by
/// the session revision it produced. The scroll geometry reads it to
/// rebase its live entry in place after an incremental edit; any other
/// revision (or a full rebuild) falls back to the full block walk. The
/// UI runs single-threaded, so a module-level ref mirrors how the other
/// process-local caches work.
let markdown_document_last_rebase : Ref[(Int32, MarkdownDocumentReindexWindow?)] = Ref(
  (0, None),
)

///|
/// Char offset of every line start for the current document, keyed by the
/// session's document identity. The visible-window slice locates a block's
/// line range here by binary search instead of rescanning a multi-megabyte
/// block per paint (a novel-shaped document made every window build —
/// every frame — materialize and walk the whole block). The
/// structure-preserving apply maintains the array in place (one offset
/// shift); every other apply invalidates it, and the next query rebuilds
/// it from one line scan — free on the open path, whose merged scan is
/// still cached.
let markdown_document_line_index : Ref[(Int32, Array[Int32])] = Ref((-1, []))

///|
fn markdown_document_line_index_invalidate() -> Unit {
  markdown_document_line_index.val = (-1, [])
}

///|
fn markdown_document_session_line_index(
  session : MarkdownDocumentSession,
) -> Array[Int32] {
  let cached = markdown_document_line_index.val
  if cached.0 == session.document_identity && cached.1.length() > 0 {
    return cached.1
  }
  let scanned = markdown_editor_line_scan_cached_lines(session.source())
  let starts : Array[Int32] = []
  for line in scanned {
    starts.push(line.start)
  }
  if starts.length() == 0 {
    starts.push(0)
  }
  markdown_document_line_index.val = (session.document_identity, starts)
  starts
}

///|
/// The blank-line-delimited block cluster containing the edit. Blank-line
/// blocks are hard parser boundaries — no setext underline, table, list,
/// indented code block, or soft-wrapped paragraph continues across one,
/// and fences/definitions that could span them are excluded earlier — so
/// re-parsing just this cluster reproduces exactly what the full parse
/// produces for the same source range. A blank block is its own cluster.
fn markdown_document_edit_cluster(
  blocks : Array[MarkdownEditorBlock],
  transaction : MarkdownEditTransaction,
) -> MarkdownDocumentEditCluster? {
  let edit_start = transaction.edit_range.start
  let edit_end = markdown_editor_max_int(transaction.edit_range.end, edit_start)
  let mut start_index = blocks.length() - 1
  for index, block in blocks {
    if block.source_range.end >= edit_start {
      start_index = index
      break
    }
  }
  let mut end_index = start_index
  for index in start_index..<blocks.length() {
    end_index = index
    if blocks[index].source_range.end >= edit_end {
      break
    }
  }
  // Editing inside a blank block can turn the empty line into paragraph
  // content (or a marker line), which lazily joins the clusters on both
  // sides of it. Grow through this blank block so the region always
  // covers the fused result; for edits inside a non-blank block the
  // blank neighbors are hard boundaries and stop the growth.
  let mut grow_start = start_index
  while grow_start > 0 &&
        !markdown_document_editor_block_is_blank(blocks[grow_start - 1]) {
    grow_start = grow_start - 1
  }
  if markdown_document_editor_block_is_blank(blocks[start_index]) {
    if grow_start > 0 {
      grow_start = grow_start - 1
    }
    while grow_start > 0 &&
          !markdown_document_editor_block_is_blank(blocks[grow_start - 1]) {
      grow_start = grow_start - 1
    }
  }
  let mut grow_end = end_index
  while grow_end + 1 < blocks.length() &&
        !markdown_document_editor_block_is_blank(blocks[grow_end + 1]) {
    grow_end = grow_end + 1
  }
  if markdown_document_editor_block_is_blank(blocks[start_index]) {
    if grow_end + 1 < blocks.length() {
      grow_end = grow_end + 1
    }
    while grow_end + 1 < blocks.length() &&
          !markdown_document_editor_block_is_blank(blocks[grow_end + 1]) {
      grow_end = grow_end + 1
    }
  }
  Some({
    start_index: grow_start,
    end_index: grow_end,
    start_block_start: blocks[grow_start].source_range.start,
    end_block_end: blocks[grow_end].source_range.end,
  })
}

///|
/// A blank-line block: the empty paragraph the parser produces for each
/// whitespace-only source line. Its range is zero-width at the line
/// start and its cluster role is always a boundary.
fn markdown_document_editor_block_is_blank(block : MarkdownEditorBlock) -> Bool {
  block.block.text == "" &&
  block.block.inlines.is_empty() &&
  block.block.kind is Paragraph &&
  block.source_range.start == block.source_range.end
}
