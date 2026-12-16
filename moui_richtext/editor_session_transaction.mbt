// Edit transactions: construction from sources, edits, and input transforms, split 2026-12-16.

///|
pub fn MarkdownEditTransaction::replace_all(
  previous_source : String,
  source : String,
  caret~ : Int32 = markdown_editor_text_length(source),
  selection~ : @core.TextRange? = None,
  reason~ : MarkdownEditReason = ReplaceEdit,
) -> MarkdownEditTransaction {
  MarkdownEditTransaction::from_sources(
    previous_source,
    source,
    caret~,
    selection~,
    reason~,
  )
}

///|
pub fn MarkdownEditTransaction::from_sources(
  previous_source : String,
  source : String,
  caret~ : Int32 = markdown_editor_text_length(source),
  selection~ : @core.TextRange? = None,
  reason~ : MarkdownEditReason = TextInput,
) -> MarkdownEditTransaction {
  let previous_length = markdown_editor_text_length(previous_source)
  let source_length = markdown_editor_text_length(source)
  let (prefix, previous_prefix_offset, source_prefix_offset) = markdown_document_common_prefix(
    previous_source, source, previous_length, source_length,
  )
  let suffix = markdown_document_common_suffix_length(
    previous_source, source, previous_length, source_length, prefix,
  )
  let previous_suffix = previous_length - suffix
  let next_suffix = source_length - suffix
  {
    previous_source,
    source,
    edit_range: { start: prefix, end: previous_suffix, },
    replacement: markdown_document_source_substring_after_prefix(
      source, source_length, prefix, next_suffix, source_prefix_offset,
    ),
    deleted: markdown_document_source_substring_after_prefix(
      previous_source, previous_length, prefix, previous_suffix, previous_prefix_offset,
    ),
    caret,
    selection,
    reason,
  }
}

///|
fn markdown_document_common_prefix(
  previous_source : String,
  source : String,
  previous_length : Int32,
  source_length : Int32,
) -> (Int32, Int32, Int32) {
  let previous_utf16_length = previous_source.length()
  let source_utf16_length = source.length()
  let limit = markdown_editor_min_int(previous_length, source_length)
  let mut index = 0
  let mut previous_offset = 0
  let mut source_offset = 0
  while index < limit &&
        previous_offset < previous_utf16_length &&
        source_offset < source_utf16_length {
    match
      (
        previous_source.get_char(previous_offset),
        source.get_char(source_offset),
      ) {
      (Some(previous_char), Some(source_char)) =>
        if previous_char == source_char {
          previous_offset = previous_offset + previous_char.utf16_len()
          source_offset = source_offset + source_char.utf16_len()
          index = index + 1
        } else {
          return (index, previous_offset, source_offset)
        }
      _ => return (index, previous_offset, source_offset)
    }
  }
  (index, previous_offset, source_offset)
}

///|
fn markdown_document_common_suffix_length(
  previous_source : String,
  source : String,
  previous_length : Int32,
  source_length : Int32,
  prefix : Int32,
) -> Int32 {
  let limit = markdown_editor_min_int(
    previous_length - prefix,
    source_length - prefix,
  )
  let previous_iter = previous_source.rev_iter()
  let source_iter = source.rev_iter()
  let mut suffix = 0
  while suffix < limit {
    match (previous_iter.next(), source_iter.next()) {
      (Some(previous_char), Some(source_char)) =>
        if previous_char == source_char {
          suffix = suffix + 1
        } else {
          return suffix
        }
      _ => return suffix
    }
  }
  suffix
}

///|
fn markdown_document_source_substring_after_prefix(
  source : String,
  source_length : Int32,
  start : Int32,
  end : Int32,
  start_offset : Int32,
) -> String {
  let source_utf16_length = source.length()
  let end_offset = if end == source_length {
    source_utf16_length
  } else {
    source
    .offset_of_nth_char(
      end - start,
      start=start_offset,
      end=source_utf16_length,
    )
    .unwrap_or(source_utf16_length)
  }
  source.exact_view(start=start_offset, end=end_offset).to_owned()
}

///|
/// Build a transaction from a recorded edit range without scanning both
/// documents. Malformed ranges (out of bounds, or a negative replacement
/// length) fall back to the O(doc) from_sources diff.
fn MarkdownEditTransaction::from_replacement_range(
  previous_source : String,
  source : String,
  edit_range : MarkdownSourceRange,
  caret~ : Int32,
  selection~ : @core.TextRange?,
  reason~ : MarkdownEditReason,
) -> MarkdownEditTransaction {
  let previous_length = markdown_editor_text_length(previous_source)
  let source_length = markdown_editor_text_length(source)
  let replacement_length = source_length -
    edit_range.start -
    (previous_length - edit_range.end)
  if edit_range.start <= edit_range.end &&
    edit_range.end <= previous_length &&
    replacement_length >= 0 {
    return MarkdownEditTransaction::from_edit(
      previous_source,
      source,
      edit_range.start,
      deleted=markdown_editor_substring(
        previous_source,
        edit_range.start,
        edit_range.end,
      ),
      replacement=markdown_editor_substring(
        source,
        edit_range.start,
        edit_range.start + replacement_length,
      ),
      caret~,
      selection~,
      reason~,
    )
  }
  MarkdownEditTransaction::from_sources(
    previous_source,
    source,
    caret~,
    selection~,
    reason~,
  )
}

///|
pub fn MarkdownEditTransaction::from_edit_result(
  previous_source : String,
  result : MarkdownEditorEditResult,
  reason~ : MarkdownEditReason = CommandEdit,
) -> MarkdownEditTransaction {
  match result.edit_range {
    // The command recorded the exact range it replaced, so build the
    // transaction directly instead of re-scanning both documents.
    // Malformed ranges fall through to the from_sources diff below.
    Some(range) =>
      MarkdownEditTransaction::from_replacement_range(
        previous_source,
        result.source,
        range,
        caret=result.caret,
        selection=result.selection,
        reason~,
      )
    None =>
      MarkdownEditTransaction::from_sources(
        previous_source,
        result.source,
        caret=result.caret,
        selection=result.selection,
        reason~,
      )
  }
}

///|
pub fn MarkdownEditTransaction::from_input_transform(
  previous_source : String,
  transform : RichTextInputTransform,
  reason~ : MarkdownEditReason = TextInput,
) -> MarkdownEditTransaction {
  match transform.edit_range {
    // The transform chain recorded the exact range it replaced, so build
    // the transaction directly instead of re-scanning both documents.
    Some(range) =>
      MarkdownEditTransaction::from_replacement_range(
        previous_source,
        transform.text,
        range,
        caret=transform.caret,
        selection=transform.selection,
        reason~,
      )
    None =>
      MarkdownEditTransaction::from_sources(
        previous_source,
        transform.text,
        caret=transform.caret,
        selection=transform.selection,
        reason~,
      )
  }
}

///|
/// Build a transaction directly from the committed edit range (the shape
/// `from_sources` recovers by scanning both documents). The ranges are
/// already grapheme-normalized by the text control.
pub fn MarkdownEditTransaction::from_edit(
  previous_source : String,
  source : String,
  start : Int32,
  deleted~ : String,
  replacement~ : String,
  caret~ : Int32,
  selection~ : @core.TextRange? = None,
  reason~ : MarkdownEditReason = TextInput,
) -> MarkdownEditTransaction {
  {
    previous_source,
    source,
    edit_range: { start, end: start + markdown_editor_text_length(deleted), },
    replacement,
    deleted,
    caret,
    selection,
    reason,
  }
}
